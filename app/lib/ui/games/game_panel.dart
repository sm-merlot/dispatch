import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat/client.dart';
import '../../games/battleships.dart';
import '../../games/dots.dart';
import '../../chat/store.dart';
import '../../games/game.dart';
import '../../games/guessing.dart';
import '../../games/session.dart';
import '../../games/invite.dart';
import '../../games/kitchen.dart';
import '../../games/play.dart';
import '../../games/result.dart';
import '../../games/table.dart';
import '../../games/word_by_word.dart';
import '../../sound/sounds.dart';
import '../fast/live.dart';
import '../group_screen.dart' show nameOf;
import '../kitchen/together.dart';
import 'boards.dart';
import 'cabinet_screen.dart';
import 'computer_player.dart';
import 'dots_view.dart';
import 'game_sign.dart';
import 'guess_views.dart';
import 'know_view.dart';
import 'question_sets.dart';
import 'sea.dart';
import 'choices.dart';
import 'table_view.dart';
import 'word_view.dart';
import '../../words/tr.dart';

/// The game that is open, beside its chat or on top of it. [still]: that one, and
/// not its latest rematch.
typedef Opened = ({String chat, String id, bool still});

class OpenGame extends Notifier<Opened?> {
  @override
  Opened? build() => null;
  void open(String chat, String id, {bool still = false}) => state = (chat: chat, id: id, still: still);
  void close() => state = null;
}

final openGameProvider = NotifierProvider<OpenGame, Opened?>(OpenGame.new);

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
  return games.values.toList().reversed.where((g) => !g.over && g.at.isAfter(month) && (g.sideOf(me) != null || g.by == me));
}

/// The open one of [games], or its latest rematch.
Game? openGame(Map<String, Game> games, Opened open) {
  var game = games[open.id];
  while (game != null && !open.still) {
    final next = games.values.where((g) => g.first.after == game!.id).lastOrNull;
    if (next == null) break;
    game = next;
  }
  return game;
}

/// The same game once more: the next round of its match, or a new one like it.
Future<void> _again(BuildContext context, WidgetRef ref, ChatClient client, String chat, Game game) async {
  final open = ref.read(openGameProvider.notifier);
  final String? id;
  final match = switch (Match.around(client.games(chat), game)) { final m? when m.over => m.of, _ => 1 };
  if (game.kind == GameKind.know) {
    id = await newKnow(context, client, chat);
  } else if (game.level case final level?) {
    // On a board they take turns to begin.
    final board = game.table == null, begins = board && !game.first.computerBegins;
    final fleet = game.kind != GameKind.battleships ? null : begins ? await askFleet(context) : Fleet.any();
    id = game.kind == GameKind.battleships && fleet == null
        ? null
        : client.startGame(chat, game.kind, word: fleet?.text ?? game.table?.setup.again.text, after: game.id, match: match, level: level, computerBegins: begins);
  } else if (game.kind == GameKind.battleships) {
    final fleet = await askFleet(context);
    id = fleet == null ? null : client.startGame(chat, game.kind, word: fleet.text, after: game.id, match: match);
  } else if (game.table case final table?) {
    id = client.startGame(chat, game.kind, word: table.setup.again.text, after: game.id, match: match);
  } else {
    id = client.startGame(chat, game.kind, after: game.id, match: match);
  }
  if (id != null) open.open(chat, id);
}

/// Says when somebody moved in the open game, and how it ended.
class _Heard extends StatefulWidget {
  const _Heard(this.game, {super.key, required this.client});
  final Game game;
  final ChatClient client;
  String get me => client.account;

  @override
  State<_Heard> createState() => _HeardState();
}

class _HeardState extends State<_Heard> {
  late int _moves = widget.game.moves;
  late bool _over = widget.game.over;

  @override
  void didUpdateWidget(_Heard old) {
    super.didUpdateWidget(old);
    final game = widget.game, moved = game.moves != _moves;
    if (game.over && !_over) {
      sounds.play(switch (game.ending!.winner) { null => Sfx.over, final who when who == widget.me => Sfx.win, _ => game.sideOf(widget.me) == null ? Sfx.over : Sfx.lose });
      unawaited(tellTrophies(context, widget.client));
    } else if (moved) {
      sounds.play(Sfx.place, loud: 0.8);
    }
    _moves = game.moves;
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
    final all = client.games(chat), match = Match.around(all, game), followed = all.values.any((g) => g.first.after == game.id);
    final others = runningGames(client.games(chat), me).where((g) => g.id != game.id).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heard(game, client: client, key: ValueKey(('heard', game.id))),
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
                    if (match != null) Text(matchWords(match, me, name), style: theme.textTheme.bodySmall),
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
                    PopupMenuItem(onTap: () => _resign(context, play), child: Text(tr('Give up'))),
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
                  if (game.know case final know?)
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
                      child: TableView(game, me: me, nameOf: name, onPlay: mine ? play : null, fits: fits),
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
                  if (game.kind.offered && (game.tooOld || game.over && !game.tooNew && game.know == null && plays && !followed))
                    FilledButton.icon(
                      onPressed: () => _again(context, ref, client, chat, game),
                      icon: const Icon(Icons.replay),
                      label: Text(game.tooOld ? tr('New game') : _againWords(match)),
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
        title: Text(tr('Give up?')),
        content: Text(tr('You lose this game.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Keep playing'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Give up'))),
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
    final open = now?.chat == chat ? openGame(games, now!) : null;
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
    if (now?.chat == chat && openGame(all, now!) != null) return const SizedBox.shrink();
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

/// How a match stands, or who won it.
String matchWords(Match match, String me, String Function(String address) nameOf) {
  final how = !match.over
      ? tr('Round {0} of {1}', [match.round, match.of])
      : switch (match.winner) { null => tr('The match is a draw'), final who when who == me => tr('You won the match'), final who => tr('{0} won the match', [nameOf(who)]) };
  return '$how · ${winsWords(match.wins, nameOf)}';
}

String winsWords(Wins wins, String Function(String address) nameOf) => [for (final w in wins) '${nameOf(w.who)} ${w.wins}'].join(' · ');

String _againWords(Match? match) => match != null && !match.over ? tr('Next round') : tr('Rematch');

/// How it went after an invitation to a live game, of which [mine] is one's own.
/// The points of the last one are [more]. [stars]: see [Results.kitchenStars].
({String how, String? more}) inviteWords(FastKind kind, Tally? tally, String me, String Function(String address) nameOf, {required bool mine, Map<int, int> stars = const {}}) {
  if (tally == null) return (how: mine ? tr('Waiting for others to join') : tr('Want to join?'), more: null);
  final last = tally.results.last, points = last.points, won = [for (final seat in last.won) last.who[seat]];
  if (last.kitchen case final now?) return (how: '${KitchenMeeting.named(now.level)} ${starsWords(now.stars)}', more: '${tr('Points: {0}', [points.first])} · ⭐ ${stars.values.fold(0, (a, b) => a + b)}/${Kitchen.levels * Kitchen.mostStars}');
  if (kind == FastKind.kitchen) return (how: tr('Best together: {0}', [tally.best]), more: tally.results.length < 2 ? null : tr('Last game: {0}', [points.firstOrNull ?? 0]));
  final how = won.contains(me)
      ? tr('You won')
      : won.isEmpty
          ? tr('A draw')
          : tr('{0} won', [won.map(nameOf).join(', ')]);
  final seat = last.who.indexOf(me), goals = [...points]..sort();
  return (
    how: how,
    more: switch (kind) {
      // One's own goals first.
      FastKind.football when points.length == 2 => seat < 0 || last.won.contains(seat) ? goals.reversed.join(':') : goals.join(':'),
      FastKind.party when points.length >= last.who.length => [for (final (i, who) in last.who.indexed) '${nameOf(who)} ${points[i]}'].join(' · '),
      _ => null,
    },
  );
}

/// The messages that began and ended games, also those that ask for a live one,
/// when nothing else was said between them: a line in the middle of the chat, as
/// they are from the app and from nobody in particular. It is about the latest,
/// and opens to show them all.
class GameTile extends ConsumerStatefulWidget {
  const GameTile(this.messages, {super.key, required this.client, required this.chat, required this.newest, required this.onDelete});

  /// The oldest first.
  final List<ChatMessage> messages;
  final ChatClient client;
  final String chat;

  /// Nothing came after it.
  final bool newest;
  final VoidCallback onDelete;

  @override
  ConsumerState<GameTile> createState() => _GameTileState();
}

class _GameTileState extends ConsumerState<GameTile> {
  bool _unfolded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), quiet = theme.colorScheme.onSurfaceVariant, client = widget.client, chat = widget.chat, me = client.account;
    final small = theme.textTheme.bodySmall?.copyWith(color: quiet);
    String name(String address) => nameOf(client, address);
    final games = client.games(chat), tallies = client.tallies(chat), now = ref.watch(openGameProvider);
    final open = now?.chat == chat ? openGame(games, now!) : null;
    // Each once, where it was last heard of: by the id of the game, or the room.
    final all = <String, ({ChatMessage m, Invite? invite})>{};
    for (final m in widget.messages) {
      final invite = Invite.parse(m.body), id = invite?.room ?? GameMessage.parse(m.body)!.id;
      all
        ..remove(id)
        ..[id] = (m: m, invite: invite);
    }
    final MapEntry(key: id, value: (m: message, :invite)) = all.entries.last;
    final game = invite == null ? games[id] : null, match = game == null ? null : Match.around(games, game);
    final ended = [
      for (final MapEntry(key: id, value: (m: _, :invite)) in all.entries)
        if (invite != null) ?tallies[id]?.results.last.at else if (games[id] case final g? when g.over) g.at,
    ];
    final session = ended.isEmpty ? null : client.session(chat, ended.reduce((a, b) => a.isAfter(b) ? a : b));
    final failed = [for (final m in widget.messages) if (m.delivery == Delivery.failed) m.id];
    ({String how, String? more}) invited(Invite i, ChatMessage m) => inviteWords(i.kind, tallies[i.room], me, name, mine: m.mine, stars: i.kind == FastKind.kitchen ? client.kitchenStars(chat) : const {});
    final live = ref.watch(liveGameProvider);
    bool closed(Invite i, ChatMessage m) => client.hasClosed(chat, i, m);
    InlineSpan line(String id, ChatMessage m, Invite? invite) {
      final (title, how) = switch (games[id]) {
        _ when invite != null && live.isIn(invite.room) => ('${invite.kind.title}: ', live.playing ? tr('The game is on') : tr('You\'re in the room')),
        // What was played there still counts.
        _ when invite != null => ('${invite.kind.title}: ', closed(invite, m) && tallies[invite.room] == null ? tr('The room is closed') : invited(invite, m).how),
        final g? => ('${g.kind.title}${g.kind.colon}', gameWords(g, me, name)),
        // Of a game that can't be followed there is only the line for people.
        null => (_said(m).substring(GameMessage.shown.length), ''),
      };
      return TextSpan(children: [TextSpan(text: title), TextSpan(text: how, style: const TextStyle(fontWeight: FontWeight.w600))]);
    }

    final again = game != null && game.over && !game.tooNew && widget.newest && game.kind.offered && game.sideOf(me) != null && !games.values.any((g) => g.first.after == id);
    final opener = ref.read(openGameProvider.notifier);
    void join(Invite invite) => live.open(LiveGame(client, chat, invite));
    final opens = game != null || all.length > 1;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Material(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: opens ? () => setState(() => _unfolded = !_unfolded) : null,
              onLongPress: widget.onDelete,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 2,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        Icon(Icons.sports_esports_outlined, size: 16, color: quiet),
                        Flexible(
                          child: ListenableBuilder(
                            listenable: live,
                            builder: (_, _) => Text.rich(line(id, message, invite), style: theme.textTheme.bodyMedium?.copyWith(color: quiet)),
                          ),
                        ),
                        if (opens) Icon(_unfolded ? Icons.expand_less : Icons.expand_more, size: 18, color: quiet, semanticLabel: _unfolded ? tr('Show less') : tr('Show more')),
                      ],
                    ),
                    if (match != null) Text(matchWords(match, me, name), textAlign: TextAlign.center, style: small),
                    if (invite != null)
                      if (invited(invite, message).more case final more?) Text(more, textAlign: TextAlign.center, style: small),
                    // A match alone has said it already.
                    if (session != null && session.wins.length > 1 && session.games > (match?.played ?? 1))
                      Text(tr('Wins: {0}', [winsWords(session.wins, name)]), textAlign: TextAlign.center, style: small),
                    if (_unfolded)
                      for (final MapEntry(key: id, value: (:m, :invite)) in all.entries)
                        InkWell(
                          onTap: invite != null ? (client.lastInvite(chat)?.invite.room == invite.room ? () => join(invite) : null) : games[id] == null ? null : () => opener.open(chat, id, still: true),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              spacing: 12,
                              children: [
                                if (invite != null)
                                  ExcludeSemantics(child: SizedBox.square(dimension: 72, child: Center(child: Text(invite.kind.sign, style: const TextStyle(fontSize: 40)))))
                                else if (games[id] case final g?)
                                  ExcludeSemantics(child: IgnorePointer(child: SizedBox.square(dimension: 72, child: FittedBox(child: SizedBox(width: 150, height: 150, child: Center(child: _picture(g, me))))))),
                                Expanded(
                                  child: Text.rich(
                                    TextSpan(children: [
                                      line(id, m, invite),
                                      if (invite != null)
                                        if (invited(invite, m).more case final more?) TextSpan(text: '\n$more', style: small),
                                    ]),
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ),
                                Text(TimeOfDay.fromDateTime(m.at.toLocal()).format(context), style: small),
                              ],
                            ),
                          ),
                        ),
                    if (failed.isNotEmpty)
                      TextButton(
                        style: _slim,
                        onPressed: () {
                          for (final id in failed) {
                            client.retry(chat, id);
                          }
                        },
                        child: Text(tr('Not sent. Send again')),
                      ),
                    if (invite != null) ...[
                      // One game at a time: only the latest is still on.
                      if (client.lastInvite(chat)?.invite.room == invite.room) InviteFoot(client, chat, invite, key: ValueKey(invite.room), at: message.at),
                    ] else if (game != null && !game.over && open?.id != id)
                      TextButton(style: _slim, onPressed: () => opener.open(chat, id), child: Text(game.turnOf(me) ? tr('Play') : tr('View')))
                    else if (again)
                      TextButton(
                        style: _slim,
                        onPressed: () => _again(context, ref, client, chat, game),
                        child: Text(game.know != null ? tr('More questions') : _againWords(match)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _slim = ButtonStyle(visualDensity: VisualDensity.compact);

  static String _said(ChatMessage m) {
    final line = m.body.split('\n').first;
    return GameMessage.saidIn(line) ?? line;
  }

  /// How it stands, in small.
  static Widget _picture(Game game, String me) => switch (game) {
        Game(table: GameTable(round: Drawings(:final now, :final last))) when (now ?? last) != null => AspectRatio(aspectRatio: 1, child: SketchView((now ?? last)!.sketch)),
        Game(table: GameTable(:final WordByWord round)) => WordBoard(round),
        Game(table: GameTable(:final Dots round)) => DotsView(round),
        Game(kind: GameKind.words) => const SizedBox.square(dimension: 72, child: WordTile('W', worth: 4)),
        Game(table: _?) => SizedBox.square(dimension: 110, child: GameSign(game.kind)),
        Game(know: _?) => const Icon(Icons.favorite_outline, size: 72),
        _ => Board(game.position!, still: true, side: game.other == game.by ? 0 : game.sideOf(me) ?? 0, looksOn: game.sideOf(me) == null),
      };
}
