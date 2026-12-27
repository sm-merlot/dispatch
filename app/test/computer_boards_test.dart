import 'dart:math';

import 'package:client/games/chess.dart';
import 'package:client/games/chess_engine.dart';
import 'package:client/games/computer.dart';
import 'package:client/games/game.dart';
import 'package:client/games/position.dart';
import 'package:client/games/rows.dart';
import 'package:flutter_test/flutter_test.dart';

import 'computer_test.dart' show duel, onBoard, short;

void main() {
  group('chess', () {
    String best(String fen, {int depth = 4}) => ChessEngine().rate(Chess.fen(fen), depth: depth).first.move;

    test('sees a mate, for both sides', () {
      expect(best('6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1'), 'd1d8');
      expect(best('3r2k1/5ppp/8/8/8/8/5PPP/6K1 b - - 0 1'), 'd8d1');
      // In two: the rooks take turns.
      final p = Chess.fen('7k/8/8/8/8/8/R7/1R4K1 w - - 0 1');
      expect(ChessEngine().rate(p, depth: 4).first.score, greaterThan(90000));
    });

    test('takes what is free, and not what is covered', () {
      expect(best('4k3/8/8/3q4/8/8/8/3RK3 w - - 0 1'), 'd1d5');
      expect(best('4k3/2p5/3p4/8/8/8/8/3QK3 w - - 0 1', depth: 2), isNot('d1d6'));
      // A fork of king and queen.
      expect(best('q3k3/8/8/1N6/8/8/8/4K3 w - - 0 1'), 'b5c7');
      expect(best('4k3/P7/8/8/8/8/8/4K3 w - - 0 1'), 'a7a8q');
    });

    test('what is lost at once', () {
      expect(ChessEngine().threat(Chess.fen('4k3/8/8/3q4/8/8/8/3RK3 w - - 0 1')), 900);
      expect(ChessEngine().threat(Chess()), 0);
    });
  });

  test('chess: each level beats the one below', () {
    final chance = Random(1);
    int? play(List<Level> levels, int n) => onBoard(Chess(), levels, chance, time: const Duration(milliseconds: 60));
    final medium = duel(6, play, Level.medium, Level.easy), hard = duel(4, play, Level.hard, Level.medium);
    printOnFailure('$medium $hard');
    expect(medium.won, greaterThan(medium.lost + 2));
    expect(hard.won, greaterThan(hard.lost + 1));
  });

  test('four in a row: each level beats the one below, and none misses a win', () {
    final chance = Random(2);
    int? play(List<Level> levels, int n) => onBoard(FourInARow(), levels, chance, time: const Duration(milliseconds: 80));
    final medium = duel(20, play, Level.medium, Level.easy), hard = duel(12, play, Level.hard, Level.medium);
    printOnFailure('$medium $hard');
    printOnFailure('$medium $hard');
    expect(medium.won, greaterThan(medium.lost + 4));
    expect(hard.won, greaterThan(hard.lost + 2));
    final three = 'a g b g c'.split(' ').fold<Position>(FourInARow(), (p, m) => p.play(m)!);
    for (final level in Level.values) {
      expect(computerMove((position: three, round: null, seat: 1, level: level, words: null), random: chance, time: short), 'd');
    }
  });
}
