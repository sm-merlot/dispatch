import 'dart:math';

import 'package:client/games/daily.dart';
import 'package:client/games/duel_words.dart';
import 'package:client/games/game.dart' show Level;
import 'package:client/games/merge.dart';
import 'package:client/games/mines.dart';
import 'package:client/games/snake.dart';
import 'package:client/games/solitaire.dart';
import 'package:client/games/sudoku.dart';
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

  group('solitaire', () {
    /// All cards, each once.
    void whole(Solitaire s) {
      final all = [...s.stock, ...s.waste, for (final c in s.columns) ...c, for (var i = 0; i < 4; i++) for (var r = 0; r < s.foundations[i]; r++) i * 13 + r]..sort();
      expect(all, [for (var i = 0; i < 52; i++) i]);
    }

    test('is dealt, and the stock goes round', () {
      for (final draws in [1, 3]) {
        var s = Solitaire.deal(draws, Random(1));
        whole(s);
        expect((s.stock.length, s.columns.map((c) => c.length).join(), s.shut.join()), (24, '1234567', '0123456'));
        final first = s.stock;
        for (var n = 0; n < 24 ~/ draws; n++) {
          s = s.draw()!;
        }
        expect((s.stock.length, s.waste.length), (0, 24));
        s = s.draw()!;
        expect(s.stock, first);
        whole(s);
      }
    });

    test('goes only where it fits', () {
      // Queen of hearts on the king of spades, aces up, kings on the ground.
      final s = Solitaire.read('{"draws":1,"stock":[],"waste":[24],"foundations":[0,0,0,0],"columns":[[5,12],[0],[],[7,38],[],[],[]],"shut":[1,0,0,1,0,0,0]}')!;
      expect(s.across(const OnWaste(), 0)!.columns[0], [5, 12, 24]);
      expect((s.across(const OnWaste(), 1), s.across(const OnWaste(), 2), s.up(const OnWaste())), (null, null, null));
      final ace = s.sent(const InColumn(1, 0))!;
      expect(ace.foundations, [1, 0, 0, 0]);
      final king = s.across(const InColumn(0, 1), 2)!;
      expect(king.columns[2], [12]);
      expect(king.shut[0], 0); // the one below turned over
      expect(s.held(const InColumn(0, 0)), isEmpty);
      // A king that lies on the ground alone stays there.
      expect(king.sent(const InColumn(2, 0)), isNull);
      // Back from the foundation: the two of hearts could go on nothing.
      expect(ace.held(const OnFoundation(0)), [0]);
    });

    test('some can be won with simple moves, and nothing gets lost', () {
      var won = 0;
      for (var seed = 0; seed < 60; seed++) {
        var s = Solitaire.deal(1, Random(seed));
        for (var idle = 0; idle < 60 && !s.won;) {
          final ups = [s.up(const OnWaste()), for (var c = 0; c < 7; c++) s.up(InColumn(c, s.columns[c].length - 1))].nonNulls;
          // Only what turns a card over, or brings one from the waste.
          final others = [
            for (var c = 0; c < 7; c++)
              if (s.shut[c] > 0) for (var to = 0; to < 7; to++) s.across(InColumn(c, s.shut[c]), to),
            for (var to = 0; to < 7; to++) s.across(const OnWaste(), to),
          ].nonNulls;
          final next = ups.followedBy(others).firstOrNull;
          next == null ? idle++ : idle = 0;
          s = next ?? s.draw() ?? s;
        }
        whole(s);
        expect(Solitaire.read(s.text)!.text, s.text);
        if (s.won) won++;
      }
      expect(won, greaterThan(3));
    });
  });

  group('sudoku', () {
    test('has one solution, more numbers when it is easy, and is quick to make', () {
      final watch = Stopwatch()..start();
      for (final (level, most) in [(Level.easy, 43), (Level.medium, 36), (Level.hard, 32)]) {
        for (var day = 1; day < 6; day++) {
          final s = Sudoku.fresh(level, day: day), given = s.given.where((n) => n > 0).length;
          expect(given, inInclusiveRange(17, most), reason: '$level');
          for (var c = 0; c < 81; c++) {
            if (s.given[c] == 0) s.put(c, s.solution[c]);
          }
          expect(s.won, isTrue);
          expect([for (var c = 0; c < 81; c++) c].any(s.clashes), isFalse);
        }
      }
      expect(watch.elapsed.inSeconds, lessThan(20));
    });

    test('is the same for everybody on a day', () {
      expect(Sudoku.fresh(Level.medium, day: 1).given.join(), '200070048000980301000002007900020175300507004745010006400600000509038000130040009');
      expect(Sudoku.fresh(Level.medium, day: 2).given.join(), isNot(Sudoku.fresh(Level.medium, day: 1).given.join()));
    });

    test('numbers, notes and what clashes', () {
      final s = Sudoku.fresh(Level.easy, day: 1), at = s.given.indexOf(0), set = s.given.indexWhere((n) => n > 0);
      s
        ..note(at, 3)
        ..note(at, 5)
        ..note(at, 3);
      expect(s.notes[at], 1 << 5);
      s.put(at, 5);
      expect((s.cells[at], s.notes[at]), (5, 0));
      s.put(at, 5);
      expect(s.cells[at], 0);
      s
        ..put(set, 9)
        ..clear(set);
      expect(s.cells[set], s.given[set]);
      final seen = [for (var o = 0; o < 81; o++) if (s.given[o] != 0 && Sudoku.sees(o, at)) o].first;
      s.put(at, s.given[seen]);
      expect((s.clashes(at), Sudoku.read(s.text)!.text), (true, s.text));
    });
  });
}
