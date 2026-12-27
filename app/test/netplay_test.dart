import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:client/games/brawl.dart';
import 'package:client/games/football.dart';
import 'package:client/games/netplay.dart';
import 'package:client/games/party.dart';
import 'package:client/games/room.dart';
import 'package:client/xmpp/map_server.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  BrawlTogether fight(int seats) => BrawlTogether(Fighter.values.take(seats).toList(), [Fighter.blob], skill: 2, seed: 77);

  /// Plays with a server in between that is [way] frames away, sometimes more.
  ({List<Netplay<BrawlTogether>> sides, int jumps}) play({required int seats, required int way, required int shaky, int frames = 1500}) {
    final chance = Random(5), sides = [for (var i = 0; i < seats; i++) Netplay(fight(seats), me: i, seats: seats)];
    for (final s in sides) {
      s.way(Duration(microseconds: way * 2 * 16667));
    }
    final ticks = <List<int>>[], now = List.filled(seats, 0), next = [for (var i = 0; i < seats; i++) <({int frame, int press})>[]];
    final up = <({int at, int seat, int frame, int press})>[], down = [for (var i = 0; i < seats; i++) <({int at, int from, int to})>[]];
    final held = List.filled(seats, 0), sent = List.filled(seats, 0);
    var jumps = 0;
    for (var t = 0; t < frames; t++) {
      for (final m in up.where((m) => m.at <= t).toList()) {
        next[m.seat].add((frame: m.frame, press: m.press));
        up.remove(m);
      }
      for (var s = 0; s < seats; s++) {
        if (next[s].isNotEmpty && next[s].first.frame <= ticks.length) now[s] = next[s].removeAt(0).press;
      }
      ticks.add([...now]);
      for (final (s, side) in sides.indexed) {
        if (t.isEven) {
          down[s].add((at: max(down[s].lastOrNull?.at ?? 0, t + way + chance.nextInt(shaky + 1)), from: sent[s], to: ticks.length));
          sent[s] = ticks.length;
        }
        while (down[s].isNotEmpty && down[s].first.at <= t) {
          final d = down[s].removeAt(0), x = side.shown.fight.bodies[s].x;
          side.told(d.from, ticks.sublist(d.from, d.to));
          // How far one is moved by surprise.
          if ((side.shown.fight.bodies[s].x - x).abs() > 12 * Brawl.one) jumps++;
        }
        if (chance.nextInt(9) == 0) held[s] = chance.nextInt(128);
        if (side.tick(held[s]) case final m?) up.add((at: t + way + chance.nextInt(shaky + 1), seat: s, frame: m.frame, press: m.press));
      }
      up.sort((a, b) => a.at.compareTo(b.at));
    }
    // Then all the rest.
    final truth = fight(seats);
    ticks.forEach(truth.step);
    for (final (s, side) in sides.indexed) {
      side.told(side.known, ticks.sublist(side.known));
      expect(side.ended.check, truth.check, reason: 'side $s');
    }
    return (sides: sides, jumps: jumps);
  }

  test('all see the same fight, also when the way is long and shaky', () {
    for (final (seats, way, shaky) in [(2, 1, 0), (2, 3, 2), (4, 5, 4), (8, 8, 9)]) {
      play(seats: seats, way: way, shaky: shaky);
    }
  });

  test('the computer stands in for who presses nothing, and gives it back at once', () {
    const two = [Fighter.dot, Fighter.whirl];
    for (final make in <Fast Function()>[
      () => BrawlTogether(two, const [], skill: 1, seed: 4),
      () => Football([for (final (i, f) in two.indexed) (fighter: f, team: i)], skill: 1, seed: 4, together: true),
      () => Football([for (final f in two) (fighter: f, team: 0)], skill: 1, seed: 4, together: true),
      () => Party(two, rounds: 6, skill: 1, seed: 4, together: true),
    ]) {
      final g = make(), what = '${g.runtimeType}';
      // The first one is always busy.
      var t = 0;
      List<int> press(int other) => [t++ % 40 < 20 ? 1 : 2, other];
      while (!g.away(1)) {
        g.step(press(0));
        expect(t, lessThan(4000), reason: what);
      }
      expect((t >= Standins.patience, g.away(0)), (true, false), reason: what);
      (int, int) where() => switch (g) { BrawlTogether() => (g.fight.bodies[1].x, g.fight.bodies[1].y), Football() => (g.players[1].x, g.players[1].y), Party() => (g.guys[1].x, g.guys[1].y), _ => (0, 0) };
      final been = <(int, int)>{};
      for (var i = 0; i < 300; i++) {
        g.step(press(0));
        been.add(where());
      }
      expect(been.length, greaterThan(20), reason: what);
      if (g is Football) {
        expect((g.at[1], g.self(1)), (-1, 1));
        g.duel = null;
        g.cheer = 0;
      }
      g.step(press(2));
      expect(g.away(1), false, reason: what);
      // Alone in a team, that is whoever is near the ball.
      if (g is Football) expect(g.at[1] >= 0 && g.players[g.at[1]].team == g.players[1].team, true);
      // The connection is gone, and back.
      final c = g.copy();
      for (final one in [g, c]) {
        one.step([1, Fast.gone]);
        expect(one.away(1), true, reason: what);
        one.step([1, 0]);
        expect(one.away(1), false, reason: what);
      }
      expect(c.check, g.check, reason: what);
    }
  });

  test('bots do the same on all devices, however late the others are heard', () {
    const three = [Fighter.dot, Fighter.whirl, Fighter.kip];
    final games = <(int, Fast Function())>[
      for (final seed in [3, 40]) ...[
        (3, () => BrawlTogether(three, [Fighter.blob], skill: 2, seed: seed)),
        (3, () => Party(three, bots: [Fighter.blob, Fighter.kiwi], rounds: 6, skill: 2, seed: seed, together: true)),
        (3, () => Football([for (final (i, f) in three.indexed) (fighter: f, team: i % 2)], bots: [(fighter: Fighter.brick, team: 0), (fighter: Fighter.nata, team: 1)], skill: 2, seed: seed, together: true)),
        // Alone in a team with two bots, whom it can't become.
        (1, () => Football([(fighter: Fighter.dot, team: 0)], bots: [(fighter: Fighter.brick, team: 0), (fighter: Fighter.nata, team: 0)], skill: 1, seed: seed, together: true)),
      ],
    ];
    for (final (seats, make) in games) {
      final chance = Random(seats), truth = make(), sides = [for (var i = 0; i < seats; i++) Netplay<Fast>(make(), me: i, seats: seats)], told = List.filled(seats, 0), ticks = <List<int>>[];
      final now = List.filled(seats, 0);
      for (final s in sides) {
        s.way(const Duration(milliseconds: 150));
      }
      for (var t = 0; t < 2400; t++) {
        final who = chance.nextInt(seats);
        if (chance.nextInt(8) == 0) now[who] = chance.nextInt(256);
        // The last one does nothing for a while, and then the connection is gone.
        if (t > 300 && t < 1500) now[seats - 1] = 0;
        if (t == 1500) now[seats - 1] = Fast.gone;
        if (t > 1500 && t < 1800) now[seats - 1] = Fast.gone;
        if (t == 1800) now[seats - 1] = 0;
        ticks.add([...now]);
        for (final (s, side) in sides.indexed) {
          side.tick(now[s]);
          // In lumps, at another time for each.
          if (chance.nextInt(7) > 0) continue;
          side.told(told[s], ticks.sublist(told[s]));
          told[s] = ticks.length;
        }
      }
      for (final now in ticks) {
        if (!truth.over) truth.step(now);
        if (truth is Football) expect([for (final (i, p) in truth.players.indexed) if (p.bot) truth.at.contains(i)], everyElement(false));
      }
      for (final (s, side) in sides.indexed) {
        side.told(told[s], ticks.sublist(told[s]));
        expect(side.ended.check, truth.check, reason: '${truth.runtimeType}, side $s');
      }
    }
  });

  test('one is seldom moved by surprise', () {
    // 60 ms there and back, as on a phone at home.
    expect(play(seats: 2, way: 2, shaky: 1).jumps, lessThan(40));
  });

  test('a press counts at once here, and nothing bangs twice', () {
    final n = Netplay(BrawlTogether([Fighter.dot, Fighter.dot], [], skill: 0, seed: 3), me: 0, seats: 2);
    for (var i = 0; i < 5; i++) {
      expect(n.tick(0), null);
    }
    final at = n.frame;
    expect(n.tick(Press.jump), (frame: at, press: Press.jump));
    expect(n.shown.fight.bodies[0].vy, lessThan(0));
    expect(n.tick(Press.jump), null);
    // Not further ahead than a press needs.
    for (var i = 0; i < 40; i++) {
      n.tick(Press.jump);
    }
    expect(n.frame, n.lead + 4);
    n.told(0, [for (var i = 0; i < 10; i++) [i < at ? 0 : Press.jump, i > 6 ? Press.right : 0]]);
    expect(n.known, 10);
    expect(n.shown.fight.bodies[1].vx, greaterThan(0));
    // The computer stands in for who left, until they are back.
    n.told(10, [[Press.jump, Fast.gone]]);
    expect((n.over, n.ended.away(1), n.ended.away(0)), (false, true, false));
    n.told(11, [[0, 0]]);
    expect(n.ended.away(1), false);
  });

  // With the real server: see .scratch, or any board-server on that port.
  final server = Platform.environment['PLAY_SERVER'];
  test('with a real server', skip: server == null, () async {
    final password = jsonDecode(await (await (await HttpClient().getUrl(Uri.parse(Platform.environment['PLAY_PASSWORD']!))).close()).transform(utf8.decoder).join()) as Map<String, Object?>;
    final at = MapServer('$server/v1/tiles/{z}/{x}/{y}', 'Basic ${base64Encode(utf8.encode('${password['username']}:${password['password']}'))}');
    final name = Room.newName(), rooms = <Room>[], games = <int, Netplay<BrawlTogether>>{};
    for (var i = 0; i < 3; i++) {
      final room = Room(at, name, {'who': 'p$i', 'as': 'dot'});
      room.onStart = (how, seed, seats) => room.join(games[i] = Netplay(BrawlTogether(List.filled(seats, Fighter.dot), [Fighter.blob], skill: 1, seed: seed), me: room.me, seats: seats, ready: 30));
      rooms.add(room);
      while (!room.here) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(room.out, null);
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect([for (final g in rooms[2].guests) g['who']], ['p0', 'p1', 'p2']);
    expect(rooms[2].me, 2);
    rooms[0].begin({'x': 1});
    final chance = Random(3), held = [0, 0, 0], clock = Stopwatch()..start();
    var done = 0;
    while (clock.elapsedMilliseconds < 4000) {
      await Future<void>.delayed(const Duration(milliseconds: 4));
      for (; done < clock.elapsedMicroseconds * 60 ~/ 1000000; done++) {
        for (final (i, room) in rooms.indexed) {
          if (chance.nextInt(9) == 0) held[i] = chance.nextInt(128);
          if (games[i]?.tick(held[i]) case final m?) room.press(m.frame, m.press);
        }
      }
    }
    final least = games.values.map((g) => g.known).reduce(min);
    // ignore: avoid_print
    print('rror: known ${[for (final g in games.values) (g.known, g.frame, g.lead)]}');
    expect(least, greaterThan(180));
    rooms[1].dispose();
    rooms[2].stop();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect([for (final g in rooms[0].guests) g['who']], ['p0', 'p2']);
    final last = games.values.map((g) => g.known).reduce(max);
    expect([games[0]!.known, games[2]!.known], [last, last]);
    expect(games[0]!.ended.check, games[2]!.ended.check);
    rooms[0].dispose();
    rooms[2].dispose();
  });
}
