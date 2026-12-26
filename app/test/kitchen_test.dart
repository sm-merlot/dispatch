import 'dart:io';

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
    bool floor(int at) => const {'.', 's'}.contains(k.kindAt(at % Kitchen.wide, at ~/ Kitchen.wide)) || const {'|', '-'}.contains(k.kindAt(at % Kitchen.wide, at ~/ Kitchen.wide)) && !k.shut(k.kindAt(at % Kitchen.wide, at ~/ Kitchen.wide));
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
        final k = Kitchen(level, 1, seed: seed), r = Robot(0);
        while (!k.over) {
          k.step([r.press(k)]);
        }
        all.add('$level: ${k.served} served, ${k.missed} missed, ${k.points} ${'*' * k.stars}');
        expect(k.served, greaterThan(2), reason: '$all');
      }
    }
    // ignore: avoid_print
    if (Platform.environment['SHOTS'] != null) print('rror: $all');
  });

  test('from the same presses the same, also from a copy, and with eight', () {
    final a = Kitchen(1, 8, seed: 9), robots = [for (var i = 0; i < 8; i++) Robot(i)];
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
    expect(clock.elapsedMilliseconds, lessThan(6000));
  });

  test('soup burns, an order runs out, doors take turns', () {
    final k = Kitchen(1, 1, seed: 4), pot = k.pots.values.first..food = Food.onion..count = 3;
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
