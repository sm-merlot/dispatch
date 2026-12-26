import 'package:flutter/material.dart';

import '../../games/game.dart';
import '../../games/table.dart';
import '../../games/word_by_word.dart';
import '../../words/tr.dart';
import 'word_view.dart';

/// The rules of a game that were chosen at its start, a line each.
List<String> rulesOf(Setup setup) => [
      switch (WordByWord.lettersOf(setup)) { Letters.english => tr('English words'), Letters.french => tr('French words') },
      setup.on(WordByWord.check, or: true) ? tr('Only words that are in the word list') : tr('Any word goes, nothing is checked'),
      setup.on(WordByWord.bonus, or: true) ? tr('50 points more for all seven tiles at once') : tr('Nothing extra for all seven tiles at once'),
    ];

/// A game for two or more: who plays, and the game. Before it begins, who is
/// there and the rules.
class TableView extends StatelessWidget {
  const TableView(this.game, {super.key, required this.me, required this.nameOf, this.onPlay});
  final Game game;
  final String me;
  final String Function(String address) nameOf;

  /// Null when it isn't the user's turn.
  final void Function(String move)? onPlay;

  @override
  Widget build(BuildContext context) {
    final table = game.table!, theme = Theme.of(context), scheme = theme.colorScheme;
    String name(String who) => who == me ? tr('You') : nameOf(who);
    if (table.round case final WordByWord round?) {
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
          WordView(round, key: ValueKey(game.id), seat: table.seatOf(me), onPlay: onPlay),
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
        Text(rulesOf(table.setup).join('\n'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
        if (!game.over && table.canJoin(me)) FilledButton(onPressed: () => onPlay?.call(GameTable.join), child: Text(tr('Play too'))),
      ],
    );
  }
}

/// Asks for the rules of a new game, for up to [seats] who can play.
class RulesDialog extends StatefulWidget {
  const RulesDialog(this.kind, {super.key, required this.group});
  final GameKind kind;
  final bool group;

  @override
  State<RulesDialog> createState() => _RulesDialogState();
}

class _RulesDialogState extends State<RulesDialog> {
  late int _seats = widget.group ? 4 : 2;
  final _choices = {WordByWord.language: language == Language.french ? Letters.french.index : Letters.english.index, WordByWord.check: 1, WordByWord.bonus: 1};

  @override
  Widget build(BuildContext context) {
    Widget toggle(String choice, String title, String about) => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: Text(about),
          value: _choices[choice] == 1,
          onChanged: (on) => setState(() => _choices[choice] = on ? 1 : 0),
        );
    return AlertDialog(
      title: Text(widget.kind.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(tr('These rules are for everyone who plays.')),
            Wrap(
              spacing: 8,
              children: [
                for (final l in Letters.values)
                  ChoiceChip(
                    label: Text(switch (l) { Letters.english => tr('English words'), Letters.french => tr('French words') }),
                    selected: _choices[WordByWord.language] == l.index,
                    onSelected: (_) => setState(() => _choices[WordByWord.language] = l.index),
                  ),
              ],
            ),
            if (widget.group) ...[
              Text(tr('How many can play')),
              Wrap(
                spacing: 8,
                children: [
                  for (final n in const [2, 3, 4]) ChoiceChip(label: Text('$n'), selected: _seats == n, onSelected: (_) => setState(() => _seats = n)),
                ],
              ),
            ],
            toggle(WordByWord.check, tr('Check the words'), tr('Only those in the word list can be played')),
            toggle(WordByWord.bonus, tr('Bonus for all seven'), tr('50 points more for all tiles at once')),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(Setup(seats: _seats, seed: Setup.newSeed(), choices: _choices)),
          child: Text(tr('Start')),
        ),
      ],
    );
  }
}
