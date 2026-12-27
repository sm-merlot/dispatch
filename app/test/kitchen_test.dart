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
    final c = k.cooks[seat], h = c.holds;
    String kind(int at) => k.kindAt(at % Kitchen.wide, at ~/ Kitchen.wide);
    bool Function(int) isA(String s) => (at) => kind(at) == s;
    bool counter(int at) => kind(at) == '#' && !k.things.containsKey(at);
    bool stove(int at) => 'PF'.contains(kind(at)) && !k.things.containsKey(at);
    int to(bool Function(int) goal) => go(k, goal, 32);
    int? lying(bool Function(int thing) what) => k.things.entries.where((t) => !k.ovens.containsKey(t.key) && what(t.value)).map((t) => t.key).firstOrNull;
    int crate(Food f) => to(isA(f.crate));
    final dish = k.orders[seat % k.orders.length].dish;
    int? pot(bool Function(Pot p) what) => lying((t) => switch (Thing.potOf(t)) { final id? => what(k.pots[id]), _ => false });
    final baked = k.ovens.keys.where((at) => k.things.containsKey(at) && k.isBaked(at)).firstOrNull;
    // Where a part can be had now.
    int? got(Part p) => switch (p.way) {
          Way.plain => 0,
          Way.cut => lying((t) => t == Thing.chopped(p.food)),
          Way.oven => baked,
          _ => pot((o) => o.part == p && o.ready),
        };

    if (Thing.isPlate(h)) {
      if (Thing.dish(h) case final d?) return k.orders.any((o) => o.dish == d) ? to(isA('H')) : to(isA('B'));
      final on = Thing.partsOn(h);
      if (on & ~dish.mask != 0) return to(isA('B'));
      final missing = dish.parts.where((p) => on & p.bit == 0);
      for (final p in missing.where((p) => p.way != Way.plain)) {
        if (got(p) case final at?) return to((a) => a == at);
      }
      return missing.every((p) => p.way == Way.plain) ? crate(missing.first.food) : to(counter);
    }
    if (Thing.potOf(h) case final id?) {
      final p = k.pots[id];
      return p.count > 0 && (p.burnt || !dish.parts.contains(p.part)) ? to(isA('B')) : to(stove);
    }
    if (Thing.dirtyOnes(h) > 0) return to(isA('W'));
    if (h == Thing.ready && k.ovens.keys.any((at) => !k.things.containsKey(at))) return to((at) => k.ovens.containsKey(at) && !k.things.containsKey(at));
    if (Thing.onDough(h) != null) return to(counter);
    if (h == Thing.baked || h == Thing.burnt) return to(isA('B'));
    if (Thing.rawFood(h) case final f?) {
      if (f.plain) return to(isA('B'));
      if (f.chops) return to((at) => kind(at) == 'C' && !k.things.containsKey(at));
    }
    if (h != 0) {
      final f = (Thing.rawFood(h) ?? Thing.choppedFood(h))!;
      if (dish.parts.any((p) => p.food == f && (p.way == Way.pot || p.way == Way.pan) && got(p) == null)) {
        if (pot((p) => p.takes(h) && dish.parts.contains(Part.of(f, p.pan ? Way.pan : Way.pot))) case final at?) return to((a) => a == at);
        return to(counter);
      }
      if (dish == Dish.pizza) {
        if (lying((t) => Thing.top(t, h) != 0) case final at?) return to((a) => a == at);
      }
      if (lying((t) => Thing.add(t, Thing.part(h)) != 0 && Thing.partsOn(t) & ~dish.mask == 0) case final at?) return to((a) => a == at);
      return dish.foods.contains(f) ? to(counter) : to(isA('B'));
    }

    // Empty hands.
    if (pot((p) => p.burnt) case final at?) return to((a) => a == at);
    for (final at in k.ovens.keys) {
      if (k.things.containsKey(at) && k.isBurnt(at)) return to((a) => a == at);
    }
    int? wash() => k.sink > 0 ? go(k, isA('W'), 64) : k.returned > 0 ? to(isA('R')) : null;
    final begun = lying((t) => Thing.isPlate(t) && Thing.partsOn(t) & ~dish.mask == 0);
    bool on(Part p) => begun != null && Thing.partsOn(k.things[begun]!) & p.bit != 0;
    if (begun == null) {
      if (!k.washes || k.clean > 0) return to(isA('D'));
      if (k.rinsed > 0) return to(isA('W'));
      if (wash() case final press?) return press;
    } else if (dish.parts.any((p) => p.way != Way.plain && !on(p) && got(p) != null) || dish.parts.every((p) => p.way == Way.plain || on(p))) {
      return to((a) => a == begun);
    }
    for (final MapEntry(key: at, value: thing) in k.things.entries) {
      if (kind(at) == 'C' && Thing.rawFood(thing) != null) return go(k, (a) => a == at, 64);
    }
    // First what has to be cut, as nothing happens to it then.
    for (final p in [...dish.parts.where((p) => p.way == Way.cut), ...dish.parts.where((p) => p.way != Way.cut && p.way != Way.plain)]) {
      if (on(p) || got(p) != null) continue;
      if (p.way == Way.cut) return crate(p.food);
      if (p.way == Way.oven) {
        if (k.ovens.keys.any(k.things.containsKey)) continue;
        final dough = lying((t) => Thing.onDough(t) != null);
        if (dough == null) return crate(Food.dough);
        final on = Thing.onDough(k.things[dough]!)!;
        if (on == 3) return to((a) => a == dough);
        final next = Thing.toppings.indexed.firstWhere((t) => on & 1 << t.$1 == 0).$2;
        if (lying((t) => t == Thing.chopped(next)) case final at?) return to((a) => a == at);
        return crate(next);
      }
      if (pot((o) => o.part == p && o.full) != null) continue;
      final pan = p.way == Way.pan, goes = p.food.whole ? Thing.raw(p.food) : Thing.chopped(p.food);
      if (pot((o) => o.pan == pan && o.takes(goes)) == null) {
        // Whatever is in there, nobody wants it.
        if (pot((o) => o.pan == pan && o.count > 0 && !dish.parts.contains(o.part)) case final at?) return to((a) => a == at);
        continue;
      }
      if (lying((t) => t == goes) case final at?) return to((a) => a == at);
      return crate(p.food);
    }
    return wash() ?? 0;
  }
}

void main() {
  test('plates take what goes together', () {
    int all(List<Part> parts) => parts.fold(Thing.plate, Thing.add);
    for (final d in Dish.values) {
      expect(Thing.dish(all(d.parts)), d);
      expect(Thing.dish(all(d.parts.reversed.toList())), d);
      if (d.parts.length > 1) expect(Thing.dish(all(d.parts.take(1).toList())), null);
    }
    expect(Thing.add(Thing.plate, Thing.part(Thing.chopped(Food.onion))), Thing.none);
    expect(Thing.add(Thing.add(Thing.plate, Part.fish), Part.bun), Thing.none);
    expect(Thing.add(Thing.add(Thing.plate, Part.meat), Part.meat), Thing.none);
    expect(Thing.top(Thing.top(Thing.chopped(Food.dough), Thing.chopped(Food.cheese)), Thing.chopped(Food.tomato)), Thing.ready);
    // Each kind of thing is only that.
    final things = [for (final f in Food.values) ...[Thing.raw(f), Thing.chopped(f)], Thing.dirty(9), Thing.pot(5), Thing.baked, Thing.burnt, Thing.plate];
    expect(things.toSet().length, things.length);
  });

  test('each kitchen has all it needs, within reach, and its own menu', () {
    final all = <Dish>{};
    for (var level = 0; level < Kitchen.levels; level++) {
      final k = Kitchen(level, [Fighter.dot], seed: 1), menu = k.menu, used = {for (final d in menu) ...d.foods};
      all.addAll(menu);
      expect(menu.length, greaterThan(1));
      String kind(int x, int y) => k.kindAt(x, y);
      for (var y = 0; y < Kitchen.high; y++) {
        for (var x = 0; x < Kitchen.wide; x++) {
          if (Kitchen.isFloor(kind(x, y)) || '#|-'.contains(kind(x, y))) continue;
          expect([(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)].any((n) => n.$1 >= 0 && n.$2 >= 0 && n.$1 < Kitchen.wide && n.$2 < Kitchen.high && Kitchen.isFloor(kind(n.$1, n.$2))), true, reason: '$level: ${kind(x, y)} at $x, $y');
          if (Food.of(kind(x, y)) case final f?) expect(used, contains(f), reason: '$level');
        }
      }
      expect(k.washes, level > 1);
    }
    expect(all, Dish.values.toSet());
  });

  test('it cooks from the first bit on, each takes longer, and all can burn', () {
    final p = Pot(0), cut = Thing.chopped(Food.onion);
    expect((p.takes(cut), p.takes(Thing.raw(Food.onion)), p.takes(Thing.chopped(Food.lettuce))), (true, false, false));
    p.add(cut, Fighter.dot);
    for (var i = 0; i < p.needs + 100; i++) {
      p.cook();
    }
    // Done, but one bit is no soup.
    expect((p.done, p.ready), (true, false));
    p.add(cut, Fighter.dot);
    expect((p.done, p.needs - p.time), (false, Kitchen.cooking ~/ 3));
    expect((p.takes(Thing.chopped(Food.tomato)), p.takes(cut)), (false, true));
    p.add(cut, Fighter.dot);
    while (!p.done) {
      p.cook();
    }
    expect((p.ready, p.takes(cut)), (true, false));
    while (!p.burnt) {
      p.cook();
    }
    expect(p.ready, false);
    p.empty();
    expect(p.takes(Thing.raw(Food.rice)), true);
    final pan = Pot(0, pan: true);
    expect((pan.takes(Thing.chopped(Food.meat)), pan.takes(Thing.raw(Food.batter)), pan.takes(Thing.chopped(Food.tomato))), (true, true, false));
  });

  test('pots are carried, poured and emptied, and come back when they are lost', () {
    final k = Kitchen(6, [Fighter.dot], seed: 1), c = k.cooks[0], stove = k.pots.single.home;
    void at(int x, int y, int fx, int fy) => c
      ..x = (x * 64 + 32) * 256
      ..y = (y * 64 + 32) * 256
      ..vx = 0
      ..vy = 0
      ..fx = fx
      ..fy = fy;
    void grab() => (k..step([0])).step([32]);
    k.pots.single
      ..food = Food.onion
      ..count = 3
      ..time = Kitchen.cooking;
    k.things[8] = Thing.plate;
    at(stove % Kitchen.wide, 5, 0, 1);
    grab();
    expect((c.holds, k.things.containsKey(stove)), (Thing.pot(0), false));
    final time = k.pots.single.time;
    k.step([0]);
    expect(k.pots.single.time, time);
    k.things[10] = Thing.plate;
    at(10, 1, 0, -1);
    grab();
    expect((k.things[10], k.pots.single.count, c.holds), (Thing.served(Dish.onionSoup), 0, Thing.pot(0)));
    // Gone, and what it held is where it was.
    k.step([Fast.gone]);
    expect((c.holds, k.things[stove]), (0, Thing.pot(0)));
  });

  test('food is thrown: caught, onto a board, into a pot, or on the floor', () {
    // One in the left of the diner, and one on the right.
    (Kitchen, Cook, Cook) two(int thing, {int x = 9, int holds = 0, int level = Kitchen.diner}) {
      final k = Kitchen(level, [Fighter.dot, Fighter.brick], seed: 1);
      for (final (c, at) in [(k.cooks[0], 6), (k.cooks[1], x)]) {
        c
          ..x = (at * 64 + 32) * 256
          ..y = (5 * 64 + 32) * 256
          ..fx = 1
          ..fy = 0
          ..holds = 0;
      }
      k.cooks[0].holds = thing;
      k.cooks[1].holds = holds;
      return (k, k.cooks[0], k.cooks[1]);
    }

    final onion = Thing.raw(Food.onion);
    var (k, a, b) = two(onion);
    k.step([64, 0]);
    expect((a.holds, k.tosses.length), (0, 1));
    final twin = k.copy();
    for (var i = 0; i < Kitchen.flight; i++) {
      k.step([64, 0]);
      twin.step([64, 0]);
    }
    expect((b.holds, k.tosses.length, twin.check), (onion, 0, k.check));

    // With full hands nobody catches anything. Then it lies there.
    (k, a, b) = two(onion, holds: Thing.plate);
    k.step([64, 0]);
    for (var i = 0; i < Kitchen.flight + 2; i++) {
      k.step([0, 0]);
    }
    expect((b.holds, k.tosses.single.lies), (Thing.plate, true));
    a
      ..x = k.tosses.single.x
      ..y = k.tosses.single.y;
    k.step([32, 0]);
    expect((a.holds, k.tosses.length), (onion, 0));

    // And not for ever.
    (k, a, b) = two(onion, x: 2);
    k.step([64, 0]);
    for (var i = 0; i < Kitchen.lost + 40; i++) {
      k.step([0, 0]);
    }
    expect(k.tosses, isEmpty);

    // Plates and pots aren't thrown.
    for (final heavy in [Thing.plate, Thing.pot(0), Thing.dirty(2)]) {
      (k, a, b) = two(heavy);
      k.step([64, 0]);
      expect((a.holds, k.tosses.length), (heavy, 0));
    }

    // Down: a pan is there, below 7 a board, and below 6 a counter.
    for (final (x, thing) in [(8, Thing.chopped(Food.meat)), (7, onion), (6, onion), (11, onion)]) {
      (k, a, b) = two(thing, x: 2);
      a
        ..x = (x * 64 + 32) * 256
        ..fx = 0
        ..fy = 1;
      final at = 6 * Kitchen.wide + x;
      k.step([64, 0]);
      for (var i = 0; i < Kitchen.flight + 2; i++) {
        k.step([0, 0]);
      }
      final kind = k.kindAt(x, 6);
      if (kind == 'F') {
        expect(k.pots[Thing.potOf(k.things[at]!)!].food, Food.meat);
      } else if (kind == 'B') {
        expect(k.things.containsKey(at), false);
      } else {
        expect(k.things[at], thing, reason: kind);
      }
      expect(k.tosses, isEmpty, reason: kind);
    }
  });

  test('whatever is thrown in any kitchen lands somewhere', () {
    for (var level = 0; level < Kitchen.levels; level++) {
      final k = Kitchen(level, [Fighter.dot, Fighter.roo], seed: 2);
      var n = 0;
      for (var t = 0; t < 6000; t++) {
        for (final c in k.cooks) {
          if (c.holds == 0 && t % 45 == 0) c.holds = Thing.raw(Food.values[n++ % Food.values.length]);
        }
        final way = const [1, 5, 4, 6, 2, 10, 8, 9][t ~/ 45 % 8];
        k.step([way | (t % 45 == 20 ? 64 : 0), 15 - way | (t % 45 == 30 ? 64 : 0)]);
        for (final o in k.tosses.where((o) => o.lies)) {
          final (x, y) = (o.x ~/ (64 * 256), o.y ~/ (64 * 256));
          final kind = k.kindAt(x, y);
          expect(Kitchen.isFloor(kind) || '|-'.contains(kind), true, reason: '$level: $x, $y');
        }
      }
      expect(n, greaterThan(100));
    }
  });

  test('plates come back dirty, are washed, and none is ever lost', () {
    final k = Kitchen(Kitchen.diner, [Fighter.dot, Fighter.brick, Fighter.nata], seed: 3), robots = [for (var i = 0; i < 3; i++) Robot(i)];
    int plates() => k.clean + k.returned + k.sink + k.rinsed + k.eating + [...k.things.values, for (final c in k.cooks) c.holds].fold(0, (n, t) => n + (Thing.isPlate(t) ? 1 : Thing.dirtyOnes(t)));
    final all = plates();
    expect(all, 3);
    var washed = false;
    while (!k.over) {
      k.step([for (final r in robots) k.time > 3000 && k.time < 3300 && r.seat == 1 ? Fast.gone : r.press(k)]);
      expect(plates(), all);
      washed = washed || k.rinsed > 0;
    }
    expect((washed, k.served > all), (true, true));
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
    final k = Kitchen(1, [Fighter.dot], seed: 4), pot = k.pots.first..food = Food.onion..count = 3;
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
