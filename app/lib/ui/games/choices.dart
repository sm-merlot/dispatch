import 'package:flutter/material.dart';

import '../../games/game.dart';
import '../../games/gin.dart';
import '../../games/last_card.dart';
import '../../games/table.dart';
import '../../games/word_by_word.dart';
import '../../words/tr.dart';

/// One rule that can be chosen when a game begins. Of the options the first is
/// the usual one. [rule] says it to who plays.
typedef Choice = ({String key, String ask, List<({int value, String label, String rule})> options});

List<Choice> _choicesOf(GameKind kind) {
  ({int value, String label, String rule}) option(int value, String label, String rule) => (value: value, label: label, rule: rule);
  return switch (kind) {
    GameKind.words => [
        (key: WordByWord.language, ask: tr('Which words'), options: [
          for (final l in language == Language.french ? Letters.values.reversed : Letters.values)
            switch (l) { Letters.english => option(l.index, tr('English'), tr('English words')), Letters.french => option(l.index, tr('French'), tr('French words')) },
        ]),
        (key: WordByWord.check, ask: tr('Check the words'), options: [
          option(1, tr('Only from the list'), tr('Only words that are in the word list')),
          option(0, tr('Any word goes'), tr('Any word goes, nothing is checked')),
        ]),
        (key: WordByWord.bonus, ask: tr('All seven tiles at once'), options: [
          option(1, tr('50 points more'), tr('50 points more for all seven tiles at once')),
          option(0, tr('Nothing extra'), tr('Nothing extra for all seven tiles at once')),
        ]),
      ],
    GameKind.gin => [
        (key: GinRummy.target, ask: tr('Play to'), options: [
          option(100, '100', tr('The first with {0} points wins', [100])),
          option(50, '50', tr('The first with {0} points wins', [50])),
          option(250, '250', tr('The first with {0} points wins', [250])),
          option(0, tr('One hand'), tr('Whoever wins the hand wins')),
        ]),
        (key: GinRummy.oklahoma, ask: tr('Knock with'), options: [
          option(0, tr('10 or less'), tr('Knock with 10 or less left over')),
          option(1, tr('What the first card says'), tr('Knock with no more left over than the first card counts; after an ace only with gin')),
        ]),
        (key: GinRummy.bonus, ask: tr('Gin brings'), options: [
          option(25, '25', tr('Gin brings {0} points more', [25])),
          option(20, '20', tr('Gin brings {0} points more', [20])),
        ]),
      ],
    GameKind.lastCard => [
        (key: LastCard.stacking, ask: tr('Draw two and draw four'), options: [
          option(1, tr('Can be passed on'), tr('Whoever has to draw can pass it on with the same sign, and it adds up')),
          option(0, tr('Drawn at once'), tr('Whoever has to draw does so at once, and is skipped')),
        ]),
        (key: LastCard.calling, ask: tr('With one card left'), options: [
          option(1, tr('Say “Last card!”'), tr('Say “Last card!” with one left, or who notices makes you draw 2')),
          option(0, tr('Say nothing'), tr('Nobody has to say that it is their last card')),
        ]),
        (key: LastCard.until, ask: tr('When nothing fits'), options: [
          option(0, tr('Draw one'), tr('Draw one card when nothing fits')),
          option(1, tr('Draw until it fits'), tr('Draw until a card fits')),
        ]),
        (key: LastCard.target, ask: tr('Play to'), options: [
          option(0, tr('One hand'), tr('Whoever wins the hand wins')),
          for (final n in const [200, 500]) option(n, '$n', tr('The first with {0} points wins', [n])),
        ]),
      ],
    _ => const [],
  };
}

/// The rules of a game that were chosen at its start, a line each.
List<String> rulesOf(GameKind kind, Setup setup) => [
      for (final c in _choicesOf(kind)) (c.options.where((o) => o.value == setup.choices[c.key]).firstOrNull ?? c.options.first).rule,
    ];

/// Asks for the rules of a new game.
class RulesDialog extends StatefulWidget {
  const RulesDialog(this.kind, {super.key, required this.group});
  final GameKind kind;
  final bool group;

  @override
  State<RulesDialog> createState() => _RulesDialogState();
}

class _RulesDialogState extends State<RulesDialog> {
  late int _seats = widget.group ? widget.kind.mostSeats : 2;
  late final _all = _choicesOf(widget.kind);
  late final _chosen = {for (final c in _all) c.key: c.options.first.value};

  @override
  Widget build(BuildContext context) {
    Widget choose(String ask, List<(int, String)> options, int now, void Function(int) set) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(ask, style: Theme.of(context).textTheme.titleSmall),
            Wrap(
              spacing: 8,
              children: [
                for (final (value, label) in options) ChoiceChip(label: Text(label), selected: value == now, onSelected: (_) => setState(() => set(value))),
              ],
            ),
          ],
        );
    return AlertDialog(
      title: Text(widget.kind.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(tr('These rules are for everyone who plays.')),
            if (widget.group && widget.kind.mostSeats > 2)
              choose(tr('How many can play'), [for (var n = 2; n <= widget.kind.mostSeats; n++) (n, '$n')], _seats, (n) => _seats = n),
            for (final c in _all) choose(c.ask, [for (final o in c.options) (o.value, o.label)], _chosen[c.key]!, (v) => _chosen[c.key] = v),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(Setup(seats: _seats, seed: Setup.newSeed(), choices: _chosen)),
          child: Text(tr('Start')),
        ),
      ],
    );
  }
}
