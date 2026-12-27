import 'dart:io';

import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/games/fast.dart';
import 'package:client/games/football.dart';
import 'package:client/ui/football/painter.dart' show steer;
import 'package:flutter_test/flutter_test.dart';

void main() {
  Football alone({Fighter who = Fighter.dot, int seed = 1, int skill = 1}) => Football([(fighter: who, team: 0)], skill: skill, seed: seed);

  test('teams of four, whoever wants to be where', () {
    final f = Football([for (var i = 0; i < 5; i++) (fighter: Fighter.dot, team: 0)], skill: 1, seed: 1);
    expect(f.players, hasLength(8));
    for (final team in [0, 1]) {
      expect({for (final p in f.players) if (p.team == team) p.role}, {0, 1, 2, 3});
      // The keeper is nobody that one can choose.
      expect([for (final p in f.players) if (p.team == team && p.fighter == null && p.mate == null) p.role], [0]);
    }
    expect([for (final p in f.players.take(5)) p.team], [0, 0, 0, 1, 1]);
    f.step(List.filled(5, 0));
    expect(f.players.where((p) => p.led), hasLength(5));
  });

  test('the computer plays football: goals, but not too many, and neither side is better', () {
    final goals = [0, 0], all = <String>[];
    for (var seed = 1; seed <= 24; seed++) {
      final f = Football([(fighter: Fighter.dot, team: seed % 2)], skill: seed % 3, seed: seed * 7919);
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
    me.x = 500 * Football.one;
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
    // It could float away.
    o
      ..cool = 999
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

  /// Wound up by the first one, who lets go [beside] of the middle.
  Football duel({Fighter who = Fighter.brick, int beside = 0, List<int> teams = const [0], int seed = 1}) {
    final f = Football([for (final t in teams) (fighter: who, team: t)], skill: 1, seed: seed), me = f.players[0]..power = Football.full;
    f.ball.by = 0;
    me.x = 0;
    for (final o in f.players.skip(1)) {
      o
        ..x = -500 * Football.one
        ..ice = 999;
    }
    List<int> p(int mine) => [mine, for (final _ in teams.skip(1)) 0];
    for (var i = 0; i < Football.charged; i++) {
      f.step(p(32));
    }
    final d = f.duel!;
    expect(me.power, 0);
    while (d.age < 20 || (d.needle - d.sweet).abs() < beside || (d.needle - d.sweet).abs() > beside + 4) {
      f.step(p(32));
    }
    f.step(p(0));
    expect((d.needle - d.sweet).abs(), lessThan(beside + 9));
    while (d.shots.isEmpty) {
      f.step(p(0));
    }
    return f;
  }

  test('a super goal: the better the needle, the more balls and the less time', () {
    final counts = <int>[], times = <int>[];
    for (final beside in [0, 14, 34, 60, 88]) {
      final f = duel(beside: beside), d = f.duel!;
      counts.add(d.shots.length);
      times.add(d.shots.first.at - d.shots.first.from);
    }
    expect(counts, [6, 5, 4, 3, 2]);
    expect(times, [...times]..sort());
    // Held for ever it goes by itself.
    final f = alone()..duel = Duel(0, Fighter.dot, 100);
    for (var i = 0; i < 320; i++) {
      f.step([32]);
    }
    expect(f.duel!.shots, isNotEmpty);
  });

  test('tapped in time all are saved, not at all none, and hammering is no good', () {
    for (final who in Fighter.values) {
      var hammered = 0, all = 0;
      for (var seed = 1; seed <= 6; seed++) {
        for (final how in ['well', 'never', 'hammer']) {
          final f = duel(who: who, teams: [0, 1], seed: seed), d = f.duel!, time = f.time;
          while (f.duel != null) {
            final tap = switch (how) {
              'well' => d.shots.any((s) => s.flies && s.at - d.age == 3),
              'never' => false,
              _ => d.age.isEven,
            };
            f.step([0, tap ? 32 : 0]);
          }
          final inside = d.shots.where((s) => s.inside).length;
          expect(f.goals, [inside, 0]);
          expect(f.time, time);
          expect(d.shots, hasLength(who == Fighter.hoop && how != 'never' && inside < d.shots.length || who == Fighter.baton ? 7 : 6));
          if (how == 'well') {
            expect((inside, f.cheer, f.players[f.ball.by].role, f.players[f.ball.by].team), (0, 0, 0, 1), reason: who.title);
          } else if (how == 'never') {
            expect((inside, f.cheer > 0, f.scorer), (who == Fighter.baton ? 7 : 6, true, 0));
          } else {
            hammered += inside;
            all += d.shots.length;
          }
        }
      }
      expect(hammered / all, greaterThan(0.25), reason: who.title);
    }
  });

  test('the computer winds up and saves too, also when somebody leaves in between', () {
    final f = duel(teams: [0, 1]), g = f.copy(), d = f.duel!;
    while (f.duel != null) {
      f.step([Fast.gone, Fast.gone]);
      g.step([Fast.gone, Fast.gone]);
      expect(g.check, f.check);
    }
    expect(f.goals[0], d.shots.where((s) => s.inside).length);
    final wound = alone()..duel = Duel(0, Fighter.spike, 120);
    for (var i = 0; i < 900 && wound.duel != null; i++) {
      wound.step([Fast.gone]);
    }
    expect(wound.duel, null);
  });

  test('every gift does something', () {
    for (final g in Gift.values.where((g) => g.index < Gift.slime.index)) {
      final f = alone(), me = f.players[0];
      f.ball.by = -1;
      f.ball.x = 600 * Football.one;
      me.gift = g;
      f.at[0] = 0;
      f.step([128]);
      expect(me.gift, null);
      expect(f.traps.length + (me.quick > 0 ? 1 : 0) + (me.magnet > 0 ? 1 : 0), 1, reason: '$g');
    }
  });

  test('only the keepers in the box, and they fetch what lies there', () {
    final f = alone(seed: 3), me = f.players[0];
    for (var i = 0; i < 400; i++) {
      f.ball
        ..by = -1
        ..x = (Football.wide - 90) * Football.one
        ..y = 120 * Football.one
        ..vx = 0
        ..vy = 0
        ..age = 0;
      f.step([2]);
      for (final p in f.players) {
        final inside = p.x.abs() > (Football.wide - Football.boxLong) * Football.one && p.y.abs() < Football.boxHalf * Football.one;
        expect(inside, p.role == 0, reason: '${p.role} at ${p.x ~/ 256}, ${p.y ~/ 256}');
      }
      final k = f.players.firstWhere((p) => p.role == 0 && p.team == 1);
      if ((k.x - f.ball.x).abs() < 20 * Football.one) break;
    }
    expect(f.ball.by < 0 || f.players[f.ball.by].role == 0, true);
    expect(me.team, 0);
  });

  test('alone one is who has the ball, whoever that is, and the keeper too', () {
    final f = alone();
    for (final i in [for (var i = 0; i < 8; i++) if (f.players[i].team == 0) i]) {
      f.ball
        ..by = i
        ..age = 0;
      f.step([0]);
      expect(f.at, [i]);
    }
    // A pass: at once whom it is for.
    f.ball
      ..by = 0
      ..age = 0;
    f.step([0]);
    f.step([16]);
    expect(f.ball.by, 0);
    f.step([0]);
    expect((f.ball.by, f.at.single != 0), (-1, true));
    // Without the ball the same button takes another.
    f.ball
      ..by = f.players.indexWhere((p) => p.team == 1 && p.role == 3)
      ..age = 0;
    f.step([0]);
    f.step([0]);
    final was = f.at.single;
    f.step([16]);
    expect(f.at.single, isNot(was));
    // Nobody controls the keeper while they save.
    expect(f.players[f.at.single].role, isNot(0));
  });

  test('two in a team are who they are, and one of them has the keeper\'s ball', () {
    final f = Football([(fighter: Fighter.dot, team: 0), (fighter: Fighter.hoop, team: 0)], skill: 1, seed: 2);
    f.step([0, 0]);
    expect(f.at, [0, 1]);
    f.ball
      ..by = f.players.indexWhere((p) => p.team == 0 && p.role == 0)
      ..age = 0;
    f.step([0, 0]);
    expect(f.at, [0, f.ball.by]);
    f.step([Fast.gone, 0]);
    expect((f.at.first, f.self(0)), (-1, 0));
    // Back again.
    f.step([0, 0]);
    expect(f.at.first, 0);
  });

  test('each has a skill of its own, and it takes a while to come back', () {
    for (final who in Fighter.values) {
      final f = alone(who: who), me = f.players[0], o = f.players.firstWhere((p) => p.team == 1 && p.role == 3);
      for (final p in f.players.skip(1)) {
        p.x = -300 * Football.one;
      }
      me
        ..x = 0
        ..y = 0
        ..fx = 1
        ..fy = 0;
      o
        ..cool = 999
        ..x = 70 * Football.one
        ..y = 0;
      f.ball.by = f.players.indexOf(o);
      f.step([0]);
      expect(f.at, [0], reason: who.title);
      f.ball
        ..by = f.players.indexOf(o)
        ..age = 99;
      f.step([64]);
      expect(me.cool, me.knack == Knack.clever ? Football.rest * 2 ~/ 3 : Football.rest);
      var got = f.ball.by == 0;
      for (var i = 0; i < 14; i++) {
        f.step([i.isEven ? 64 : 0]);
        got = got || f.ball.by == 0;
      }
      final did = switch (who) {
        Fighter.dot || Fighter.toro || Fighter.brick || Fighter.plank || Fighter.graoully || Fighter.faience || Fighter.tripel || Fighter.bath || Fighter.klomp || Fighter.yaga || Fighter.kiwi || Fighter.shizi || Fighter.bagh => o.down > 0,
        Fighter.spike || Fighter.dokkaebi => me.x > 150 * Football.one,
        Fighter.whirl => got,
        Fighter.hoop || Fighter.melusine || Fighter.medusa || Fighter.pho => o.ring > 0,
        Fighter.twinkle || Fighter.roo || Fighter.shiraz || Fighter.cigo || Fighter.nata || Fighter.daruma => me.safe,
        Fighter.digger => f.traps.single.gift == Gift.cube,
        Fighter.kip || Fighter.pretzel || Fighter.pie || Fighter.pinata => o.slow > 0,
        Fighter.fiets || Fighter.moka || Fighter.tuktuk => me.quick > 0,
        Fighter.gruyere || Fighter.durian => o.slow > 0 && f.ball.by != f.players.indexOf(o),
        Fighter.baton || Fighter.zwerg || Fighter.freya || Fighter.nessie => got,
        Fighter.blob || Fighter.poutine => f.traps.single.gift == Gift.slime && o.slow > 0,
      };
      expect(did, true, reason: who.title);
    }
  });

  // Somebody of that kind, who has the ball or not, and one of the others.
  (Football, Player, Player) two(Fighter who, {bool ball = true, int far = 70, int seed = 1}) {
    final f = alone(who: who, seed: seed), me = f.players[0], o = f.players.firstWhere((p) => p.team == 1 && p.role == 3);
    for (final p in f.players.skip(1)) {
      p
        ..x = -500 * Football.one
        ..wait = 999;
    }
    me
      ..x = 0
      ..y = 0
      ..fx = 1
      ..fy = 0;
    o
      ..x = far * Football.one
      ..y = 0;
    f.ball
      ..by = ball ? 0 : f.players.indexOf(o)
      ..age = 99;
    return (f, me, o);
  }

  test('everybody is better at something', () {
    for (final who in Fighter.values) {
      expect(Knack.values.where((k) => k.who.contains(who)), hasLength(1), reason: who.title);
    }
    int power(Fighter who) {
      final (f, me, _) = two(who)..$1.step([0]);
      for (var i = 0; i < 300; i++) {
        f.step([0]);
      }
      return me.power;
    }

    expect(power(Fighter.tripel), greaterThan(power(Fighter.dot) * 5 ~/ 4));
    // It goes away from there, and comes back.
    final (f, me, _) = two(Fighter.whirl, far: -300);
    f.step([32 | 8]);
    f.step([8]);
    expect(f.ball.by, -1);
    final ways = <int>{};
    for (var i = 0; i < 110 && f.ball.by < 0; i++) {
      ways.add(f.ball.vy.sign);
      f.step([0]);
    }
    expect((ways.first, ways.last, me.knack), (-1, 1, Knack.curve));
    // Some of the tackles leave it the ball.
    int kept(Fighter who) {
      var n = 0;
      for (var seed = 1; seed <= 20; seed++) {
        final (f, me, o) = two(who, seed: seed * 7919);
        o
          ..x = 60 * Football.one
          ..vx = -1900
          ..fx = -1
          ..lunge = 15;
        for (var i = 0; i < 15; i++) {
          f.step([0]);
        }
        if (me.down == 0) n++;
      }
      return n;
    }

    expect(kept(Fighter.dot), 0);
    expect(kept(Fighter.blob), inInclusiveRange(4, 16));
    // No banana bothers it.
    for (final (who, slips) in const [(Fighter.dot, true), (Fighter.nessie, false)]) {
      final (f, me, _) = two(who);
      f.traps.add(Trap(Gift.banana, 0, 0, 0, 0, 100, 1));
      f.step([0]);
      expect(me.down > 0, slips);
    }
  });

  test('the golden crate: farther, longer, all of them, and again at once', () {
    final (f, me, _) = two(Fighter.dot);
    f.gold = (0, 0);
    f.step([0]);
    expect((f.gold, me.gold, me.cool), (null, Football.golden, 0));
    // Three at once, where it's only the nearest otherwise.
    for (final (who, gold, count) in const [(Fighter.yaga, 0, 1), (Fighter.yaga, 500, 3), (Fighter.medusa, 0, 1), (Fighter.medusa, 500, 3), (Fighter.kip, 0, 1), (Fighter.kip, 500, 3)]) {
      final (f, me, _) = two(who);
      final foes = [for (final p in f.players) if (p.team == 1 && p.role != 0) p];
      for (final (i, p) in foes.indexed) {
        p
          ..x = (90 + i * 20) * Football.one
          ..y = (i - 1) * 70 * Football.one;
      }
      me.gold = gold;
      f.step([64]);
      expect(foes.where((p) => p.down > 0 || p.ring > 0 || p.slow > 0), hasLength(count), reason: '$who $gold');
      if (gold > 0) expect(me.cool, lessThan(Football.rest ~/ 3));
    }
    final (g, blob, _) = two(Fighter.blob);
    blob.gold = 500;
    g.step([64]);
    expect(g.traps.single.size, 260);
  });

  test('a captain and two mates, each with something odd', () {
    final f = Football([(fighter: Fighter.dot, team: 1)], mates: const [[], [Mate.duck, Mate.duck]], skill: 1, seed: 1);
    for (final team in const [0, 1]) {
      final all = f.players.where((p) => p.team == team && p.role != 0);
      expect((all.where((p) => p.fighter != null).length, all.where((p) => p.mate != null).length), (1, 2));
    }
    expect(f.players.where((p) => p.team == 1 && p.mate == Mate.duck), hasLength(2));

    // A mate at the ball, the captain further on, and one who tackles.
    (Football, Player, Player, Player) with_(Mate mate, {Fighter foe = Fighter.dot}) {
      final f = Football([(fighter: Fighter.dot, team: 0)], mates: [[mate, mate], []], skill: 1, seed: 7919);
      for (final p in f.players) {
        p
          ..x = -500 * Football.one
          ..y = -300 * Football.one
          ..wait = 999;
      }
      final me = f.players.firstWhere((p) => p.mate == mate && p.team == 0), captain = f.players[0], o = f.captain(1);
      me
        ..x = 0
        ..y = 0;
      captain
        ..x = 100 * Football.one
        ..y = 200 * Football.one;
      f.ball
        ..by = f.players.indexOf(me)
        ..age = 99;
      f.at[0] = f.ball.by;
      return (f, me, captain, o);
    }

    // To the captain, and no super goal.
    var (g, me, captain, o) = with_(Mate.sock);
    g.step([64]);
    expect(g.ball.by, -1);
    for (var i = 0; i < 90 && g.ball.by < 0; i++) {
      g.step([0]);
    }
    expect(g.ball.by, g.players.indexOf(captain));
    (g, me, captain, o) = with_(Mate.sock);
    captain.power = Football.full;
    for (var i = 0; i < Football.charged + 5; i++) {
      g.step([32]);
    }
    expect((g.duel, me.charge), (null, Football.charged));
    // Over their heads, where others pass along the ground.
    for (final (mate, high) in const [(Mate.spring, true), (Mate.duck, false)]) {
      (g, me, captain, o) = with_(mate);
      g.step([64]);
      expect(g.ball.high > 0, high, reason: mate.title);
    }
    // Tackled: who falls, for how long, and where the ball goes.
    (int, int, int) tackled(Mate mate) {
      (g, me, captain, o) = with_(mate);
      o
        ..x = 60 * Football.one
        ..y = 0
        ..vx = -1900
        ..fx = -1
        ..lunge = 15;
      while (me.down == 0) {
        g.step([0]);
      }
      return (me.down, o.down, g.ball.vx.abs() + g.ball.vy.abs());
    }

    final sock = tackled(Mate.sock), cone = tackled(Mate.cone), cactus = tackled(Mate.cactus), duck = tackled(Mate.duck);
    expect((sock.$1 > cone.$1 * 3 ~/ 2, cone.$2, cactus.$2 > 0, duck.$3 > cone.$3), (true, 0, true, true));
    // It stays, and the other one makes room.
    (g, me, captain, o) = with_(Mate.cone);
    o
      ..x = 20 * Football.one
      ..y = 0;
    g.step([0]);
    expect((me.x, o.x > 20 * Football.one), (0, true));
  });

  test('the stick decides who gets the ball, also from the keeper', () {
    for (final from in const [0, 1]) {
      final (f, me, _) = two(Fighter.dot);
      final keeper = f.players.indexWhere((p) => p.team == 0 && p.role == 0), mates = [for (final (i, p) in f.players.indexed) if (p.team == 0 && p.role != 0 && (from == 0 || i != 0)) i];
      final by = from == 0 ? keeper : 0;
      if (from == 0) {
        me
          ..x = 100 * Football.one
          ..y = -200 * Football.one;
      }
      final places = from == 0 ? [(100, -250), (-300, 0), (100, 250)] : [(200, -200), (200, 200)];
      for (final (n, i) in mates.indexed) {
        f.players[i]
          ..x = places[n].$1 * Football.one
          ..y = places[n].$2 * Football.one;
      }
      f.players[by]
        ..x = (from == 0 ? -650 : 0) * Football.one
        ..y = 0
        // Where it ran before says nothing.
        ..fx = 0
        ..fy = 1;
      f.ball.by = by;
      f.at[0] = by;
      for (final (press, n) in from == 0 ? const [(2 | 4, 0), (2, 1), (2 | 8, 2)] : const [(2 | 4, 0), (4, 0), (8, 1)]) {
        f.players[by].before = press;
        expect(f.target(by), mates[n], reason: '$from $press');
      }
      f.players[by].before = 0;
      expect(f.target(by), isNotNull);
      // And that is who gets it.
      f.players[by].before = 2 | 8;
      f.step([2 | 8 | 16]);
      f.step([2 | 8]);
      expect((f.ball.by, f.at[0], f.ball.vy > 0), (-1, mates.last, true));
    }
  });

  test('the others let the keeper play it out, and who has just got the ball is left alone', () {
    final f = alone(), keeper = f.players.indexWhere((p) => p.team == 0 && p.role == 0);
    final foes = f.players.where((p) => p.team == 1 && p.role != 0);
    for (final (n, p) in foes.indexed) {
      p
        ..x = -480 * Football.one
        ..y = (n - 1) * 120 * Football.one;
    }
    f.ball
      ..by = keeper
      ..age = 0;
    for (var i = 0; i < 200; i++) {
      f.step([0]);
    }
    expect(f.ball.by, keeper);
    expect(foes.every((p) => p.x > -250 * Football.one), true);
    for (final (age, falls) in const [(0, false), (60, true)]) {
      final (f, me, o) = two(Fighter.dot);
      o
        ..x = 50 * Football.one
        ..vx = -1900
        ..fx = -1
        ..lunge = 3;
      f.ball.age = age;
      f.step([0]);
      expect(me.down > 0, falls, reason: '$age');
    }
  });

  test('a pass is harder the longer it was held, and a lob goes over their heads', () {
    (int, int, int) pass(int press, int held) {
      final (f, _, o) = two(Fighter.dot, far: 100);
      final to = f.players.indexWhere((p) => p.team == 0 && p.mate != null);
      f.players[to]
        ..x = 300 * Football.one
        ..y = 0;
      o.ice = 999;
      f.step([2]);
      for (var i = 0; i < held; i++) {
        f.step([2 | press]);
      }
      f.step([2]);
      final speed = f.ball.vx;
      expect((f.ball.by, f.ball.to), (-1, to));
      for (var i = 0; i < 120 && f.ball.by < 0; i++) {
        f.step([0]);
      }
      return (speed, f.ball.high, f.ball.by == to ? 1 : 0);
    }

    final tap = pass(16, 2), held = pass(16, 20);
    expect(held.$1, greaterThan(tap.$1 + 400));
    // The one in between doesn't get it.
    expect(pass(Football.lob, 1).$3, 1);
    // Held for ever it goes by itself.
    final (f, _, _) = two(Fighter.dot);
    for (var i = 0; i <= Football.pushed; i++) {
      f.step([16]);
    }
    expect(f.ball.by, -1);
  });

  test('a sprint is faster, until it is out of breath', () {
    int run(int press, int frames) {
      final (f, me, _) = two(Fighter.dot, far: -300);
      me.x = -800 * Football.one;
      for (var i = 0; i < frames; i++) {
        f.step([2 | press]);
      }
      return me.x ~/ Football.one + 800;
    }

    expect(run(Football.sprint, 90), greaterThan(run(0, 90) * 5 ~/ 4));
    final (f, me, _) = two(Fighter.dot, far: -300);
    var least = 0;
    for (var i = 0; i < Football.lungs + 10; i++) {
      f.step([(i ~/ 40).isEven ? 2 | Football.sprint : 1 | Football.sprint]);
      least = me.breath < least ? me.breath : least;
    }
    expect(least, lessThan(0));
    for (var i = 0; i < Football.lungs * 3; i++) {
      f.step([0]);
    }
    expect(me.breath, Football.lungs);
  });

  test('the stick knows more than eight ways, and both teams see it the same way round', () {
    expect(Football.stick(Football.angle), (256, 0));
    expect(Football.stick(9 * Football.angle), (0, 256));
    expect(Football.stick(17 * Football.angle), (-256, 0));
    expect(Football.stick(25 * Football.angle), (0, -256));
    expect(Football.stick(2 | 8), (181, 181));
    expect(Football.stick(0), (0, 0));
    // Up on the screen is towards the goal of the others.
    for (final team in const [0, 1]) {
      final all = steer(4 | 25 * Football.angle | Football.sprint, team);
      expect((Football.stick(all).$1, all & Football.sprint), (256 * Football.way(team), Football.sprint));
      expect(Football.stick(all & 15).$1, 256 * Football.way(team));
    }
  });

  test('from the same presses the same, also from a copy, and quick', () {
    final a = Football([for (var i = 0; i < 6; i++) (fighter: Fighter.values[i], team: i % 2)], skill: 2, seed: 8);
    Football? b;
    final clock = Stopwatch()..start();
    for (var t = 0; t < 6000; t++) {
      final p = [for (var i = 0; i < 6; i++) t > 3000 && i == 2 ? Fast.gone : (t * (i + 7) ~/ 23) * 37 % 33792];
      if (t == 900) b = a.copy();
      a.step(p);
      b?.step(p);
      if (t % 500 == 0 && b != null) expect(b.check, a.check);
    }
    expect(b!.check, a.check);
    expect(clock.elapsedMilliseconds, lessThan(3000));
  });
}
