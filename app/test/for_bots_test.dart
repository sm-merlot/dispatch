import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:client/games/chess.dart';
import 'package:client/games/dots.dart';
import 'package:client/games/for_bots.dart';
import 'package:client/games/game.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/signs.dart';
import 'package:client/games/table.dart';
import 'package:client/games/word_by_word.dart';
import 'package:client/games/word_duel.dart';
import 'package:client/games/word_list.dart';
import 'package:flutter_test/flutter_test.dart';

const me = 'me@example.net', bot = 'bot@example.net';

void main() {
  setUpAll(() {
    for (final l in Letters.values) {
      WordList.known[l] = WordList(Uint8List.fromList(gzip.decode(File('assets/words/${l.code}.txt.gz').readAsBytesSync())));
    }
  });

  final games = <(GameKind, Map<String, int>)>[
    (GameKind.signs, {}),
    (GameKind.signs, {Signs.five: 1}),
    (GameKind.dots, {}),
    (GameKind.dots, {Dots.again: 0, Dots.size: 4}),
    (GameKind.duel, {WordDuel.count: 3}),
    (GameKind.duel, {WordDuel.strict: 1, WordByWord.language: 1}),
    (GameKind.words, {}),
    (GameKind.words, {WordByWord.language: 1}),
    (GameKind.gin, {}),
    (GameKind.gin, {'oklahoma': 1, 'target': 50}),
    (GameKind.lastCard, {}),
    (GameKind.lastCard, {'stacking': 0, 'until': 1, 'target': 200}),
  ];
  for (final (i, (kind, choices)) in games.indexed) {
    test('${kind.english} $choices: all that an agent is offered can be done, to the end', () {
      for (var seed = 1; seed <= 3; seed++) {
        final chance = Random(seed * 100 + i);
        final setup = Setup(seats: 2, seed: seed * 7919, choices: choices);
        var round = Game.all([(who: me, at: DateTime(2026), body: GameMessage(kind: kind, id: 'g', word: hideWord(setup.text)).text())], other: (_) => bot)['g']!.table!.round!;
        var moves = 0;
        while (round.end == null) {
          expect(moves++, lessThan(3000));
          final seat = round.canAct(1) ? 1 : 0;
          final (:now, :options) = forBot(round, seat, random: chance);
          expect(now, isNotEmpty);
          expect(options, isNotEmpty, reason: '$now');
          for (final (move, about) in options) {
            expect(round.play(seat, move), isNotNull, reason: '$move: $about');
            expect(RegExp(r'^[^\s,()]+$').hasMatch(move), isTrue, reason: move);
          }
          expect(round.play(seat, GameMessage.remind), isNull);
          // Mostly the first: only by chance, some would never end.
          round = round.play(seat, options[chance.nextInt(4) > 0 ? 0 : chance.nextInt(options.length)].$1)!;
        }
      }
    }, timeout: const Timeout(Duration(minutes: 2)));
  }

  test('what it reads: its own cards only, and how to answer', () {
    Game after(GameKind kind, List<(String, String)> said) => Game.all([
          (who: me, at: DateTime(2026), body: GameMessage(kind: kind, id: 'g', word: hideWord(const Setup(seats: 2, seed: 5).text)).text()),
          for (final (i, (who, play)) in said.indexed) (who: who, at: DateTime(2026), body: GameMessage(kind: kind, id: 'g', move: i + 1, play: play).text()),
        ], other: (_) => bot)['g']!;

    var g = after(GameKind.signs, []);
    expect(g.howTo, allOf(contains('1-rock (beats scissors)'), contains('game: signs, id: g, move: 1, play: MOVE\n'), contains('two lines')));
    // Quinn's program reads it like this.
    expect(g.howTo, matches(RegExp(r'\nYour moves, choose one of them:\n(\S+ \(.+\)\n)+Answer with ')));
    // Its throw is not hidden, mine is.
    g = after(GameKind.signs, [(bot, '1-rock'), (me, hideWord('1-paper'))]);
    expect(g.table!.round!.scores, [1, 0]);
    expect(g.howTo, allOf(contains('you threw rock, and I threw paper'), contains('2-rock')));
    expect(after(GameKind.signs, [(bot, '1-rock')]).howTo, contains('nothing to answer'));

    g = after(GameKind.duel, [(bot, '1-HOUSE')]);
    final duel = g.table!.round! as WordDuel;
    expect(g.howTo, allOf(contains('You guessed HOUSE: H '), isNot(contains(duel.word.toLowerCase()))));
    expect(after(GameKind.signs, [(me, GameMessage.resign)]).howTo, contains('is over'));
  });

  test('boards don\'t take a reminder for a move', () {
    for (final kind in [GameKind.ticTacToe, GameKind.fourInARow, GameKind.chess]) {
      expect(kind.start(GameMessage(kind: kind, id: 'g'))!.play(GameMessage.remind), isNull);
    }
  });

  test('chess: only sensible moves, with what comes of them', () {
    // The queen can be taken by a pawn, or take one that is covered.
    final free = chessOptions(Chess.fen('4k3/8/8/3q4/4P3/8/8/4K3 w - - 0 1'));
    expect(free.map((o) => o.$1), ['e4d5']);
    expect(free.single.$2, 'moves your pawn, takes my queen, is safe');
    expect(chessOptions(Chess.fen('6k1/5ppp/8/8/8/8/5PPP/3R2K1 w - - 0 1')).single, ('d1d8', 'checkmate, you win'));
    final first = chessOptions(Chess());
    expect(first.length, inInclusiveRange(2, 6));
    expect(first.every((o) => o.$2.endsWith('is safe')), isTrue);
    final game = Game.all([(who: me, at: DateTime(2026), body: const GameMessage(kind: GameKind.chess, id: 'g').text())], other: (_) => bot)['g']!;
    expect(game.howTo, contains(RegExp(r'You are white\.\nYour moves, choose one of them:\n[a-h][1-8][a-h][1-8] \(moves your ')));
  });
}
