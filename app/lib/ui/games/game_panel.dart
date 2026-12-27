import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat/client.dart';
import '../../games/battleships.dart';
import '../../games/dots.dart';
import '../../games/game.dart';
import '../../games/last_card.dart';
import '../../games/play.dart';
import '../../games/rent.dart';
import '../../games/table.dart';
import '../../games/word_by_word.dart';
import '../../sound/sounds.dart';
import '../group_screen.dart' show nameOf;
import 'boards.dart';
import 'computer_player.dart';
import 'dots_view.dart';
import 'game_sign.dart';
import 'guess_views.dart';
import 'know_view.dart';
import 'last_card_view.dart';
import 'question_sets.dart';
import 'new_game.dart';
import 'sea.dart';
import 'choices.dart';
import 'playing_card.dart';
import 'table_view.dart';
import 'word_view.dart';
import '../../words/tr.dart';

/// The game that is open, beside its chat or on top of it.
class OpenGame extends Notifier<({String chat, String id})?> {
  @override
  ({String chat, String id})? build() => null;
  void open(String chat, String id) => state = (chat: chat, id: id);
  void close() => state = null;
}

final openGameProvider = NotifierProvider<OpenGame, ({String chat, String id})?>(OpenGame.new);

/// The lines above a chat that were put away, with the game as it was then.
class PutAway extends Notifier<Set<(String, int)>> {
  @override
  Set<(String, int)> build() => const {};
  void add(Game game) => state = {...state, (game.id, game.moves)};
}

final putAwayProvider = NotifierProvider<PutAway, Set<(String, int)>>(PutAway.new);

/// The game that waits for [me], for the line above the chat. One that nobody
/// touched for a week is forgotten.
Game? _waiting(Map<String, Game> games, String me, Set<(String, int)> away) {
  final week = DateTime.now().subtract(const Duration(days: 7));
  return games.values.where((g) => g.turnOf(me) && g.at.isAfter(week) && !away.contains((g.id, g.moves))).lastOrNull;
}

/// Those that go on and are for [me], the newest first. After a month without a
/// move one is forgotten.
Iterable<Game> runningGames(Map<String, Game> games, String me) {
  final month = DateTime.now().subtract(const Duration(days: 30));
  return games.values.toList().reversed.where((g) => !g.over && g.at.isAfter(month) && (g.sideOf(me) != null || g.by == me || g.kind.guessing));
}

/// The open one of [games], or its latest rematch.
Game? openGame(Map<String, Game> games, String? id) {
  var game = games[id];
  while (game != null) {
    final next = games.values.where((g) => g.first.after == game!.id).lastOrNull;
    if (next == null) break;
    game = next;
  }
  return game;
}

/// The other games have a rematch, those to guess need a new word.
Future<void> _again(BuildContext context, WidgetRef ref, ChatClient client, String chat, Game game) async {
  final open = ref.read(openGameProvider.notifier);
  final String? id;
  if (game.kind == GameKind.know) {
    id = await newKnow(context, client, chat);
  } else if (game.kind.guessing) {
    id = await newGame(context, client, chat);
  } else if (game.level case final level?) {
    // On a board they take turns to begin.
    final board = game.table == null, begins = board && !game.first.computerBegins;
    final fleet = game.kind != GameKind.battleships ? null : begins ? await askFleet(context) : Fleet.any();
    id = game.kind == GameKind.battleships && fleet == null
        ? null
        : client.startGame(chat, game.kind, word: fleet?.text ?? game.table?.setup.again.text, after: game.id, level: level, computerBegins: begins);
  } else if (game.kind == GameKind.battleships) {
    final fleet = await askFleet(context);
    id = fleet == null ? null : client.startGame(chat, game.kind, word: fleet.text, after: game.id);
  } else if (game.table case final table?) {
    id = client.startGame(chat, game.kind, word: table.setup.again.text, after: game.id);
  } else {
    id = client.startGame(chat, game.kind, after: game.id);
  }
  if (id != null) open.open(chat, id);
}

/// Says when somebody moved in the open game, and how it ended.
class _Heard extends StatefulWidget {
  const _Heard(this.game, {super.key, required this.me});
  final Game game;
  final String me;

  @override
  State<_Heard> createState() => _HeardState();
}

class _HeardState extends State<_Heard> {
  late int _moves = widget.game.moves;
  late bool _over = widget.game.over;
  late (int, int)? _dice = _thrown;
  (int, int)? get _thrown => switch (widget.game.table?.round) { final RentDay r => r.dice, _ => null };

  @override
  void didUpdateWidget(_Heard old) {
    super.didUpdateWidget(old);
    final game = widget.game, moved = game.moves != _moves;
    if (game.over && !_over) {
      sounds.play(switch (game.ending!.winner) { null => Sfx.over, final who when who == widget.me => Sfx.win, _ => game.sideOf(widget.me) == null ? Sfx.over : Sfx.lose });
    } else if (moved) {
      sounds.play(switch (game.kind) { GameKind.gin || GameKind.lastCard => Sfx.card, GameKind.rent => _thrown == null || _thrown == _dice ? Sfx.coin : Sfx.dice, _ => Sfx.place }, loud: 0.8);
    }
    _moves = game.moves;
    _dice = _thrown;
    _over = game.over;
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// A game to play: whose turn it is, the board, and what else can be done.
class GamePanel extends ConsumerWidget {
  const GamePanel({super.key, required this.client, required this.chat, required this.game, this.onFold});
  final ChatClient client;
  final String chat;
  final Game game;

  /// Makes it a line, where it takes room from the chat.
  final VoidCallback? onFold;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final me = client.account;
    String name(String address) => nameOf(client, address);
    void play(String move) {
      HapticFeedback.lightImpact();
      client.playGame(chat, game, move);
    }

    final mine = game.turnOf(me), other = game.tooNew || game.tooOld, plays = game.sideOf(me) != null;
    final asked = game.offers != null && game.offers != me && plays;
    final others = runningGames(client.games(chat), me).where((g) => g.id != game.id).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heard(game, me: me, key: ValueKey(('heard', game.id))),
        if (game.level != null && chat == me) ComputerPlayer(game, key: ValueKey(('computer', game.id)), client: client, chat: chat),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(game.level == null ? game.kind.title : '${game.kind.title} · ${game.level!.title}', style: theme.textTheme.titleMedium),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        gameWords(game, me, name),
                        style: theme.textTheme.bodySmall?.copyWith(color: mine ? theme.colorScheme.primary : null, fontWeight: mine ? FontWeight.w600 : null),
                      ),
                    ),
                  ],
                ),
              ),
              if (others.isNotEmpty) _GamesMenu(others, client: client, chat: chat, others: true),
              if (!game.over && !other && (plays || game.by == me))
                PopupMenuButton<void>(
                  tooltip: tr('Game options'),
                  itemBuilder: (_) => [
                    if (game.kind == GameKind.chess && game.offers == null && game.level == null) PopupMenuItem(onTap: () => play(GameMessage.draw), child: Text(tr('Offer a draw'))),
                    if (game.table case final table?) PopupMenuItem(onTap: () => unawaited(_rules(context, table.setup)), child: Text(tr('Rules'))),
                    PopupMenuItem(onTap: () => _resign(context, play), child: Text(game.kind.guessing ? tr('Reveal the answer') : tr('Give up'))),
                  ],
                ),
              if (onFold != null) IconButton(onPressed: onFold, tooltip: tr('Minimise'), icon: const Icon(Icons.expand_less)),
              IconButton(onPressed: ref.read(openGameProvider.notifier).close, tooltip: tr('Close game'), icon: const Icon(Icons.close)),
            ],
          ),
        ),
        Flexible(
          child: LayoutBuilder(builder: (context, box) {
            final fits = _shrinks(game) && box.maxHeight >= 400;
            const around = EdgeInsets.fromLTRB(16, 0, 16, 12);
            final content = Center(
              heightFactor: 1,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  if (game.hangman case final hangman?)
                    HangmanView(hangman, mine: game.by == me, onGuess: mine ? (w) => client.guess(chat, game, w) : null)
                  else if (game.drawing case final drawing?)
                    DrawingView(drawing, guessers: [for (final g in game.guessers) g == me ? tr('You') : name(g)], mine: game.by == me, onGuess: mine ? (w) => client.guess(chat, game, w) : null)
                  else if (game.know case final know?)
                    KnowView(
                      know,
                      key: ValueKey(game.id),
                      id: game.id,
                      side: game.sideOf(me) ?? (game.other == null ? 0 : null),
                      names: [for (final side in const [0, 1]) switch (game.playerOf(side)) { null => tr('the other one'), final who => name(who) }],
                      over: game.over,
                      onDone: mine ? (a) => play(a.play) : null,
                      onAgain: game.kind.offered ? () => _again(context, ref, client, chat, game) : null,
                    )
                  else if (game.table case final table?) ...[
                    Flexible(
                      flex: fits ? 1 : 0,
                      child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: TableView(game, me: me, nameOf: name, onPlay: mine ? play : null, onAny: plays && !game.over && !other ? play : null, bot: client.isModel(chat) || game.level != null, fits: fits),
                      ),
                    ),
                    if (!game.over && !other && game.by == me && table.canBegin) FilledButton(onPressed: () => play(GameTable.begin), child: Text(tr('Start'))),
                  ] else
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: _boardWidth(context) * (game.kind == GameKind.battleships ? 0.9 : 1)),
                      // Who only looks on sees it as who begins.
                      child: Board(game.position!, side: game.other == game.by ? 0 : game.sideOf(me) ?? 0, onPlay: mine ? play : null, looksOn: game.sideOf(me) == null),
                    ),
                  if (client.unsentIn(chat, game) case final unsent when unsent.isNotEmpty)
                    TextButton(onPressed: () {
                        for (final id in unsent) {
                          client.retry(chat, id);
                        }
                      }, child: Text(tr('Not sent. Send again'))),
                  if (asked && !game.over) FilledButton(onPressed: () => play(GameMessage.draw), child: Text(tr('Accept draw'))),
                  if (game.kind.offered && (game.tooOld || game.over && !game.tooNew && game.know == null && (plays || game.kind.guessing)))
                    FilledButton.icon(
                      onPressed: () => _again(context, ref, client, chat, game),
                      icon: const Icon(Icons.replay),
                      label: Text(game.kind.guessing || game.tooOld ? tr('New game') : tr('Rematch')),
                    ),
                ],
              ),
            );
            return fits ? Padding(padding: around, child: content) : SingleChildScrollView(padding: around, child: content);
          }),
        ),
      ],
    );
  }

  /// Dragging tiles and scrolling don't go together, so all of it is in sight.
  static bool _shrinks(Game game) => game.table?.round is WordByWord;

  /// Something of the chat stays in sight below it.
  double _boardWidth(BuildContext context) => onFold == null ? 520 : max(200, MediaQuery.sizeOf(context).height * 0.46);

  Future<void> _rules(BuildContext context, Setup setup) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr('Rules')),
          content: Text(rulesOf(game.kind, setup).join('\n')),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Close')))],
        ),
      );

  Future<void> _resign(BuildContext context, void Function(String) play) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(game.kind.guessing ? tr('Reveal the answer?') : tr('Give up?')),
        content: Text(game.kind.guessing ? tr('This ends the game.') : tr('You lose this game.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Keep playing'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(game.kind.guessing ? tr('Reveal the answer') : tr('Give up'))),
        ],
      ),
    );
    if (sure == true) play(GameMessage.resign);
  }
}

/// On top of a chat: the open game, or a line for one that waits for the user.
/// [beside]: an open one has its own place next to the chat. [folded]: there is
/// no room for it now.
class GameDock extends ConsumerStatefulWidget {
  const GameDock({super.key, required this.client, required this.chat, required this.beside, required this.folded});
  final ChatClient client;
  final String chat;
  final bool beside, folded;

  @override
  ConsumerState<GameDock> createState() => _GameDockState();
}

class _GameDockState extends ConsumerState<GameDock> {
  bool _folded = false;

  /// Something in the game has the keyboard.
  bool _typing = false;

  @override
  Widget build(BuildContext context) {
    final me = widget.client.account, chat = widget.chat;
    final games = widget.client.games(chat);
    if (games.isEmpty) return const SizedBox.shrink();
    if (widget.client.isModel(chat)) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? widget.client.remind(chat) : null);
    final now = ref.watch(openGameProvider);
    final open = now?.chat == chat ? openGame(games, now!.id) : null;
    if (widget.beside && open != null) return const SizedBox.shrink();
    final game = open ?? _waiting(games, me, ref.watch(putAwayProvider));
    if (game == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final folded = open == null || _folded || widget.folded && !_typing;
    void unfold() {
      if (widget.folded) FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _folded = false);
      ref.read(openGameProvider.notifier).open(chat, game.id);
    }

    return Material(
      color: scheme.surfaceContainer,
      elevation: 2,
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
      clipBehavior: Clip.antiAlias,
      child: folded
            ? InkWell(
                onTap: unfold,
                child: Padding(
                  padding: const EdgeInsets.only(left: 16),
                  child: Row(
                    children: [
                      Icon(Icons.sports_esports_outlined, size: 20, color: scheme.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text('${game.kind.title}${game.kind.colon}${gameWords(game, me, (a) => nameOf(widget.client, a))}', maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      IconButton(
                        onPressed: () {
                          ref.read(putAwayProvider.notifier).add(game);
                          ref.read(openGameProvider.notifier).close();
                        },
                        tooltip: tr('Close game'),
                        icon: const Icon(Icons.close, size: 20),
                      ),
                    ],
                  ),
                ),
              )
            // Slides down. The other way it goes at once: the keyboard needs the room.
            : TweenAnimationBuilder(
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                builder: (_, open, child) => ClipRect(child: Align(alignment: Alignment.bottomCenter, heightFactor: open, child: child)),
                child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onFocusChange: (has) => setState(() => _typing = has),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: _most(context, game)),
                  child: GamePanel(client: widget.client, chat: chat, game: game, onFold: () => setState(() => _folded = true)),
                  ),
                ),
              ),
    );
  }

  double _most(BuildContext context, Game game) {
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    final room = MediaQuery.sizeOf(context).height - keyboard - 190;
    return max(120, keyboard > 0 ? room : room * (GamePanel._shrinks(game) ? 0.95 : 0.82));
  }
}

/// Floats over a chat while a game goes on in it that isn't open: the way back
/// to it, without looking for its message.
class GameButton extends ConsumerWidget {
  const GameButton({super.key, required this.client, required this.chat});
  final ChatClient client;
  final String chat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = client.account, all = client.games(chat);
    if (all.isEmpty) return const SizedBox.shrink();
    final now = ref.watch(openGameProvider);
    if (now?.chat == chat && openGame(all, now!.id) != null) return const SizedBox.shrink();
    // The line above the chat leads to that one.
    final line = _waiting(all, me, ref.watch(putAwayProvider));
    final games = runningGames(all, me).where((g) => g.id != line?.id).toList();
    if (games.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.topEnd,
      child: Padding(padding: const EdgeInsets.all(8), child: _GamesMenu(games, client: client, chat: chat)),
    );
  }
}

/// Leads to one of these [games]. With a dot when one waits for the user.
class _GamesMenu extends ConsumerWidget {
  const _GamesMenu(this.games, {required this.client, required this.chat, this.others = false});
  final List<Game> games;
  final ChatClient client;
  final String chat;

  /// They are beside the one that is open.
  final bool others;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = client.account;
    void open(Game g) => ref.read(openGameProvider.notifier).open(chat, g.id);
    return MenuAnchor(
      menuChildren: [
        for (final g in games)
          MenuItemButton(onPressed: () => open(g), child: Text('${g.kind.title}${g.kind.colon}${gameWords(g, me, (a) => nameOf(client, a))}')),
      ],
      builder: (_, menu, _) {
        // What it leads to is only clear when no other is open.
        void tap() => games.length == 1 && !others ? open(games.single) : menu.isOpen ? menu.close() : menu.open();
        final tooltip = others ? tr('Other games') : games.length == 1 ? tr('Open the game') : tr('Open a game');
        return Badge(
          isLabelVisible: games.any((g) => g.turnOf(me)),
          smallSize: 12,
          child: others
              ? IconButton(onPressed: tap, tooltip: tooltip, icon: const Icon(Icons.sports_esports_outlined))
              : IconButton.filledTonal(onPressed: tap, tooltip: tooltip, icon: const Icon(Icons.sports_esports_outlined)),
        );
      },
    );
  }
}

/// A game in the chat: what became of it, and the way to it. For the message
/// that began it, and the one that ended it.
class GameCard extends ConsumerWidget {
  const GameCard(this.message, {super.key, required this.client, required this.chat, required this.color, required this.text});
  final GameMessage message;
  final ChatClient client;
  final String chat;
  final Color color;

  /// The line for people.
  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final games = client.games(chat);
    final game = games[message.id];
    final open = ref.watch(openGameProvider);
    final style = TextStyle(color: color, fontSize: 15, height: 1.35);
    final ends = message.move != null;
    if (game == null) return Text(text, style: style);
    final me = client.account;
    final here = open?.chat == chat && openGame(games, open!.id)?.id == game.id;
    final again = games.values.any((g) => g.first.after == game.id);
    return SizedBox(
      width: 220,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text(ends ? GameMessage.saidIn(text) ?? text : '${GameMessage.shown}${game.kind.title}', style: style.copyWith(fontWeight: FontWeight.w600)),
          // Once is enough.
          if (ends || !game.over && !here)
            ExcludeSemantics(
              child: IgnorePointer(
                child: SizedBox(
                  height: 150,
                  child: Center(
                    child: switch (game) {
                      Game(:final hangman?) => CustomPaint(size: const Size(150, 130), painter: GallowsPainter(hangman.wrong, color, color)),
                      Game(:final drawing?) => AspectRatio(aspectRatio: 1, child: SketchView(drawing.sketch)),
                      Game(table: GameTable(:final WordByWord round)) => WordBoard(round),
                      Game(kind: GameKind.gin) => const SizedBox(width: 150, child: Row(spacing: 6, children: [Expanded(child: PlayingCard(0)), Expanded(child: PlayingCard(13))])),
                      Game(table: GameTable(:final LastCard round)) => SizedBox(width: 90, child: ColorCard(round.pile.last)),
                      Game(kind: GameKind.lastCard) => const SizedBox(width: 90, child: ColorCard('wW')),
                      Game(table: GameTable(:final Dots round)) => DotsView(round),
                      Game(kind: GameKind.dots || GameKind.duel || GameKind.signs || GameKind.rent) => SizedBox.square(dimension: 110, child: GameSign(game.kind)),
                      Game(table: _?) => const SizedBox.square(dimension: 72, child: WordTile('W', worth: 4)),
                      Game(know: _?) => Icon(Icons.favorite_outline, size: 72, color: color),
                      _ => Board(game.position!, still: true, side: game.other == game.by ? 0 : game.sideOf(me) ?? 0, looksOn: game.sideOf(me) == null),
                    },
                  ),
                ),
              ),
            ),
          if (!ends) Text(gameWords(game, me, (a) => nameOf(client, a)), style: style),
          if (!here && game.over && game.know?.done == true)
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: color, side: BorderSide(color: color.withValues(alpha: 0.5))),
              onPressed: () => ref.read(openGameProvider.notifier).open(chat, game.id),
              child: Text(tr('See the answers')),
            )
          else if (!here && !game.over)
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: color, side: BorderSide(color: color.withValues(alpha: 0.5))),
              onPressed: () => ref.read(openGameProvider.notifier).open(chat, game.id),
              child: Text(game.turnOf(me) ? tr('Play') : tr('View')),
            )
          else if (ends && !again && game.kind.offered && (game.sideOf(me) != null || game.kind.guessing))
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: color, side: BorderSide(color: color.withValues(alpha: 0.5))),
              onPressed: () => _again(context, ref, client, chat, game),
              child: Text(game.kind.guessing ? tr('New game') : game.know != null ? tr('More questions') : tr('Rematch')),
            ),
        ],
      ),
    );
  }
}
