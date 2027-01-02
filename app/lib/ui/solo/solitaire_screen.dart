import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../chat/client.dart';
import '../../games/solitaire.dart';
import '../../sound/sounds.dart';
import '../../words/tr.dart';
import '../games/playing_card.dart';
import 'result_picture.dart';
import 'solo.dart';

/// Klondike: a tap sends a card where it fits, or it is dragged.
class SolitaireScreen extends StatefulWidget {
  const SolitaireScreen({super.key, required this.client});
  final ChatClient client;

  @override
  State<SolitaireScreen> createState() => _SolitaireScreenState();
}

class _SolitaireScreenState extends State<SolitaireScreen> {
  Solitaire? _game;
  final _before = <Solitaire>[];
  int _won = 0;
  Timer? _finishing;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _finishing?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final kept = Solitaire.read(await SoloStore.text('solitaire')), won = await SoloStore.best('solitaire');
    if (!mounted) return;
    setState(() {
      _game = kept ?? Solitaire.deal(1);
      _won = won ?? 0;
    });
  }

  void _set(Solitaire game) {
    setState(() => _game = game);
    unawaited(SoloStore.keep('solitaire', game.text));
  }

  void _play(Solitaire? next) {
    final game = _game;
    if (next == null || game == null) return unawaited(HapticFeedback.heavyImpact());
    unawaited(HapticFeedback.selectionClick());
    sounds.play(next.won ? Sfx.win : Sfx.card);
    _before.add(game);
    _set(next);
    if (next.won) {
      setState(() => _won++);
      unawaited(SoloStore.keepBest('solitaire', _won));
    }
  }

  void _undo() => _set(_before.removeLast());

  void _deal(int draws) {
    _finishing?.cancel();
    _before.clear();
    _set(Solitaire.deal(draws));
  }

  void _finish() {
    _finishing = Timer.periodic(const Duration(milliseconds: 90), (timer) {
      final next = _game?.finish();
      next == null ? timer.cancel() : _play(next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final game = _game;
    return Scaffold(
      appBar: AppBar(
        title: Text(SoloKind.solitaire.title),
        actions: [
          IconButton(onPressed: _before.isEmpty || (game?.won ?? true) ? null : _undo, tooltip: tr('Undo'), icon: const Icon(Icons.undo)),
          PopupMenuButton<int>(
            tooltip: tr('New game'),
            icon: const Icon(Icons.replay),
            onSelected: _deal,
            itemBuilder: (_) => [
              PopupMenuItem(value: 1, child: Text(tr('New game, turn one card'))),
              PopupMenuItem(value: 3, child: Text(tr('New game, turn three cards'))),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: game == null
            ? const SizedBox()
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: game.won
                        ? Center(
                            child: SoloEnd(
                              tr('All cards are up!'),
                              more: tr('Games won: {0}', [_won]),
                              onShare: () => shareResult(context, widget.client, SoloKind.solitaire, '🃏 ${tr('Solitaire')}: ${tr('All cards are up!')}', ResultPicture.solitaire()),
                              onAgain: () => _deal(game.draws),
                            ),
                          )
                        : LayoutBuilder(builder: (context, box) => _table(game, box)),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _table(Solitaire game, BoxConstraints box) {
    const gap = 4.0;
    final width = (box.maxWidth - 6 * gap) / 7, height = width / PlayingCard.ratio;
    // What is open shows its corner. All has to fit without scrolling.
    final room = box.maxHeight - height * 2 - 60;
    final most = [for (final (i, c) in game.columns.indexed) game.shut[i] * 0.45 + max(0, c.length - game.shut[i] - 1)].reduce(max);
    final step = min(height * 0.36, room / max(1, most));

    Widget card(int? c) => SizedBox(width: width, height: height, child: PlayingCard(c));
    Widget empty([Widget? child]) => Container(
          width: width,
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(width * 0.12), border: Border.all(color: Theme.of(context).colorScheme.outlineVariant, width: 1.5)),
          child: child,
        );
    Widget pile(List<int> cards, double step) => SizedBox(
          width: width,
          height: height + step * (cards.length - 1),
          child: Stack(children: [for (final (i, c) in cards.indexed) Positioned(top: i * step, child: card(c))]),
        );
    Widget moving(Spot from, Widget child) => Draggable<Spot>(
          data: from,
          onDragStarted: () => unawaited(HapticFeedback.selectionClick()),
          feedback: Material(type: MaterialType.transparency, child: pile(game.held(from), step)),
          childWhenDragging: Opacity(opacity: 0.25, child: child),
          child: GestureDetector(onTap: () => _play(game.sent(from)), child: child),
        );
    Widget target(Solitaire? Function(Spot) next, Widget child) => DragTarget<Spot>(
          onWillAcceptWithDetails: (d) => next(d.data) != null,
          onAcceptWithDetails: (d) => _play(next(d.data)),
          builder: (context, over, _) => over.isEmpty ? child : DecoratedBox(position: DecorationPosition.foreground, decoration: BoxDecoration(borderRadius: BorderRadius.circular(width * 0.12), border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2.5)), child: child),
        );

    final shown = game.waste.length <= game.draws ? game.waste : game.waste.sublist(game.waste.length - (game.draws == 1 ? 1 : 3));
    return Column(
      children: [
        Row(
          spacing: gap,
          children: [
            Semantics(
              button: true,
              label: game.stock.isEmpty ? tr('Turn the cards over') : tr('Draw a card'),
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => _play(game.draw()),
                child: game.stock.isEmpty ? empty(const Icon(Icons.refresh)) : card(null),
              ),
            ),
            SizedBox(
              width: width * 2 + gap,
              height: height,
              child: Stack(
                children: [
                  for (final (i, c) in shown.indexed)
                    Positioned(
                      left: i * width * 0.4,
                      child: i == shown.length - 1 ? moving(const OnWaste(), card(c)) : card(c),
                    ),
                ],
              ),
            ),
            for (var s = 0; s < 4; s++)
              target(
                game.up,
                game.foundations[s] == 0 ? empty(Text('${const ['♠', '♥', '♦', '♣'][s]}\u{fe0e}', style: TextStyle(fontSize: width * 0.5, color: Theme.of(context).colorScheme.outline))) : moving(OnFoundation(s), card(s * 13 + game.foundations[s] - 1)),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: gap,
            children: [
              for (final (x, column) in game.columns.indexed)
                target(
                  (from) => game.across(from, x),
                  SizedBox(
                    width: width,
                    height: box.maxHeight - height - 60,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (column.isEmpty) empty(),
                        for (final (i, c) in column.indexed)
                          Positioned(
                            top: min(i, game.shut[x]) * step * 0.45 + max(0, i - game.shut[x]) * step,
                            child: i < game.shut[x] ? card(null) : moving(InColumn(x, i), card(c)),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (game.clear && !(_finishing?.isActive ?? false)) FilledButton(onPressed: _finish, child: Text(tr('Finish'))),
      ],
    );
  }
}
