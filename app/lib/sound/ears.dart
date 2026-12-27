import '../games/brawl.dart';
import '../games/football.dart';
import '../games/kitchen.dart';
import '../games/party.dart';
import 'sounds.dart';

/// Hears a fast game: from what it looks like and how it looked the frame
/// before. The game itself knows nothing of sounds.
abstract class Ear {
  Ear._();
  static Ear? of(Fast game) => switch (game) {
        Brawl() || BrawlTogether() => _Fight(),
        Football() => _Pitch(),
        Kitchen() => _Cooks(),
        Party() => _Guests(),
        _ => null,
      };

  /// Once for each frame, for the one in this [seat].
  void hear(Fast game, List<Bang> bangs, int seat);

  /// Whether that one won, null when nobody did.
  bool? won(Fast game, int seat);

  /// What it was before, and keeps what it is now.
  final _before = <Object, int>{};
  int _was(Object what, int now) {
    final was = _before[what] ?? now;
    _before[what] = now;
    return was;
  }

  /// Others are softer than what the user does.
  static double _near(bool mine) => mine ? 1 : 0.5;
}

class _Fight extends Ear {
  _Fight() : super._();
  static Brawl _of(Fast game) => game is BrawlTogether ? game.fight : game as Brawl;

  @override
  void hear(Fast game, List<Bang> bangs, int seat) {
    final fight = _of(game);
    for (final b in bangs) {
      final side = b.x / 700, near = b.seat == seat ? 1.0 : 0.8;
      if (b.out) {
        sounds.play(Sfx.out, side: side);
      } else if (b.power >= 3500) {
        sounds.play(Sfx.smash, loud: near, side: side);
      } else {
        sounds.play(Sfx.hit, loud: near * (0.45 + b.power / 6000).clamp(0, 1), side: side);
      }
    }
    for (final (i, b) in fight.bodies.indexed) {
      final side = b.x / Brawl.one / 700, near = Ear._near(i == seat);
      final ground = b.ground ? 1 : 0, stood = _was((i, 'ground'), ground), jumps = _was((i, 'jumps'), b.jumps);
      final guard = _was((i, 'guard'), b.guard ? 1 : 0), dizzy = _was((i, 'dizzy'), b.dizzy), kind = b.attack?.index ?? -1, attack = _was((i, 'attack'), kind);
      if (!b.here || b.bag) continue;
      if (b.vy < 0 && b.stun == 0 && b.attack == null && (stood == 1 && ground == 0 || b.jumps < jumps)) sounds.play(Sfx.jump, loud: near * 0.8, side: side);
      if (stood == 0 && ground == 1) sounds.play(Sfx.land, loud: near * 0.7, side: side);
      if (b.guard && guard == 0) sounds.play(Sfx.shield, loud: near, side: side);
      if (b.dizzy > 0 && dizzy == 0) sounds.play(Sfx.burst, side: side);
      if (kind >= 0 && kind != attack) sounds.play([b.fighter.special, b.fighter.below, b.fighter.aside].contains(b.attack) ? Sfx.special : Sfx.swing, loud: near * 0.7, side: side);
    }
  }

  @override
  bool? won(Fast game, int seat) {
    final fight = _of(game);
    if (fight.contest != Contest.fight) return fight.result > 0;
    return fight.winner == null ? null : fight.winner == seat;
  }
}

class _Pitch extends Ear {
  _Pitch() : super._();
  bool _begun = false;

  @override
  void hear(Fast game, List<Bang> bangs, int seat) {
    final g = game as Football, ball = g.ball, side = ball.x / Football.one / Football.wide;
    final cheer = _was('cheer', g.cheer), goals = _was('goals', g.goals[0] + g.goals[1]);
    if (!_begun && g.time > 0 || cheer > 0 && g.cheer == 0) sounds.play(Sfx.whistle);
    _begun = _begun || g.time > 0;
    if (g.goals[0] + g.goals[1] > goals) {
      sounds.play(Sfx.cheer);
      if (g.cheer > 0) sounds.play(Sfx.whistle, loud: 0.7);
    }

    if (g.duel != null) {
      for (final b in bangs) {
        // Shot by shot, and which are saved. The goals are cheered for already.
        if (b.power == 6000) sounds.play(Sfx.special);
        if (b.power == 3000) sounds.play(Sfx.save);
      }
      final flying = g.duel!.shots.where((s) => g.duel!.age >= s.from).length;
      if (flying > _was('flying', flying)) sounds.play(Sfx.shot, loud: 0.8);
      return;
    }
    final speed = ball.vx.abs() + ball.vy.abs(), by = _was('by', ball.by), fast = _was('speed', speed);
    final wx = _was('vx', ball.vx), wy = _was('vy', ball.vy);
    var kicked = false;
    if (by >= 0 && ball.by < 0 && speed > 600) {
      kicked = true;
      sounds.play(speed > 5200 ? Sfx.shot : Sfx.kick, loud: (0.4 + speed / 9000).clamp(0, 1), side: side);
    } else if (ball.by >= 0 && by < 0 && g.players[ball.by].role == 0 && fast > 2500) {
      sounds.play(Sfx.save, side: side);
    } else if (ball.by < 0 && by < 0 && fast > 900 && (wx * ball.vx < 0 || wy * ball.vy < 0)) {
      sounds.play(Sfx.wall, loud: (fast / 6000).clamp(0.2, 0.9), side: side);
    }
    for (final b in bangs) {
      final at = b.x / Football.wide;
      if (b.power >= 6000 && b.power < 9000) {
        sounds.play(b.out ? Sfx.smash : Sfx.special, side: at);
      } else if (b.out && b.power < 9000) {
        sounds.play(Sfx.burst, side: at);
      } else if (!kicked && b.power < 6000) {
        sounds.play(Sfx.hit, loud: (0.35 + b.power / 5000).clamp(0, 1), side: at);
      }
    }
  }

  @override
  bool? won(Fast game, int seat) {
    final g = game as Football;
    return g.winner == null ? null : g.winner == g.players[seat].team;
  }
}

class _Cooks extends Ear {
  _Cooks() : super._();

  @override
  void hear(Fast game, List<Bang> bangs, int seat) {
    final g = game as Kitchen;
    final served = _was('served', g.served), missed = _was('missed', g.missed);
    if (g.served > served) sounds.play(Sfx.serve);
    if (g.missed > missed) sounds.play(Sfx.bad);
    for (final b in bangs) {
      final side = b.x / (Kitchen.wide * Kitchen.tile) * 2 - 1, near = Ear._near(b.seat == seat);
      if (b.power == 300) sounds.play(Sfx.chop, loud: near, side: side);
      if (b.power == 320) sounds.play(Sfx.swing, loud: near, side: side);
      if (b.power == 330) sounds.play(Sfx.place, loud: near, side: side);
      if (b.power == 310) sounds.play(Sfx.wash, loud: near, side: side);
      if (b.power == 200 && g.served == served) sounds.play(Sfx.pick, loud: near, side: side);
      if (b.power == 3500) sounds.play(Sfx.swing, side: side);
    }
    for (final (i, c) in g.cooks.indexed) {
      final side = c.x / Kitchen.one / (Kitchen.wide * Kitchen.tile) * 2 - 1;
      if (c.away > 0 && _was((i, 'away'), c.away) == 0) sounds.play(Sfx.splash, side: side);
      if (c.away == 0) _was((i, 'away'), 0);
      if (c.dash > _was((i, 'dash'), c.dash)) sounds.play(Sfx.swing, loud: 0.5 * Ear._near(i == seat), side: side);
    }
    g.things.forEach((at, thing) {
      final id = Thing.potOf(thing);
      if (id == null) return;
      final p = g.pots[id];
      if (p.count > _was(('pot', id), p.count)) sounds.play(Sfx.sizzle, side: _side(at));
      _cooking(('pot', id), at, ready: p.ready, burnt: p.burnt, left: p.done && !p.calm ? p.lasts - p.time : 0);
    });
    g.ovens.forEach((at, time) {
      final baking = g.things.containsKey(at);
      _cooking(('oven', at), at, ready: baking && g.isBaked(at), burnt: baking && g.isBurnt(at), left: baking && g.isBaked(at) ? Kitchen.baking + Kitchen.burning - time : 0);
    });
  }

  static double _side(int at) => at % Kitchen.wide / Kitchen.wide * 2 - 1;

  /// It says so for a while before, and once when it's too late.
  void _cooking(Object what, int at, {required bool ready, required bool burnt, required int left}) {
    if (_was((what, 'ready'), ready ? 1 : 0) == 0 && ready) sounds.play(Sfx.ready, side: _side(at));
    if (left > 0 && left < 4 * Fast.perSecond && left % 40 == 0) sounds.play(Sfx.tick, loud: 0.8, side: _side(at));
    if (_was((what, 'burnt'), burnt ? 1 : 0) == 0 && burnt) sounds.play(Sfx.burnt, side: _side(at));
  }

  @override
  bool? won(Fast game, int seat) => (game as Kitchen).stars > 0;
}

class _Guests extends Ear {
  _Guests() : super._();

  @override
  void hear(Fast game, List<Bang> bangs, int seat) {
    final g = game as Party;
    final phase = _was('phase', g.phase.index);
    if (g.phase == Phase.play && phase != Phase.play.index) sounds.play(Sfx.go);
    if (g.phase == Phase.result && phase == Phase.play.index) {
      final most = g.guys.map((o) => o.won).reduce((a, b) => a > b ? a : b);
      sounds.play(seat < g.guys.length && g.guys[seat].won == most ? Sfx.good : Sfx.over);
    }
    for (final b in bangs) {
      final side = b.x / Party.wide * 2 - 1, near = Ear._near(b.seat == seat);
      switch (b.power) {
        case 6000:
          sounds.play(g.game == Mini.potato ? Sfx.out : Sfx.splash, side: side);
        case 4000:
          sounds.play(Sfx.smash, side: side);
        case 700:
          sounds.play(Sfx.coin, loud: near, side: side);
        case 3000:
          sounds.play(Sfx.good, loud: near, side: side);
        case 2500:
          sounds.play(Sfx.bad, loud: near, side: side);
        case 1500:
          sounds.play(Sfx.pop, side: side);
        default:
          sounds.play(Sfx.hit, loud: near, side: side);
      }
    }
    if (_was('red', g.red ? 1 : 0) == 0 && g.red) sounds.play(Sfx.burnt);
    for (final (i, o) in g.guys.indexed) {
      if (o.lunge > _was((i, 'lunge'), o.lunge)) sounds.play(Sfx.swing, loud: 0.6 * Ear._near(i == seat), side: o.x / Party.one / Party.wide * 2 - 1);
    }
    // Faster and faster, until it goes off.
    if (g.phase == Phase.play && g.game == Mini.potato && g.holder >= 0 && g.fuse > 0 && g.fuse % (g.fuse < 90 ? 12 : 30) == 0) sounds.play(Sfx.tick, loud: 0.7);
  }

  @override
  bool? won(Fast game, int seat) => (game as Party).winners.contains(seat);
}
