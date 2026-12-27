import 'dart:math';

import 'package:client/games/daily.dart';
import 'package:client/games/duel_words.dart';
import 'package:client/games/game.dart' show Level;
import 'package:client/games/merge.dart';
import 'package:client/games/mines.dart';
import 'package:client/games/snake.dart';
import 'package:client/games/word_by_word.dart';
import 'package:client/games/word_duel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('daily word', () {
    Daily on(int day, [String? kept]) => Daily.read(Letters.english, kept, DateTime(2026, 12, 26 + day, 23, 59));
    Daily guess(Daily d, String word) => d.guess(d.round.says(word));

    test('the same for everybody, and another one each day', () {
      expect((on(1).day, on(5).day, on(1).word), (1, 5, on(1).word));
      expect({for (var d = 1; d < 60; d++) on(d).word}.length, greaterThan(50));
      expect(Daily.read(Letters.french, null, DateTime(2026, 12, 27)).word, isIn(duelWords(Letters.french)));
      // It must never change: friends compare theirs.
      expect([for (var d = 1; d < 4; d++) on(d).word], ['HOBBY', 'DRESS', 'GUEST']);
    });

    test('is kept for the day, and counts the days in a row', () {
      var d = on(1);
      final other = duelWords(Letters.english).firstWhere((w) => w != d.word);
      d = guess(d, other);
      d = on(1, d.text);
      expect(d.guesses, [other]);
      expect((d.over, d.squares.runes.length), (false, 5));
      d = guess(d, d.word);
      expect((d.won, d.tries, d.streak, d.played), (true, '2/6', 1, 1));
      expect(d.squares.split('\n').last, '🟩🟩🟩🟩🟩');
      expect(identical(guess(d, other), d), isTrue);
      var next = on(2, d.text);
      expect((next.guesses.length, next.streak, next.over), (0, 1, false));
      next = guess(next, next.word);
      expect((next.streak, next.played), (2, 2));
      // A day left out.
      expect((on(4, next.text).streak, on(4, next.text).played), (0, 2));
    });

    test('is lost after six', () {
      var d = on(3);
      for (final w in duelWords(Letters.english).where((w) => w != d.word).take(WordDuel.tries)) {
        d = guess(d, w);
      }
      expect((d.over, d.won, d.tries, d.streak, d.played), (true, false, 'X/6', 0, 1));
    });
  });

  group('minesweeper', () {
    test('the first tap opens some, and all without a mine wins', () {
      for (final level in Level.values) {
        for (var seed = 0; seed < 20; seed++) {
          final m = Mines(level, random: Random(seed))..tap(33);
          expect((m.mines.length, m.over, m.near(33)), (m.count, false, 0));
          expect(m.open.length, greaterThan(3));
          for (var c = 0; c < m.width * m.height; c++) {
            if (!m.mines.contains(c)) m.tap(c);
          }
          expect(m.won, isTrue);
        }
      }
    });

    test('flags keep a cell shut, and open what is around when they are enough', () {
      final m = Mines(Level.easy, random: Random(1))..tap(0);
      final mine = m.mines.first;
      m
        ..flag(mine)
        ..tap(mine);
      expect(m.hit, isNull);
      final edge = m.open.firstWhere((c) => m.near(c) > 0);
      m.flags
        ..clear()
        ..addAll(m.around(edge).where(m.mines.contains));
      m.tap(edge);
      expect((m.around(edge).every((c) => m.open.contains(c) || m.flags.contains(c)), m.hit), (true, null));
      m.flags.clear();
      m.tap(mine);
      expect((m.hit, m.over, m.won), (mine, true, false));
    });
  });

  group('2048', () {
    Merge of(List<int> cells) => Merge.read('{"cells": $cells, "score": 0}')!;
    List<int> row(Merge m, int y) => [for (var x = 0; x < 4; x++) m.at(y * 4 + x)?.value ?? 0];
    // The new tile comes anywhere: only the first row is looked at when it's full.
    test('two alike become one, once for each move', () {
      final m = of([2, 2, 4, 4, 2, 2, 2, 0, ...List.filled(8, 0)]).move(Way.left, Random(1))!;
      expect(row(m, 0).take(2), [4, 8]);
      expect(m.score, 16);
      expect(row(m, 1).take(2), [4, 2]);
      expect(of([4, 2, 2, 0, ...List.filled(12, 0)]).move(Way.right, Random(1))!.at(3)!.value, 4);
      final down = of([2, 0, 0, 0, 2, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0]).move(Way.down, Random(1))!;
      expect((down.at(12)!.value, down.at(8)!.value), (4, 4));
    });

    test('nothing moves when it can\'t, and then it is over', () {
      expect(of([2, 4, 0, 0, ...List.filled(12, 0)]).move(Way.left), isNull);
      expect(of([2, 4, 2, 4, 4, 2, 4, 2, 2, 4, 2, 4, 4, 2, 4, 2]).stuck, isTrue);
      expect(of([2, 4, 2, 4, 4, 2, 4, 2, 2, 4, 2, 4, 4, 2, 4, 4]).stuck, isFalse);
    });

    test('goes on to the end, and is kept', () {
      final chance = Random(3);
      var m = Merge.start(chance);
      expect(m.tiles.length, 2);
      while (!m.stuck) {
        m = Way.values.map((w) => m.move(w, chance)).nonNulls.first;
        expect({for (final t in m.tiles) t.id}.length, m.tiles.length);
        expect({for (final t in m.tiles) t.cell}.length, m.tiles.length);
      }
      final again = Merge.read(m.text)!;
      expect((again.text, again.score, again.stuck), (m.text, m.score, true));
    });
  });

  group('snake', () {
    test('eats, grows and gets faster', () {
      final s = Snake(random: Random(1)), pace = s.pace;
      s.food = (x: 7, y: 10);
      s.step();
      expect((s.body.length, s.eaten, s.pace < pace, s.body.contains(s.food)), (5, 1, true, false));
    });

    test('ends at the wall and at itself, but follows its own end', () {
      final wall = Snake(random: Random(1))..food = (x: 0, y: 0);
      for (var i = 0; i < 8; i++) {
        wall.step();
      }
      expect((wall.over, wall.body.first.x), (false, 14));
      wall.step();
      expect(wall.over, isTrue);
      // Four in a square: where the end was is free by then.
      final round = Snake(random: Random(1))..food = (x: 0, y: 0);
      for (final way in [Way.down, Way.left, Way.up, Way.right]) {
        round
          ..turn(way)
          ..step();
      }
      expect(round.over, isFalse);
    });

    test('two quick turns both count, and never back into itself', () {
      final s = Snake(random: Random(1))..food = (x: 0, y: 0);
      s
        ..turn(Way.left)
        ..turn(Way.up)
        ..turn(Way.left)
        ..step()
        ..step();
      expect((s.way, s.body.first), (Way.left, (x: 5, y: 9)));
    });
  });
}
