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
        SizedBox(height: 52, child: cardFan([for (final _ in round.hands[seat == null ? 1 : 1 - seat]) const PlayingCard(null)], 36)),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 20,
          children: [
            CardPile(what: tr('Draw a card'), onTap: draws && !first ? () => play(GinRummy.draw) : null, under: '${round.stock.length}', child: const PlayingCard(null)),
            CardPile(what: tr('Take this card'), onTap: draws && round.pile.isNotEmpty ? () => play(GinRummy.take) : null, under: '', child: round.pile.isEmpty ? null : PlayingCard(round.pile.last)),
          ],
        ),
        if (said.isNotEmpty) Semantics(liveRegion: true, child: Text(said)),
        if (sorted != null) ...[
          // Lifted cards need some room above.
          SizedBox(
            height: 104,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: cardFan([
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
}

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
          cardFan([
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
