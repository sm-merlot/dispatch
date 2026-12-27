import 'dart:math';

import 'brawl.dart' show Fighter;
import 'fast.dart';
import 'table.dart' show Dice;

enum Mini {
  /// Who holds the bomb when it goes off is out.
  potato,

  /// The most tiles in one's own color.
  paint,

  /// Tiles break behind whoever walked on them.
  ice,

  /// Coins from the sky, and not only coins.
  coins,

  /// Shove the others off a platform that shrinks.
  shove,

  /// Only run while the light is green.
  light,
}

enum Phase { intro, play, result }

class Guy {
  Guy(this.fighter, {this.person = false});
  Guy._of(Guy o)
      : fighter = o.fighter, person = o.person, x = o.x, y = o.y, vx = o.vx, vy = o.vy, fx = o.fx, fy = o.fy, lunge = o.lunge, rest = o.rest, tipsy = o.tipsy,
        dizzy = o.dizzy, out = o.out, score = o.score, points = o.points, won = o.won, before = o.before, wait = o.wait, wish = o.wish;
  final Fighter fighter;

  /// Otherwise the computer plays.
  bool person;
  int x = 0, y = 0, vx = 0, vy = 0, fx = 1, fy = 0;

  /// Frames: in a dash, until the next one, and seeing stars.
  int lunge = 0, rest = 0, dizzy = 0;

  /// Frames that left is right, and up is down.
  int tipsy = 0;

  /// In which frame of this game it was out, or 0.
  int out = 0;

  /// In this game, altogether, and what this game brought.
  int score = 0, points = 0, won = 0;
  int before = 0;

  /// Of the computer: what it does until it thinks again.
  int wait = 0, wish = 0;
}

/// Falls from the sky, and lies there for a while.
class Drop {
  Drop(this.x, this.y, this.worth, this.left);
  final int x, y;

  /// 0 is a bomb.
  final int worth;

  /// It lands at [Party.lies].
  int left;
}

/// A few small games in a row, for one to eight. All are seen from above, with
/// the same stick and the same button. Each brings as many points as there are
/// others who did worse.
class Party implements Fast {
  /// With [bots], or else with as many of the computer as it takes to be four.
  /// [together], the computer helps out for who does nothing for long.
  Party(List<Fighter> people, {List<Fighter>? bots, required int rounds, required this.skill, required int seed, bool together = false}) : seats = people.length, _away = Standins(people.length, idle: together), _dice = Dice(seed) {
    guys.addAll([for (final f in people) Guy(f, person: true), for (final f in bots ?? const <Fighter>[]) Guy(f)]);
    final others = [...Fighter.values]..removeWhere(people.contains);
    _dice.shuffle(others);
    while (bots == null && guys.length < 4) {
      guys.add(Guy(others.removeLast()));
    }
    final all = [...Mini.values];
    _dice.shuffle(all);
    games.addAll(all.take(rounds));
    _begin();
  }
  Party._(this.seats, this.skill, this._dice, this._away);

  static const one = 256, tile = 100, across = 13, down = 7, wide = across * tile, high = down * tile;
  static const intro = 210, results = 210, cracks = 70, hole = 1000, lies = 300, body = 30;

  /// The line to run to, and where they begin.
  static const goal = wide - 110, start = 90;

  final int skill, seats;
  final Standins _away;
  final Dice _dice;
  final guys = <Guy>[];
  final games = <Mini>[];
  int round = 0;
  Phase phase = Phase.intro;

  /// Frames of this phase.
  int time = 0;

  /// For each tile: who painted it, or how long it is cracking.
  final floor = List.filled(across * down, 0);
  final drops = <Drop>[];

  /// Who has the bomb, and until when; not back at once.
  int holder = -1, fuse = 0, _passed = 0;

  /// Frames until the light changes, and whether it is red.
  int turn = 0;
  bool red = false;

  /// For how long already: at first it looks away.
  int _seen = 0;

  Mini get game => games[round];
  bool get amber => !red && turn <= 30;

  /// Of the platform.
  int get radius => max(0, 335 - max(0, time - 240) ~/ 9);

  /// How long this game may take, or null where the end comes by itself.
  int? get lasts => switch (game) { Mini.paint || Mini.coins => 30 * Fast.perSecond, Mini.light => 50 * Fast.perSecond, _ => null };

  @override
  final bangs = <Bang>[];
  @override
  bool get over => round == games.length - 1 && phase == Phase.result && time >= results;

  /// Who has the most points.
  List<int> get winners {
    final most = guys.map((g) => g.points).reduce(max);
    return [for (final (i, g) in guys.indexed) if (g.points == most) i];
  }

  @override
  Party copy() {
    final p = Party._(seats, skill, Dice(_dice.state), _away.copy())
      ..guys.addAll([for (final g in guys) Guy._of(g)])
      ..games.addAll(games)
      ..round = round
      ..phase = phase
      ..time = time
      ..drops.addAll([for (final d in drops) Drop(d.x, d.y, d.worth, d.left)])
      ..holder = holder
      ..fuse = fuse
      .._passed = _passed
      ..turn = turn
      ..red = red
      .._seen = _seen;
    p.floor.setAll(0, floor);
    return p;
  }

  @override
  int get check {
    var n = time + round * 7919 + phase.index;
    void add(int v) => n = (n * 31 + v) & 0x3fffffff;
    for (final g in guys) {
      [g.x, g.y, g.vx, g.vy, g.out, g.score, g.points].forEach(add);
    }
    floor.forEach(add);
    [holder, fuse, turn, drops.length, _dice.state, _away.check].forEach(add);
    return n;
  }

  static int _root(int n) {
    if (n <= 0) return 0;
    var x = n, y = (x + 1) ~/ 2;
    while (y < x) {
      x = y;
      y = (x + n ~/ x) ~/ 2;
    }
    return x;
  }

  static int _far(int ax, int ay, int bx, int by) {
    final dx = (ax - bx) ~/ one, dy = (ay - by) ~/ one;
    return _root(dx * dx + dy * dy);
  }

  void _bang(Guy g, int power, {bool out = false}) => bangs.add((x: g.x ~/ one, y: g.y ~/ one, power: power, out: out, seat: guys.indexOf(g)));

  void _begin() {
    phase = Phase.intro;
    time = 0;
    floor.fillRange(0, floor.length, game == Mini.paint ? -1 : 0);
    drops.clear();
    holder = -1;
    red = false;
    _seen = 0;
    turn = 150;
    // In a circle, or side by side for the run.
    const ring = [(0, -200), (0, 200), (-260, 0), (260, 0), (-190, -140), (190, 140), (190, -140), (-190, 140)];
    for (final (i, g) in guys.indexed) {
      final (x, y) = game == Mini.light ? (start - wide ~/ 2, (i * 2 + 1) * high ~/ (guys.length * 2) - high ~/ 2) : ring[i];
      g
        ..x = (x + wide ~/ 2) * one
        ..y = (y + high ~/ 2) * one
        ..vx = 0
        ..vy = 0
        ..fx = x > 0 ? -1 : 1
        ..fy = 0
        ..lunge = 0
        ..rest = 0
        ..tipsy = 0
        ..dizzy = 0
        ..out = 0
        ..score = 0
        ..won = 0
        ..wait = 0
        ..wish = 0;
    }
  }

  @override
  bool away(int seat) => _away.away(seat);

  @override
  void step(List<int> presses) {
    bangs.clear();
    if (over) return;
    time++;
    _away.see(presses, busy: (s) => phase == Phase.play && guys[s].out == 0);
    switch (phase) {
      case Phase.intro:
        if (time < intro) return;
        phase = Phase.play;
        time = 0;
        if (game == Mini.potato) _give(_dice.next(guys.length));
      case Phase.play:
        for (final (i, g) in guys.indexed) {
          if (g.out == 0) _act(g, g.person && !away(i) ? presses[i] : _think(i, g));
        }
        _meet();
        switch (game) {
          case Mini.potato: _potato();
          case Mini.paint: _paint();
          case Mini.ice: _ice();
          case Mini.coins: _coins();
          case Mini.shove: _shove();
          case Mini.light: _light();
        }
        if (_done) _settle();
      case Phase.result:
        if (time < results || round == games.length - 1) return;
        round++;
        _begin();
    }
  }

  int get _in => guys.where((g) => g.out == 0).length;
  bool get _done => switch (game) {
        Mini.potato || Mini.ice || Mini.shove => _in < 2,
        Mini.light => time >= lasts! || _in == 0,
        _ => time >= lasts!,
      };

  void _settle() {
    // Who is still in did better than all who are out; in the run it's the
    // other way round, and there who got further did better.
    int mark(Guy g) => switch (game) {
          Mini.potato || Mini.ice || Mini.shove => g.out == 0 ? 1 << 30 : g.out,
          Mini.light => g.out == 0 ? g.x ~/ one : (1 << 30) - g.out,
          _ => g.score,
        };
    for (final g in guys) {
      g.won = guys.where((o) => mark(o) < mark(g)).length;
      g.points += g.won;
    }
    phase = Phase.result;
    time = 0;
  }

  void _drop(Guy g) {
    g.out = max(1, time);
    _bang(g, 6000, out: true);
  }

  void _act(Guy g, int press) {
    if (g.tipsy > 0) {
      g.tipsy--;
      press = press & ~15 | (press & 5) << 1 | (press & 10) >> 1;
    }
    final fresh = press & ~g.before, slides = game == Mini.shove;
    g.before = press;
    if (g.rest > 0) g.rest--;
    final wx = (press & 2 != 0 ? 1 : 0) - (press & 1 != 0 ? 1 : 0), wy = (press & 8 != 0 ? 1 : 0) - (press & 4 != 0 ? 1 : 0);
    if (g.dizzy > 0) {
      g
        ..dizzy -= 1
        ..vx = g.vx * 235 ~/ 256
        ..vy = g.vy * 235 ~/ 256;
    } else if (g.lunge > 0) {
      g.lunge--;
      // A square one stops where it wants.
      if (g.lunge == 0 && g.fighter == Fighter.digger) {
        g
          ..vx = 0
          ..vy = 0;
      }
      // Twisted: it comes back.
      if (g.lunge == 5 && g.fighter == Fighter.pretzel) {
        g
          ..vx = -g.vx
          ..vy = -g.vy;
      }
      if (g.fighter == Fighter.twinkle && (wx != 0 || wy != 0) && (wx != g.fx || wy != g.fy)) {
        final v = _root(g.vx * g.vx + g.vy * g.vy), d = wx != 0 && wy != 0 ? 181 : 256;
        g
          ..fx = wx
          ..fy = wy
          ..vx = wx * v * d ~/ 256
          ..vy = wy * v * d ~/ 256;
      }
    } else {
      if (wx != 0 || wy != 0) {
        g
          ..fx = wx
          ..fy = wy;
      }
      // The sticky one hardly slides.
      final v = switch (game) { Mini.light => 480, Mini.potato when guys[holder] == g => 1080, _ => 920 }, d = wx != 0 && wy != 0 ? 181 : 256, k = !slides ? 5 : g.fighter == Fighter.blob ? 9 : 22;
      g
        ..vx = (g.vx * k + wx * v * d ~/ 256 * 2) ~/ (k + 2)
        ..vy = (g.vy * k + wy * v * d ~/ 256 * 2) ~/ (k + 2);
      if (fresh & 32 != 0 && g.rest == 0) {
        final d = g.fx != 0 && g.fy != 0 ? 181 : 256, v = switch (game) { Mini.shove => 1500, Mini.light => 1300, Mini.ice => 3000, _ => 2000 } * switch (g.fighter) { Fighter.baton => 5, Fighter.cigo => 3, _ => 4 } ~/ 4;
        g
          ..lunge = switch (g.fighter) { Fighter.dot => 14, Fighter.cigo || Fighter.shizi => 20, Fighter.fiets || Fighter.tuktuk => 26, Fighter.melusine => 16, _ => 11 }
          ..rest = switch (g.fighter) { Fighter.spike => 44, Fighter.moka => 60 - min(30, time ~/ 60), _ => 60 }
          ..vx = g.fx * v * d ~/ 256
          ..vy = g.fy * v * d ~/ 256;
      }
    }
    g
      ..x += g.vx
      ..y += g.vy;
    if (slides) return;
    g
      ..x = g.x.clamp(body * one, (wide - body) * one)
      ..y = g.y.clamp(body * one, (high - body) * one);
  }

  /// Nobody stands in anybody else, and a dash hurts.
  void _meet() {
    for (var i = 0; i < guys.length; i++) {
      for (var j = i + 1; j < guys.length; j++) {
        final a = guys[i], b = guys[j];
        if (a.out > 0 || b.out > 0) continue;
        final far = _far(a.x, a.y, b.x, b.y);
        // Long arms, and a dash that goes right through.
        bool long(Guy g) => (g.fighter == Fighter.plank || g.fighter == Fighter.graoully) && g.lunge > 0;
        if (far >= body * 2 + (long(a) || long(b) ? 16 : 0)) continue;
        if (far >= body * 2) {
          final dx = (b.x - a.x) ~/ far, dy = (b.y - a.y) ~/ far;
          if (long(a)) _hit(a, b, dx, dy);
          if (long(b)) _hit(b, a, -dx, -dy);
          continue;
        }
        bool slips(Guy g) => g.fighter == Fighter.hoop && g.lunge > 0;
        final through = slips(a) || slips(b);
        final dx = far == 0 ? one : (b.x - a.x) ~/ far, dy = far == 0 ? 0 : (b.y - a.y) ~/ far, push = (body * 2 - far + 1) ~/ 2;
        if (!through) {
          a
            ..x -= dx * push
            ..y -= dy * push;
          b
            ..x += dx * push
            ..y += dy * push;
        }
        final hitsB = a.lunge > 0 && b.dizzy == 0, hitsA = b.lunge > 0 && a.dizzy == 0;
        if (hitsB) _hit(a, b, dx, dy);
        if (hitsA) _hit(b, a, -dx, -dy);
        if (a.lunge > 0 && !slips(a)) a.lunge = 1;
        if (b.lunge > 0 && !slips(b)) b.lunge = 1;
        if (game == Mini.potato && (holder == i || holder == j) && _passed == 0) {
          _bang(guys[holder], 1500);
          _give(holder == i ? j : i, fuse: fuse);
        }
      }
    }
  }

  void _hit(Guy by, Guy g, int dx, int dy) {
    // In the air nobody gets at it.
    if (g.dizzy > 0 || (g.fighter == Fighter.roo || g.fighter == Fighter.nessie || g.fighter == Fighter.dokkaebi) && g.lunge > 0) return;
    // Further on the slippery platform.
    final v = (game == Mini.shove ? 7 : 4) * (by.fighter == Fighter.whirl ? 4 : 3) ~/ (g.fighter == Fighter.brick ? 6 : 3);
    // On the hook it comes along, to the other side.
    if (by.fighter == Fighter.zwerg || by.fighter == Fighter.pho) {
      g
        ..x = by.x * 2 - g.x
        ..y = by.y * 2 - g.y;
    }
    final way = by.fighter == Fighter.zwerg || by.fighter == Fighter.pho ? -1 : 1, hard = switch (by.fighter) { Fighter.klomp || Fighter.toro || Fighter.kiwi || Fighter.bagh => 4, Fighter.pie || Fighter.medusa => 0, Fighter.yaga => 3, _ => by.fighter == Fighter.faience || g.fighter == Fighter.faience ? 3 : 2 };
    // Splashed away to the side.
    if (by.fighter == Fighter.bath) (dx, dy) = (-dy, dx);
    g
      ..vx = dx * v * way * hard ~/ 2
      ..vy = dy * v * way * hard ~/ 2
      ..lunge = 0
      ..dizzy = (game == Mini.shove ? 26 : 32) * (by.fighter == Fighter.kip || by.fighter == Fighter.pie || by.fighter == Fighter.medusa ? 3 : 2) ~/ (g.fighter == Fighter.brick || g.fighter == Fighter.nata || g.fighter == Fighter.daruma ? 4 : 2);
    // Too disgusted to dash.
    if (by.fighter == Fighter.gruyere || by.fighter == Fighter.poutine || by.fighter == Fighter.durian) g.rest = 150;
    // A face full of sweets.
    if (g.fighter == Fighter.pinata) by.tipsy = 90;
    // Straight on to the next one, or a headache.
    if (by.fighter == Fighter.freya) by.rest = 8;
    if (by.fighter == Fighter.toro) by.dizzy = 14;
    if (by.fighter == Fighter.shiraz || by.fighter == Fighter.tripel) g.tipsy = 150;
    if (game == Mini.coins && g.score > 0) g.score--;
    _bang(g, 1600);
  }

  void _give(int to, {int? fuse}) {
    holder = to;
    _passed = 34;
    this.fuse = fuse ?? 270 + _dice.next(210);
  }

  void _potato() {
    if (_passed > 0) _passed--;
    if (--fuse > 0) return;
    _drop(guys[holder]);
    final left = [for (final (i, g) in guys.indexed) if (g.out == 0) i];
    _give(left[_dice.next(left.length)]);
  }

  static int _tile(Guy g) => (g.y ~/ one ~/ tile).clamp(0, down - 1) * across + (g.x ~/ one ~/ tile).clamp(0, across - 1);

  void _paint() {
    for (final (i, g) in guys.indexed) {
      floor[_tile(g)] = i;
    }
    for (final (i, g) in guys.indexed) {
      g.score = floor.where((f) => f == i).length;
    }
  }

  void _ice() {
    for (var i = 0; i < floor.length; i++) {
      if (floor[i] > 0 && floor[i] < hole) floor[i] = floor[i] > cracks ? hole : floor[i] + 1;
    }
    for (final g in guys) {
      // Over a hole with a dash.
      if (g.out > 0 || g.lunge > 0) continue;
      final at = _tile(g);
      if (floor[at] >= hole) {
        _drop(g);
      } else if (floor[at] == 0) {
        floor[at] = 1;
      }
    }
  }

  void _coins() {
    if (time % max(9, 30 - guys.length * 3) == 0) {
      final kind = _dice.next(10);
      drops.add(Drop((_dice.next(across * 2 - 2) + 1) * tile ~/ 2 + tile ~/ 4, (_dice.next(down * 2 - 2) + 1) * tile ~/ 2 + tile ~/ 4, kind < 3 ? 0 : kind == 3 ? 3 : 1, lies + 55));
    }
    drops.removeWhere((d) {
      d.left--;
      if (d.left > lies) return false;
      if (d.worth == 0) {
        bangs.add((x: d.x, y: d.y, power: 4000, out: false, seat: 0));
        for (final g in guys) {
          final far = _far(g.x, g.y, d.x * one, d.y * one);
          if (far > 95) continue;
          g
            ..dizzy = 70
            ..lunge = 0
            ..vx = (g.x - d.x * one) * 5 ~/ max(20, far)
            ..vy = (g.y - d.y * one) * 5 ~/ max(20, far)
            ..score = max(0, g.score - 3);
        }
        return true;
      }
      for (final g in guys) {
        if (g.dizzy > 0 || _far(g.x, g.y, d.x * one, d.y * one) > 46) continue;
        g.score += d.worth;
        _bang(g, 700);
        return true;
      }
      return d.left <= 0;
    });
  }

  void _shove() {
    for (final g in guys) {
      if (g.out == 0 && _far(g.x, g.y, wide ~/ 2 * one, high ~/ 2 * one) > radius) _drop(g);
    }
  }

  void _light() {
    if (--turn <= 0) {
      red = !red;
      turn = red ? 70 + _dice.next(60) : 80 + _dice.next(130);
    }
    _seen = red ? _seen + 1 : 0;
    for (final g in guys) {
      if (g.out > 0) continue;
      if (g.x > goal * one) {
        // There, not out.
        g.out = time;
        _bang(g, 3000);
      } else if (g.dizzy == 0 && _seen > 14 && g.vx.abs() + g.vy.abs() > 170) {
        // Seen!
        g
          ..x = max(start * one, g.x - 260 * one)
          ..dizzy = 40
          ..lunge = 0
          ..vx = 0
          ..vy = 0;
        _bang(g, 2500);
      }
    }
  }

  int _to(Guy g, int x, int y, {int near = 14}) {
    final dx = x - g.x ~/ one, dy = y - g.y ~/ one;
    return (dx > near && dx.abs() * 5 > dy.abs() * 2 ? 2 : 0) | (dx < -near && dx.abs() * 5 > dy.abs() * 2 ? 1 : 0) | (dy > near && dy.abs() * 5 > dx.abs() * 2 ? 8 : 0) | (dy < -near && dy.abs() * 5 > dx.abs() * 2 ? 4 : 0);
  }

  int _think(int i, Guy g) {
    if (--g.wait > 0) return g.wish & ~32;
    g.wait = const [17, 10, 5][skill] + _dice.next(6);
    return g.wish = _wish(i, g);
  }

  int _wish(int i, Guy g) {
    final x = g.x ~/ one, y = g.y ~/ one;
    Guy? near;
    for (final o in guys) {
      if (o != g && o.out == 0 && (near == null || _far(o.x, o.y, g.x, g.y) < _far(near.x, near.y, g.x, g.y))) near = o;
    }
    final close = near == null ? 9999 : _far(near.x, near.y, g.x, g.y);
    switch (game) {
      case Mini.potato:
        if (holder == i) return near == null ? 0 : _to(g, near.x ~/ one, near.y ~/ one, near: 4) | (close < 190 && _dice.next(3) <= skill ? 32 : 0);
        final h = guys[holder], far = _far(h.x, h.y, g.x, g.y);
        if (far > 380) return _dice.next(3) == 0 ? _to(g, wide ~/ 2, high ~/ 2) : 0;
        // Away, but not into a corner.
        final ax = (x - h.x ~/ one) * 200 ~/ max(1, far) + (wide ~/ 2 - x) ~/ 4, ay = (y - h.y ~/ one) * 200 ~/ max(1, far) + (high ~/ 2 - y) ~/ 3;
        return _to(g, x + ax, y + ay) | (far < 110 && _dice.next(4) <= skill ? 32 : 0);
      case Mini.paint:
        var best = 0, least = 1 << 30;
        for (var t = 0; t < floor.length; t++) {
          if (floor[t] == i) continue;
          final tx = t % across * tile + tile ~/ 2, ty = t ~/ across * tile + tile ~/ 2, cost = _root((tx - x) * (tx - x) + (ty - y) * (ty - y)) + _dice.next(130 - skill * 40);
          if (cost < least) (best, least) = (t, cost);
        }
        return _to(g, best % across * tile + tile ~/ 2, best ~/ across * tile + tile ~/ 2) | (close < 100 && _dice.next(9) == 0 ? 32 : 0);
      case Mini.ice:
        final at = _tile(g), cx = at % across, cy = at ~/ across;
        bool whole(int tx, int ty) => tx >= 0 && ty >= 0 && tx < across && ty < down && floor[ty * across + tx] == 0;
        var best = -1, most = -1, jump = false;
        for (final reach in const [1, 2]) {
          for (var ty = -reach; ty <= reach; ty++) {
            for (var tx = -reach; tx <= reach; tx++) {
              if (!whole(cx + tx, cy + ty) || tx == 0 && ty == 0) continue;
              // As many ways on from there as possible; a dumb one sees less.
              var ways = _dice.next(8 - skill * 3) + (tx == 0 || ty == 0 ? 3 : 0) + (tx.sign == g.fx && ty.sign == g.fy ? 3 : 0);
              for (var n = 0; n < 9; n++) {
                if (whole(cx + tx + n % 3 - 1, cy + ty + n ~/ 3 - 1)) ways++;
              }
              if (ways > most) (best, most, jump) = ((cy + ty) * across + cx + tx, ways, reach == 2);
            }
          }
          if (best >= 0) break;
        }
        if (best < 0) return 0;
        return _to(g, best % across * tile + tile ~/ 2, best ~/ across * tile + tile ~/ 2, near: 6) | (jump ? 32 : 0);
      case Mini.coins:
        for (final d in drops) {
          if (d.worth == 0 && _far(g.x, g.y, d.x * one, d.y * one) < 120 && _dice.next(4) <= skill + 1) return _to(g, x * 2 - d.x + (x == d.x ? 50 : 0), y * 2 - d.y, near: 0);
        }
        Drop? best;
        var least = 1 << 30;
        for (final d in drops) {
          final cost = _far(g.x, g.y, d.x * one, d.y * one) - d.worth * 60 + _dice.next(120 - skill * 40);
          if (d.worth > 0 && cost < least) (best, least) = (d, cost);
        }
        return best == null ? _to(g, wide ~/ 2, high ~/ 2, near: 150) : _to(g, best.x, best.y) | (close < 90 && _dice.next(8) == 0 ? 32 : 0);
      case Mini.shove:
        final edge = radius - _far(g.x, g.y, wide ~/ 2 * one, high ~/ 2 * one);
        // Where it is going to be, as it slides.
        final sx = x + g.vx * 14 ~/ one, sy = y + g.vy * 14 ~/ one;
        if (near == null || edge < 75 + skill * 15 || _root((sx - wide ~/ 2) * (sx - wide ~/ 2) + (sy - high ~/ 2) * (sy - high ~/ 2)) > radius - 50) return _to(g, wide ~/ 2 - g.vx * 10 ~/ one, high ~/ 2 - g.vy * 10 ~/ one, near: 8);
        final outer = _far(near.x, near.y, wide ~/ 2 * one, high ~/ 2 * one) > radius - edge;
        return _to(g, near.x ~/ one, near.y ~/ one, near: 6) | (close < 140 && outer && _dice.next(4) <= skill + 1 ? 32 : 0);
      case Mini.light:
        if (red || amber && _dice.next(5) <= skill + 2) return 0;
        return 2 | (turn > 90 && _dice.next(12) <= skill ? 32 : 0);
    }
  }
}
