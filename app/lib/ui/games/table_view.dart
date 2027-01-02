import 'package:flutter/material.dart';

import '../../games/game.dart';
import '../../games/dots.dart';
import '../../games/guessing.dart';
import '../../games/signs.dart';
import '../../games/table.dart';
import '../../games/word_by_word.dart';
import '../../games/word_duel.dart';
import '../../words/tr.dart';
import 'choices.dart';
import 'dots_view.dart';
import 'duel_view.dart';
import 'guess_views.dart';
import 'signs_view.dart';
import 'tokens.dart';
import 'word_view.dart';

/// A game for two or more: who plays, and the game. Before it begins, who is
/// there and the rules.
class TableView extends StatelessWidget {
  /// See [WordView.fits].
  final bool fits;

  const TableView(this.game, {super.key, required this.me, required this.nameOf, this.onPlay, this.fits = false});
  final Game game;
  final String me;
  final String Function(String address) nameOf;

  /// Null when it isn't the user's turn.
  final void Function(String move)? onPlay;

  @override
  Widget build(BuildContext context) {
    final table = game.table!, theme = Theme.of(context), scheme = theme.colorScheme;
    String name(String who) => who == me ? tr('You') : nameOf(who);
    if (table.round case final round?) {
      final names = [for (final who in table.seated) name(who)];
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (seat, name) in names.indexed)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: !game.over && round.canAct(seat) ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      // Whose lines and boxes are whose.
                      if (round is Dots) ShapeMark(colorOfSeat(seat), 14),
                      Flexible(
                        child: Text(
                          '$name ${round.scores[seat]}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: !game.over && round.canAct(seat) ? scheme.onPrimaryContainer : scheme.onSurface,
                            decoration: round.out.contains(seat) ? TextDecoration.lineThrough : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          switch (round) {
            final WordByWord r when fits => Flexible(child: WordView(r, key: ValueKey(game.id), seat: table.seatOf(me), onPlay: onPlay, fits: true)),
            final WordByWord r => WordView(r, key: ValueKey(game.id), seat: table.seatOf(me), onPlay: onPlay),
            final Dots r => DotsView(r, key: ValueKey(game.id), names: names, onPlay: onPlay),
            final WordDuel r => DuelView(r, key: ValueKey(game.id), seat: table.seatOf(me), names: names, onPlay: onPlay),
            final Drawings r => DrawingsView(r, key: ValueKey(game.id), seat: table.seatOf(me), names: names, onPlay: onPlay),
            final Signs r => SignsView(r, key: ValueKey(game.id), seat: table.seatOf(me), names: names, onPlay: onPlay),
            _ => const SizedBox(),
          },
        ],
      );
    }
    final free = table.setup.seats - table.seated.length;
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
            if (free > 3)
              Chip(avatar: const Icon(Icons.person_add_alt, size: 18), label: Text('${tr('Free')} × $free'))
            else
              for (var i = 0; i < free; i++) Chip(avatar: const Icon(Icons.person_add_alt, size: 18), label: Text(tr('Free'))),
          ],
        ),
        Text(rulesOf(game.kind, table.setup).join('\n'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
        if (!game.over && table.canJoin(me)) FilledButton(onPressed: () => onPlay?.call(GameTable.join), child: Text(tr('Join'))),
      ],
    );
  }
}
