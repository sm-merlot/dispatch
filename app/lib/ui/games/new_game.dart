import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat/client.dart';
import '../../games/result.dart';
import '../../games/battleships.dart';
import '../../games/brawl.dart';
import '../../games/chess.dart';
import '../../games/game.dart';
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
import 'question_sets.dart';
import 'sea.dart';
import 'choices.dart';
import 'word_view.dart';
import 'game_sign.dart';
import '../../words/tr.dart';
import '../fast/live.dart';

/// Asks which game, and for what it needs. Returns the id of the game that was
/// begun in [chat], or null. [onChosen]: one was chosen, which may have a screen
/// of its own.
Future<String?> newGame(BuildContext context, ChatClient client, String chat, {VoidCallback? onChosen}) async {
  final navigator = Navigator.of(context);
  // The computer plays what agents play.
  final alone = chat == client.account;
  bool fits(GameKind kind) => kind.forBots || !alone && !client.isModel(chat);
  // Those need eyes and thumbs.
  final live = !client.isModel(chat) && await client.hasLiveGames();
  if (!context.mounted) return null;
  // One live game at a time: in this chat, and for this user.
  final container = ProviderScope.containerOf(context), now = container.read(liveGameProvider), last = alone ? null : client.lastInvite(chat);
  var busy = !alone && now.active ? now.game!.invite.kind : null;
  if (busy == null && last != null && mayBeOn(last.at)) {
    final there = await peekInto(container.read(peekProvider), client, last.invite.room).timeout(const Duration(seconds: 2), onTimeout: () => null);
    if ((there?.people ?? 0) > 0) busy = last.invite.kind;
  }
  if (!context.mounted) return null;
  final taken = busy == null ? null : tr('One live game at a time: {0} is still open', [busy.title]);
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
            (tr('Single player'), [if (alone) ...SoloKind.values]),
            (tr('Turn based'), [for (final can in const [true, false]) ...[...GameKind.quick, ...GameKind.boards, ...GameKind.ofWords, ...GameKind.guesses].where((k) => k.offered && fits(k) == can)]),
            (tr('Multiplayer'), [if (live) ...FastKind.values.where((k) => k.offered)]),
          ])
            if (games.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
                child: Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
              ),
              if (games.first is FastKind && taken != null) Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 8), child: Text(taken)),
              GridView.extent(
                maxCrossAxisExtent: 124,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [for (final g in games) _GameTile(g, off: g is GameKind && !fits(g) ? tr('Needs other players') : g is FastKind ? taken : null)],
              ),
            ],
        ],
      ),
    ),
  );
  if (kind == null || !navigator.mounted) return null;
  onChosen?.call();
  if (kind is SoloKind) {
    await navigator.push(MaterialPageRoute<void>(builder: (_) => kind.screen(client)));
    return null;
  }
  if (kind is FastKind) {
    if (!alone && !client.takesOptions(chat)) {
      ProviderScope.containerOf(navigator.context).read(liveGameProvider).open(LiveGame.invites(client, chat, kind));
      return null;
    }
    await navigator.push(MaterialPageRoute<void>(builder: (_) => kind == FastKind.dustUp
                ? BrawlScreen(client: client, chat: chat)
                : StartScreen(kind)));
    return null;
  }
  if (alone) {
    final chosen = await showDialog<ChosenRules>(context: navigator.context, builder: (_) => RulesDialog(kind as GameKind, people: 2, alone: true));
    if (chosen == null) return null;
    final word = (kind as GameKind).atTable ? chosen.setup.text : kind == GameKind.battleships ? Fleet.any().text : null;
    return client.startGame(chat, kind, word: word, match: chosen.match, level: chosen.level);
  }
  if (kind == GameKind.know) return newKnow(navigator.context, client, chat);
  final chosen = await showDialog<ChosenRules>(context: navigator.context, builder: (_) => RulesDialog(kind as GameKind, people: client.groups[chat]?.members.length ?? 2));
  if (chosen == null || !navigator.mounted) return null;
  final match = chosen.match;
  switch (kind as GameKind) {
    case GameKind.battleships:
      final fleet = await askFleet(navigator.context);
      return fleet == null ? null : client.startGame(chat, kind, word: fleet.text, match: match);
    case final kind when kind.atTable:
      final setup = chosen.setup;
      // An agent is told which words it could lay.
      if (kind == GameKind.words && client.isModel(chat)) {
        await ProviderScope.containerOf(navigator.context).read(wordListProvider(WordByWord.lettersOf(setup)).future).then<void>((_) {}, onError: (_) {});
      }
      return client.startGame(chat, kind, word: setup.text, match: match);
    case _:
      return client.startGame(chat, kind, match: match);
  }
}

/// A game to choose, as a square. What it is like shows on a long press.
class _GameTile extends StatelessWidget {
  const _GameTile(this.game, {this.off});

  /// Why it is there to see, but not to choose, so that it doesn't seem to be
  /// gone.
  final String? off;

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
            GameKind.drawing => tr('Draw something for the others'),
            GameKind.know => tr('Answer, and guess what the other says'),
            GameKind.dots => tr('Draw lines and close boxes'),
            GameKind.duel => tr('Same word for everyone, fewest tries wins'),
            GameKind.signs => tr('Everyone at once, over in a minute'),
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
            _ => FittedBox(child: Text(kind.sign)),
          },
        ),
      final SoloKind kind => (kind.title, kind.about, FittedBox(child: Text(kind.sign))),
      _ => throw ArgumentError(game),
    };
    final hint = off ?? about;
    return Tooltip(
      message: hint,
      triggerMode: off != null ? TooltipTriggerMode.tap : null,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: off == null,
        hint: hint,
        child: Opacity(
          opacity: off != null ? 0.4 : 1,
          child: Material(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: off != null ? null : () => Navigator.of(context).pop(game),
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
      GameKind.drawing => Icon(Icons.draw_outlined, size: 34, color: scheme.primary),
      GameKind.know => Icon(Icons.favorite_outline, size: 34, color: scheme.primary),
      GameKind.dots || GameKind.duel || GameKind.signs => GameSign(kind),
      GameKind.words => GridView.count(
          crossAxisCount: 2,
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          children: [for (final l in ['W', 'O', 'R', 'D']) WordTile(l, worth: 0)],
        ),
    };
  }
}
