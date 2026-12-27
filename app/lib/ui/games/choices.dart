import 'package:flutter/material.dart';

import '../../games/dots.dart';
import '../../games/game.dart';
import '../../games/gin.dart';
import '../../games/last_card.dart';
import '../../games/rent.dart';
import '../../games/signs.dart';
import '../../games/table.dart';
import '../../games/word_by_word.dart';
import '../../games/word_duel.dart';
import '../../words/tr.dart';
import 'rent_view.dart';

/// One rule that can be chosen when a game begins. Of the options the first is
/// the usual one. [rule] says it to who plays.
typedef Choice = ({String key, String ask, List<({int value, String label, String rule})> options});

List<Choice> _choicesOf(GameKind kind) {
  ({int value, String label, String rule}) option(int value, String label, String rule) => (value: value, label: label, rule: rule);
  Choice checked(String key) => (key: key, ask: tr('Allowed words'), options: [
        option(1, tr('Word list only'), tr('Only words in the word list')),
        option(0, tr('Any word goes'), tr('Any word goes')),
      ]);
  final words = (key: WordByWord.language, ask: tr('Language'), options: [
    for (final l in language.frenchToo ? Letters.values.reversed : Letters.values)
      switch (l) { Letters.english => option(l.index, tr('English'), tr('English words')), Letters.french => option(l.index, tr('French'), tr('French words')) },
  ]);
  return switch (kind) {
    GameKind.words => [
        words,
        checked(WordByWord.check),
        (key: WordByWord.bonus, ask: tr('Using all seven tiles'), options: [
          option(1, tr('50 bonus points'), tr('50 bonus points for using all seven tiles at once')),
          option(0, tr('No bonus'), tr('No bonus for using all seven tiles at once')),
        ]),
      ],
    GameKind.gin => [
        (key: GinRummy.target, ask: tr('Play to'), options: [
          option(100, '100', tr('First to {0} points wins', [100])),
          option(50, '50', tr('First to {0} points wins', [50])),
          option(250, '250', tr('First to {0} points wins', [250])),
          option(0, tr('One hand'), tr('One hand decides the game')),
        ]),
        (key: GinRummy.oklahoma, ask: tr('Knock with'), options: [
          option(0, tr('10 or less'), tr('Knock with 10 or less left over')),
          option(1, tr('Set by the first card'), tr('The first card\'s value is the knock limit. After an ace you need gin')),
        ]),
        (key: GinRummy.bonus, ask: tr('Gin bonus'), options: [
          option(25, '25', tr('Gin earns {0} extra points', [25])),
          option(20, '20', tr('Gin earns {0} extra points', [20])),
        ]),
      ],
    GameKind.lastCard => [
        (key: LastCard.stacking, ask: tr('Draw two and draw four'), options: [
          option(1, tr('Can be passed on'), tr('Pass a draw on with the same kind of card, and it adds up')),
          option(0, tr('Drawn straight away'), tr('Whoever has to draw does so straight away, and misses a turn')),
        ]),
        (key: LastCard.calling, ask: tr('With one card left'), options: [
          option(1, tr('Say “Last card!”'), tr('Say “Last card!” with one left, or draw 2 if someone catches you')),
          option(0, tr('Say nothing'), tr('No need to say “Last card!”')),
        ]),
        (key: LastCard.until, ask: tr('When nothing fits'), options: [
          option(0, tr('Draw one'), tr('Draw one card when nothing fits')),
          option(1, tr('Draw until it fits'), tr('Draw until a card fits')),
        ]),
        (key: LastCard.target, ask: tr('Play to'), options: [
          option(0, tr('One hand'), tr('One hand decides the game')),
          for (final n in const [200, 500]) option(n, '$n', tr('First to {0} points wins', [n])),
        ]),
      ],
    GameKind.dots => [
        (key: Dots.size, ask: tr('Board size'), options: [for (final n in const [5, 4, 6]) option(n, '$n × $n', tr('{0} by {0} boxes', [n]))]),
        (key: Dots.again, ask: tr('After closing a box'), options: [
          option(1, tr('Go again'), tr('Close a box and go again')),
          option(0, tr('Turn ends'), tr('One line per turn, even after closing a box')),
        ]),
      ],
    GameKind.duel => [
        words,
        checked(WordDuel.check),
        (key: WordDuel.strict, ask: tr('Letters already found'), options: [
          option(0, tr('Optional'), tr('Guess any word')),
          option(1, tr('Must be used'), tr('Letters you\'ve found must be in your next guesses')),
        ]),
      ],
    GameKind.signs => [
        (key: Signs.target, ask: tr('Play to'), options: [
          option(3, '3', tr('First to {0} points wins', [3])),
          option(1, '1', tr('First point wins')),
          option(5, '5', tr('First to {0} points wins', [5])),
        ]),
        (key: Signs.five, ask: tr('Moves'), options: [
          option(0, '✊ ✋ ✌️', tr('Rock beats scissors, scissors beat paper, paper beats rock')),
          option(1, '✊ ✋ ✌️ 🦎 👽', tr('Rock beats scissors and lizard, paper beats rock and alien, scissors beat paper and lizard, the lizard beats paper and alien, the alien beats rock and scissors')),
        ]),
      ],
    GameKind.rent => [
        (key: RentDay.rounds, ask: tr('Length'), options: [
          for (final n in const [15, 10, 25]) option(n, tr('{0} rounds', [n]), tr('After {0} rounds the richest wins, counting money, streets and houses', [n])),
          option(0, tr('No limit'), tr('Last one not broke wins')),
        ]),
        (key: RentDay.money, ask: tr('Starting money'), options: [
          for (final n in const [1000, 700, 1500]) option(n, chestnuts(n), tr('Everyone starts with {0}', [chestnuts(n)])),
        ]),
        (key: RentDay.auction, ask: tr('Unsold streets'), options: [
          option(1, tr('Are auctioned'), tr('Unsold streets are auctioned')),
          option(0, tr('Stay for sale'), tr('Unsold streets stay for sale')),
        ]),
        (key: RentDay.pot, ask: tr('Fines and taxes'), options: [
          option(0, tr('Go to the bank'), tr('Fines and taxes go to the bank')),
          option(1, tr('Go to the park'), tr('Whoever lands in the park gets the fines and taxes')),
        ]),
        (key: RentDay.landing, ask: tr('Landing on the start line'), options: [
          option(0, tr('Normal: {0}', [chestnuts(RentDay.salary)]), tr('{0} for passing the start line', [chestnuts(RentDay.salary)])),
          option(1, tr('Double'), tr('{0} for passing the start line, double for landing on it', [chestnuts(RentDay.salary)])),
        ]),
      ],
    _ => const [],
  };
}

/// The rules of a game that were chosen at its start, a line each.
List<String> rulesOf(GameKind kind, Setup setup) => [
      for (final c in _choicesOf(kind)) (c.options.where((o) => o.value == setup.choices[c.key]).firstOrNull ?? c.options.first).rule,
    ];

/// What was chosen for a new game. [level]: against the computer.
typedef ChosenRules = ({Setup setup, Level? level});

/// Asks for the rules of a new game. [alone]: and against whom.
class RulesDialog extends StatefulWidget {
  const RulesDialog(this.kind, {super.key, required this.group, this.alone = false});
  final GameKind kind;
  final bool group, alone;

  @override
  State<RulesDialog> createState() => _RulesDialogState();
}

class _RulesDialogState extends State<RulesDialog> {
  /// The one from before.
  static Level _last = Level.medium;
  late Level? _level = widget.alone ? _last : null;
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
            if (widget.alone)
              choose(
                tr('Computer'),
                [for (final l in Level.values) (l.index, l.title), if (!widget.kind.atTable && widget.kind != GameKind.battleships) (-1, tr('None, I play both sides'))],
                _level?.index ?? -1,
                (n) => _level = n < 0 ? null : Level.values[n],
              ),
            if (widget.group && widget.kind.mostSeats > 2)
              choose(tr('Players'), [for (var n = 2; n <= widget.kind.mostSeats; n++) (n, '$n')], _seats, (n) => _seats = n),
            for (final c in _all) choose(c.ask, [for (final o in c.options) (o.value, o.label)], _chosen[c.key]!, (v) => _chosen[c.key] = v),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: () {
            if (_level case final level?) _last = level;
            Navigator.of(context).pop<ChosenRules>((setup: Setup(seats: _seats, seed: Setup.newSeed(), choices: _chosen), level: _level));
          },
          child: Text(tr('Start')),
        ),
      ],
    );
  }
}
