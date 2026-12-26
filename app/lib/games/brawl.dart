import 'dart:math';

import 'table.dart' show Dice;

/// What is pressed, as bits. All that a device tells another about a fight.
abstract final class Press {
  static const left = 1, right = 2, up = 4, down = 8, jump = 16, hit = 32, special = 64;
}

/// Who one can fight as. Speeds are in 1/256 of a step for each frame, and a
/// hundred is the usual weight.
enum Fighter {
  dot('Dot', run: 1500, air: 1150, jump: 4500, fall: 190, weight: 100, radius: 34),
  spike('Spike', run: 1900, air: 1450, jump: 4800, fall: 205, weight: 80, radius: 31),
  brick('Brick', run: 1150, air: 900, jump: 4250, fall: 215, weight: 130, radius: 40);

  const Fighter(this.title, {required this.run, required this.air, required this.jump, required this.fall, required this.weight, required this.radius});
  final String title;
  final int run, air, jump, fall, weight, radius;
}

/// One way to hit. [x], [y] from the middle of who hits, forward and down;
/// [push] where it sends somebody, in 1/256.
enum Attack {
  jab(before: 3, on: 4, after: 9, x: 44, y: 0, size: 30, harm: 4, base: 900, growth: 13, push: (225, -120)),
  side(before: 8, on: 5, after: 16, x: 58, y: 0, size: 36, harm: 11, base: 1500, growth: 32, push: (215, -140)),
  up(before: 6, on: 6, after: 14, x: 8, y: -52, size: 38, harm: 9, base: 1500, growth: 28, push: (40, -253)),
  down(before: 7, on: 6, after: 16, x: 16, y: 46, size: 36, harm: 10, base: 1200, growth: 26, push: (90, 240)),
  rise(before: 2, on: 14, after: 6, x: 0, y: -20, size: 42, harm: 7, base: 1500, growth: 18, push: (90, -240)),
  dash(before: 6, on: 18, after: 16, x: 14, y: 0, size: 44, harm: 10, base: 1500, growth: 27, push: (200, -160)),
  slam(before: 10, on: 40, after: 18, x: 0, y: 26, size: 58, harm: 14, base: 1700, growth: 31, push: (170, -190)),
  shot(before: 10, on: 1, after: 14, x: 0, y: 0, size: 0, harm: 6, base: 1000, growth: 12, push: (240, -90));

  const Attack({required this.before, required this.on, required this.after, required this.x, required this.y, required this.size, required this.harm, required this.base, required this.growth, required this.push});

  /// Frames until it can hit, while it can, and until something else can be
  /// done.
  final int before, on, after;
  final int x, y, size, harm, base, growth;
  final (int, int) push;
  int get frames => before + on + after;
}

/// Something to stand on. The big one can't be jumped through.
typedef Ledge = ({int left, int right, int y, bool solid});

class Body {
  Body(this.fighter, this.x, this.y, this.facing);
  Body._of(Body o)
      : fighter = o.fighter, x = o.x, y = o.y, facing = o.facing, vx = o.vx, vy = o.vy, harm = o.harm, lives = o.lives, jumps = o.jumps,
        ground = o.ground, attack = o.attack, frame = o.frame, struck = o.struck, stun = o.stun, hold = o.hold, safe = o.safe, away = o.away,
        risen = o.risen, before = o.before, by = o.by, drop = o.drop;

  final Fighter fighter;

  /// In 1/256 steps, down is more.
  int x, y, facing;
  int vx = 0, vy = 0;

  /// The more, the further one flies.
  int harm = 0, lives = Brawl.livesAtStart, jumps = 2;
  bool ground = false;
  Attack? attack;

  /// Of the attack.
  int frame = 0;

  /// Bits of those that this attack has hit already.
  int struck = 0;

  /// Frames: can't do anything, stands still from a hit, can't be hurt, is not
  /// back yet, falls through what it stands on.
  int stun = 0, hold = 0, safe = 0, away = 0, drop = 0;
  bool risen = false;

  /// What was pressed the frame before.
  int before = 0;

  /// Who hit last.
  int by = -1;

  bool get gone => lives <= 0;
  bool get here => !gone && away == 0;
  bool get hits => attack != null && frame >= attack!.before && frame < attack!.before + attack!.on;
}

class Shot {
  Shot(this.by, this.x, this.y, this.vx, this.left);
  final int by;
  int x, y, vx, left;
}

/// For the eyes and ears only: a hit and how hard, or that somebody is out.
typedef Bang = ({int x, int y, int power, bool out, int seat});

/// A fight for up to eight. Only whole numbers, and everything follows from what
/// is pressed: so two devices that know the same presses see the same fight, and
/// one can go back to a [copy] when a press arrives late.
class Brawl {
  Brawl(List<Fighter> fighters, {required int seed})
      : _dice = Dice(seed),
        bodies = [
          for (final (i, f) in fighters.indexed)
            Body(f, _startOf(i, fighters.length), -f.radius * one, _startOf(i, fighters.length) <= 0 ? 1 : -1)..ground = true,
        ];
  Brawl._(this.bodies, this.shots, this.time, this._dice);

  static const one = 256, perSecond = 60, livesAtStart = 3, most = 8;
  static const ledges = <Ledge>[
    (left: -520, right: 520, y: 0, solid: true),
    (left: -400, right: -170, y: -165, solid: false),
    (left: 170, right: 400, y: -165, solid: false),
    (left: -120, right: 120, y: -320, solid: false),
  ];

  /// Beyond it one is out.
  static const wide = 960, high = -820, deep = 520;

  static int _startOf(int seat, int all) => all == 1 ? 0 : (-360 + 720 * seat ~/ (all - 1)) * one;

  final List<Body> bodies;
  List<Shot> shots = [];
  int time = 0;
  final Dice _dice;

  /// What the last frame did.
  final bangs = <Bang>[];

  Brawl copy() => Brawl._([for (final b in bodies) Body._of(b)], [for (final s in shots) Shot(s.by, s.x, s.y, s.vx, s.left)], time, Dice(_dice.state));

  /// To see whether two devices still agree.
  int get check {
    var n = time;
    void add(int v) => n = (n * 31 + v) & 0x3fffffff;
    for (final b in bodies) {
      [b.x, b.y, b.vx, b.vy, b.harm, b.lives, b.stun, b.frame].forEach(add);
    }
    for (final s in shots) {
      [s.x, s.y].forEach(add);
    }
    add(_dice.state);
    return n;
  }

  List<int> get standing => [for (final (i, b) in bodies.indexed) if (!b.gone) i];
  bool get over => standing.length < (bodies.length == 1 ? 1 : 2);

  /// Null while it goes on, or when the last ones went at the same time.
  int? get winner => over ? standing.firstOrNull : null;

  /// One frame, with what each presses.
  void step(List<int> presses) {
    bangs.clear();
    if (over) return;
    time++;
    for (final (i, b) in bodies.indexed) {
      _act(i, b, presses[i]);
    }
    _shoot();
    for (final (i, b) in bodies.indexed) {
      if (b.here && b.hits && b.hold == 0) _strike(i, b);
    }
    for (final (i, b) in bodies.indexed) {
      if (b.here && (b.x.abs() > wide * one || b.y < high * one || b.y > deep * one)) _lose(i, b);
    }
  }

  void _act(int seat, Body b, int press) {
    final fresh = press & ~b.before;
    b.before = press;
    if (b.gone) return;
    if (b.away > 0) {
      if (--b.away == 0) {
        b
          ..x = (_dice.next(5) - 2) * 90 * one
          ..y = -480 * one
          ..vx = 0
          ..vy = 0
          ..safe = 120;
      }
      return;
    }
    if (b.hold > 0) {
      b.hold--;
      // Not lost: a button pressed now counts afterwards.
      b.before &= ~fresh;
      return;
    }
    if (b.safe > 0) b.safe--;
    if (b.drop > 0) b.drop--;
    final f = b.fighter, way = (press & Press.right != 0 ? 1 : 0) - (press & Press.left != 0 ? 1 : 0);
    if (b.stun > 0) {
      b.stun--;
    } else {
      if (b.attack case final attack?) {
        b.frame++;
        if (b.frame >= attack.frames) b.attack = null;
      }
      if (b.attack == null) _choose(b, press, fresh, way);
      if (b.attack == null || !b.ground) _move(b, way, f);
      _during(seat, b);
    }
    // Slower by itself: quickly on the ground, hardly in the air.
    if (b.ground && (way == 0 || b.attack != null) && b.attack != Attack.dash) {
      b.vx = b.vx * 200 ~/ 256;
    } else if (b.stun > 0) {
      b.vx = b.vx * 251 ~/ 256;
    }
    if (!b.ground) b.vy = min(b.vy + f.fall, b.attack == Attack.slam ? 6400 : max(b.vy, press & Press.down != 0 && b.stun == 0 ? 4300 : 3000));
    _fly(b);
  }

  void _choose(Body b, int press, int fresh, int way) {
    if (way != 0) b.facing = way;
    if (fresh & Press.special != 0) {
      if (press & Press.up != 0) {
        if (b.risen) return;
        b.risen = true;
        _begin(b, Attack.rise);
      } else {
        _begin(b, switch (b.fighter) { Fighter.dot => Attack.dash, Fighter.spike => Attack.shot, Fighter.brick => Attack.slam });
      }
    } else if (fresh & Press.hit != 0) {
      _begin(b, press & Press.up != 0 ? Attack.up : press & Press.down != 0 ? Attack.down : way != 0 ? Attack.side : Attack.jab);
    } else if (fresh & Press.jump != 0 && b.jumps > 0) {
      b
        ..jumps -= 1
        ..vy = b.ground ? -b.fighter.jump : -b.fighter.jump * 230 ~/ 256
        ..ground = false;
    } else if (fresh & Press.down != 0 && b.ground && b.y + b.fighter.radius * one < 0) {
      b
        ..drop = 12
        ..ground = false;
    }
  }

  void _begin(Body b, Attack attack) => b
    ..attack = attack
    ..frame = 0
    ..struck = 0;

  void _move(Body b, int way, Fighter f) {
    if (way == 0) return;
    final most = b.ground ? f.run : f.air, by = b.ground ? 260 : 110;
    // Who flies faster than they can run isn't held back.
    if (b.vx * way < most) b.vx = way * min(b.vx * way + by, most);
  }

  /// What some attacks do besides hitting.
  void _during(int seat, Body b) {
    final first = b.attack != null && b.frame == b.attack!.before;
    switch (b.attack) {
      case Attack.rise when first:
        b
          ..vy = -5600
          ..vx = b.facing * 700
          ..ground = false;
      case Attack.dash when b.hits:
        b
          ..vx = b.facing * 3000
          ..vy = min(b.vy, 0);
      case Attack.slam when !b.hits && b.frame < Attack.slam.before:
        b
          ..vx = 0
          ..vy = b.ground ? -2600 : -900
          ..ground = false;
      case Attack.slam when first:
        b.vy = 6400;
      case Attack.slam when b.hits && b.ground:
        // It lands: that is the end of it.
        b.frame = Attack.slam.before + Attack.slam.on - 1;
      case Attack.shot when first:
        shots.add(Shot(seat, b.x + b.facing * 40 * one, b.y, b.facing * 2700, 70));
      default:
    }
  }

  void _fly(Body b) {
    final r = b.fighter.radius * one, foot = b.y + r;
    b.x += b.vx;
    b.y += b.vy;
    final wasOn = b.ground;
    b.ground = false;
    if (b.vy >= 0) {
      for (final l in ledges) {
        if (b.x < l.left * one || b.x > l.right * one || !l.solid && b.drop > 0) continue;
        final y = l.y * one;
        if (foot > y || b.y + r < y) continue;
        // Hit hard into the floor one bounces.
        if (b.stun > 0 && b.vy > 2600) {
          b
            ..y = y - r
            ..vy = -b.vy * 150 ~/ 256;
          return;
        }
        b
          ..y = y - r
          ..vy = 0
          ..ground = true
          ..jumps = 2
          ..risen = b.risen && b.attack == Attack.rise;
        return;
      }
    }
    // The big one is solid from the side and from below.
    final main = ledges.first, depth = 70 * one;
    if (b.y + r > main.y * one + one && b.y - r < main.y * one + depth && b.x.abs() < main.right * one + r) {
      if (foot - r > main.y * one + depth ~/ 2 && b.vy < 0 && b.x.abs() < main.right * one) {
        b
          ..y = main.y * one + depth + r
          ..vy = 0;
      } else if (b.x.abs() > main.right * one - r) {
        b
          ..x = b.x.sign * (main.right * one + r)
          ..vx = 0;
      }
    }
    // Who walks off an edge has one jump left.
    if (wasOn && b.jumps == 2) b.jumps = 1;
  }

  bool _touch(int ax, int ay, int ar, int bx, int by, int br) {
    final dx = (ax - bx) ~/ one, dy = (ay - by) ~/ one, r = ar + br;
    return dx * dx + dy * dy < r * r;
  }

  void _strike(int seat, Body b) {
    final a = b.attack!;
    if (a.size == 0) return;
    final x = b.x + b.facing * a.x * one, y = b.y + a.y * one;
    for (final (i, o) in bodies.indexed) {
      if (i == seat || b.struck & (1 << i) != 0 || !_touch(x, y, a.size, o.x, o.y, o.fighter.radius)) continue;
      // For those that go to all sides, away from the middle.
      final way = a == Attack.slam || a == Attack.rise ? (o.x == b.x ? b.facing : (o.x - b.x).sign) : b.facing;
      if (_hurt(i, o, seat, a, way)) {
        b
          ..struck |= 1 << i
          ..hold = 5;
      }
    }
  }

  void _shoot() {
    shots = [
      for (final s in shots)
        if (_flies(s)) s,
    ];
  }

  bool _flies(Shot s) {
    s.x += s.vx;
    if (--s.left <= 0) return false;
    for (final (i, o) in bodies.indexed) {
      if (i != s.by && _touch(s.x, s.y, 14, o.x, o.y, o.fighter.radius) && _hurt(i, o, s.by, Attack.shot, s.vx.sign)) return false;
    }
    return true;
  }

  bool _hurt(int seat, Body o, int by, Attack a, int way) {
    if (!o.here || o.safe > 0) return false;
    o.harm = min(o.harm + a.harm, 999);
    final power = (a.base + a.growth * o.harm) * 100 ~/ o.fighter.weight;
    o
      ..vx = way * power * a.push.$1 ~/ 256
      ..vy = power * a.push.$2 ~/ 256
      ..attack = null
      ..ground = false
      ..stun = min(8 + power ~/ 200, 70)
      ..hold = min(4 + power ~/ 900, 12)
      ..by = by;
    // From the floor one can't be sent into it.
    if (o.vy > 0 && ledges.any((l) => (o.y + o.fighter.radius * one - l.y * one).abs() < one * 2 && o.x.abs() < 520 * one)) o.vy = -o.vy * 3 ~/ 4;
    bangs.add((x: o.x ~/ one, y: o.y ~/ one, power: power, out: false, seat: seat));
    return true;
  }

  void _lose(int seat, Body b) {
    bangs.add((x: (b.x ~/ one).clamp(-wide, wide), y: (b.y ~/ one).clamp(high, deep), power: 9000, out: true, seat: seat));
    b
      ..lives -= 1
      ..harm = 0
      ..stun = 0
      ..hold = 0
      ..attack = null
      ..ground = false
      ..jumps = 2
      ..risen = false
      ..vx = 0
      ..vy = 0
      ..away = 75;
  }
}

/// Plays against somebody. [skill] from 0 to 2: how fast it notices, and how
/// often it does the right thing.
class Rival {
  Rival(this.seat, {required this.skill, required int seed}) : _dice = Dice(seed);
  final int seat, skill;
  final Dice _dice;
  int _press = 0, _wait = 0;

  int press(Brawl g) {
    // Buttons are let go again, or they count only once.
    if (--_wait > 0) return _press & (Press.left | Press.right | Press.up | Press.down);
    _wait = const [16, 9, 5][skill] + _dice.next(6);
    return _press = _think(g);
  }

  int _think(Brawl g) {
    final me = g.bodies[seat];
    if (!me.here) return 0;
    final x = me.x ~/ Brawl.one, y = me.y ~/ Brawl.one;
    // Back to the stage before anything else.
    if (x.abs() > 500 || y > 20) {
      final back = x > 0 ? Press.left : Press.right;
      if (me.vy < 0) return back;
      return back | (me.jumps > 0 ? Press.jump : Press.up | Press.special);
    }
    Body? near;
    for (final (i, o) in g.bodies.indexed) {
      if (i == seat || !o.here) continue;
      if (near == null || (o.x - me.x).abs() + (o.y - me.y).abs() < (near.x - me.x).abs() + (near.y - me.y).abs()) near = o;
    }
    if (near == null) return 0;
    final dx = near.x ~/ Brawl.one - x, dy = near.y ~/ Brawl.one - y, to = dx > 0 ? Press.right : Press.left;
    // Doesn't run after somebody into the abyss.
    if (near.x.abs() > 540 * Brawl.one) return x.abs() > 400 ? (x > 0 ? Press.left : Press.right) : 0;
    // Now and then it dreams.
    if (_dice.next(10) >= const [5, 7, 9][skill]) return _dice.next(3) == 0 ? to ^ (Press.left | Press.right) : 0;
    if (dx.abs() < 95 && dy.abs() < 50) return _dice.next(3) == 0 ? Press.hit : to | (_dice.next(5) == 0 ? Press.special : Press.hit);
    if (dx.abs() < 60 && dy < 0 && dy > -120) return Press.up | (_dice.next(4) == 0 ? Press.special : Press.hit);
    if (dx.abs() < 60 && dy > 0 && dy < 110) return Press.down | Press.hit;
    if (dy < -90 && me.jumps > 0 && me.vy >= 0) return to | Press.jump;
    if (dy > 90 && me.ground) return Press.down;
    if (dx.abs() > 260 && _dice.next(6) == 0 && x.abs() < 300) return to | Press.special;
    return to | (_dice.next(9) == 0 ? Press.jump : 0);
  }
}
