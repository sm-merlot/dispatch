import 'package:flutter/material.dart';

import '../../games/game.dart';
import '../../games/gin.dart';
import '../../games/last_card.dart';
import '../../games/table.dart';
import '../../games/word_by_word.dart';
import '../../words/tr.dart';
import 'choices.dart';
import 'gin_view.dart';
import 'last_card_view.dart';
import 'word_view.dart';

/// A game for two or more: who plays, and the game. Before it begins, who is
/// there and the rules.
class TableView extends StatelessWidget {
  const TableView(this.game, {super.key, required this.me, required this.nameOf, this.onPlay, this.onAny});
  final Game game;
  final String me;
  final String Function(String address) nameOf;

  /// Null when it isn't the user's turn.
  final void Function(String move)? onPlay;

  /// For what can be done out of turn too. Null for who only looks on.
  final void Function(String move)? onAny;

  @override
  Widget build(BuildContext context) {
    final table = game.table!, theme = Theme.of(context), scheme = theme.colorScheme;
    String name(String who) => who == me ? tr('You') : nameOf(who);
    if (table.round case final round?) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (seat, who) in table.seated.indexed)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: !game.over && seat == round.turn ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${name(who)} ${round.scores[seat]}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: !game.over && seat == round.turn ? scheme.onPrimaryContainer : scheme.onSurface,
                      decoration: round.out.contains(seat) ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
            ],
          ),
          switch (round) {
            final WordByWord r => WordView(r, key: ValueKey(game.id), seat: table.seatOf(me), onPlay: onPlay),
            final GinRummy r => GinView(r, key: ValueKey(game.id), seat: table.seatOf(me), names: [for (final who in table.seated) name(who)], onPlay: onPlay),
            final LastCard r => LastCardView(r, key: ValueKey(game.id), seat: table.seatOf(me), names: [for (final who in table.seated) name(who)], onPlay: onPlay, onAny: onAny),
            _ => const SizedBox(),
          },
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final who in table.seated) Chip(avatar: const Icon(Icons.person, size: 18), label: Text(name(who))),
            for (var i = table.seated.length; i < table.setup.seats; i++) Chip(avatar: const Icon(Icons.person_add_alt, size: 18), label: Text(tr('Free'))),
          ],
        ),
        Text(rulesOf(game.kind, table.setup).join('\n'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
        if (!game.over && table.canJoin(me)) FilledButton(onPressed: () => onPlay?.call(GameTable.join), child: Text(tr('Play too'))),
      ],
    );
  }
}
