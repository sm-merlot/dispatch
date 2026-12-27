import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:client/games/battleships.dart';
import 'package:client/games/chess.dart';
import 'package:client/games/chess_engine.dart';
import 'package:client/games/computer.dart';
import 'package:client/games/game.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/position.dart';
import 'package:client/games/rows.dart';
import 'package:client/games/table.dart';
import 'package:client/games/word_by_word.dart';
import 'package:client/games/word_list.dart';
import 'package:client/ui/games/computer_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const me = 'me@example.net';
const short = Duration(milliseconds: 25);

/// Plays to the end, and tells who won: 0, 1 or null.
int? onBoard(Position p, List<Level> levels, Random chance, {Duration time = short}) {
  for (var n = 0; p.end == null && n < 200; n++) {
    final move = computerMove((position: p, round: null, seat: p.turn, level: levels[p.turn], words: null), random: chance, time: time);
    final next = p.play(move);
    expect(next, isNotNull, reason: move);
    p = next!;
  }
  return p.end?.winner;
}

int? atTable(GameKind kind, int seed, List<Level> levels, Random chance, {Map<String, int> choices = const {}}) {
  final setup = Setup(seats: 2, seed: seed, choices: choices);
  final body = GameMessage(kind: kind, id: 'g', word: hideWord(setup.text), level: Level.easy).text();
  Round round = Game.all([(who: me, at: DateTime(2026), body: body)])['g']!.table!.round!;
  for (var n = 0; round.end == null; n++) {
    expect(n, lessThan(3000));
    final seat = round.canAct(0) ? 0 : 1;
    final move = computerMove((position: null, round: round, seat: seat, level: levels[seat], words: WordList.known[Letters.english]), random: chance);
    final next = round.play(seat, move);
    expect(next, isNotNull, reason: move);
    round = next!;
  }
  return round.end!.winner;
}

/// How often the first level beats the second, who begins in turns.
({int won, int lost}) duel(int games, int? Function(List<Level> levels, int n) play, Level a, Level b) {
  var won = 0, lost = 0;
  for (var n = 0; n < games; n++) {
    final winner = play(n.isEven ? [a, b] : [b, a], n);
    if (winner == null) continue;
    winner == n % 2 ? won++ : lost++;
  }
  return (won: won, lost: lost);
}

void main() {
  setUpAll(() => WordList.known[Letters.english] = WordList(Uint8List.fromList(gzip.decode(File('assets/words/en.txt.gz').readAsBytesSync()))));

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
    final medium = duel(8, play, Level.medium, Level.easy), hard = duel(6, play, Level.hard, Level.medium);
    printOnFailure('$medium $hard');
    expect(medium.won, greaterThan(medium.lost + 3));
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

  test('tic-tac-toe: nobody beats the hard one, but the easy one', () {
    final chance = Random(3);
    int? play(List<Level> levels, int n) => onBoard(TicTacToe(), levels, chance);
    expect(duel(60, play, Level.easy, Level.hard).won, 0);
    expect(duel(60, play, Level.medium, Level.easy).won, greaterThan(15));
  });

  test('battleships: each level beats the one below', () {
    final chance = Random(4);
    int? play(List<Level> levels, int n) => onBoard(Battleships(Fleet.any(chance)), levels, chance);
    final medium = duel(60, play, Level.medium, Level.easy), hard = duel(60, play, Level.hard, Level.medium);
    printOnFailure('$medium $hard');
    expect(medium.won, greaterThan(medium.lost));
    expect(hard.won, greaterThan(hard.lost));
  });

  for (final (kind, games, choices) in <(GameKind, int, Map<String, int>)>[
    (GameKind.dots, 40, {}),
    (GameKind.lastCard, 60, {'until': 1, 'target': 200}),
    (GameKind.gin, 24, {}),
    (GameKind.duel, 40, {}),
    (GameKind.words, 6, {}),
  ]) {
    test('${kind.english}: the hard one beats the easy one', () {
      final chance = Random(5);
      final (:won, :lost) = duel(games, (levels, n) => atTable(kind, n * 7919 + 1, levels, chance, choices: choices), Level.hard, Level.easy);
      printOnFailure('$won to $lost');
      expect(won, greaterThan(lost));
    });
  }

  test('all levels play all games to the end', () {
    final chance = Random(6);
    for (final level in Level.values) {
      for (final (kind, choices) in <(GameKind, Map<String, int>)>[
        (GameKind.signs, {}), (GameKind.dots, {'again': 0, 'size': 3}), (GameKind.lastCard, {'stacking': 0}), (GameKind.gin, {'oklahoma': 1, 'target': 50}), (GameKind.duel, {'strict': 1}), //
      ]) {
        atTable(kind, 11, [level, level], chance, choices: choices);
      }
    }
  });

  test('it can think elsewhere: all that it needs gets there', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final think = ProviderContainer().read(thinkProvider);
    for (final kind in GameKind.values.where((k) => k.forBots)) {
      final word = kind.atTable ? const Setup(seats: 2, seed: 7).text : kind == GameKind.battleships ? Fleet.any().text : null;
      final body = GameMessage(kind: kind, id: 'g', word: word == null ? null : hideWord(word), level: Level.medium, computerBegins: !kind.atTable).text();
      final game = Game.all([(who: me, at: DateTime(2026), body: body)])['g']!, round = game.table?.round;
      final seat = round == null ? 0 : round.canAct(0) ? 0 : 1;
      final move = await think((position: game.position, round: round, seat: seat, level: Level.medium, words: kind == GameKind.words ? WordList.known[Letters.english] : null));
      expect(round == null ? game.position!.play(move) : round.play(seat, move), isNotNull, reason: '$kind $move');
    }
  });

  group('a game against the computer', () {
    Map<String, Game> all(List<GameMessage> messages) => Game.all([for (final m in messages) (who: me, at: DateTime(2026), body: m.text())], other: (_) => me);

    test('its moves come from the same account', () {
      const begun = GameMessage(kind: GameKind.ticTacToe, id: 'g', level: Level.hard);
      GameMessage move(int n, String play, {bool computer = false}) => GameMessage(kind: GameKind.ticTacToe, id: 'g', move: n, play: play, byComputer: computer);
      expect(GameMessage.parse(begun.text())!.level, Level.hard);
      final game = all([begun])['g']!;
      expect((game.turnOf(me), game.turnOf(Game.computer), computerIsOn(game)), (true, false, false));
      // Not for the other one.
      expect(all([begun, move(1, '5', computer: true)])['g']!.moves, 0);
      final next = all([begun, move(1, '5'), move(2, '1')])['g']!;
      expect((next.moves, computerIsOn(next)), (1, true));
      expect(all([begun, move(1, '5'), move(2, '1', computer: true)])['g']!.turnOf(me), isTrue);
      expect(all([begun, move(1, 'resign')])['g']!.ending!.winner, Game.computer);
    });

    test('it can begin, and has a seat at a table', () {
      expect(computerIsOn(all([const GameMessage(kind: GameKind.chess, id: 'g', level: Level.easy, computerBegins: true)])['g']!), isTrue);
      final table = all([GameMessage(kind: GameKind.signs, id: 'g', level: Level.easy, word: hideWord(const Setup(seats: 2, seed: 5).text))])['g']!;
      expect((table.table!.round != null, table.sideOf(me), table.sideOf(Game.computer)), (true, 1, 0));
    });
  });
}
