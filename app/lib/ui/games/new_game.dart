import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat/client.dart';
import '../../games/battleships.dart';
import '../../games/brawl.dart';
import '../../games/chess.dart';
import '../../games/game.dart';
import '../../games/guessing.dart';
import '../../games/invite.dart';
import '../../games/play.dart';
import '../../games/position.dart';
import '../../games/rows.dart';
import '../../games/word_by_word.dart';
import '../../games/word_list.dart';
import '../brawl/brawl_screen.dart';
import '../brawl/painter.dart';
import '../fast/start_screen.dart';
import '../solo/solo.dart';
import 'boards.dart';
import 'guess_views.dart';
import 'last_card_view.dart';
import 'question_sets.dart';
import 'sea.dart';
import 'choices.dart';
import 'playing_card.dart';
import 'word_view.dart';
import 'game_sign.dart';
import '../../words/tr.dart';
import '../fast/room_screen.dart';

/// Asks which game, and for what it needs. Returns the id of the game that was
/// begun in [chat], or null.
Future<String?> newGame(BuildContext context, ChatClient client, String chat) async {
  final navigator = Navigator.of(context);
  // The computer plays what agents play.
  final alone = chat == client.account;
  bool fits(GameKind kind) => kind.forBots || !alone && !client.isModel(chat);
  // Three are enough to find them again.
  final last = {for (final g in client.games(chat).values.toList().reversed) g.kind}.where(fits).take(3).toList();
  // Those need eyes and thumbs.
  final live = !client.isModel(chat) && await client.hasLiveGames();
  if (!context.mounted) return null;
  final kind = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 480),
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          for (final (title, games) in <(String, List<Object>)>[
            (tr('Recent'), last),
            (tr('Single player'), [if (alone) ...SoloKind.values]),
            (tr('Turn based'), [for (final can in const [true, false]) ...[...GameKind.quick, ...GameKind.boards, ...GameKind.cardsAndWords, ...GameKind.guesses].where((k) => fits(k) == can && !last.contains(k))]),
            (tr('Multiplayer'), [if (live) ...FastKind.values]),
          ])
            if (games.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                child: Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              ),
              GridView.extent(
                maxCrossAxisExtent: 124,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [for (final g in games) _GameTile(g, off: g is GameKind && !fits(g))],
              ),
            ],
        ],
      ),
    ),
  );
  if (kind == null || !navigator.mounted) return null;
  if (kind is SoloKind) {
    await navigator.push(MaterialPageRoute<void>(builder: (_) => kind.screen(client)));
    return null;
  }
  if (kind is FastKind) {
    await navigator.push(MaterialPageRoute<void>(builder: (_) => !alone && !client.takesOptions(chat)
            ? RoomScreen.invites(client, chat, kind)
            : kind == FastKind.dustUp
                ? BrawlScreen(client: client, chat: chat)
                : StartScreen(kind)));
    return null;
  }
  if (alone) {
    final chosen = await showDialog<ChosenRules>(context: navigator.context, builder: (_) => RulesDialog(kind as GameKind, group: false, alone: true));
    if (chosen == null) return null;
    final word = (kind as GameKind).atTable ? chosen.setup.text : kind == GameKind.battleships ? Fleet.any().text : null;
    return client.startGame(chat, kind, word: word, level: chosen.level);
  }
  switch (kind as GameKind) {
    case GameKind.hangman:
      final word = await showDialog<String>(context: navigator.context, builder: (_) => const _WordDialog());
      return word == null ? null : client.startGame(chat, kind, word: word);
    case GameKind.drawing:
      final made = await navigator.push(MaterialPageRoute<({String word, Sketch sketch})>(fullscreenDialog: true, builder: (_) => const DrawPage()));
      return made == null ? null : client.startGame(chat, kind, word: made.word, sketch: made.sketch);
    case GameKind.battleships:
      final fleet = await askFleet(navigator.context);
      return fleet == null ? null : client.startGame(chat, kind, word: fleet.text);
    case GameKind.know:
      return newKnow(navigator.context, client, chat);
    case final kind when kind.atTable:
      final chosen = await showDialog<ChosenRules>(context: navigator.context, builder: (_) => RulesDialog(kind, group: client.groups.has(chat)));
      final setup = chosen?.setup;
      // An agent is told which words it could lay.
      if (setup != null && kind == GameKind.words && client.isModel(chat) && navigator.mounted) {
        await ProviderScope.containerOf(navigator.context).read(wordListProvider(WordByWord.lettersOf(setup)).future).then<void>((_) {}, onError: (_) {});
      }
      return setup == null ? null : client.startGame(chat, kind, word: setup.text);
    case _:
      return client.startGame(chat, kind);
  }
}

/// A game to choose, as a square. What it is like shows on a long press.
class _GameTile extends StatelessWidget {
  const _GameTile(this.game, {this.off = false});

  /// To see, but not to choose, so that it doesn't seem to be gone.
  final bool off;

  /// A [GameKind], a [FastKind] or a [SoloKind].
  final Object game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (title, about, sample) = switch (game) {
      final GameKind kind => (
          kind.title,
          switch (kind) {
            GameKind.ticTacToe => tr('Three in a row wins'),
            GameKind.fourInARow => tr('Four in a row wins'),
            GameKind.chess => tr('Take as long as you like'),
            GameKind.battleships => tr('Find their ships before they find yours'),
            GameKind.hangman => tr('Think of a word for the others'),
            GameKind.drawing => tr('Draw something for the others'),
            GameKind.know => tr('Answer, and guess what the other says'),
            GameKind.dots => tr('Draw lines and close boxes'),
            GameKind.duel => tr('Same word for everyone, fewest tries wins'),
            GameKind.signs => tr('Everyone at once, over in a minute'),
            GameKind.rent => tr('Buy streets, build houses, collect rent'),
            GameKind.lastCard => tr('Match the colour or symbol, and get rid of your cards'),
            GameKind.gin => tr('Collect sets and runs, and knock first'),
            GameKind.words => tr('Make crossing words with your tiles'),
          },
          _Sample(kind),
        ),
      final FastKind kind => (
          kind.title,
          switch (kind) {
            FastKind.dustUp => tr('Knock the computer off the stage, or beat a record alone'),
            FastKind.kitchen => tr('Chop, cook and serve together, against the clock'),
            FastKind.football => tr('Football with super goals, bananas and no referee'),
            FastKind.party => tr('Hot potato, thin ice and other quick games'),
          },
          switch (kind) {
            FastKind.dustUp => const FighterView(Fighter.dot, 0, size: 48),
            FastKind.kitchen => const FittedBox(child: Text('🍲')),
            FastKind.football => const FittedBox(child: Text('⚽')),
            FastKind.party => const FittedBox(child: Text('🎉')),
          },
        ),
      final SoloKind kind => (kind.title, kind.about, FittedBox(child: Text(kind.sign))),
      _ => throw ArgumentError(game),
    };
    final hint = off ? tr('Needs other players') : about;
    return Tooltip(
      message: hint,
      triggerMode: off ? TooltipTriggerMode.tap : null,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: !off,
        hint: hint,
        child: Opacity(
          opacity: off ? 0.4 : 1,
          child: Material(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: off ? null : () => Navigator.of(context).pop(game),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
                child: Column(
                  children: [
                    Expanded(child: Center(child: AspectRatio(aspectRatio: 1, child: ExcludeSemantics(child: IgnorePointer(child: sample))))),
                    const SizedBox(height: 4),
                    // Two lines, so that all the pictures are as big.
                    SizedBox(
                      height: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4).scale(30),
                      child: Center(
                        child: Text(title,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
                            style: theme.textTheme.labelMedium?.copyWith(height: 1.15)),
                      ),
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
}

/// A game in small.
class _Sample extends StatelessWidget {
  const _Sample(this.kind);
  final GameKind kind;

  static Position _after(Position p, String moves) => moves.split(' ').fold(p, (p, m) => p.play(m)!);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return switch (kind) {
      GameKind.ticTacToe => Board(_after(TicTacToe(), '5 1 3 7')),
      GameKind.fourInARow => Center(child: Board(_after(FourInARow(), 'd d c e e c b'))),
      GameKind.chess => Board(Chess()),
      GameKind.battleships => const Sea(
          ships: [Ship(11, ShipKind.battleship, down: false), Ship(38, ShipKind.cruiser, down: true), Ship(62, ShipKind.submarine, down: false)],
          hits: {48: true, 58: true, 35: false, 81: false},
          mine: true,
        ),
      GameKind.hangman => CustomPaint(painter: GallowsPainter(5, scheme.onSurface, scheme.error)),
      GameKind.drawing => Icon(Icons.draw_outlined, size: 34, color: scheme.primary),
      GameKind.know => Icon(Icons.favorite_outline, size: 34, color: scheme.primary),
      GameKind.dots || GameKind.duel || GameKind.signs || GameKind.rent => GameSign(kind),
      GameKind.lastCard => const Row(children: [Expanded(child: ColorCard('c7')), Expanded(child: ColorCard('tR'))]),
      GameKind.gin => const Row(children: [Expanded(child: PlayingCard(0)), Expanded(child: PlayingCard(13))]),
      GameKind.words => GridView.count(
          crossAxisCount: 2,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          children: [for (final l in ['W', 'O', 'R', 'D']) WordTile(l, worth: 0)],
        ),
    };
  }
}

class _WordDialog extends StatefulWidget {
  const _WordDialog();

  @override
  State<_WordDialog> createState() => _WordDialogState();
}

class _WordDialogState extends State<_WordDialog> {
  final _word = TextEditingController();

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final word = _word.text.trim(), fits = Hangman.fits(word);
    void done() => Navigator.of(context).pop(word);
    return AlertDialog(
      title: Text(tr('Your word')),
      content: TextField(
        controller: _word,
        autofocus: true,
        maxLength: Hangman.longest,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        onSubmitted: fits ? (_) => done() : null,
        decoration: InputDecoration(
          hintText: tr('A word, or a few'),
          errorText: word.length > 1 && !fits ? tr('Only letters and spaces') : null,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
        FilledButton(onPressed: fits ? done : null, child: Text(tr('Start'))),
      ],
    );
  }
}

/// Somewhere to draw, with a word to draw. Gives both back.
class DrawPage extends StatefulWidget {
  const DrawPage({super.key});

  @override
  State<DrawPage> createState() => _DrawPageState();
}

class _DrawPageState extends State<DrawPage> {
  final _word = TextEditingController(text: _any());
  final _strokes = <Stroke>[];
  int _colour = 0, _width = 1;

  static String _any() => tr(thingsToDraw[Random().nextInt(thingsToDraw.length)]);

  bool get _full => Sketch(_strokes).points >= Sketch.most;

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  Point<int> _at(Offset at, double size) => Point((at.dx / size * 255).round().clamp(0, 255), (at.dy / size * 255).round().clamp(0, 255));

  void _begin(Offset at, double size) {
    if (_full) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _strokes.add(Stroke(_colour, _width, [_at(at, size)])));
  }

  void _move(Offset at, double size) {
    if (_strokes.isEmpty || _full) return;
    final p = _at(at, size), points = _strokes.last.points;
    // Closer together they only make the message longer.
    if (points.last.squaredDistanceTo(p) < 5) return;
    setState(() => points.add(p));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final word = _word.text.trim();
    final ready = _strokes.isNotEmpty && word.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Draw')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: ready ? () => Navigator.of(context).pop((word: word, sketch: Sketch([..._strokes]))) : null, child: Text(tr('Send'))),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                spacing: 12,
                children: [
                  TextField(
                    controller: _word,
                    maxLength: Drawing.longest,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: tr('What you draw'),
                      counterText: '',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(onPressed: () => setState(() => _word.text = _any()), tooltip: tr('Something else'), icon: const Icon(Icons.casino_outlined)),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: LayoutBuilder(
                          builder: (context, box) => Listener(
                            // Not a gesture: nothing on this page is to take it away.
                            onPointerDown: (e) => _begin(e.localPosition, box.maxWidth),
                            onPointerMove: (e) => _move(e.localPosition, box.maxWidth),
                            child: DecoratedBox(
                              position: DecorationPosition.foreground,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: scheme.outlineVariant)),
                              child: SketchView(Sketch(_strokes)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_full) Text(tr('That\'s all that fits.')),
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      for (final (i, c) in Sketch.colours.indexed)
                        Semantics(
                          button: true,
                          selected: i == _colour,
                          label: [tr('Black'), tr('Red'), tr('Orange'), tr('Yellow'), tr('Green'), tr('Blue'), tr('Purple'), tr('Brown'), tr('White')][i],
                          child: InkResponse(
                            onTap: () => setState(() => _colour = i),
                            radius: 22,
                            child: Container(
                              width: 30,
                              height: 30,
                              margin: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Color(c),
                                shape: BoxShape.circle,
                                border: Border.all(color: i == _colour ? scheme.primary : scheme.outlineVariant, width: i == _colour ? 4 : 1),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final (i, name) in [tr('Thin'), tr('Medium'), tr('Thick')].indexed)
                        IconButton(
                          onPressed: () => setState(() => _width = i),
                          isSelected: i == _width,
                          tooltip: name,
                          style: IconButton.styleFrom(backgroundColor: i == _width ? scheme.secondaryContainer : null),
                          icon: Icon(Icons.circle, size: 7.0 + 7 * i),
                        ),
                      const SizedBox(width: 24),
                      IconButton(
                        onPressed: _strokes.isEmpty ? null : () => setState(_strokes.removeLast),
                        tooltip: tr('Undo'),
                        icon: const Icon(Icons.undo),
                      ),
                      IconButton(
                        onPressed: _strokes.isEmpty ? null : () => setState(_strokes.clear),
                        tooltip: tr('Start again'),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
