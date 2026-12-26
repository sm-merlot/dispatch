import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:client/games/brawl.dart';
import 'package:client/games/score.dart';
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

  int harm(Attack a, Fighter by) => a.harm * by.might ~/ 100;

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

  test('a bubble keeps hits out, gets smaller, and bursts', () {
    final g = close(), b = g.bodies[1];
    run(g, 2, 0, Press.block);
    run(g, 1, Press.hit, Press.block);
    run(g, 12, 0, Press.block);
    expect((b.guard, b.harm, b.shield < Brawl.bubble - 15 - 8), (true, 0, true));
    // Let go it comes back.
    final left = b.shield;
    run(g, 40);
    expect((b.guard, b.shield > left), (false, true));
    run(g, Brawl.bubble + 20, 0, Press.block);
    expect((b.guard, b.dizzy > 0, b.stun > 0), (false, true, true));
    run(g, 1, Press.hit);
    g.bodies[0].x = b.x - 70 * one;
    run(g, 10);
    expect(b.harm, greaterThan(0));
  });

  test('block and a side rolls out of the way, not over the edge, and once in the air', () {
    final g = close(), b = g.bodies[1];
    run(g, 1, 0, Press.block | Press.left);
    run(g, 1, Press.hit);
    run(g, 30);
    // Past the other one, unhurt, and looking back at it.
    expect((b.harm, b.x < g.bodies[0].x, b.facing), (0, true, 1));
    b.x = 520 * one;
    while (!b.ground) {
      run(g, 1);
    }
    for (var i = 0; i < 6; i++) {
      run(g, 1, 0, Press.block | Press.right);
      run(g, 30);
    }
    expect((b.ground, b.lives), (true, 3));
    run(g, 1, 0, Press.jump);
    run(g, 5);
    run(g, 1, 0, Press.block);
    expect((b.dodged, b.safe > 0), (true, true));
  });

  test('what nobody is told: sliding out of the air, and a bubble just in time', () {
    final g = close(), b = g.bodies[0]..x = -200 * one;
    while (!b.ground) {
      run(g, 1);
    }
    final from = b.x;
    run(g, 1, Press.jump);
    run(g, 3);
    run(g, 1, Press.block | Press.right | Press.down);
    run(g, 9);
    // On the ground again, still sliding, and free to hit.
    expect((b.ground, b.vx > 800, b.x > from + 40 * one), (true, true, true));
    run(g, 1, Press.hit);
    expect(b.attack, Fighter.dot.jab);

    final f = close(), o = f.bodies[1];
    run(f, 1, Press.hit);
    run(f, 1);
    run(f, 6, 0, Press.block);
    expect((o.harm, o.shield >= Brawl.bubble - 6, f.bodies[0].stun > 0), (0, true, true));
  });

  test('grabbed through the bubble, and thrown where the stick says', () {
    for (final (press, check) in <(int, bool Function(Body, Body))>[
      (Press.right, (a, o) => o.vx > 0),
      (Press.left, (a, o) => o.vx < 0),
      (Press.up, (a, o) => o.vy < -1000),
      (0, (a, o) => o.vx > 0),
    ]) {
      final g = close(), a = g.bodies[0], o = g.bodies[1];
      run(g, 1, Press.block, Press.block);
      run(g, 1, Press.block | Press.hit, Press.block);
      run(g, 9, Press.block, Press.block);
      expect((a.grips, o.harm, o.guard), (1, 0, false), reason: '$press');
      run(g, press == 0 ? 45 : 1, press, 0);
      expect((a.grips, o.harm > 0, check(a, o)), (-1, true, true), reason: '$press');
    }
    // Who is hit lets go.
    final g = Brawl([Fighter.dot, Fighter.dot, Fighter.dot], seed: 5);
    for (final (i, x) in const [0, 70, -70].indexed) {
      g.bodies[i].x = x * one;
    }
    g.step([Press.block, 0, 0]);
    g.step([Press.block | Press.hit, 0, 0]);
    for (var i = 0; i < 9; i++) {
      g.step([0, 0, 0]);
    }
    expect(g.bodies[0].grips, 1);
    g.bodies[2].facing = 1;
    g.step([0, 0, Press.hit]);
    for (var i = 0; i < 12; i++) {
      g.step([0, 0, 0]);
    }
    expect(g.bodies[0].grips, -1);
  });

  test('a hit hurts, and sends further the more somebody is hurt', () {
    int flown(int harm, [Fighter who = Fighter.dot]) {
      final g = close(Fighter.dot, who);
      g.bodies[1].harm = harm;
      run(g, 8, Press.right);
      g.bodies[0]
        ..x = 0
        ..vx = 0;
      run(g, 1, Press.right | Press.hit);
      run(g, 45);
      expect(g.bodies[1].harm, harm + Fighter.dot.side.harm);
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
    expect((g.shots.length, g.bodies[1].harm), (0, harm(Attack.shot, Fighter.spike)));
    g = close(Fighter.brick);
    run(g, 1, Press.special);
    run(g, 60);
    expect(g.bodies[1].harm, harm(Attack.slam, Fighter.brick));
    g = two();
    run(g, 1, Press.up | Press.special);
    run(g, 24);
    expect(g.bodies[0].y, lessThan(-200 * one));
    run(g, 1, Press.up | Press.special);
    expect(g.bodies[0].attack, null);
  });

  group('own specials', () {
    Brawl after(Fighter who, int presses, int frames, {Fighter other = Fighter.dot, int far = 70, int press = 0}) {
      final g = close(who, other);
      g.bodies[1].x = far * one;
      run(g, 1, presses, press);
      run(g, frames);
      return g;
    }

    const below = Press.down | Press.special;
    test('all of them do what they say', () {
      expect(after(Fighter.spike, below, 60, far: 40).bodies[1].harm, harm(Fighter.spike.below, Fighter.spike));
      expect(after(Fighter.plank, Press.special, 30, far: 150).bodies[1].harm, harm(Fighter.plank.special, Fighter.plank));
      expect(after(Fighter.plank, Press.hit, 12, far: 110).bodies[1].harm, harm(Fighter.plank.jab, Fighter.plank));
      expect(after(Fighter.dot, Press.hit, 12, far: 110).bodies[1].harm, 0);
      expect(after(Fighter.whirl, Press.special, 30).bodies[1].harm, harm(Fighter.whirl.special, Fighter.whirl));
      // Sucked in from far.
      expect(after(Fighter.whirl, below, 45, far: 140).bodies[1].harm, harm(Fighter.whirl.below, Fighter.whirl));
      expect(after(Fighter.twinkle, Press.special, 60, far: 110).bodies[1].harm, harm(Fighter.twinkle.special, Fighter.twinkle));
      expect(after(Fighter.twinkle, below, 45, far: 95).bodies[1].harm, harm(Fighter.twinkle.below, Fighter.twinkle));
      expect(after(Fighter.blob, Press.special, 45, far: 50).bodies[1].harm, harm(Fighter.blob.special, Fighter.blob));
      expect(after(Fighter.blob, below, 20).bodies[0].y, lessThan(-150 * one));
    });

    test('the ring comes back, and only then can be thrown again', () {
      final g = after(Fighter.hoop, Press.special, 12, far: 200);
      expect((g.shots.single.what.returns, g.bodies[1].harm), (true, 0));
      run(g, 20);
      expect(g.bodies[1].harm, harm(Attack.hoop, Fighter.hoop));
      run(g, 1, Press.special);
      expect(g.bodies[0].attack, null);
      run(g, 110);
      expect(g.shots, isEmpty);
    });

    test('the newcomers: a nap heals, a boomerang returns, a smell stays, a croissant flies in a bow', () {
      final g = two(Fighter.kip)..bodies[0].harm = 40;
      run(g, 1, below);
      run(g, 90);
      expect(g.bodies[0].harm, inInclusiveRange(20, 30));
      expect(after(Fighter.kip, Press.special, 60).bodies[1].harm, harm(Attack.dropBear, Fighter.kip));
      final r = after(Fighter.roo, Press.special, 45, far: 200);
      expect((r.bodies[1].harm, r.shots.single.what), (harm(Attack.boomerang, Fighter.roo), Attack.boomerang));
      run(r, 110);
      expect(r.shots, isEmpty);
      final s = after(Fighter.gruyere, Press.special, 90, far: 600);
      expect(s.shots.single.x - s.bodies[0].x, lessThan(320 * one));
      final c = after(Fighter.baton, Press.special, 12, far: 600), y = c.shots.single.y;
      run(c, 14);
      expect(c.shots.single.y, greaterThan(y));
    });

    test('what is called does the rest by itself', () {
      // Three balls, that still jump after a while.
      final balls = after(Fighter.dot, below, 60, far: 900);
      expect(balls.shots, isNotEmpty);
      expect(after(Fighter.dot, below, 60, far: 200).bodies[1].harm, greaterThan(0));
      // The star comes from the top, right above who calls it.
      final star = after(Fighter.twinkle, below, 12, far: 300);
      expect((star.shots.single.x - star.bodies[0].x, star.shots.single.y < -500 * one), (0, true));
      run(star, 40);
      expect((star.shots.length, star.bodies[1].harm, star.bodies[0].harm), (0, 0, 0));
      // Somebody from the pouch, and never two of them.
      final joey = after(Fighter.roo, below, 70, far: 250);
      expect(joey.bodies[1].harm, harm(Attack.joey, Fighter.roo));
      final again = after(Fighter.roo, below, 40, far: 480);
      run(again, 1, below);
      run(again, 14);
      expect(again.shots, hasLength(1));
      // The wheel goes on after it hit, over the edge and down.
      final wheel = after(Fighter.gruyere, below, 60, far: 200);
      expect((wheel.bodies[1].harm, wheel.bodies[1].stinks > 0, wheel.shots.length), (harm(Attack.roller, Fighter.gruyere), true, 1));
      run(wheel, 80);
      expect(wheel.shots.single.y, greaterThan(0));
      // Up with the tower. In the air there is none, so it saves nobody.
      final tower = after(Fighter.baton, below, 24, far: 50);
      expect((tower.bodies[1].harm, tower.bodies[0].y < -150 * one), (harm(Attack.tower, Fighter.baton), true));
      final falling = close(Fighter.baton)..bodies[0].x = 700 * one..bodies[0].y = -100 * one..bodies[0].ground = false;
      run(falling, 1, below);
      run(falling, 14);
      expect((falling.shots.length, falling.bodies[0].vy > 0), (0, true));
      // Rain, on those below only.
      final rain = after(Fighter.shiraz, below, 50, far: 150);
      expect((rain.bodies[1].harm > 0, rain.bodies[1].tipsy > 0, rain.bodies[0].harm), (true, true, 0));
      expect(after(Fighter.shiraz, below, 50, far: 420).bodies[1].harm, 0);
      // The other gnome waits until somebody comes, or it has waited enough.
      final gnome = after(Fighter.zwerg, below, 100, far: 400);
      expect((gnome.shots.single.vx, gnome.bodies[1].harm), (0, 0));
      gnome.bodies[1].x = gnome.shots.single.x + 20 * one;
      run(gnome, 2);
      expect((gnome.shots.length, gnome.bodies[1].harm, gnome.bodies[0].harm), (0, harm(Attack.gnome, Fighter.zwerg), 0));
      final bored = after(Fighter.zwerg, below, 260, far: 400);
      expect((bored.shots.length, bored.bodies[1].harm), (0, 0));
      // The family comes from behind, and one of them is enough.
      expect(after(Fighter.cigo, below, 90, far: 200).bodies[1].harm, harm(Attack.flock, Fighter.cigo));
    });

    test('tied up: no way to move, but not twice in a row, and a hit sets free', () {
      final g = after(Fighter.pretzel, below, 14, far: 120), o = g.bodies[1], x = o.x;
      expect(o.bound, true);
      run(g, 30, 0, Press.right);
      expect(o.x, x);
      run(g, 40, 0, Press.right);
      expect((o.bound, o.x > x), (false, true));
      o.x = g.bodies[0].x + 100 * one;
      run(g, 1, below);
      run(g, 16);
      expect(o.bound, false);
      final h = after(Fighter.pretzel, below, 14, far: 70);
      run(h, 28);
      run(h, 1, Press.hit);
      run(h, 10);
      expect((h.bodies[1].harm, h.bodies[1].bound), (harm(Attack.pinch, Fighter.pretzel), false));
    });

    test('from western Europe: a cork, a barrel, the sea, tulips, soap, a duck and peas', () {
      final cork = after(Fighter.tripel, Press.special, 30, far: 330);
      expect((cork.bodies[1].harm, cork.bodies[0].x < 0), (harm(Attack.cork, Fighter.tripel), true));
      expect(after(Fighter.tripel, below, 70, far: 300).bodies[1].harm, harm(Attack.keg, Fighter.tripel));
      expect(after(Fighter.klomp, Press.special, 40, far: 200).bodies[1].harm, harm(Attack.clog, Fighter.klomp));
      // The sea takes them along, and goes on.
      final sea = after(Fighter.klomp, below, 45, far: 160);
      expect((sea.bodies[1].harm, sea.shots.single.what), (harm(Attack.flood, Fighter.klomp), Attack.flood));
      run(sea, 80);
      expect(sea.shots, isEmpty);
      expect(after(Fighter.fiets, Press.special, 40, far: 200).bodies[1].harm, harm(Attack.bell, Fighter.fiets));
      final tulips = after(Fighter.fiets, below, 40, far: 700);
      expect(tulips.shots, hasLength(3));
      tulips.bodies[1]
        ..x = tulips.shots.last.x
        ..y = -34 * one;
      run(tulips, 2);
      expect((tulips.bodies[1].harm, tulips.shots.length), (harm(Attack.flowers, Fighter.fiets), 2));
      expect(after(Fighter.bath, Press.special, 60, far: 250).bodies[1].harm, harm(Attack.soap, Fighter.bath));
      // It falls on whoever is ahead, wherever that is.
      for (final far in const [120, 280]) {
        expect(after(Fighter.bath, below, 60, far: far).bodies[1].harm, harm(Attack.duck, Fighter.bath), reason: '$far');
      }
      final peas = after(Fighter.pie, Press.special, 12, far: 700);
      expect(peas.shots, hasLength(3));
      final soup = after(Fighter.pie, below, 20, far: 58);
      expect((soup.shots.length, soup.bodies[1].harm > 0, soup.bodies[1].stinks > 0, soup.bodies[0].harm), (2, true, true, 0));
    });

    test('the second lot: a bubble, a whirlpool, hearts, a lid, the herd and the tram', () {
      final caught = after(Fighter.melusine, Press.special, 32, far: 200);
      expect((caught.bodies[1].bound, caught.shots.length), (true, 0));
      final whirl = after(Fighter.melusine, below, 60, far: 240);
      expect((whirl.bodies[1].x < 200 * one, whirl.shots.single.what), (true, Attack.whirlpool));
      expect(after(Fighter.freya, Press.special, 40, far: 260).bodies[1].harm, harm(Attack.javelin, Fighter.freya));
      // They find somebody behind her, too.
      final love = after(Fighter.freya, below, 100, far: -260);
      expect((love.bodies[1].harm > 0, love.bodies[1].tipsy > 0), (true, true));
      final boil = after(Fighter.moka, below, 30, far: 700);
      expect(boil.shots.single.what, Attack.potLid);
      run(boil, 130);
      expect(boil.shots, isEmpty);
      expect(after(Fighter.moka, below, 30, far: 60).bodies[1].harm, greaterThanOrEqualTo(harm(Attack.boil, Fighter.moka)));
      // The longer, the further.
      expect(after(Fighter.toro, Press.special, 60, far: 200).bodies[1].harm, harm(Attack.charge, Fighter.toro));
      expect(after(Fighter.toro, below, 90, far: 200).bodies[1].harm, greaterThanOrEqualTo(harm(Attack.herd, Fighter.toro)));
      expect(after(Fighter.nata, Press.special, 40, far: 140).bodies[1].harm, greaterThan(0));
      // Behind her or ahead, nobody is safe from the 28.
      for (final far in const [-200, 200]) {
        expect(after(Fighter.nata, below, 110, far: far).bodies[1].harm, harm(Attack.tram, Fighter.nata), reason: '$far');
      }
    });

    test('from further away: a dive, a look, snakes, a pestle, blocks, sweets and a snowball', () {
      // Under water nobody hits it, and it comes up below whoever is near.
      final loch = after(Fighter.nessie, below, 15, far: 330);
      expect(loch.bodies[0].flat, true);
      run(loch, 20);
      expect(loch.bodies[1].harm, harm(Attack.lochDive, Fighter.nessie));
      expect(after(Fighter.nessie, Press.special, 40, far: 200).bodies[1].harm, harm(Attack.bagpipes, Fighter.nessie));
      final stone = after(Fighter.medusa, Press.special, 26, far: 200), x = stone.bodies[1].x;
      expect(stone.bodies[1].bound, true);
      run(stone, 20, 0, Press.right);
      expect(stone.bodies[1].x, x);
      // Her looks don't reach that far.
      expect(after(Fighter.medusa, Press.special, 60, far: 620).bodies[1].bound, false);
      for (final far in const [-62, 124]) {
        expect(after(Fighter.medusa, below, 40, far: far).bodies[1].harm, harm(Attack.snakes, Fighter.medusa), reason: '$far');
      }
      final brew = after(Fighter.yaga, Press.special, 60, far: 240);
      expect((brew.bodies[1].harm, brew.bodies[1].tipsy > 0), (harm(Attack.potion, Fighter.yaga), true));
      expect(after(Fighter.yaga, below, 60, far: 250).bodies[1].harm, harm(Attack.pestle, Fighter.yaga));
      expect(after(Fighter.daruma, Press.special, 12, far: 600).shots, hasLength(3));
      // Tilting, it sends back what comes.
      final back = close(Fighter.daruma, Fighter.spike)..bodies[1].x = 300 * one;
      back.bodies[1].facing = -1;
      run(back, 1, 0, Press.special);
      run(back, 6);
      run(back, 1, below);
      run(back, 60);
      expect((back.bodies[0].harm, back.bodies[1].harm > 0), (0, true));
      // Down again twice as soon.
      int dizzy(Fighter who) {
        final g = close(Fighter.dot, who);
        run(g, 1, Press.right | Press.hit);
        var most = 0;
        for (var i = 0; i < 30; i++) {
          run(g, 1);
          most = max(most, g.bodies[1].stun);
        }
        return most;
      }

      expect(dizzy(Fighter.daruma), lessThan(dizzy(Fighter.klomp)));
      // Whoever hits it gets sweets.
      final hit = close(Fighter.dot, Fighter.pinata);
      run(hit, 1, Press.right | Press.hit);
      run(hit, 14);
      expect(hit.shots.single.what, Attack.sweets);
      expect(hit.shots.single.by, 1);
      expect(after(Fighter.pinata, below, 30, far: 700).shots, hasLength(5));
      final gravy = after(Fighter.poutine, Press.special, 60, far: 900);
      expect(gravy.shots.single.what, Attack.goo);
      final ball = after(Fighter.poutine, below, 18, far: 900), size = ball.shots.single.size;
      run(ball, 60);
      expect(ball.shots.single.size, greaterThan(size + 8));
    });

    test('an oval ball, and an egg that breaks or hatches', () {
      expect(after(Fighter.kiwi, Press.special, 60, far: 240).bodies[1].harm, greaterThan(0));
      // Whoever comes near has it all over.
      final broken = after(Fighter.kiwi, below, 60, far: 300);
      expect(broken.shots.single.what, Attack.egg);
      broken.bodies[1].x = broken.shots.single.x;
      run(broken, 3);
      expect(broken.shots, isEmpty);
      expect(broken.bodies[1].harm, harm(Attack.egg, Fighter.kiwi));
      // Left alone, it hatches, and what comes out runs to the nearest.
      final hatched = after(Fighter.kiwi, below, 200, far: 300);
      expect(hatched.bodies[1].harm, 0);
      run(hatched, 130);
      expect(hatched.bodies[1].harm, harm(Attack.chick, Fighter.kiwi));
    });

    test('crackers, half a lion, a hat, a bat, smoke, noodles and spikes', () {
      // They go on on the ground.
      final bang = after(Fighter.shizi, Press.special, 60, far: 900);
      expect(bang.shots.map((s) => s.what).toSet(), {Attack.crackle});
      // The back half finds them, wherever they are.
      for (final far in const [250, -250]) {
        expect(after(Fighter.shizi, below, 90, far: far).bodies[1].harm, harm(Attack.hindHalf, Fighter.shizi), reason: '$far');
      }
      expect(after(Fighter.dokkaebi, Press.special, 110, far: 250).bodies[1].harm, harm(Attack.wisp, Fighter.dokkaebi));
      // Unseen it goes where it wants, and nobody can hurt it.
      final hat = close(Fighter.dokkaebi, Fighter.dot)..bodies[1].x = 340 * one;
      final x = hat.bodies[0].x;
      run(hat, 1, below);
      run(hat, 30, Press.right);
      expect((hat.bodies[0].flat, hat.bodies[0].x > x + 100 * one), (true, true));
      // Back, and faster.
      final bat = close(Fighter.bagh, Fighter.spike)..bodies[1].x = 330 * one;
      bat.bodies[1].facing = -1;
      run(bat, 1, 0, Press.special);
      while (bat.shots.isEmpty) {
        run(bat, 1);
      }
      final speed = bat.shots.single.vx.abs();
      while (bat.shots.isNotEmpty && bat.shots.single.vx < 0) {
        run(bat, 1, bat.bodies[0].attack == null && bat.shots.single.x < 190 * one ? below : 0);
      }
      expect(bat.shots.single.vx, greaterThan(speed));
      run(bat, 60);
      expect((bat.bodies[0].harm, bat.bodies[1].harm > 0), (0, true));
      final smoke = after(Fighter.tuktuk, below, 40, far: -80);
      expect((smoke.bodies[1].harm > 0, smoke.bodies[1].stinks > 0), (true, true));
      // Nearer than before.
      final noodle = after(Fighter.pho, Press.special, 16, far: 125);
      expect(noodle.bodies[1].vx, lessThan(0));
      for (final far in const [110, -110]) {
        expect(after(Fighter.pho, below, 40, far: far).bodies[1].harm, harm(Attack.broth, Fighter.pho), reason: '$far');
      }
      expect(after(Fighter.durian, Press.special, 12, far: 900).shots, hasLength(5));
      final spiky = close(Fighter.dot, Fighter.durian);
      run(spiky, 1, Press.right | Press.hit);
      run(spiky, 14);
      expect(spiky.bodies[0].harm, 2);
    });

    test('some leave a trail to the side: fire, and melted cheese', () {
      for (final (who, what) in const [(Fighter.graoully, Attack.embers), (Fighter.gruyere, Attack.goo)]) {
        final g = after(who, Press.special | Press.right, 40, far: 700);
        expect(g.shots.where((s) => s.what == what).length, greaterThan(1));
        run(g, 200);
        expect(g.shots, isEmpty);
      }
    });

    test('what is left on the ground: waves, fire, pieces and slime', () {
      // To both sides, and one can jump over them.
      final waves = after(Fighter.brick, Press.special, 40, far: 200);
      expect(waves.bodies[1].harm, harm(Attack.wave, Fighter.brick));
      final fire = after(Fighter.graoully, below, 50, far: 700);
      expect(fire.shots.map((s) => s.what), [Attack.embers, Attack.embers, Attack.embers]);
      fire.bodies[1]
        ..x = fire.shots.first.x
        ..y = -34 * one
        ..vx = 0;
      run(fire, 2);
      expect(fire.bodies[1].harm, harm(Attack.embers, Fighter.graoully));
      run(fire, 130);
      expect(fire.shots, isEmpty);
      final pieces = after(Fighter.faience, below, 90, far: 700);
      expect(pieces.shots.where((s) => s.what == Attack.bits && s.vx == 0), hasLength(4));
      final slime = after(Fighter.blob, below, 80, far: 480);
      slime.bodies[1]
        ..x = slime.shots.single.x
        ..y = -34 * one;
      run(slime, 1);
      expect((slime.bodies[1].stinks > 0, slime.bodies[1].harm), (true, 0));
    });

    test('a hit on the mirror comes back, stone hardly feels it, a puddle not at all', () {
      Brawl against(Fighter who, int what) {
        final g = close(Fighter.dot, who);
        g.bodies[1].facing = -1;
        run(g, 6, 0, what);
        run(g, 1, Press.hit);
        run(g, 9);
        return g;
      }

      var g = against(Fighter.hoop, below);
      expect((g.bodies[0].harm, g.bodies[1].harm), (harm(Attack.mirror, Fighter.hoop), 0));
      g = against(Fighter.brick, below);
      expect((g.bodies[1].harm, g.bodies[1].stun, g.bodies[1].vx), (1, 0, 0));
      g = against(Fighter.blob, Press.special);
      expect(g.bodies[1].harm, 0);
    });

    test('shots: through the hole, and back from the spinning top', () {
      expect(after(Fighter.spike, Press.special, 60, other: Fighter.hoop, far: 200).bodies[1].harm, 0);
      final g = close(Fighter.spike, Fighter.whirl);
      g.bodies[1].x = 260 * one;
      run(g, 1, Press.special);
      run(g, 12);
      run(g, 1, 0, Press.special);
      run(g, 60);
      expect((g.bodies[0].harm, g.bodies[1].harm), (harm(Attack.shot, Fighter.whirl), 0));
    });

    test('a star jumps four times', () {
      final g = two(Fighter.twinkle);
      for (var i = 0; i < 5; i++) {
        run(g, 1, Press.jump);
        run(g, 8);
      }
      expect(g.bodies[0].jumps, 0);
      expect(g.bodies[0].y, lessThan(-400 * one));
    });
  });

  test('each has its own four hits, and all of them hit', () {
    expect({for (final f in Fighter.values) ...[f.jab, f.side, f.up, f.down]}, hasLength(4 * Fighter.values.length));
    for (final f in Fighter.values) {
      for (final (attack, press, x, y) in [(f.jab, Press.hit, 55, 0), (f.side, Press.right | Press.hit, 75, 0), (f.up, Press.up | Press.hit, 10, -95), (f.down, Press.down | Press.hit, 20, 80)]) {
        final g = Brawl([f, Fighter.dot], seed: 5);
        // In the air, where there is room below.
        g.bodies[0]
          ..x = 0
          ..y = -500 * one
          ..facing = 1
          ..ground = false;
        run(g, 1, press);
        for (var i = 0; i < 40 && g.bodies[1].harm == 0; i++) {
          final a = g.bodies[0];
          g.bodies[1]
            ..x = a.x + x * one
            ..y = a.y + y * one
            ..vx = 0
            ..vy = 0;
          run(g, 1);
        }
        expect(g.bodies[1].harm, harm(attack, f), reason: '${f.title} ${attack.name}');
      }
    }
  });

  test('with a flick it is a smash: stronger, slower, and stronger still when held', () {
    expect({for (final f in Fighter.values) ...[f.smashSide, f.smashUp, f.smashDown, f.aside]}, hasLength(4 * Fighter.values.length));
    /// How far the other flies, and what hit them.
    (Attack?, int) flies(Fighter f, int way, {required bool flick, int held = 1}) {
      final g = Brawl([f, Fighter.dot], seed: 5), a = g.bodies[0], b = g.bodies[1];
      a
        ..x = 0
        ..facing = 1;
      b.x = 700 * one;
      if (!flick) run(g, 9, way);
      a
        ..x = 0
        ..vx = 0;
      run(g, 1, way | Press.hit);
      final attack = a.attack;
      for (var i = 0; i < 160 && b.harm == 0; i++) {
        b
          ..x = a.x + (attack!.x + 20) * one
          ..y = a.y + min(0, attack.y) * one
          ..vx = 0
          ..vy = 0
          ..harm = 0;
        run(g, 1, i < held ? way | Press.hit : 0);
      }
      return (attack, b.vx.abs() + b.vy.abs());
    }

    for (final f in Fighter.values) {
      for (final (way, smash, tilt) in [(Press.right, f.smashSide, f.side), (Press.up, f.smashUp, f.up), (Press.down, f.smashDown, f.down)]) {
        final quick = flies(f, way, flick: false), hard = flies(f, way, flick: true), held = flies(f, way, flick: true, held: 60);
        expect((quick.$1, hard.$1, held.$1), (tilt, smash, smash), reason: f.title);
        expect(smash.before, greaterThan(tilt.before), reason: smash.name);
        expect(held.$2, greaterThan(hard.$2 * 5 ~/ 4), reason: smash.name);
        // Those that hit again and again finish with the last one.
        if (smash.again == 0 && way != Press.down) expect(hard.$2, greaterThan(quick.$2), reason: smash.name);
      }
    }
    // Not in the air.
    final g = two(), b = g.bodies[0]
      ..y = -300 * one
      ..ground = false;
    run(g, 1, Press.right | Press.hit);
    expect(b.attack, Fighter.dot.side);
  });

  test('to a side everybody has another special, in the air once', () {
    for (final f in Fighter.values) {
      final g = close(f);
      // The flask comes down further away.
      g.bodies[1].x = (f == Fighter.blob ? 230 : 130) * one;
      run(g, 1, Press.right | Press.special);
      expect(g.bodies[0].attack, f.aside);
      run(g, 70);
      expect(g.bodies[1].harm, greaterThan(0), reason: f.title);
      final h = two(f), b = h.bodies[0]
        ..y = -700 * one
        ..ground = false;
      var times = 0;
      for (var i = 0; i < 90 && !b.ground; i++) {
        final was = b.attack;
        run(h, 1, i.isEven ? Press.right | Press.special : 0);
        if (was == null && b.attack == f.aside) times++;
        b.x = 0;
      }
      expect(times, 1, reason: f.title);
    }
  });

  test('a special that is held gets stronger, and waits for that', () {
    for (final f in Fighter.values) {
      final harms = <int>[];
      for (final held in [1, 30, 200]) {
        final g = Brawl([f, Fighter.brick], seed: 5);
        g.bodies[0]
          ..x = 0
          ..facing = 1;
        g.bodies[1].x = 70 * one;
        for (var i = 0; i < 260 && g.bodies[1].harm == 0; i++) {
          g.step([i < held ? Press.special : 0, 0]);
          if (held == 200 && i < 40) expect((g.bodies[0].loads, g.bodies[1].harm), (i > 3, 0), reason: '${f.title} $i');
        }
        harms.add(g.bodies[1].harm);
      }
      expect(harms[0], greaterThan(0), reason: f.title);
      expect(harms[1], greaterThan(harms[0]), reason: f.title);
      expect(harms[2], greaterThan(harms[1]), reason: f.title);
    }
  });

  test('everybody gets back from far out, each in its own way', () {
    expect({for (final f in Fighter.values) f.rise}, hasLength(Fighter.values.length));
    for (final f in Fighter.values) {
      final g = two(f, Fighter.dot), b = g.bodies[0]
        ..x = 700 * one
        ..y = 60 * one
        ..facing = -1
        ..jumps = 1
        ..ground = false;
      for (var i = 0; i < 260 && !b.ground; i++) {
        final press = b.hang > 0 ? (i.isEven ? Press.jump : 0) : Press.left | (i == 2 ? Press.jump : i == 26 ? Press.up | Press.special : i > 26 && i < 90 ? Press.up : 0);
        g.step([press, 0]);
      }
      expect((b.lives, b.ground), (Brawl.livesAtStart, true), reason: f.title);
    }
  });

  test('the edge: holds who falls past it, and lets go', () {
    Brawl there() {
      final g = two(), b = g.bodies[0]
        ..x = 545 * one
        ..y = -60 * one
        ..jumps = 0
        ..ground = false;
      for (var i = 0; i < 60 && b.hang == 0; i++) {
        run(g, 1);
      }
      expect((b.hang > 0, b.jumps, b.facing), (true, 2, -1));
      return g;
    }

    var g = there();
    run(g, 1, Press.left);
    expect((g.bodies[0].ground, g.bodies[0].x < 520 * one), (true, true));
    g = there();
    run(g, 1, Press.jump);
    expect((g.bodies[0].hang, g.bodies[0].vy < 0), (0, true));
    g = there();
    run(g, 1, Press.hit);
    expect(g.bodies[0].attack, Fighter.dot.side);
    g = there();
    run(g, 1, Press.down);
    run(g, 20);
    expect(g.bodies[0].y, greaterThan(80 * one));
    // Not for ever, and a hit gets it off.
    g = there();
    run(g, 150);
    expect(g.bodies[0].hang, 0);
    g = there();
    g.bodies[0].safe = 0;
    g.bodies[1]
      ..x = 480 * one
      ..facing = 1;
    run(g, 1, 0, Press.down | Press.hit);
    run(g, 10);
    expect((g.bodies[0].hang, g.bodies[0].harm > 0), (0, true));
  });

  group('alone', () {
    test('long shot: the bag stays near for ten seconds, then flies', () {
      final g = Brawl.alone(Contest.longShot, Fighter.dot, seed: 1), me = g.bodies[0], bag = g.bodies[1];
      while (g.time < Brawl.beating) {
        // Runs to it and hits.
        final to = bag.x > me.x ? Press.right : Press.left;
        g.step([(bag.x - me.x).abs() > 70 * one ? to : g.time.isEven ? to | Press.hit : to, 0]);
      }
      expect(bag.harm, inInclusiveRange(40, 250));
      expect((bag.x ~/ one).abs(), lessThan(3000));
      expect((g.from, g.over, g.result), (null, false, 0));
      // Without another hit there is no result.
      final missed = g.copy();
      run(missed, Brawl.last);
      expect((missed.over, missed.result), (true, 0));
      for (var i = 0; g.from == null && i < 300; i++) {
        final to = bag.x > me.x ? Press.right : Press.left;
        g.step([(bag.x - me.x).abs() > 70 * one ? to : g.time.isEven ? to | Press.hit : to, 0]);
      }
      final harm = bag.harm;
      for (var i = 0; !g.over && i < 1200; i++) {
        g.step([Press.right | (i.isEven ? Press.hit : 0), 0]);
      }
      expect(g.over, true);
      expect(bag.harm, harm);
      expect(g.result ~/ Brawl.metre, inInclusiveRange(30, 800));
    });

    test('targets: a hit breaks them, falling costs only time', () {
      final g = Brawl.alone(Contest.targets, Fighter.spike, seed: 1), me = g.bodies[0];
      expect(g.targets, hasLength(10));
      me
        ..x = -430 * one
        ..facing = -1;
      run(g, 1, Press.hit);
      run(g, 12);
      expect(g.targets, hasLength(9));
      me
        ..y = 600 * one
        ..ground = false;
      run(g, 1);
      expect((me.lives, me.here, g.over), (Brawl.livesAtStart, false, false));
      run(g, 90);
      expect(me.here, true);
      g.targets.clear();
      expect((g.over, g.result), (true, g.time));
    });

    test('everybody can get at each of the targets', () {
      for (final f in Fighter.values) {
        for (final target in Brawl.alone(Contest.targets, f, seed: 1).targets) {
          var got = false;
          // From some places on the stage, with some ways to jump and hit.
          for (final from in [-510, -400, -285, -100, 0, 100, 285, 400, 510]) {
            for (final (jump, again, hit) in [for (final j in [0, 1, 2]) for (final a in [10, 18, 26]) for (final h in [4, 14, 24, 34, 46, 60]) (j, a, h)]) {
              if (got) break;
              final g = Brawl.alone(Contest.targets, f, seed: 1), me = g.bodies[0], way = target.$1 > from ? Press.right : Press.left;
              me.x = from * one;
              for (var i = 0; i < 110 && !got; i++) {
                var p = (target.$1 - me.x ~/ one).abs() > 40 ? way : 0;
                if (jump == 1 && (i == 1 || i == 1 + again)) p |= Press.jump;
                if (i == hit) p = Press.up | Press.special;
                if (i > hit + 14 && i % 12 == 0) p |= Press.hit;
                // Past the edge without getting hold of it.
                if (jump == 2 && me.x.abs() > 520 * one) p |= Press.down;
                g.step([p]);
                got = !g.targets.contains(target);
              }
            }
          }
          expect(got, true, reason: '${f.title} $target');
        }
      }
    });

    test('the horde: more and more, and one life', () {
      final g = Brawl.alone(Contest.horde, Fighter.dot, seed: 5);
      void run(Brawl g, int frames) {
        for (var i = 0; i < frames; i++) {
          g.step([for (final _ in g.bodies) 0]);
        }
      }

      expect(g.bodies, hasLength(2));
      for (var n = 1; n <= 3; n++) {
        run(g, 60);
        g.bodies[1].x = 2000 * one;
        run(g, 1);
        expect(g.knocked, n);
      }
      expect(g.bodies, hasLength(3));
      // They leave each other alone.
      run(g, 200);
      for (final b in g.bodies.skip(1)) {
        b
          ..x = 100 * one
          ..facing = 1
          ..safe = 0;
      }
      g.bodies[2].x = 160 * one;
      final harm = g.bodies[2].harm;
      g.step([0, Press.hit, 0]);
      run(g, 10);
      expect(g.bodies[2].harm, harm);
      g.bodies[0].x = 2000 * one;
      run(g, 1);
      expect((g.over, g.result), (true, 3));
    });
  });

  test('a result as a message, and back', () {
    const score = Score(Contest.longShot, Fighter.plank, 1720);
    expect(score.text(), '🏆 Long shot with Plank: 143.3 m\ndust-up: longShot, with: plank, result: 1720');
    final again = Score.parse(score.text())!;
    expect((again.contest, again.fighter, again.value), (Contest.longShot, Fighter.plank, 1720));
    expect(Score.parse('🏆 I won\nyes'), null);
    expect(Score.parse('🏆 Fight\ndust-up: fight, with: dot, result: 3'), null);
  });

  test('a cube lies where it fell, until somebody stands on it. Three at most', () {
    final g = two(Fighter.digger);
    g.bodies[0].x = -300 * one;
    g.bodies[1].x = 450 * one;
    for (var i = 0; i < 4; i++) {
      run(g, 1, Press.special);
      run(g, 60);
    }
    expect(g.shots, hasLength(3));
    final lies = g.shots.last;
    expect((lies.vx, lies.y), (0, 0));
    final x = lies.x;
    run(g, 30);
    expect(lies.x, x);
    g.bodies[1].x = x + 12 * one;
    run(g, 1);
    expect((g.bodies[1].harm, g.bodies[1].vx > 0), (harm(Attack.cube, Fighter.digger), true));
    expect(g.shots, hasLength(2));
    // Below the ground nobody gets at it.
    final d = close(Fighter.dot, Fighter.digger);
    run(d, 8, 0, Press.down | Press.special);
    run(d, 1, Press.hit);
    run(d, 10);
    expect(d.bodies[1].harm, 0);
    run(d, 30);
    expect(d.bodies[0].harm, harm(Attack.burrow, Fighter.digger));
  });

  test('the five from the east: a rod that pulls, fire, three jumps, a bundle and pieces', () {
    Brawl after(Fighter f, int press, int frames, {int far = 90}) {
      final g = close(f)..bodies[1].x = far * one;
      run(g, 1, press);
      run(g, frames);
      return g;
    }

    // The gnome's rod reaches far, and brings them back.
    final rod = after(Fighter.zwerg, Press.special, Attack.angling.before + 5, far: 130);
    expect((rod.bodies[1].harm, rod.bodies[1].vx < 0), (harm(Attack.angling, Fighter.zwerg), true));
    // Fire hurts for as long as one stands in it.
    expect(after(Fighter.graoully, Press.special, 40, far: 100).bodies[1].harm, greaterThan(harm(Attack.flame, Fighter.graoully)));
    // Three grains of salt, three pieces of a plate.
    expect(after(Fighter.pretzel, Press.special, Attack.salt.before + 1, far: 500).shots, hasLength(3));
    expect(after(Fighter.faience, Press.special, Attack.shards.before + 1, far: 500).shots, hasLength(3));
    // Somebody's baby comes down in an arc.
    final baby = after(Fighter.cigo, Press.special, Attack.bundle.before + 1, far: 500), y = baby.shots.single.y;
    run(baby, 8);
    expect(baby.shots.single.y, lessThan(y));
    // To burst costs something, and what is near a lot more.
    final burst = after(Fighter.faience, Press.special | Press.down, Attack.shatter.before + 3);
    expect(burst.bodies[0].harm, 9);
    expect(burst.bodies[1].harm, harm(Attack.shatter, Fighter.faience));
    // Nobody hits harder, and nobody weighs less.
    int hardest(Fighter f) => [f.smashSide, f.smashUp].map((a) => a.harm * f.might).reduce(max);
    for (final f in Fighter.values) {
      if (f == Fighter.faience) continue;
      expect((hardest(f) < hardest(Fighter.faience), f.weight > Fighter.faience.weight), (true, true), reason: f.title);
    }
  });

  test('a splash of wine: left is right for a while', () {
    final g = close(Fighter.shiraz)..bodies[1].x = 150 * one;
    run(g, 1, Press.special);
    for (var i = 0; i < 60 && g.bodies[1].tipsy == 0; i++) {
      run(g, 1);
    }
    expect(g.bodies[1].tipsy, greaterThan(90));
    g.bodies[1]
      ..x = 0
      ..vx = 0
      ..stun = 0;
    run(g, 20, 0, Press.right);
    expect(g.bodies[1].vx, lessThan(0));
    run(g, 100);
    run(g, 20, 0, Press.right);
    expect(g.bodies[1].vx, greaterThan(0));
  });

  group('places', () {
    Brawl at(Place place, [Fighter a = Fighter.dot]) => Brawl([a, Fighter.dot], seed: 5, place: place);

    test('the basket over Paris carries who stands in it', () {
      final g = at(Place.roofs), b = g.bodies[0];
      b
        ..x = g.balloon.$1 * one
        ..y = (g.balloon.$2 - Fighter.dot.foot - 30) * one
        ..ground = false;
      run(g, 30);
      final from = g.balloon;
      expect(b.ground, true);
      for (var i = 0; i < 1600; i++) {
        run(g, 1);
        expect((b.ground, b.y ~/ one + Fighter.dot.foot), (true, g.balloon.$2), reason: '$i');
      }
      run(g, 300);
      expect(g.balloon, isNot(from));
      expect((b.x ~/ one - g.balloon.$1).abs(), lessThan(76));
    });

    test('the whirlwind takes everybody up, and hurts nobody', () {
      final g = at(Place.outback);
      var top = 0;
      expect(g.devil, null);
      for (var i = 0; i < 17 * 60; i++) {
        run(g, 1);
        top = min(top, g.bodies[0].y);
      }
      expect(top, lessThan(-350 * one));
      expect([for (final b in g.bodies) (b.harm, b.lives)], [(0, 3), (0, 3)]);
    });

    test('a copy goes on the same in every place, with the computer', () {
      for (final place in Place.values) {
        BrawlTogether a = BrawlTogether([Fighter.gruyere, Fighter.kip], [Fighter.roo, Fighter.baton], skill: 2, seed: 4, place: place), b = a;
        for (var i = 0; i < 2500; i++) {
          if (i == 700) b = a.copy();
          a.step([i * 7 % 128, i * 5 % 128]);
          if (i >= 700) b.step([i * 7 % 128, i * 5 % 128]);
        }
        expect(b.check, a.check, reason: place.name);
      }
    });
  });

  test('who is near the cheese can hardly run, and smells for a while', () {
    int ran(Fighter other) {
      final g = close(other);
      run(g, 30, 0, Press.right);
      return g.bodies[1].x;
    }

    expect(ran(Fighter.gruyere), lessThan(ran(Fighter.brick)));
    final g = close(Fighter.gruyere)..bodies[1].x = 400 * one;
    run(g, 5);
    expect(g.bodies[1].stinks, 0);
    g.bodies[1].x = 80 * one;
    run(g, 1);
    g.bodies[1].x = 400 * one;
    run(g, 30);
    expect(g.bodies[1].stinks, greaterThan(0));
    expect(g.bodies[0].stinks, 0);
    run(g, 40);
    expect(g.bodies[1].stinks, 0);
  });

  test('nobody is far too strong', () async {
    // Side by side, since these are many.
    // A few at a time, so that the tests next to it get their turn.
    final left = [...Fighter.values], rounds = <List<({Fighter a, Fighter b, Fighter won})>>[], times = Platform.environment['SHOTS'] == null ? 2 : 5;
    await Future.wait([
      for (var i = 0; i < 4; i++)
        Future(() async {
          while (left.isNotEmpty) {
            final a = left.removeLast();
            rounds.add(await Isolate.run(() => _against(a, times)));
          }
        }),
    ]);
    final part = {
      for (final f in Fighter.values)
        f.title: () {
          final fights = [for (final round in rounds) for (final fight in round) if (fight.a == f || fight.b == f) fight];
          return fights.where((x) => x.won == f).length * 100 ~/ fights.length;
        }(),
    };
    // ignore: avoid_print
    if (Platform.environment['SHOTS'] != null) print('rror: $part');
    for (final MapEntry(:key, :value) in part.entries) {
      expect(value, inInclusiveRange(30, 70), reason: '$key $part');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('jumping out at the top costs nothing, being knocked there does', () {
    for (final (flung, lives) in [(false, 3), (true, 2)]) {
      final g = two();
      g.bodies[0]
        ..y = -830 * one
        ..ground = false
        ..flung = flung;
      run(g, 1);
      expect(g.bodies[0].lives, lives);
    }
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
      Brawl fresh() => Brawl([for (var i = 0; i < players; i++) Fighter.values[i % 8]], seed: 9);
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
      final who = [Fighter.values[seed % 8], Fighter.values[seed ~/ 3 % 8]];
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
    final g = Brawl([for (var i = 0; i < 8; i++) Fighter.values[i % 8]], seed: 2);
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

/// How [a] does against each of the others, a few times over.
List<({Fighter a, Fighter b, Fighter won})> _against(Fighter a, int times) => [
      for (final b in Fighter.values)
        if (a != b)
          for (var n = 0; n < times; n++)
            if (_fight(a, b, a.index * 1000 + b.index * 100 + n + 1) case final won?) (a: a, b: b, won: won),
    ];

/// Who wins, if they get that far within five minutes.
Fighter? _fight(Fighter a, Fighter b, int seed) {
  final g = Brawl([a, b], seed: seed), rivals = [Rival(0, skill: 2, seed: seed + 7), Rival(1, skill: 2, seed: seed + 8)];
  while (!g.over && g.time < 60 * 60 * 5) {
    g.step([for (final r in rivals) r.press(g)]);
  }
  return g.winner == null ? null : [a, b][g.winner!];
}
