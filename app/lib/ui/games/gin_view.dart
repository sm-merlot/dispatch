import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/gin.dart';
import '../../words/tr.dart';
import 'playing_card.dart';

/// Gin rummy, for who sits at [seat]. The app sorts the cards. Without [seat]
/// one looks on.
class GinView extends StatefulWidget {
  const GinView(this.round, {super.key, required this.seat, required this.names, this.onPlay});
  final GinRummy round;
  final int? seat;
  final List<String> names;

  /// Null when it isn't the user's turn.
  final void Function(String move)? onPlay;

  @override
  State<GinView> createState() => _GinViewState();
}

class _GinViewState extends State<GinView> {
  int? _chosen;

  /// The hand before that was looked at: by the points after it, which only go
  /// up, or its cards.
  String? _seen;
  static String _key(GinRummy r) => '${r.scores} ${r.last?.rest}';

  @override
  void didUpdateWidget(GinView old) {
    super.didUpdateWidget(old);
    final round = widget.round;
    if (widget.onPlay == null || round.drew == null || !round.hands[round.turn].contains(_chosen)) _chosen = null;
  }

  @override
  Widget build(BuildContext context) {
    final round = widget.round, seat = widget.seat, play = widget.onPlay;
    // A few moves into the next one there is no need to see how the last went.
    if (round.last case final last? when round.end != null || _seen != _key(round) && round.handMoves < 4) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          _HandOver(last, names: widget.names, seat: seat),
          if (round.end == null) FilledButton(onPressed: () => setState(() => _seen = _key(round)), child: Text(tr('Next hand'))),
        ],
      );
    }
    final theme = Theme.of(context);
    final drew = round.drew, draws = play != null && drew == null, first = round.offered > 0;
    final chosen = _chosen;
    final said = play == null
        ? ''
        : drew != null
            ? tr('Put a card down')
            : first
                ? tr('Take the first card, or pass')
                : tr('Draw a card');
    final sorted = seat == null ? null : GinRummy.sorted(round.hands[seat]);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        SizedBox(height: 52, child: _fan([for (final _ in round.hands[seat == null ? 1 : 1 - seat]) const PlayingCard(null)], 36)),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 20,
          children: [
            _pile(tr('Draw a card'), const PlayingCard(null), draws && !first ? () => play(GinRummy.draw) : null, '${round.stock.length}'),
            _pile(tr('Take this card'), round.pile.isEmpty ? null : PlayingCard(round.pile.last), draws && round.pile.isNotEmpty ? () => play(GinRummy.take) : null, ''),
          ],
        ),
        if (said.isNotEmpty) Semantics(liveRegion: true, child: Text(said)),
        if (sorted != null) ...[
          // Lifted cards need some room above.
          SizedBox(
            height: 104,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: _fan([
                for (final (i, c) in [...sorted.melds.expand((m) => m), ...sorted.rest].indexed)
                  Semantics(
                    button: play != null && drew != null,
                    selected: chosen == c,
                    child: GestureDetector(
                      onTap: play == null || drew == null || c == drew.taken ? null : () => setState(() => _chosen = chosen == c ? null : c),
                      child: AnimatedSlide(
                        offset: Offset(0, chosen == c ? -0.18 : 0),
                        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 120),
                        child: PlayingCard(c, marked: i < sorted.melds.fold(0, (n, m) => n + m.length)),
                      ),
                    ),
                  ),
              ], 60),
            ),
          ),
          Text(tr('{0} left over. Knock with {1} or less', [GinRummy.sum(sorted.rest), round.limit]), style: theme.textTheme.bodySmall),
          if (play != null && first && drew == null) OutlinedButton(onPressed: () => play(GinRummy.pass), child: Text(tr('Pass'))),
          if (play != null && drew != null)
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                OutlinedButton(onPressed: chosen == null ? null : () => play(GinRummy.drop(chosen)), child: Text(tr('Put down'))),
                if (chosen != null && round.canKnock(chosen))
                  FilledButton(
                    onPressed: () => play(GinRummy.knock(chosen)),
                    child: Text(switch (GinRummy.sum(GinRummy.sorted([for (final c in round.hands[seat!]) if (c != chosen) c]).rest)) {
                      0 => tr('Gin!'),
                      final left => tr('Knock with {0}', [left]),
                    }),
                  ),
              ],
            ),
        ],
      ],
    );
  }

  Widget _pile(String what, Widget? card, VoidCallback? onTap, String under) => Column(
        spacing: 4,
        children: [
          Semantics(
            button: onTap != null,
            hint: onTap == null ? null : what,
            child: GestureDetector(
              onTap: onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(width: 2.5, color: onTap == null ? Colors.transparent : Theme.of(context).colorScheme.primary),
                ),
                child: SizedBox(width: 62, height: 62 / PlayingCard.ratio, child: card),
              ),
            ),
          ),
          Text(under, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
}

/// Cards of this [width] beside each other, on top of each other as far as
/// needed.
Widget _fan(List<Widget> cards, double width) => LayoutBuilder(
      builder: (context, box) {
        final step = cards.length < 2 ? 0.0 : min(width + 4, (box.maxWidth - width) / (cards.length - 1));
        return SizedBox(
          width: width + step * max(0, cards.length - 1),
          height: width / PlayingCard.ratio,
          child: Stack(
            clipBehavior: Clip.none,
            children: [for (final (i, c) in cards.indexed) Positioned(left: i * step, width: width, height: width / PlayingCard.ratio, child: c)],
          ),
        );
      },
    );

/// How a hand ended, with everyone's cards.
class _HandOver extends StatelessWidget {
  const _HandOver(this.over, {required this.names, required this.seat});
  final HandEnd over;
  final List<String> names;
  final int? seat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final you = over.winner != null && over.winner == seat;
    final who = over.winner == null ? '' : names[over.winner!];
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        Text(
          switch (over) {
            HandEnd(winner: null) => tr('The cards ran out: nobody wins this hand'),
            HandEnd(gin: true) => you ? tr('Gin! You get {0} points', [over.points]) : tr('Gin! {0} gets {1} points', [who, over.points]),
            HandEnd(undercut: true) => you ? tr('Undercut! You get {0} points', [over.points]) : tr('Undercut! {0} gets {1} points', [who, over.points]),
            _ => you ? tr('You get {0} points', [over.points]) : tr('{0} gets {1} points', [who, over.points]),
          },
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        for (final (i, name) in names.indexed) ...[
          Text(i == over.knocker ? tr('{0}, who knocked: {1} left over', [name, GinRummy.sum(over.rest[i])]) : tr('{0}: {1} left over', [name, GinRummy.sum(over.rest[i])]), style: theme.textTheme.bodySmall),
          _fan([
            for (final c in over.melds[i].expand((m) => m)) PlayingCard(c, marked: true),
            if (i != over.knocker) for (final c in over.added) PlayingCard(c, marked: true),
            for (final c in over.rest[i]) PlayingCard(c),
          ], 46),
        ],
        if (over.added.isNotEmpty) Text(tr('Added to the other hand: {0}', [over.added.map(cardWords).join(', ')]), textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
