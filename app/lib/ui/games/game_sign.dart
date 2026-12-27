import 'package:flutter/material.dart';

import '../../games/dots.dart';
import '../../games/game.dart';
import '../../games/signs.dart';
import '../../games/table.dart';
import 'dots_view.dart';
import 'duel_view.dart';

/// What stands for a game in small.
class GameSign extends StatelessWidget {
  const GameSign(this.kind, {super.key});
  final GameKind kind;

  static final _dots = ['0', '2', '6', '7', '4', '1', '8', '3', '9'].fold(Dots.deal(const Setup(seats: 2, seed: 1, choices: {Dots.size: 2}), 2), (d, l) => d.play(d.turn, l)!);

  @override
  Widget build(BuildContext context) => switch (kind) {
        GameKind.drawing => const FittedBox(child: Icon(Icons.draw_outlined)),
        GameKind.dots => DotsView(_dots),
        GameKind.duel => FittedBox(child: Padding(padding: const EdgeInsets.all(2), child: DuelGrid('GAMES', const ['TEAMS', 'GAMES'], size: 20, letters: false, rows: 2))),
        _ => FittedBox(child: Text([for (final s in const [Sign.rock, Sign.paper, Sign.scissors]) s.emoji].join())),
      };
}
