import 'dart:io';
import 'dart:typed_data';

import 'package:client/games/game.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/table.dart';
import 'package:client/games/word_by_word.dart';
import 'package:client/games/word_list.dart';
import 'package:flutter_test/flutter_test.dart';

const c = WordByWord.middle;

/// Tiles from [at] on, those of [rack] at these places.
Map<int, Tile> _row(WordByWord g, int at, List<int> which, {bool down = false}) => {
      for (final (i, n) in which.indexed)
        at + i * (down ? 15 : 1): (letter: g.racks[g.turn][n] == '?' ? 'E' : g.racks[g.turn][n], blank: g.racks[g.turn][n] == '?'),
    };

int _all(WordByWord g) => g.bag.length + g.board.length + g.racks.fold(0, (n, r) => n + r.length);

void main() {
  test('chance is the same everywhere', () {
    // As it was in the first version: games that go on depend on it.
    final dice = Dice(12345);
    expect([for (var i = 0; i < 6; i++) dice.next(100)], [56, 18, 98, 69, 34, 72]);
    final g = WordByWord.deal(const Setup(seats: 2, seed: 12345), 2);
    expect((g.turn, g.racks[0].join(), g.racks[1].join()), (1, 'OODPTPG', 'EUIVIAT'));
  });

  test('the rules travel with the game', () {
    const text = 'seats=3;seed=99;words=1;check=0';
    final setup = Setup.read(text)!;
    expect((setup.text, setup.seats, WordByWord.lettersOf(setup), setup.on('check', or: true), setup.on('bonus', or: true)), (text, 3, Letters.french, false, true));
    for (final bad in ['', 'seats=1;seed=9', 'seats=51;seed=9', 'seats=2', 'seats=2;seed=0', 'seats=2;seed=x', 'seats=2;seed=9;A b=1', 'seats=2;seed=99999999999']) {
      expect(Setup.read(bad), null, reason: bad);
    }
  });

  test('words are laid, and count', () {
    var g = WordByWord.deal(const Setup(seats: 2, seed: 7), 2);
    final total = _all(g);
    expect(total, Letters.english.all.length);
    expect(g.tryOut(_row(g, c + 1, [0, 1])).problem, Misplaced.start);
    expect(g.tryOut(_row(g, c, [0])).problem, Misplaced.start);
    expect(g.tryOut({c: (letter: 'A', blank: false), c + 2: (letter: 'B', blank: false)}).problem, Misplaced.gap);
    expect(g.tryOut({c: (letter: 'A', blank: false), c + 16: (letter: 'B', blank: false)}).problem, Misplaced.line);
    // The middle doubles the word, and the third from it its letter.
    Tile t(String l, {bool blank = false}) => (letter: l, blank: blank);
    expect(g.tryOut({c: t('C'), c + 1: t('A'), c + 2: t('T'), c + 3: t('S')}).points, (4 + 1 + 1 + 1 * 2) * 2);
    expect(g.tryOut({c: t('C', blank: true), c + 1: t('A')}).points, 2);
    // All seven at once.
    final seven = _row(g, c - 3, [0, 1, 2, 3, 4, 5, 6]);
    final bare = WordByWord.deal(const Setup(seats: 2, seed: 7, choices: {'bonus': 0}), 2);
    expect(g.tryOut(seven).points - bare.tryOut(seven).points, 50);

    final first = _row(g, c, [0, 1, 2]);
    final seat = g.turn, points = g.tryOut(first).points;
    // Not out of turn, and only what one has.
    expect(g.play(1 - seat, WordByWord.lay(first)), null);
    for (final bad in ['', 'x', 'h8', 'h8a', 'h16A', 'p8A', 'h8A.h8B', 'h0A', 'swap-', 'swap-!', 'h8*Q.i8*Q.j8*Q']) {
      expect(g.play(seat, bad), null, reason: bad);
    }
    g = g.play(seat, WordByWord.lay(first))!;
    expect((g.scores[seat], g.turn, g.board.length, g.racks[seat].length, _all(g)), (points, 1 - seat, 3, 7, total));
    expect(g.tryOut(_row(g, 0, [0, 1])).problem, Misplaced.alone);
    expect(g.tryOut(_row(g, c, [0])).problem, Misplaced.taken);
    // Down from the first letter: the word crosses, the squares under it are used up.
    final down = g.tryOut(_row(g, c + 15, [0], down: true));
    expect((down.words.length, down.words.single.length, down.words.single[0]), (1, 2, first[c]!.letter));
    // Beside a word all the short ones count too.
    expect(g.tryOut(_row(g, c + 15, [0, 1])).words, hasLength(3));
    // Around the edge is no neighbour.
    final edge = WordByWord.deal(const Setup(seats: 2, seed: 7), 2);
    expect(edge.tryOut({14: t('A'), 15: t('B')}).problem, Misplaced.line);
  });

  test('swapping, passing, and the end', () {
    var g = WordByWord.deal(const Setup(seats: 2, seed: 7), 2);
    final total = _all(g), seat = g.turn;
    final given = g.racks[seat].take(2).toList();
    g = g.play(seat, WordByWord.swap(given))!;
    expect((g.last!.swapped, g.racks[seat].length, _all(g)), (2, 7, total));
    for (var i = 0; i < 2; i++) {
      g = g.play(g.turn, WordByWord.pass)!;
      expect(g.end, null);
    }
    final rest = [for (final r in g.racks) r.fold(0, (n, t) => n + g.letters.worth(t))];
    g = g.play(g.turn, WordByWord.pass)!;
    expect(g.scores, [-rest[0], -rest[1]]);
    expect(g.end!.winner, rest[0] == rest[1] ? null : rest[0] < rest[1] ? 0 : 1);
    expect(g.play(g.turn, WordByWord.pass), null);
  });

  test('a whole game is the same for all, and comes to its end', () {
    for (final players in [2, 3, 4]) {
      WordByWord run() {
        var g = WordByWord.deal(Setup(seats: players, seed: 1000 + players), players);
        for (var moves = 0; g.end == null; moves++) {
          expect(moves, lessThan(400));
          // The first place where two tiles, or one, fit.
          String? move;
          for (final which in [[0, 1], [0]]) {
            if (which.length > g.racks[g.turn].length) continue;
            for (var at = 0; at < 225 && move == null; at++) {
              for (final down in [false, true]) {
                if (at % 15 > 13 || at > 208) continue;
                final tiles = _row(g, at, which, down: down);
                if (g.tryOut(tiles).problem == null) move ??= WordByWord.lay(tiles);
              }
            }
          }
          g = g.play(g.turn, move ?? WordByWord.pass)!;
          expect(_all(g), Letters.english.all.length);
        }
        return g;
      }

      final (a, b) = (run(), run());
      expect((a.scores.toString(), a.board.toString()), (b.scores.toString(), b.board.toString()));
      expect(a.scores.every((s) => a.end!.winner == null || s <= a.scores[a.end!.winner!]), isTrue);
    }
  });

  test('in a group they sit down, begin, and one can leave', () {
    final said = <({String who, DateTime at, String body})>[];
    Game now() => Game.all(said).values.single;
    void say(String who, {int? move, String? play, String? word}) =>
        said.add((who: who, at: DateTime(2026), body: GameMessage(kind: GameKind.words, id: 'a1', move: move, play: play, word: word).text()));
    say('ana', word: hideWord('seats=4;seed=5'));
    expect((now().turnOf('ana'), now().turnOf('bob')), (false, true));
    // Both at the same time.
    say('bob', move: 1, play: 'join');
    say('cat', move: 1, play: 'join');
    say('cat', move: 3, play: 'join');
    say('bob', move: 3, play: 'begin');
    expect((now().table!.seated.join(' '), now().table!.round), ('ana bob cat', null));
    say('ana', move: 3, play: 'begin');
    expect((now().moves, now().table!.round!.scores.join(' ')), (3, '0 0 0'));
    say('dan', move: 4, play: 'join');
    expect((now().table!.seated.length, now().turnOf('dan')), (3, false));
    final first = now().table!.next!;
    say(first, move: 4, play: 'resign');
    expect((now().over, now().table!.next == first, now().moves), (false, false, 4));
    final second = now().table!.next!;
    say(second, move: 5, play: 'pass');
    expect(now().table!.next, isNot(anyOf(first, second)));
    say(second, move: 6, play: 'resign');
    expect(now().ending, (winner: ['ana', 'bob', 'cat'].singleWhere((p) => p != first && p != second), how: 'gave up'));
  });

  test('in a chat of two it begins at once', () {
    final g = Game.all([(who: 'ana', at: DateTime(2026), body: GameMessage(kind: GameKind.words, id: 'a1', word: hideWord('seats=2;seed=5')).text())], other: (_) => 'bob').values.single;
    expect((g.table!.seated.join(' '), g.table!.round != null, g.turnOf('ana') != g.turnOf('bob')), ('ana bob', true, true));
    expect(Game.all([(who: 'ana', at: DateTime(2026), body: GameMessage(kind: GameKind.words, id: 'a1', word: hideWord('seats=9;seed=5')).text())]), isEmpty);
  });

  test('the word lists', () {
    WordList read(String code) => WordList(Uint8List.fromList(gzip.decode(File('assets/words/$code.txt.gz').readAsBytesSync())));
    final en = read('en'), fr = read('fr');
    expect([for (final w in ['CAT', 'QI', 'AA', 'ZZZQ', 'ZA', 'CATT', 'CA', '', 'OK', 'OKAY', 'SELFIE']) en.has(w)], [true, true, true, false, true, false, false, false, true, true, true]);
    expect([for (final w in ['ETE', 'ECOLE', 'COEUR', 'WAGON', 'THE', 'XQ', 'OK']) fr.has(w)], [true, true, true, true, true, false, true]);
    final all = String.fromCharCodes(gzip.decode(File('assets/words/en.txt.gz').readAsBytesSync())).split('\n');
    expect((en.has(all.first), en.has(all.last), [for (var i = 0; i < all.length; i += 997) all[i]].every(en.has)), (true, true, true));
  });
}
