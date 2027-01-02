import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/dots.dart';
import '../../games/game.dart';
import '../../games/guessing.dart';
import '../../games/signs.dart';
import '../../games/table.dart';
import '../../games/word_by_word.dart';
import '../../games/word_duel.dart';
import '../../words/tr.dart';

/// One rule that can be chosen when a game begins. Of the options the first is
/// the usual one. [rule] says it to who plays.
typedef Choice = ({String key, String ask, List<({int value, String label, String rule})> options});

List<Choice> _choicesOf(GameKind kind, int seats) {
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
        if (seats == 2)
          (key: Signs.target, ask: tr('Play to'), options: [
            option(3, '3', tr('First to {0} points wins', [3])),
            option(1, '1', tr('First point wins')),
            option(5, '5', tr('First to {0} points wins', [5])),
          ])
        else
          // How many points it takes depends on how many join.
          (key: Signs.target, ask: tr('Length'), options: [
            for (final (value, label) in [(3, tr('Normal')), (1, tr('Short')), (5, tr('Long'))]) option(value, label, tr('A point for everyone you beat')),
          ]),
        (key: Signs.five, ask: tr('Moves'), options: [
          option(0, '✊ ✋ ✌️', tr('Rock beats scissors, scissors beat paper, paper beats rock')),
          option(1, '✊ ✋ ✌️ 🦎 👽', tr('Rock beats scissors and lizard, paper beats rock and alien, scissors beat paper and lizard, the lizard beats paper and alien, the alien beats rock and scissors')),
        ]),
      ],
    GameKind.drawing => [
        (key: Drawings.rounds, ask: tr('Rounds'), options: [for (final n in const [3, 1, 2, 5]) option(n, '$n', n == 1 ? tr('Everyone draws once') : tr('Everyone draws {0} times', [n]))]),
        (key: Drawings.tries, ask: tr('Guesses for each drawing'), options: [for (final n in const [5, 3, 8]) option(n, '$n', tr('{0} guesses for each drawing. The fewer you need, the more points. If someone gets it, who drew it gets 1 to 3 points: more for a harder word', [n]))]),
      ],
    _ => const [],
  };
}

/// The rules of a game that were chosen at its start, a line each.
List<String> rulesOf(GameKind kind, Setup setup) => [
      for (final c in _choicesOf(kind, setup.seats)) (c.options.where((o) => o.value == setup.choices[c.key]).firstOrNull ?? c.options.first).rule,
    ];

/// What was chosen for a new game. [level]: against the computer.
typedef ChosenRules = ({Setup setup, int match, Level? level});

/// Asks for the rules of a new game, in a chat of so many [people]. [alone]: and
/// against whom.
class RulesDialog extends StatefulWidget {
  const RulesDialog(this.kind, {super.key, required this.people, this.alone = false});
  final GameKind kind;
  final int people;
  final bool alone;

  @override
  State<RulesDialog> createState() => _RulesDialogState();
}

class _RulesDialogState extends State<RulesDialog> {
  /// The one from before.
  static Level _last = Level.medium;
  late Level? _level = widget.alone ? _last : null;
  late final _most = max(2, min(widget.people, widget.kind.mostSeats));
  late int _seats = _most;
  int _match = 1;
  late final _all = _choicesOf(widget.kind, _most);
  late final _chosen = {for (final c in _all) c.key: c.options.first.value};

  /// Numbers go up, whichever is the usual one.
  static List<(int, String)> _inOrder(Choice c) {
    final all = [for (final o in c.options) (o.value, o.label)];
    return all.every((o) => o.$2 == '${o.$1}') ? (all..sort((a, b) => a.$1 - b.$1)) : all;
  }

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
            // All throw at once, so nobody has to wait for many.
            if (_most > 2 && widget.kind != GameKind.signs)
              choose(tr('Players'), [for (var n = 2; n <= _most; n++) (n, '$n')], _seats, (n) => _seats = n),
            if (widget.kind.inMatches) choose(tr('Rounds'), [for (final n in Match.choices) (n, '$n')], _match, (n) => _match = n),
            for (final c in _all) choose(c.ask, _inOrder(c), _chosen[c.key]!, (v) => _chosen[c.key] = v),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: () {
            if (_level case final level?) _last = level;
            Navigator.of(context).pop<ChosenRules>((setup: Setup(seats: _seats, seed: Setup.newSeed(), choices: _chosen), match: _match, level: _level));
          },
          child: Text(tr('Start')),
        ),
      ],
    );
  }
}
