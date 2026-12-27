import 'dart:io';

import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/games/fast.dart';
import 'package:client/games/kitchen.dart';
import 'package:flutter_test/flutter_test.dart';

/// Cooks by itself what is asked for first, a step after the other.
class Robot {
  Robot(this.seat);
  final int seat;
  int _still = 0;

  /// The way to a tile beside one of [goals], and then what to press there.
  int go(Kitchen k, bool Function(int at) goal, int press) {
    final c = k.cooks[seat], here = (c.y ~/ (64 * 256)) * Kitchen.wide + c.x ~/ (64 * 256);
    bool floor(int at) {
      final x = at % Kitchen.wide, y = at ~/ Kitchen.wide, kind = k.kindAt(x, y);
      return const {'|', '-'}.contains(kind) ? !k.shut(kind) : Kitchen.isFloor(kind) && kind != 'w' && !k.erupts(x, y) && !k.smokes(x, y);
    }
    if (c.fx * c.fy == 0 && k.facing(c) != null && goal(k.facing(c)!)) {
      _still++;
      return press == 64 ? 64 : _still.isEven ? press : 0;
    }
    final from = {here: here}, open = [here];
    while (open.isNotEmpty) {
      final at = open.removeAt(0);
      for (final (d, p) in const [(-1, 1), (1, 2), (-Kitchen.wide, 4), (Kitchen.wide, 8)]) {
        final to = at + d;
        if (goal(to)) {
          if (at == here) return p;
          var step = at;
          while (from[step] != here) {
            step = from[step]!;
          }
          final mx = (step % Kitchen.wide * 2 + 1) * 32 * 256 - c.x, my = (step ~/ Kitchen.wide * 2 + 1) * 32 * 256 - c.y;
          return mx.abs() > my.abs() ? (mx < 0 ? 1 : 2) : (my < 0 ? 4 : 8);
        }
        if (from.containsKey(to) || !floor(to)) continue;
        from[to] = at;
        open.add(to);
      }
    }
    return 0;
  }

  int press(Kitchen k) {
    final c = k.cooks[seat];
    String kind(int at) => k.kindAt(at % Kitchen.wide, at ~/ Kitchen.wide);
    bool Function(int) isA(String s) => (at) => kind(at) == s;
    final raw = Thing.rawFood(c.holds), cut = Thing.choppedFood(c.holds), dish = Thing.dish(c.holds);
    final order = k.orders[seat % k.orders.length].dish;
    if (dish != null) return k.orders.any((o) => o.dish == dish) ? go(k, isA('H'), 32) : go(k, isA('B'), 32);
    bool wanted(Food f) => order.soup == null ? f == Food.lettuce || f == Food.tomato : f == order.soup;
    final pot = k.pots.entries.where((p) => !p.value.full && (p.value.food == null || p.value.food == cut)).map((p) => p.key).toSet();
    if (raw != null) return go(k, (at) => kind(at) == 'C' && !k.things.containsKey(at), 32);
    if (cut != null) {
      if (order.soup == cut && pot.isNotEmpty) return go(k, pot.contains, 32);
      final plate = k.things.entries.where((t) => Thing.isPlate(t.value) && Thing.add(t.value, cut) != 0).map((t) => t.key).toSet();
      return plate.isNotEmpty ? go(k, plate.contains, 32) : go(k, isA('B'), 32);
    }
    final done = k.pots.entries.where((p) => p.value.done).map((p) => p.key).toSet();
    if (c.holds == Thing.plate) return done.isNotEmpty ? go(k, done.contains, 32) : go(k, (at) => kind(at) == '#' && !k.things.containsKey(at), 32);
    if (Thing.isPlate(c.holds)) return go(k, (at) => kind(at) == '#' && !k.things.containsKey(at), 32);
    // Empty hands.
    final ready = k.things.entries.where((t) => Thing.dish(t.value) != null).map((t) => t.key).toSet();
    if (ready.isNotEmpty) return go(k, ready.contains, 32);
    final burnt = k.pots.entries.where((p) => p.value.burnt).map((p) => p.key).toSet();
    if (burnt.isNotEmpty) return go(k, burnt.contains, 32);
    if (done.isNotEmpty) return go(k, isA('D'), 32);
    final onBoard = k.things.entries.where((t) => kind(t.key) == 'C').toList();
    for (final t in onBoard) {
      if (Thing.rawFood(t.value) != null) return go(k, (at) => at == t.key, 64);
    }
    if (order == Dish.salad) {
      final begun = k.things.values.where((t) => Thing.isPlate(t)).firstOrNull;
      if (begun == null) return go(k, isA('D'), 32);
      final next = begun == Thing.lettuceOnly ? Food.tomato : Food.lettuce;
      for (final t in onBoard) {
        if (Thing.choppedFood(t.value) == next) return go(k, (at) => at == t.key, 32);
      }
      if (onBoard.length > 1) return go(k, (at) => at == onBoard.first.key, 32);
      return go(k, isA(next == Food.tomato ? 't' : 'l'), 32);
    }
    for (final t in onBoard) {
      if (wanted(Thing.choppedFood(t.value)!) || onBoard.length > 1) return go(k, (at) => at == t.key, 32);
    }
    // All in pots already: wait.
    if (k.pots.values.any((p) => p.full && p.food == order.soup)) return 0;
    return go(k, isA(switch (order.soup!) { Food.tomato => 't', Food.onion => 'o', _ => 'm' }), 32);
  }
}

void main() {
  test('plates take what goes together', () {
    expect(Thing.add(Thing.add(Thing.plate, Food.lettuce), Food.tomato), Thing.served(Dish.salad));
    expect(Thing.add(Thing.add(Thing.plate, Food.tomato), Food.lettuce), Thing.served(Dish.salad));
    expect(Thing.add(Thing.plate, Food.onion), Thing.none);
    expect(Thing.dish(Thing.served(Dish.onionSoup)), Dish.onionSoup);
    expect((Thing.dish(Thing.lettuceOnly), Thing.dish(Thing.plate)), (null, null));
  });

  test('one can cook alone in every kitchen', () {
    final all = <String>[];
    for (var level = 0; level < Kitchen.levels; level++) {
      for (final seed in [1, 2, 3]) {
        final k = Kitchen(level, [Fighter.dot], seed: seed), r = Robot(0);
        while (!k.over) {
          k.step([r.press(k)]);
        }
        all.add('$level: ${k.served} served, ${k.missed} missed, ${k.points} ${'*' * k.stars}');
      }
    }
    // ignore: avoid_print
    if (Platform.environment['SHOTS'] != null) print('rror: $all');
    for (final (i, line) in all.indexed) {
      expect(int.parse(line.split(' ')[1]), greaterThan(i < 9 ? 2 : 1), reason: line);
    }
  });

  test('from the same presses the same, also from a copy, and with eight', () {
    final a = Kitchen(7, Fighter.values.take(8).toList(), seed: 9), robots = [for (var i = 0; i < 8; i++) Robot(i)];
    Kitchen? b;
    final clock = Stopwatch()..start();
    for (var t = 0; t < 4000; t++) {
      final p = [for (final r in robots) t > 2000 && r.seat == 3 ? Fast.gone : r.press(a)];
      if (t == 700) b = a.copy();
      a.step(p);
      b?.step(p);
      if (t % 500 == 0 && b != null) expect(b.check, a.check);
    }
    expect(b!.check, a.check);
    expect(a.cooks[3].gone, true);
    a.step(List.filled(8, 0));
    expect(a.cooks[3].gone, false);
    expect(clock.elapsedMilliseconds, lessThan(6000));
  });

  test('a door that shuts pushes out who stands in it, wherever they stand', () {
    for (final (level, x, y) in [(1, 6, 1), (1, 6, 3), (2, 5, 1), (7, 6, 1), (7, 6, 3)]) {
      for (final off in [-31, -12, 0, 12, 31]) {
        final k = Kitchen(level, [Fighter.dot], seed: 1), c = k.cooks[0];
        // Until just before this one shuts.
        while (k.time % Kitchen.turns != Kitchen.turns - 1 || k.shut(k.kindAt(x, y))) {
          k.step([0]);
        }
        c
          ..x = (x * 64 + 32 + off) * 256
          ..y = (y * 64 + 32) * 256
          ..vx = 0
          ..vy = 0
          ..away = 0;
        for (var i = 0; i < 40; i++) {
          k.step([0]);
        }
        expect(k.shut(k.kindAt(x, y)), true);
        expect(c.x ~/ (64 * 256), isNot(x), reason: '$level at $off');
        // And can walk on.
        final was = c.y;
        for (var i = 0; i < 12; i++) {
          k.step([y == 1 ? 8 : 4]);
        }
        expect(c.y == was && c.away == 0, false, reason: 'stuck in $level at $off');
      }
    }
  });

  test('water and lava take a cook away for a moment, but not the sticky one', () {
    for (final (who, gone) in [(Fighter.dot, true), (Fighter.blob, false), (Fighter.cigo, false)]) {
      final k = Kitchen(7, [who], seed: 1), c = k.cooks[0]
        ..x = 4 * 64 * 256 + 8192
        ..y = 2 * 64 * 256 + 8192
        ..holds = Thing.plate;
      k.step([0]);
      expect((c.away > 0, c.holds == 0), (gone, gone));
      for (var i = 0; i < 110; i++) {
        k.step([0]);
      }
      expect(c.away, 0);
    }
  });

  test('the bird takes what lies around, unless somebody is near', () {
    for (final near in [false, true]) {
      final k = Kitchen(Kitchen.barbecue, [Fighter.dot], seed: 1), at = 2 * Kitchen.wide, c = k.cooks[0];
      k.things[at] = Thing.raw(Food.onion);
      k.things[at + 2 * Kitchen.wide] = Thing.plate;
      while (k.time < Kitchen.visits + Kitchen.circles + 5) {
        c
          ..x = ((near ? 1 : 10) * 64 + 32) * 256
          ..y = (2 * 64 + 32) * 256;
        k.step([0]);
      }
      expect(k.things.containsKey(at), near);
      // Plates are too heavy.
      expect(k.things.containsKey(at + 2 * Kitchen.wide), true);
    }
  });

  test('rush hour in the boulangerie: more guests', () {
    int asked(int level) {
      final k = Kitchen(level, [Fighter.dot], seed: 3);
      while (k.time < Kitchen.rush * 2) {
        k.step([0]);
      }
      expect(k.rushes, level == Kitchen.bakery);
      k.orders.clear();
      var n = 0;
      while (k.time < Kitchen.rush * 3 - 1) {
        k.step([0]);
        n += k.orders.length;
        k.orders.clear();
      }
      return n;
    }

    expect(asked(Kitchen.bakery), greaterThan(asked(0)));
  });

  test('each cook is good at something', () {
    int chops(Fighter f) {
      final k = Kitchen(0, [f], seed: 1), c = k.cooks[0]
        ..x = (64 + 32) * 256
        ..y = (2 * 64 + 32) * 256
        ..fx = -1
        ..fy = 0;
      k.things[2 * Kitchen.wide] = Thing.raw(Food.onion);
      var n = 0;
      while (Thing.rawFood(k.things[2 * Kitchen.wide]!) != null) {
        k.step([64]);
        n++;
      }
      expect(c.holds, 0);
      return n;
    }

    expect(chops(Fighter.spike) * 2, chops(Fighter.dot));
    expect(chops(Fighter.zwerg), inExclusiveRange(chops(Fighter.spike), chops(Fighter.dot)));
    final k = Kitchen(1, [Fighter.brick], seed: 1), c = k.cooks[0]
      ..x = (5 * 64 + 32) * 256
      ..y = (64 + 32) * 256;
    expect(k.shut('|'), true);
    for (var i = 0; i < 50; i++) {
      k.step([2]);
    }
    expect(c.x ~/ (64 * 256), greaterThan(6));
  });

  test('soup burns, an order runs out, doors take turns', () {
    final k = Kitchen(1, [Fighter.dot], seed: 4), pot = k.pots.values.first..food = Food.onion..count = 3;
    expect((k.shut('|'), k.shut('-')), (true, false));
    for (var i = 0; i < Kitchen.cooking - 1; i++) {
      k.step([0]);
    }
    expect(pot.done, false);
    k.step([0]);
    expect((pot.done, pot.burnt), (true, false));
    while (k.time < Kitchen.turns) {
      k.step([0]);
    }
    expect((k.shut('|'), k.shut('-')), (false, true));
    while (k.time < Kitchen.cooking + Kitchen.burning) {
      k.step([0]);
    }
    expect((pot.done, pot.burnt), (false, true));
    expect(k.missed, 0);
    while (k.time < 76 * 60) {
      k.step([0]);
    }
    expect(k.missed, greaterThan(0));
  });
}
