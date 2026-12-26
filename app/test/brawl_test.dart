import 'dart:math';

import 'package:client/games/brawl.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const one = Brawl.one;
  Brawl two([Fighter a = Fighter.dot, Fighter b = Fighter.dot]) => Brawl([a, b], seed: 5);
  void run(Brawl g, int frames, [int a = 0, int b = 0]) {
    for (var i = 0; i < frames; i++) {
      g.step([a, b]);
    }
  }

  /// Side by side.
  Brawl close([Fighter a = Fighter.dot, Fighter b = Fighter.dot]) {
    final g = two(a, b);
    g.bodies[0].x = 0;
    g.bodies[1].x = 70 * one;
    return g;
  }

  test('runs, jumps twice, and lands again', () {
    final g = two(), b = g.bodies[0];
    final from = b.x;
    run(g, 20, Press.right);
    expect(b.x, greaterThan(from + 80 * one));
    expect(b.ground, true);
    run(g, 1, Press.jump);
    run(g, 15);
    final up = b.y;
    expect(up, lessThan(-120 * one));
    // Held down it is only one jump.
    run(g, 1, Press.jump);
    expect((b.jumps, b.vy < 0), (0, true));
    run(g, 200);
    expect((b.ground, b.jumps), (true, 2));
  });

  test('stands on a small ledge, and drops through it', () {
    final g = two(), b = g.bodies[0]..x = -285 * one..y = -300 * one..ground = false;
    run(g, 60);
    expect(b.y + b.fighter.radius * one, -165 * one);
    run(g, 1, Press.down);
    run(g, 60);
    expect(b.y + b.fighter.radius * one, 0);
  });

  test('a hit hurts, and sends further the more somebody is hurt', () {
    int flown(int harm, [Fighter who = Fighter.dot]) {
      final g = close(Fighter.dot, who);
      g.bodies[1].harm = harm;
      run(g, 1, Press.right | Press.hit);
      run(g, 45);
      expect(g.bodies[1].harm, harm + 11);
      return g.bodies[1].x;
    }

    expect(flown(80), greaterThan(flown(0) + 100 * one));
    expect(flown(60, Fighter.brick), lessThan(flown(60, Fighter.spike)));
  });

  test('each attack hits once', () {
    final g = close();
    run(g, 1, Press.hit);
    run(g, 30);
    expect(g.bodies[1].harm, 4);
  });

  test('specials: a dash, a shot and a slam, and the rise once until landing', () {
    var g = close();
    run(g, 1, Press.special);
    run(g, 30);
    expect(g.bodies[1].harm, 10);
    g = two(Fighter.spike);
    run(g, 1, Press.special);
    run(g, 12);
    expect(g.shots, hasLength(1));
    run(g, 70);
    expect((g.shots.length, g.bodies[1].harm), (0, 6));
    g = close(Fighter.brick);
    run(g, 1, Press.special);
    run(g, 60);
    expect(g.bodies[1].harm, 14);
    g = two();
    run(g, 1, Press.up | Press.special);
    run(g, 24);
    expect(g.bodies[0].y, lessThan(-200 * one));
    run(g, 1, Press.up | Press.special);
    expect(g.bodies[0].attack, null);
  });

  test('off the stage costs a life, and the last one standing wins', () {
    final g = two(), b = g.bodies[1];
    for (var life = 2; life >= 0; life--) {
      b
        ..x = 1000 * one
        ..safe = 0;
      run(g, 1);
      expect((b.lives, b.here, b.harm), (life, false, 0));
      if (life > 0) run(g, 80);
    }
    expect((g.over, g.winner), (true, 0));
    final time = g.time;
    run(g, 5);
    expect(g.time, time);
  });

  test('who comes back can\'t be hurt at once', () {
    final g = two(), b = g.bodies[1]..x = 1000 * one;
    run(g, 90);
    expect((b.here, b.safe > 0), (true, true));
    g.bodies[0]
      ..x = b.x - 60 * one
      ..y = b.y;
    run(g, 1, Press.hit);
    run(g, 6);
    expect(b.harm, 0);
  });

  test('the same presses make the same fight, also from a copy', () {
    for (final players in [2, 4, 8]) {
      final chance = Random(players);
      final all = [for (var i = 0; i < 2400; i++) [for (var p = 0; p < players; p++) i % 7 == 0 ? chance.nextInt(128) : 0]];
      Brawl fresh() => Brawl([for (var i = 0; i < players; i++) Fighter.values[i % 3]], seed: 9);
      final a = fresh(), b = fresh();
      Brawl? kept;
      for (final (i, presses) in all.indexed) {
        a.step(presses);
        b.step(presses);
        expect(a.check, b.check);
        if (i == 1000) kept = a.copy();
        if (i == 1100) {
          // Back to then and once more, as when a press arrives late.
          for (final again in all.sublist(1001, 1101)) {
            kept!.step(again);
          }
          expect(kept!.check, a.check);
        }
      }
    }
  });

  test('fights between computers end, and the better one wins more', () {
    final won = [0, 0], long = <int>[];
    for (var seed = 1; seed <= 60; seed++) {
      final who = [Fighter.values[seed % 3], Fighter.values[seed ~/ 3 % 3]];
      final better = seed.isEven ? 0 : 1;
      final g = Brawl(who, seed: seed);
      final rivals = [for (var i = 0; i < 2; i++) Rival(i, skill: i == better ? 2 : 0, seed: seed * 31 + i)];
      while (!g.over && g.time < 60 * 60 * 6) {
        g.step([for (final r in rivals) r.press(g)]);
      }
      expect(g.over, true, reason: 'seed $seed');
      long.add(g.time);
      if (g.winner case final w?) won[w == better ? 0 : 1]++;
    }
    long.sort();
    printOnFailure('$won, ${long.first ~/ 60} ${long[30] ~/ 60} ${long.last ~/ 60} s');
    expect(won[0], greaterThan(40));
    // A fight is between a half and four minutes.
    expect(long[30], inInclusiveRange(30 * 60, 240 * 60));
  });

  test('a frame is quick, also with eight', () {
    final g = Brawl([for (var i = 0; i < 8; i++) Fighter.values[i % 3]], seed: 2);
    final rivals = [for (var i = 0; i < 8; i++) Rival(i, skill: 1, seed: i + 1)];
    final watch = Stopwatch()..start();
    var frames = 0;
    for (; frames < 6000 && !g.over; frames++) {
      g.step([for (final r in rivals) r.press(g)]);
    }
    // To go back ten frames has to fit in one of 16 ms.
    expect(watch.elapsedMicroseconds / frames, lessThan(500));
  });
}
