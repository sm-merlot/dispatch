import 'package:client/games/dots.dart';
import 'package:client/games/duel_words.dart';
import 'package:client/games/game.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/last_card.dart';
import 'package:client/games/signs.dart';
import 'package:client/games/table.dart';
import 'package:client/games/word_by_word.dart';
import 'package:client/games/word_duel.dart';
import 'package:client/games/word_list.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every game is in one group of the list', () {
    expect([...GameKind.quick, ...GameKind.boards, ...GameKind.cardsAndWords, ...GameKind.guesses]..sort((a, b) => a.index - b.index), GameKind.values);
  });

  group('connect the dots', () {
    Dots deal(int side, {int players = 2, int again = 1}) => Dots.deal(Setup(seats: players, seed: 3, choices: {'size': side, 'again': again}), players);
    Dots draw(Dots g, int line) => g.play(g.turn, '$line')!;

    test('who closes a box gets it, and goes again', () {
      for (final again in [1, 0]) {
        var g = deal(2, again: again);
        // Around the first box: above, below, left and right.
        expect(g.around(0), [0, 2, 6, 7]);
        for (final l in [0, 2, 6]) {
          final was = g.turn;
          g = draw(g, l);
          expect([g.turn, g.scores], [1 - was, [0, 0]]);
        }
        final who = g.turn;
        g = draw(g, 7);
        expect((g.boxes[0], g.closed.single, g.scores[who], g.turn), (who, 0, 1, again == 1 ? who : 1 - who));
        for (final no in ['7', '-1', '12', 'x', '']) {
          expect(g.play(g.turn, no), null, reason: no);
        }
        expect(g.play(1 - g.turn, '1'), null);
      }
    });

    test('whole games, also with two boxes at once and somebody leaving', () {
      var twice = false;
      for (var players = 2; players <= 4; players++) {
        for (var seed = 1; seed < 12; seed++) {
          var g = deal(4, players: players);
          final order = [for (var i = 0; i < g.lines.length; i++) i];
          Dice(seed).shuffle(order);
          for (final (n, l) in order.indexed) {
            expect(g.end, null);
            if (n == 20 && players > 2) {
              final gone = g.turn;
              g = g.leave(gone);
              expect(g.turn, isNot(gone));
            }
            expect(g.out, isNot(contains(g.turn)));
            g = draw(g, l);
            twice |= g.closed.length == 2;
          }
          expect((g.scores.reduce((a, b) => a + b), g.boxes.contains(null)), (16, false));
          expect(g.end, isNotNull);
          if (g.end!.winner case final w?) {
            expect([for (final (i, s) in g.scores.indexed) if (!g.out.contains(i) && i != w) s], everyElement(lessThan(g.scores[w])));
          }
        }
      }
      expect(twice, isTrue);
    });
  });

  group('rock, paper, scissors', () {
    Signs deal(int players, [Map<String, int> choices = const {}]) => Signs.deal(Setup(seats: players, seed: 1, choices: choices), players);
    Signs all(Signs g, List<Sign?> signs) {
      for (final (i, s) in signs.indexed) {
        if (s != null) g = g.play(i, g.throws(s))!;
      }
      return g;
    }

    test('each sign beats as many as it loses to', () {
      for (final a in Sign.values) {
        expect((Sign.values.where(a.beats).length, Sign.values.where((b) => b.beats(a)).length), (2, 2));
        expect(Sign.values.where((b) => a.beats(b) && b.beats(a)), isEmpty);
      }
      expect((Sign.rock.beats(Sign.scissors), Sign.scissors.beats(Sign.paper), Sign.paper.beats(Sign.rock)), (true, true, true));
    });

    test('for two, to three points', () {
      var g = all(deal(2), [Sign.rock, null]);
      expect((g.canAct(0), g.canAct(1), g.last), (false, true, null));
      expect(g.play(0, g.throws(Sign.paper)), null, reason: 'changes their mind');
      expect((g.play(1, g.throws(Sign.lizard)), g.play(1, 'rock'), g.play(1, hideWord('2-rock'))), (null, null, null));
      g = g.play(1, g.throws(Sign.rock))!;
      expect([g.scores, g.last!.won, g.count], [[0, 0], <int>{}, 2]);
      for (var i = 0; i < 3; i++) {
        expect(g.end, null);
        g = all(g, [Sign.paper, Sign.rock]);
      }
      expect([g.end?.winner, g.scores, g.canAct(0)], [0, [3, 0], false]);
    });

    test('for more, with five signs, and somebody leaving', () {
      var g = all(deal(4, {'five': 1, 'target': 1}), [Sign.rock, Sign.rock, Sign.scissors, Sign.lizard]);
      // Two at the top: it goes on until it is one.
      expect([g.scores, g.end], [[1, 1, 0, 0], null]);
      g = all(g, [Sign.rock, Sign.paper, Sign.scissors, null]);
      g = g.leave(3);
      // Each is beaten by another.
      expect([g.last!.won, g.count], [<int>{}, 3]);
      g = all(g, [Sign.alien, Sign.rock, Sign.rock]);
      expect(g.end?.winner, 0);
    });
  });

  group('word duel', () {
    test('marks, also for a letter that is there twice', () {
      List<Mark> marks(String word, String guess) => WordDuel.marks(word, guess);
      const r = Mark.right, e = Mark.near, n = Mark.none;
      expect(marks('GAMES', 'TEAMS'), [n, e, e, e, r]);
      expect(marks('ALLOY', 'LLAMA'), [e, r, e, n, n]);
      expect(marks('ABBEY', 'KEBAB'), [n, e, r, e, e]);
      expect(marks('CRANE', 'EERIE'), [n, n, e, n, r]);
    });

    test('points, the next word, and the end', () {
      const older = Setup(seats: 2, seed: 5, choices: {'count': 3, 'check': 1});
      // From now on it is one word.
      expect(WordDuel.deal(older.again, 2).words, hasLength(1));
      expect(older.again.choices, {'check': 1});
      var g = WordDuel.deal(const Setup(seats: 2, seed: 5, choices: {'count': 3}), 2);
      expect(g.words.toSet(), hasLength(3));
      final wrong = duelWords(Letters.english).where((w) => !g.words.contains(w)).take(6).toList();
      g = g.play(0, g.says(wrong[0]))!;
      expect(g.play(0, g.says(wrong[0])), null, reason: 'the same again');
      expect((g.play(0, g.says('ABC')), g.play(0, g.says('ABCDEF')), g.play(0, 'crane'), g.play(0, hideWord('2-CRANE'))), (null, null, null, null));
      g = g.play(0, g.says(g.word))!;
      expect([g.canAct(0), g.canAct(1), g.scores], [false, true, [0, 0]]);
      final first = g.word;
      for (final w in wrong) {
        g = g.play(1, g.says(w))!;
      }
      expect([g.scores, g.past.length, g.word != first, g.guesses], [[5, 0], 1, true, [<String>[], <String>[]]]);
      for (var i = 0; i < 2; i++) {
        g = g.play(1, g.says(g.word))!;
        g = g.play(0, g.says(wrong[0]))!;
        g = g.play(0, g.says(g.word))!;
      }
      expect([g.scores, g.end?.winner], [[15, 12], 0]);
    });

    test('what was found has to be used, if wanted', () {
      var g = WordDuel.deal(const Setup(seats: 2, seed: 5, choices: {'strict': 1}), 2);
      final word = g.word;
      // The first letter in its place, and the last one elsewhere.
      final before = '${word[0]}${word[4]}QQQ';
      g = g.play(0, g.says(before))!;
      final marks = WordDuel.marks(word, before);
      expect(marks.first, Mark.right);
      expect([g.misses(0, 'QQQQQ'), g.misses(0, word), g.misses(1, 'QQQQQ')], [word[0], null, null]);
      if (marks[1] != Mark.none) expect(g.misses(0, '${word[0]}QQQQ'), word[4]);
      expect(g.play(0, g.says('QQQQQ')), null);
    });

    test('all words can be guessed', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final all = ProviderContainer();
      addTearDown(all.dispose);
      for (final l in Letters.values) {
        final list = await all.read(wordListProvider(l).future), words = duelWords(l);
        expect((words.length > 500, words.toSet().length), (true, words.length));
        expect([for (final w in words) if (w.length != 5 || !list.has(w)) w], isEmpty);
      }
    });
  });

  test('at the same time, it doesn\'t matter who is heard first', () {
    for (final (kind, a, b) in [
      (GameKind.signs, hideWord('1-rock'), hideWord('1-paper')),
      (GameKind.duel, hideWord('1-CRANE'), hideWord('1-STONE')),
    ]) {
      Game play(List<(String, int, String)> said) => Game.all([
            (who: 'ana', at: DateTime(2026), body: GameMessage(kind: kind, id: 'x', word: hideWord('seats=2;seed=5')).text()),
            for (final (who, move, play) in said) (who: who, at: DateTime(2026), body: GameMessage(kind: kind, id: 'x', move: move, play: play).text()),
          ], other: (_) => 'bob').values.single;
      final one = play([('ana', 1, a)]);
      expect((one.turnOf('ana'), one.turnOf('bob')), (kind == GameKind.duel, true));
      final first = play([('ana', 1, a), ('bob', 1, b)]), last = play([('bob', 1, b), ('ana', 1, a)]);
      expect((first.moves, last.moves), (2, 2));
      expect(first.table!.round!.scores, last.table!.round!.scores);
      if (kind == GameKind.signs) expect(first.table!.round!.scores, [0, 1]);
    }
  });

  test('last card: between two, nobody is caught who is on again', () {
    var skipped = 0;
    for (var seed = 1; seed < 400; seed++) {
      var g = LastCard.deal(Setup(seats: 2, seed: seed), 2);
      for (var n = 0; n < 300 && g.end == null; n++) {
        final seat = g.turn, card = g.hands[seat].where(g.fits).firstOrNull;
        g = g.play(seat, card == null ? g.due > 0 ? LastCard.take : g.drawn != null ? LastCard.keep : LastCard.draw : LastCard.put(card, color: LastCard.wild(card) ? 'c' : null))!;
        if (g.end == null && g.silent == g.turn && g.silent != null) {
          skipped++;
          expect((g.catchable, g.play(1 - g.turn, LastCard.catchOut(g.turn))), (null, null));
        }
      }
    }
    expect(skipped, greaterThan(3));
  });
}
