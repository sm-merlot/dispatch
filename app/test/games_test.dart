import 'dart:math';

import 'package:client/games/battleships.dart';
import 'package:client/games/chess.dart';
import 'package:client/games/game.dart';
import 'package:client/games/play.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/know.dart';
import 'package:client/games/position.dart';
import 'package:client/games/questions.dart';
import 'package:client/games/rows.dart';
import 'package:client/games/table.dart';
import 'package:flutter_test/flutter_test.dart';

T run<T extends Position>(T from, String moves) => moves.split(' ').fold(from, (p, m) => p.play(m)! as T);

int count(Chess p, int depth) {
  if (depth == 0) return 1;
  var n = 0;
  for (var from = 0; from < 64; from++) {
    for (final to in p.movesFrom(from)) {
      for (final become in p.becomes(from, to) ? ['q', 'r', 'b', 'n'] : ['']) {
        final next = p.play('${Chess.nameOf(from)}${Chess.nameOf(to)}$become')!;
        n += count(next, depth - 1);
      }
    }
  }
  return n;
}

void main() {
  test('tic-tac-toe', () {
    final won = run(TicTacToe(), '1 4 2 5 3');
    expect((won.end?.winner, won.play('6')), (0, null));
    expect(won.won, [0, 1, 2]);
    expect(run(TicTacToe(), '1 2 3 5 4 6 8 7 9').end, (winner: null, how: 'the board is full'));
    for (final no in ['0', '10', 'x', '', '1']) {
      expect(run(TicTacToe(), '1').play(no), isNull, reason: no);
    }
  });

  test('four in a row', () {
    expect(run(FourInARow(), 'a b a b a b a').end?.winner, 0);
    expect(run(FourInARow(), 'g a b a c a d').end, isNull);
    expect(run(FourInARow(), 'a b b c c d c d d g d').won, [35, 29, 23, 17]);
    final full = run(FourInARow(), 'a a a a a a');
    expect([full.play('a'), full.play('h'), full.play('ab')], [null, null, null]);
  });

  // How many ways there are to go on is known for these.
  test('chess: all moves and no others', () {
    expect(count(Chess(), 3), 8902);
    expect(count(Chess.fen('r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1'), 2), 2039);
    expect(count(Chess.fen('8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1'), 3), 2812);
    expect(count(Chess.fen('r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1'), 3), 9467);
    expect(count(Chess.fen('rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8'), 2), 1486);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('chess: how it ends', () {
    expect(run(Chess(), 'f2f3 e7e5 g2g4 d8h4').end, (winner: 1, how: 'checkmate'));
    expect(Chess.fen('7k/5Q2/6K1/8/8/8/8/8 b - - 0 1').end, (winner: null, how: 'stalemate'));
    expect(Chess.fen('7k/8/6K1/8/8/8/8/6B1 b - - 0 1').end?.how, 'too few pieces are left');
    expect(run(Chess(), 'g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1').end, isNull);
    expect(run(Chess(), 'g1f3 g8f6 f3g1 f6g8 g1f3 g8f6 f3g1 f6g8').end?.how, 'the same position three times');
    expect(run(Chess.fen('7k/8/6K1/8/8/8/8/R7 w - - 99 80'), 'a1a2').end?.how, 'fifty moves without a capture');
  });

  test('chess: what the rules forbid', () {
    for (final no in ['e2e5', 'e7e5', 'e1e2', 'e2e4q', 'rubbish', '', 'a1a9']) {
      expect(Chess().play(no), isNull, reason: no);
    }
    final pawn = Chess.fen('7k/P7/8/8/8/8/8/K7 w - - 0 1');
    expect((pawn.play('a7a8'), pawn.play('a7a8n')!.board[0]), (null, 'N'));
  });

  const fleet = 'a1h.a3h.a5h.a7h.g1v';
  test('battleships', () {
    expect(Fleet.read(fleet)!.text, fleet);
    expect(Fleet.read(hideWord(fleet))!.cells, hasLength(17));
    expect([for (final c in ['a1', 'j10', 'a0', 'k1', 'a11', 'a', '']) Fleet.cellOf(c)], [0, 99, null, null, null, null, null]);
    // Too far right, on top of another, one missing, not cells.
    for (final no in ['g1h.a3h.a5h.a7h.g1v', 'a1h.a1v.a5h.a7h.g1v', 'a1h.a3h.a5h.a7h', 'k1h.a3h.a5h.a7h.g1v', 'a11h.a3h.a5h.a7h.g1v', '', 'a1x.a3h.a5h.a7h.g1v']) {
      expect(Fleet.read(no), isNull, reason: no);
    }
    for (var i = 0; i < 200; i++) {
      final any = Fleet.any(Random(i));
      expect((any.sound, Fleet.read(any.text)?.text), (true, any.text));
    }
    var p = Battleships(Fleet.read(fleet)!);
    expect((p.turn, p.ready, p.play('a1'), p.last), (0, false, null, null));
    p = run(p, 'a1v.c1v.e1v.g1v.h7v');
    expect((p.turn, p.ready, p.allowed.length), (1, true, 100));
    // Player 1 shoots down the columns, player 0 only ever hits water.
    p = run(p, 'a1 h8');
    expect((p.play('a1'), p.play('k1'), p.play('a11'), p.allowed.length), (null, null, null, 99));
    p = run(p, 'a2 h7 a3 h6 a4 h5 a5');
    expect(p.last, (hit: true, sunk: ShipKind.battleship));
    expect((p.afloat(0).length, p.afloat(1).length), (4, 5));
    expect(p.lines(0, own: false)[1], ' 1 # . . . . . . . . .');
    expect(p.lines(0, own: true)[1], ' 1 # . S . S . S . . .');
    expect(p.lines(1, own: true)[8], ' 8 . . . . . . . o . .');
    p = run(p, 'a10 c1 b10 c2 c10 c3 d10 c4 e10 e1 f10 e2 g10 e3 h10 g1 i10 g2 j10 g3 j9 h7 j8 h8');
    expect((p.end?.winner, p.allowed.length, p.play('b1')), (1, 0, null));
  });

  group('from messages', () {
    const ana = 'ana@x', me = 'me@x', bo = 'bo@x';
    final start = GameMessage(kind: GameKind.ticTacToe, id: 'g1').text();
    String move(int n, String play, {GameKind kind = GameKind.ticTacToe}) => GameMessage(kind: kind, id: 'g1', move: n, play: play).text();
    Game? game(List<(String, String)> said, {bool group = false}) => Game.all(
          [for (final (i, (who, body)) in said.indexed) (who: who, at: DateTime.utc(2026, 1, 1, 0, i), body: body)],
          other: group ? null : (by) => by == me ? ana : me,
        )['g1'];

    test('a message and back', () {
      expect(start, '🎮 Tic-tac-toe, who dares?\ngame: ttt, id: g1');
      final m = GameMessage.parse(move(3, '7'))!;
      expect((m.kind, m.id, m.move, m.play, m.over), (GameKind.ticTacToe, 'g1', 3, '7', false));
      final last = GameMessage(kind: GameKind.chess, id: 'g', move: 9, play: 'd8h4', over: true).text('checkmate 🎉');
      expect(last, startsWith('🎮 Chess: checkmate 🎉\n'));
      expect(GameMessage.parse(last)!.over, isTrue);
      for (final no in ['🎮 Games tonight?', '🎮 a\nb', '🎮 a\ngame: poker, id: 1', '🎮 a\ngame: ttt', '🕹 a\ngame: ttt, id: 1, move: 2', '🕹 a\ngame: ttt, id: 1, move: x, play: 1', 'game: ttt, id: 1']) {
        expect(GameMessage.parse(no), isNull, reason: no);
      }
    });

    test('only moves that are allowed count', () {
      final g = game([
        (me, start),
        (me, move(1, '1')), // the other one begins
        (ana, move(2, '1')),
        (ana, move(1, '5')),
        (ana, move(1, '6')), // from another device, too late
        (ana, move(2, '6')),
        (me, move(2, '5')), // taken
        (me, move(2, '1')),
      ])!;
      expect((g.moves, g.turnOf(ana), g.turnOf(me), g.over), (2, true, false, false));
      expect((g.position! as TicTacToe).cells, [1, null, null, null, 0, null, null, null, null]);
    });

    test('it ends with a win, giving up or a draw', () {
      final won = [(me, start), (ana, move(1, '1')), (me, move(2, '4')), (ana, move(3, '2')), (me, move(4, '5')), (ana, move(5, '3'))];
      expect(game(won)!.ending, (winner: ana, how: ''));
      expect(game([...won, (me, move(6, '6'))])!.moves, 5);
      expect(game([(me, start), (me, move(1, 'resign'))])!.ending, (winner: ana, how: 'gave up'));
      expect(game([(me, start), (me, move(1, 'draw')), (me, move(1, 'draw'))])!.offers, me);
      expect(game([(me, start), (me, move(1, 'draw')), (ana, move(1, 'draw'))])!.ending, (winner: null, how: 'agreed'));
      expect(game([(me, start), (me, move(1, 'draw')), (ana, move(1, '1')), (ana, move(1, 'draw'))])!.ending, isNull);
    });

    test('in a group the first to move plays', () {
      final said = [(me, start), (me, move(1, '1')), (bo, move(1, '5')), (ana, move(1, '1')), (ana, move(2, '1'))];
      expect((game(said, group: true)!.other, game(said, group: true)!.moves), (bo, 1));
      expect(game([(me, start), (ana, move(1, 'resign'))], group: true)!.over, isFalse);
    });

    test('with other rules nobody plays, and it says who has to update', () {
      GameMessage asks(int rules) => GameMessage(kind: GameKind.ticTacToe, id: 'g1', rules: rules);
      expect(asks(1).text(), isNot(contains('rules')));
      expect(GameMessage.parse(asks(1).text())!.rules, 1);
      for (final (rules, says) in [(2, 'Update the app'), (0, 'Started in an older version')]) {
        final g = game([(me, asks(rules).text()), (ana, move(1, '5'))])!;
        expect((g.moves, g.turnOf(me), g.turnOf(ana), g.over), (0, false, false, false));
        expect(gameWords(g, me, (a) => a), startsWith(says));
        const ends = GameMessage(kind: GameKind.ticTacToe, id: 'g1', move: 6, play: '9', over: true);
        expect(game([(me, asks(rules).text()), (ana, ends.text('I won! 🎉'))])!.over, isTrue);
      }
    });

    test('an agent is told how to play', () {
      final g = game([(me, start), (ana, move(1, '5')), (me, move(2, '1'))])!;
      expect(g.howTo, contains('o . .\n. x .\n. . .\n'));
      expect(g.howTo, contains('You are x.\nAllowed: 2 3 4 6 7 8 9\n'));
      expect(g.howTo, contains('🕹 Tic-tac-toe: move 3\ngame: ttt, id: g1, move: 3, play: MOVE\n'));
      expect(GameMessage.parse('$start${g.howTo}')!.move, isNull);
      expect(Chess().allowed, hasLength(20));
      // Asked for a draw, out of turn and in turn.
      expect(game([(me, start), (ana, move(1, '5')), (me, move(2, 'draw'))])!.howTo, contains('It is my move.'));
      expect(game([(me, start), (me, move(1, 'draw'))])!.howTo, contains('To agree, the move is draw.\nAllowed: draw 1 2'));
    });

    test('battleships: the ships are hidden, and an agent gets some to begin with', () {
      final set = GameMessage(kind: GameKind.battleships, id: 'g1', word: hideWord(fleet));
      String say(int n, String what) => move(n, what, kind: GameKind.battleships);
      expect(set.text(), isNot(contains('a1h')));
      expect(game([(me, set.text().replaceFirst(hideWord(fleet), 'x'))]), isNull);
      var g = game([(me, set.text())])!;
      expect((g.turnOf(ana), g.turnOf(me)), (true, false));
      final example = RegExp(r'Allowed: (\S+)').firstMatch(g.howTo)![1]!;
      expect(Fleet.read(example), isNotNull);
      expect(g.howTo, isNot(contains(fleet)));
      // Nobody shoots before that.
      g = game([(me, set.text()), (me, say(1, 'a1')), (ana, say(1, 'a1')), (ana, say(1, example)), (me, say(2, 'a1'))])!;
      expect((g.moves, g.turnOf(ana)), (2, true));
      expect(g.howTo, allOf(contains('Your shots at my ships'), contains(' 1 . . . . . . . . . .'), isNot(contains(example))));
    });

    test('one that the app doesn\'t have shows as its line for people', () {
      const gone = '🎮 Gin rummy, who dares?\ngame: gin, id: 01020304, word: c2VhdHM9Mg';
      expect((GameMessage.parse(gone), GameMessage.ofUnknown(gone)), (null, '🎮 Gin rummy, who dares?'));
      expect(game([(me, gone)]), isNull);
      for (final other in [const GameMessage(kind: GameKind.chess, id: 'g1').text(), '🎮 Shall we play?', '🎮 Shall we\nplay chess?', 'game: gin']) {
        expect(GameMessage.ofUnknown(other), isNull);
      }
    });

    test('draw and guess', () {
      const sketch = Sketch([Stroke(5, 1, [Point(0, 0), Point(255, 128)]), Stroke(8, 2, [Point(3, 4)])]);
      final back = Sketch.parse(sketch.text)!;
      expect([for (final s in back.strokes) (s.colour, s.width, s.points.last)], [(5, 1, const Point(255, 128)), (8, 2, const Point(3, 4))]);
      expect([for (final no in ['', '!!', 'AAAA', '8AABAAA']) Sketch.parse(no)], everyElement(isNull));
      // From before there were rounds: only the line is left.
      expect(game([(me, '🎮 Draw and guess, who dares?\ngame: draw, id: g1, word: ${hideWord('Egg')}, sketch: ${sketch.text}')]), isNull);
      final start = GameMessage(kind: GameKind.drawing, id: 'g1', word: hideWord('seats=2;seed=7;rounds=1;tries=2'), rules: 2).text();
      String say(String play) => move(1, play, kind: GameKind.drawing);
      String draw(int n, int level, String word) => say('$n.$level.${hideWord(word)}.${sketch.text}');
      String guess(int n, String what) => say('$n.${hideWord(what)}');
      final said = [
        (me, start),
        (ana, draw(0, 0, 'Egg')), // not hers to draw
        (me, draw(0, 2, 'Hot air balloon')),
        (me, guess(0, 'Hot air balloon')),
        (ana, guess(0, 'A cloud, or rain')),
        (ana, guess(0, 'a cloud or rain')), // the same again costs nothing
        (ana, guess(0, 'hot-air BALOON')),
        (ana, draw(1, 0, 'Egg')),
        (me, guess(0, 'Late')),
        (me, guess(1, 'Leg')),
      ];
      final g = game(said)!, r = g.table!.round! as Drawings;
      expect([r.scores, r.count, r.last!.word, r.triesLeft(0), g.turnOf(me), g.turnOf(ana)], [[3, 1], 1, 'Hot air balloon', 1, true, false]);
      final end = game([...said, (me, guess(1, 'Ego'))])!;
      expect([end.ending?.winner, (end.table!.round! as Drawings).scores], [me, [3, 1]]);
      expect(game([...said, (me, say('1'))])!.over, isTrue);
      expect(game([...said, (me, guess(1, 'egg'))])!.table!.round!.scores, [4, 2]);
      expect(game([...said, (ana, say(GameMessage.resign))])!.ending?.winner, me);
    });

    test('draw and guess with more than two: in any order, and one can leave', () {
      const sketch = Sketch([Stroke(5, 1, [Point(0, 0), Point(255, 128)])]);
      Drawings go(Drawings g, List<(int, String)> all) => all.fold(g, (g, m) => g.play(m.$1, m.$2)!);
      final first = Drawings.deal(const Setup(seats: 3, seed: 9, choices: {'rounds': 2, 'tries': 3}), 3);
      final g = first.play(0, first.draws(Level.easy, 'Snail', sketch))!;
      final said = [(1, g.says('Snake')), (2, g.says('Snial')), (1, g.passes)];
      for (final order in [[0, 1, 2], [1, 0, 2], [0, 2, 1]]) {
        final then = go(g, [for (final i in order) said[i]]);
        expect([then.scores, then.count, then.turn, then.round], [[1, 0, 3], 1, 1, 1]);
      }
      // Who has to draw leaves, or who is the last to guess.
      final then = go(g, said).leave(1);
      expect((then.turn, then.count, then.last!.word), (2, 2, 'Snail'));
      expect(go(g, [said[1]]).leave(1).scores, [1, 0, 3]);
      expect(first.wordFor(Level.hard), first.wordFor(Level.hard));
      expect({for (var i = 0; i < 6; i++) Drawings.deal(const Setup(seats: 2, seed: 5), 2).wordFor(Level.easy)}, hasLength(1));
      expect(then.wordFor(Level.easy), isNot(first.wordFor(Level.easy)));
    });

    test('a match: the most wins, over as soon as nobody can catch up', () {
      var n = 0;
      final said = <({String who, DateTime at, String body})>[];
      void say(String who, GameMessage m) => said.add((who: who, at: DateTime.utc(2026, 1, 1, 0, n++), body: m.text()));
      // Whom [winner] beats, or nobody.
      void round(String id, String? after, String? winner, {int match = 1}) {
        say(me, GameMessage(kind: GameKind.ticTacToe, id: id, after: after, match: match));
        if (winner != null) say(winner == me ? ana : me, GameMessage(kind: GameKind.ticTacToe, id: id, move: 1, play: GameMessage.resign, over: true));
      }

      Match? match(String id) => switch (Game.all(said, other: (by) => by == me ? ana : me)) { final all => Match.around(all, all[id]!) };
      round('a', null, ana, match: 3);
      expect(match('a')!.over, isFalse);
      round('b', 'a', me);
      expect((match('b')!.over, match('b')!.round, match('a')!.round), (false, 2, 1));
      round('c', 'b', me);
      expect((match('c')!.over, match('c')!.winner, match('c')!.wins.first.wins), (true, me, 2));
      round('d', 'c', null);
      expect(match('d'), isNull);
      round('e', 'c', ana, match: 5);
      round('f', 'e', ana);
      round('g', 'f', ana);
      expect((match('f')!.over, match('g')!.over, match('g')!.winner), (false, true, ana));
      round('h', 'h', null);
      round('i', 'j', null);
      round('j', 'i', null);
      expect((match('h'), match('j')), (null, null));
    });

    test('how well do you know me', () {
      const set = QuestionSet('Us', [Question('Who snores?', Question.us), Question('Best?', ['a', 'b', 'c'])]);
      expect(QuestionSet.read(set.text)!.text, set.text);
      final start = GameMessage(kind: GameKind.know, id: 'g1', word: hideWord(set.text)).text();
      String say(List<int> own, List<int> guess) => move(1, Answers(own, guess).play, kind: GameKind.know);
      // In either order, and nobody counts.
      for (final said in [
        [(me, say([0, 2], [0, 1])), (ana, say([0, 0], [0, 2]))],
        [(ana, say([0, 0], [0, 2])), (me, say([0, 2], [0, 1]))],
      ]) {
        final half = game([(me, start), said.first])!;
        expect((half.over, half.turnOf(said.first.$1), half.turnOf(said.last.$1)), (false, false, true));
        final g = game([(me, start), ...said])!;
        expect((g.know!.score(1), g.know!.score(0), g.know!.percent(0)), (1, 2, 100));
        expect(g.ending, (winner: ana, how: ''));
      }
      // Once is enough, and only what can be answered.
      final g = game([(me, start), (ana, say([1, 1], [1, 1])), (ana, say([0, 0], [0, 0])), (me, say([2, 0], [0, 0])), (me, say([0], [0])), (me, move(1, 'x', kind: GameKind.know))])!;
      expect([g.know!.said.keys.single, g.know!.said[0]!.own], [0, [1, 1]]);
      // In a group: the first to answer plays.
      final group = game([(me, start), (bo, say([1, 1], [1, 1])), (ana, say([0, 0], [0, 0]))], group: true)!;
      expect((group.other, group.turnOf(ana), group.turnOf(me), group.moves), (bo, false, true, 1));
      expect(game([(me, start), (me, move(1, 'resign', kind: GameKind.know))])!.ending?.winner, ana);
      expect(game([(me, GameMessage(kind: GameKind.know, id: 'g1', word: hideWord('Us')).text())]), isNull);
    });

    test('the sets of questions', () {
      for (final s in questionSets) {
        expect(s.questions.length, greaterThanOrEqualTo(30), reason: s.title);
        final asks = {for (final q in s.questions) q.line};
        expect(asks, hasLength(s.questions.length), reason: s.title);
      }
      final first = questionSets.first.some({});
      final second = questionSets.first.some({for (final q in first.questions) q.ask});
      expect({for (final q in [...first.questions, ...second.questions]) q.ask}, hasLength(20));
    });
  });
}
