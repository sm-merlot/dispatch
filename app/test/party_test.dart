import 'dart:io';

import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/games/fast.dart';
import 'package:client/games/party.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// All six games, played by the computer.
  Party played(int people, int seed, {int skill = 1, void Function(Party)? each}) {
    final p = Party(Fighter.values.take(people).toList(), rounds: 6, skill: skill, seed: seed);
    var was = Phase.intro;
    for (var i = 0; !p.over && i < 60 * 400; i++) {
      p.step(List.filled(people, Fast.gone));
      if (p.phase == Phase.result && was == Phase.play) each?.call(p);
      was = p.phase;
    }
    expect(p.over, true, reason: '${p.game} never ends');
    return p;
  }

  test('each game ends, nobody wins them all by their place, and they are not over at once', () {
    final won = List.filled(4, 0), took = <Mini, List<int>>{};
    for (var seed = 1; seed <= 40; seed++) {
      var time = 0;
      final p = Party(Fighter.values.take(4).toList(), rounds: 6, skill: seed % 3, seed: seed);
      while (!p.over) {
        final playing = p.phase == Phase.play;
        if (playing) time = p.time;
        p.step(List.filled(4, Fast.gone));
        if (playing && p.phase == Phase.result) {
          (took[p.game] ??= []).add(time ~/ 60);
          for (final (i, g) in p.guys.indexed) {
            won[i] += g.won;
          }
        }
      }
    }
    // ignore: avoid_print
    if (Platform.environment['SHOTS'] != null) print('rror: $won $took');
    final all = won.reduce((a, b) => a + b);
    for (final w in won) {
      expect(w / all, inInclusiveRange(0.17, 0.33));
    }
    for (final t in took.values) {
      final mean = t.reduce((a, b) => a + b) / t.length;
      // The ice melts quickest: around eight.
      expect(mean, inInclusiveRange(7, 45));
    }
  });

  test('eight at a time, each a different game, and points for each who did worse', () {
    final seen = <Mini>{};
    final p = played(8, 5, each: (p) {
      seen.add(p.game);
      expect(p.guys, hasLength(8));
      expect(p.guys.map((g) => g.won).reduce((a, b) => a > b ? a : b), lessThan(8));
    });
    expect(seen, Mini.values.toSet());
    expect(p.winners, isNotEmpty);
  });

  test('better computers do better', () {
    // The one who doesn't move, against the computer.
    var points = 0, others = 0;
    for (var seed = 1; seed <= 12; seed++) {
      final p = Party([Fighter.dot], rounds: 6, skill: 2, seed: seed);
      while (!p.over) {
        p.step([0]);
      }
      points += p.guys[0].points;
      others += p.guys.skip(1).fold(0, (a, g) => a + g.points);
    }
    expect(points, lessThan(others / 3 * 0.75));
  });

  Party at(Mini game) {
    for (var seed = 1; ; seed++) {
      final p = Party([Fighter.dot, Fighter.blob, Fighter.hoop, Fighter.brick], rounds: 1, skill: 1, seed: seed);
      if (p.game != game) continue;
      while (p.phase == Phase.intro) {
        p.step([0, 0, 0, 0]);
      }
      return p;
    }
  }

  test('the bomb goes to whom one touches', () {
    final p = at(Mini.potato), a = p.guys[p.holder], to = (p.holder + 1) % 4, b = p.guys[to];
    for (var i = 0; i < 40; i++) {
      p.step([0, 0, 0, 0]);
    }
    a
      ..x = b.x - 40 * Party.one
      ..y = b.y;
    p.step([0, 0, 0, 0]);
    expect(p.holder, to);
    while (b.out == 0) {
      p.step([0, 0, 0, 0]);
    }
    expect(p.holder, isNot(to));
  });

  test('a dash gets over a hole, a walk does not', () {
    for (final dash in [true, false]) {
      final p = at(Mini.ice), g = p.guys[0]
        ..x = 480 * Party.one
        ..y = 350 * Party.one;
      p.floor[3 * Party.across + 5] = Party.hole;
      for (var i = 0; i < 14; i++) {
        p.step([dash && i == 0 ? 34 : 2, 0, 0, 0]);
      }
      expect(g.out > 0, !dash);
    }
  });

  test('each dashes in its own way', () {
    /// How it goes when [who] dashes at somebody [far] ahead, who is [hit].
    Guy dash(Fighter who, {Fighter hit = Fighter.dot, int far = 100, int then = 0}) {
      for (var seed = 1; ; seed++) {
        final p = Party([who, hit, Fighter.blob, Fighter.blob], rounds: 1, skill: 1, seed: seed);
        if (p.game != Mini.paint) continue;
        while (p.phase == Phase.intro) {
          p.step([0, 0, 0, 0]);
        }
        for (final (i, g) in p.guys.indexed) {
          g
            ..x = (i == 0 ? 300 : i == 1 ? 300 + far : 60) * Party.one
            ..y = (i < 2 ? 300 : 100 + i * 100) * Party.one;
        }
        for (var i = 0; i < 24; i++) {
          p.step([i == 0 ? 34 : i > 4 ? then : 0, 0, 0, 0]);
        }
        return p.guys[then == 0 ? 1 : 0];
      }
    }

    final usual = dash(Fighter.spike).x;
    expect(usual, greaterThan(410 * Party.one));
    expect(dash(Fighter.whirl).x, greaterThan(usual));
    expect(dash(Fighter.spike, hit: Fighter.brick).x, lessThan(usual));
    expect(dash(Fighter.spike, far: 155).dizzy, 0);
    expect(dash(Fighter.plank, far: 155).dizzy, greaterThan(0));
    expect(dash(Fighter.kip).dizzy, greaterThan(dash(Fighter.spike).dizzy));
    expect(dash(Fighter.gruyere).rest, greaterThan(100));
    expect(dash(Fighter.shiraz).tipsy, greaterThan(100));
    expect(dash(Fighter.digger, far: 400, then: 16).vx, 0);
    // On the hook to the other side, and a plate hits and flies harder.
    expect(dash(Fighter.zwerg).x, lessThan(300 * Party.one));
    expect(dash(Fighter.faience).x, greaterThan(usual));
    expect(dash(Fighter.spike, hit: Fighter.faience).x, greaterThan(usual));
    expect(dash(Fighter.graoully, far: 155).dizzy, greaterThan(0));
    // A long way, and there and back.
    expect(dash(Fighter.cigo, far: 400, then: 1).x, greaterThan(dash(Fighter.hoop, far: 400, then: 1).x));
    expect(dash(Fighter.pretzel, far: 400, then: 1).x, lessThan(dash(Fighter.hoop, far: 400, then: 1).x));
    expect(dash(Fighter.baton, far: 400, then: 1).x, greaterThan(dash(Fighter.hoop, far: 400, then: 1).x));
    expect(dash(Fighter.twinkle, far: 400, then: 8).y, greaterThan(dash(Fighter.hoop, far: 400, then: 8).y));
  });

  test('seen at red: back', () {
    final p = at(Mini.light), g = p.guys[0]..x = 700 * Party.one;
    p
      ..red = true
      ..turn = 100;
    for (var i = 0; i < 30; i++) {
      p.step([2, 0, 0, 0]);
    }
    expect(g.x, lessThan(560 * Party.one));
    expect(p.guys[1].x, Party.start * Party.one);
  });

  test('from the same presses the same, also from a copy, and quick', () {
    final a = Party(Fighter.values.take(8).toList(), rounds: 6, skill: 2, seed: 4), clock = Stopwatch()..start();
    Party? b;
    for (var t = 0; t < 9000 && !a.over; t++) {
      final p = [for (var i = 0; i < 8; i++) t > 3000 && i > 3 ? Fast.gone : (t * (i + 7) ~/ 23) * 37 % 64];
      if (t % 1500 == 700) b = a.copy();
      a.step(p);
      b?.step(p);
      if (t % 100 == 0 && b != null) expect(b.check, a.check);
    }
    expect(clock.elapsedMilliseconds, lessThan(4000));
  });
}
