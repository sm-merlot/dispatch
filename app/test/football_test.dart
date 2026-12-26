import 'dart:io';

import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/games/fast.dart';
import 'package:client/games/football.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Football alone({Fighter who = Fighter.dot, int seed = 1, int skill = 1}) => Football([(fighter: who, team: 0)], skill: skill, seed: seed);

  test('teams of four, whoever wants to be where', () {
    final f = Football([for (var i = 0; i < 5; i++) (fighter: Fighter.dot, team: 0)], skill: 1, seed: 1);
    expect(f.players, hasLength(8));
    for (final team in [0, 1]) {
      expect({for (final p in f.players) if (p.team == team) p.role}, {0, 1, 2, 3});
    }
    expect([for (final p in f.players.take(5)) p.team], [0, 0, 0, 1, 1]);
    expect(f.players.where((p) => p.person), hasLength(5));
  });

  test('the computer plays football: goals, but not too many, and neither side is better', () {
    final goals = [0, 0], all = <String>[];
    for (var seed = 1; seed <= 24; seed++) {
      final f = Football([(fighter: Fighter.dot, team: 0)], skill: seed % 3, seed: seed);
      while (!f.over && f.time < Football.lasts * 2) {
        // Nobody holds the phone.
        f.step([Fast.gone]);
      }
      expect(f.over, true);
      goals[0] += f.goals[0];
      goals[1] += f.goals[1];
      all.add('${f.goals[0]}:${f.goals[1]}');
    }
    // ignore: avoid_print
    if (Platform.environment['SHOTS'] != null) print('rror: $all');
    expect((goals[0] + goals[1]) / 24, inInclusiveRange(1.5, 9));
    expect(goals[0] / (goals[0] + goals[1]), inInclusiveRange(0.3, 0.7));
  });

  test('a shot at an empty goal, the cheering, and the others begin', () {
    final f = alone(), me = f.players[0];
    for (final p in f.players.skip(1)) {
      p
        ..x = -500 * Football.one
        ..ice = 9999;
    }
    f.ball.by = 0;
    me.x = 300 * Football.one;
    for (var i = 0; i < 30; i++) {
      f.step([32]);
    }
    expect((f.ball.by, me.charge), (0, 30));
    for (var i = 0; f.cheer == 0 && i < 120; i++) {
      f.step([0]);
    }
    expect(f.goals, [1, 0]);
    expect(f.scorer, 0);
    final time = f.time;
    for (var i = 0; i < 151; i++) {
      f.step([0]);
    }
    expect(f.time, lessThan(time + 3));
    expect(f.players[f.ball.by].team, 1);
  });

  test('a tackle fells them and frees the ball', () {
    final f = alone(), me = f.players[0], i = f.players.indexWhere((p) => p.team == 1 && p.role == 3), o = f.players[i];
    me
      ..x = 0
      ..y = 0
      ..fx = 1;
    o
      ..x = 80 * Football.one
      ..y = 0;
    f.ball.by = i;
    f.step([32]);
    for (var n = 0; n < 6; n++) {
      f.step([0]);
    }
    expect(o.down, greaterThan(0));
    expect(f.ball.by, isNot(i));
  });

  test('each has a super shot, and every gift does something', () {
    for (final who in Fighter.values) {
      final f = alone(who: who), me = f.players[0]..power = Football.full;
      f.ball.by = 0;
      f.step([64]);
      expect((f.ball.magic, f.ball.by, me.power), (who, -1, 0));
      for (var i = 0; i < 200; i++) {
        f.step([0]);
      }
    }
    for (final g in Gift.values) {
      final f = alone(), me = f.players[0];
      f.ball.by = -1;
      f.ball.x = 600 * Football.one;
      me.gift = g;
      f.step([64]);
      expect(me.gift, null);
      expect(f.traps.length + (me.quick > 0 ? 1 : 0) + (me.magnet > 0 ? 1 : 0), 1, reason: '$g');
    }
  });

  test('from the same presses the same, also from a copy, and quick', () {
    final a = Football([for (var i = 0; i < 6; i++) (fighter: Fighter.values[i], team: i % 2)], skill: 2, seed: 8);
    Football? b;
    final clock = Stopwatch()..start();
    for (var t = 0; t < 6000; t++) {
      final p = [for (var i = 0; i < 6; i++) t > 3000 && i == 2 ? Fast.gone : (t * (i + 7) ~/ 23) * 37 % 128];
      if (t == 900) b = a.copy();
      a.step(p);
      b?.step(p);
      if (t % 500 == 0 && b != null) expect(b.check, a.check);
    }
    expect(b!.check, a.check);
    expect(clock.elapsedMilliseconds, lessThan(3000));
  });
}
