import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/brawl.dart' show Fighter;
import '../../games/fast.dart';
import '../../games/football.dart';
import '../brawl/painter.dart';
import '../fast/sparks.dart';
import 'duel.dart';
import 'mate.dart';

/// The colors of the teams are those of these seats.
const teamSeats = [0, 4];

/// Up on the stick is towards the other goal, so for the game it is right for
/// the ones and left for the others.
int steer(int press, int team) {
  const bits = [(4, 2, 1), (1, 4, 8), (8, 1, 2), (2, 8, 4)];
  var now = press & 1008;
  // A quarter of a turn, too.
  if (press ~/ Football.angle case final a when a > 0) now |= ((a - 1 + (team == 0 ? 8 : 24)) % 32 + 1) * Football.angle;
  for (final (from, reds, blues) in bits) {
    if (press & from != 0) now |= team == 0 ? reds : blues;
  }
  return now;
}

/// Behind the player, looking at the goal they shoot at, and after the ball.
///
/// Places on the pitch are said as how [far] up it they are, how much to the
/// [right], and how high.
class PitchView extends Sparks {
  double _far = -200, _right = 0, _near = 1;
  bool _began = false;

  /// Who is steered, and for how long already.
  int _who = -1, _since = 0;
  final _depth = Expando<double>();
  Size _size = Size.zero;

  static const _tilt = 0.6;
  double get _high => 400 * _near;
  double get _eye => _far - 430 * _near;

  void watch(Football g, int me, List<Bang> bangs) {
    if (g.duel != null) return;
    _since = g.at[me] == _who ? _since + 1 : 0;
    _who = g.at[me];
    final p = g.players[g.self(me)], w = Football.way(p.team), b = g.ball;
    for (final bang in bangs) {
      final before = all.length;
      burst((x: bang.y * w, y: -24, power: bang.power, out: bang.out, seat: teamSeats[g.players[bang.seat].team]));
      for (final s in all.skip(before)) {
        _depth[s] = (bang.x * w).toDouble();
      }
    }
    follow(const []);
    final far = p.x * w / Football.one, right = p.y * w / Football.one, ahead = b.x * w / Football.one - far, side = b.y * w / Football.one - right;
    // Never without who holds the phone, and further up the pitch than behind.
    final toFar = (far + (ahead * 0.5).clamp(-230, 260)).clamp(140.0 - Football.wide, Football.wide - 280.0), toRight = (right + (side * 0.5).clamp(-260, 260)) * 0.8;
    final toNear = g.cheer > 0 ? 0.8 : p.charge > 0 ? 1.1 : p.role == 0 ? 1.55 : 1.3;
    final step = _began ? 0.08 : 1.0;
    _began = true;
    _far += (toFar - _far) * step;
    _right += (toRight - _right) * step;
    _near += (toNear - _near) * step;
  }

  /// How big a step is there.
  double scale(double far, [double high = 0]) => _size.height * 1.12 / max(30, (far - _eye) * cos(_tilt) + (_high - high) * sin(_tilt));

  /// Where that is on the screen.
  Offset at(double far, double right, [double high = 0]) {
    final k = scale(far, high);
    return Offset(_size.width / 2 + (right - _right) * k, _size.height * 0.6 + ((_high - high) * cos(_tilt) - (far - _eye) * sin(_tilt)) * k);
  }

  /// What is nearer than this is behind the eye.
  double get nearest => _eye - 170 * _near;

  @override
  void paint(Canvas canvas) {
    for (final s in all) {
      final far = _depth[s] ?? 0;
      if (far < nearest) continue;
      canvas.drawCircle(at(far, s.at.dx, -s.at.dy), s.size * s.life * scale(far), Paint()..color = s.color.withValues(alpha: s.life.clamp(0, 1)));
    }
  }
}

class PitchPainter extends CustomPainter {
  PitchPainter(this.game, this.view, {required this.names, required this.me, super.repaint});
  final Football game;
  final PitchView view;
  final List<String> names;
  final int me;

  late final int _way = Football.way(game.players[me].team);
  double _far(int x) => x * _way / Football.one;
  double _right(int y) => y * _way / Football.one;

  static const _dark = Color(0xff26352f);
  static const _long = Football.wide * 1.0, _half = Football.deep * 1.0, _mouth = Football.mouth * 1.0, _crowd = [Color(0xffffd166), Color(0xffef476f), Color(0xff06d6a0), Color(0xff8ecae6), Color(0xfff4f1de)];

  @override
  void paint(Canvas canvas, Size size) {
    if (game.duel case final duel?) return paintDuel(canvas, size, game, duel, me);
    view._size = size;
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = _dark)
      ..save()
      ..translate(sin(game.time * 1.9) * view.shake, cos(game.time * 2.3) * view.shake);
    _people(canvas);
    _pitch(canvas);
    _passes(canvas);
    // From the back to the front.
    final things = <(double, VoidCallback)>[
      for (final far in const [_long, -_long]) (far, () => _goal(canvas, far)),
      for (final (x, y) in game.crates) (x * _way * 1.0, () => _crate(canvas, x, y)),
      if (game.gold case (final x, final y)?) (x * _way * 1.0, () => _crate(canvas, x, y, gold: true)),
      for (final t in game.traps)
        if (t.gift == Gift.slime) (9999, () => _slime(canvas, t)) else if (t.gift == Gift.cube) (_far(t.x), () => _there(canvas, _far(t.x), _right(t.y), () => paintCube(canvas, const Offset(0, -20), 22, 0))) else (_far(t.x), () => _sign(canvas, t.gift.sign, _far(t.x), _right(t.y), 40, t.gift == Gift.bomb ? sin(pi * t.left / 40) * 70 : 0)),
      for (var i = 0; i < game.players.length; i++) (_far(game.players[i].x), () => _player(canvas, i)),
      (_far(game.ball.x), () => _ball(canvas)),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    for (final (far, draw) in things) {
      if (far > view.nearest) draw();
    }
    view.paint(canvas);
    canvas.restore();
    _map(canvas);
    // Where the ball is, when it isn't on the screen.
    final far = _far(game.ball.x), at = view.at(max(far, view.nearest), _right(game.ball.y));
    if (!(Offset.zero & size).contains(at)) emoji(canvas, '⚽', Offset(at.dx.clamp(24, size.width - 24), at.dy.clamp(24, size.height - 24)), 28);
  }

  /// Who gets the ball of the user when they pass now.
  int? get _target {
    final i = game.at[me];
    return i >= 0 && game.ball.by == i && game.cheer == 0 ? game.target(i) : null;
  }

  /// Dots on the grass, from the ball to there.
  void _passes(Canvas canvas) {
    final to = _target;
    if (to == null) return;
    final a = game.ball, b = game.players[to];
    for (var i = 1; i < 12; i++) {
      final t = (i + game.time * 0.04 % 1) / 12, far = _far(a.x) + (_far(b.x) - _far(a.x)) * t;
      if (far > view.nearest) canvas.drawCircle(view.at(far, _right(a.y) + (_right(b.y) - _right(a.y)) * t), 6 * view.scale(far), Paint()..color = const Color(0xccffe066));
    }
  }

  /// All of it from above, up where the goal is that one shoots at.
  void _map(Canvas canvas) {
    const k = 0.058, middle = Offset(44, 72);
    Offset at(int x, int y) => middle + Offset(_right(y), -_far(x)) * k;
    final all = Rect.fromCenter(center: middle, width: _half * 2 * k + 8, height: _long * 2 * k + 8);
    canvas
      ..drawRRect(RRect.fromRectAndRadius(all, const Radius.circular(6)), Paint()..color = const Color(0x99122018))
      ..drawLine(Offset(all.left, middle.dy), Offset(all.right, middle.dy), Paint()..color = Colors.white38);
    for (final (i, p) in game.players.indexed) {
      final to = at(p.x, p.y);
      if (i == game.at[me]) canvas.drawCircle(to, 5.5, Paint()..color = Colors.white);
      canvas.drawCircle(to, 3.6, Paint()..color = brawlColors[teamSeats[p.team]]);
    }
    canvas
      ..drawCircle(at(game.ball.x, game.ball.y), 3.4, Paint()..color = const Color(0xff1c1c1c))
      ..drawCircle(at(game.ball.x, game.ball.y), 2.4, Paint()..color = const Color(0xffffe066));
  }

  /// Lying on the grass, from one corner to the other.
  void _flat(Canvas canvas, double far, double right, double far2, double right2, Paint paint) {
    final a = max(far, view.nearest), b = max(far2, view.nearest);
    if (a == b) return;
    canvas.drawPath(Path()..addPolygon([view.at(a, right), view.at(b, right), view.at(b, right2), view.at(a, right2)], true), paint);
  }

  /// Standing on it.
  void _wall(Canvas canvas, double far, double right, double far2, double right2, double high, Paint paint) {
    final a = max(far, view.nearest), b = max(far2, view.nearest);
    if (a == view.nearest && b == view.nearest) return;
    canvas.drawPath(Path()..addPolygon([view.at(a, right), view.at(b, right2), view.at(b, right2, high), view.at(a, right, high)], true), paint);
  }

  void _people(Canvas canvas) {
    void one(int n, double far, double right, double high) {
      if (far < view.nearest) return;
      final hop = game.cheer > 0 ? sin(game.cheer * 0.3 + n * 1.7).abs() * 22 : 0.0, k = view.scale(far, high);
      canvas
        ..drawCircle(view.at(far, right, high + hop), 17 * k, Paint()..color = Color.lerp(_crowd[n * 7 % _crowd.length], _dark, 0.6)!)
        ..drawCircle(view.at(far, right, high + hop + 23), 11 * k, Paint()..color = Color.lerp(const [Color(0xffffdbac), Color(0xffc68642), Color(0xff8d5524)][n % 3], _dark, 0.6)!);
    }

    for (var row = 3; row >= 0; row--) {
      for (var i = -14; i <= 14; i++) {
        one(i + 42 + row * 5, _long + 110 + row * 40, i * 42.0 + row % 2 * 21, 34 + row * 44);
      }
    }
    for (var i = 42; i >= 0; i--) {
      for (final side in const [-1, 1]) {
        for (var row = 1; row >= 0; row--) {
          one(i * 3 + row + side + 1, i * 46.0 - _long - 40, side * (_half + 70 + row * 46), 30 + row * 40);
        }
      }
    }
  }

  void _pitch(Canvas canvas) {
    _flat(canvas, -_long - 70, -_half - 30, _long + 70, _half + 30, Paint()..color = const Color(0xff3f7a3f));
    const strip = _long / 9;
    for (var i = 0; i < 18; i++) {
      _flat(canvas, -_long + i * strip, -_half, -_long + (i + 1) * strip + 1, _half, Paint()..color = i.isEven ? const Color(0xff5aa856) : const Color(0xff4f994c));
    }
    final line = Paint()..color = Colors.white.withValues(alpha: 0.8);
    void box(double far, double right, double far2, double right2) {
      _flat(canvas, far, right, far2, right + 6, line);
      _flat(canvas, far, right2 - 6, far2, right2, line);
      _flat(canvas, far, right, far + 6, right2, line);
      _flat(canvas, far2 - 6, right, far2, right2, line);
    }

    box(-_long, -_half, _long, _half);
    for (final far in const [-_long, _long - Football.boxLong]) {
      _flat(canvas, far, -Football.boxHalf * 1.0, far + Football.boxLong, Football.boxHalf * 1.0, Paint()..color = const Color(0x22000000));
      box(far, -Football.boxHalf * 1.0, far + Football.boxLong, Football.boxHalf * 1.0);
    }
    _flat(canvas, -3, -_half, 3, _half, line);
    // Between two rings, and only what is before the eye.
    final ring = Path()..fillType = PathFillType.evenOdd;
    for (final r in const [89.0, 95.0]) {
      ring.addPolygon([for (var i = 0; i < 48; i++) view.at(max(cos(i * pi / 24) * r, view.nearest), sin(i * pi / 24) * r)], true);
    }
    canvas.drawPath(ring, line);
    // The boards around it.
    for (final side in const [-1, 1]) {
      for (var i = 0; i < 18; i++) {
        _wall(canvas, -_long + i * strip, side * (_half + 14), -_long + (i + 1) * strip, side * (_half + 14), 34, Paint()..color = i.isEven ? const Color(0xfff4f1de) : const Color(0xffffd166));
      }
      _wall(canvas, _long + 6, side * _mouth, _long + 6, side * (_half + 14), 34, Paint()..color = const Color(0xfff4f1de));
    }
  }

  void _goal(Canvas canvas, double far) {
    final side = far.sign, back = far + side * 62, color = brawlColors[teamSeats[side * _way < 0 ? 0 : 1]], k = view.scale(far);
    const high = 104.0;
    if (back < view.nearest) return;
    if (side > 0) _wall(canvas, back, -_mouth, back, _mouth, high * 0.8, Paint()..color = const Color(0x99182620));
    final net = Paint()..color = Colors.white38..strokeWidth = 1.2;
    for (var i = 0; i <= 14; i++) {
      final r = -_mouth + i * _mouth / 7;
      canvas
        ..drawLine(view.at(back, r), view.at(back, r, high * 0.8), net)
        ..drawLine(view.at(back, r, high * 0.8), view.at(far, r, high), net);
    }
    for (var i = 0; i <= 5; i++) {
      final h = high * i / 5;
      canvas
        ..drawLine(view.at(back, -_mouth, h * 0.8), view.at(back, _mouth, h * 0.8), net)
        ..drawLine(view.at(back, -_mouth, h * 0.8), view.at(far, -_mouth, h), net)
        ..drawLine(view.at(back, _mouth, h * 0.8), view.at(far, _mouth, h), net);
    }
    canvas.drawPath(
      Path()..addPolygon([view.at(far, -_mouth), view.at(far, -_mouth, high), view.at(far, _mouth, high), view.at(far, _mouth)], false),
      Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 11 * k..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round,
    );
  }

  /// Draws as if a step was as big as on the screen, with the place at zero.
  void _there(Canvas canvas, double far, double right, VoidCallback draw) {
    final at = view.at(far, right);
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(view.scale(far));
    draw();
    canvas.restore();
  }

  void _sign(Canvas canvas, String sign, double far, double right, double size, double high) => _there(canvas, far, right, () {
        canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: size, height: size * 0.4), Paint()..color = Colors.black26);
        emoji(canvas, sign, Offset(0, -size * 0.45 - high), size);
      });

  void _slime(Canvas canvas, Trap t) => _there(canvas, _far(t.x), _right(t.y), () {
        final color = brawlColors[teamSeats[game.players[t.by].team]].withValues(alpha: min(0.6, t.left / 60));
        canvas.scale(t.size / 85);
        for (final (x, y, r) in const [(0.0, 0.0, 85.0), (-52.0, 14.0, 44.0), (56.0, -10.0, 40.0)]) {
          canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: r * 2, height: r * 0.9), Paint()..color = color);
        }
        for (var i = 0; i < 4; i++) {
          canvas.drawCircle(Offset(i * 32.0 - 48, sin(game.time * 0.06 + i * 2) * 9), 7, Paint()..color = Colors.white30);
        }
      });

  void _crate(Canvas canvas, int x, int y, {bool gold = false}) => _there(canvas, x * _way * 1.0, y * _way * 1.0, () {
        final box = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, -30 + sin(game.time * 0.07 + x) * 5), width: 50, height: 50), const Radius.circular(10));
        if (gold) {
          canvas.scale(1.35);
          for (var i = 0; i < 8; i++) {
            final way = Offset.fromDirection(i * pi / 4 + game.time * 0.03);
            canvas.drawLine(box.center + way * 36, box.center + way * (52 + sin(game.time * 0.15 + i) * 6), Paint()..color = const Color(0xffffe066)..strokeWidth = 6..strokeCap = StrokeCap.round);
          }
        }
        canvas
          ..drawOval(Rect.fromCenter(center: Offset.zero, width: 50, height: 18), Paint()..color = Colors.black26)
          ..drawRRect(box, Paint()..color = const Color(0xffffc94d))
          ..drawRRect(box, Paint()..color = const Color(0xffa86f13)..style = PaintingStyle.stroke..strokeWidth = 4);
        emoji(canvas, gold ? '⭐' : '🎁', box.center, 30);
      });

  void _ball(Canvas canvas) {
    final b = game.ball, far = _far(b.x), right = _right(b.y), high = b.high > 0 && b.arc > 0 ? 4 * b.high * (b.arc - b.high) / b.arc / b.arc * min(b.arc * 2.6, 150) : 0.0;
    if (b.by < 0) {
      // Where it comes from, and where a high one comes down.
      for (var n = 1; n < 9; n++) {
        final x = _far(b.x - b.vx * n), y = _right(b.y - b.vy * n);
        if (high < 1 && x > view.nearest) canvas.drawCircle(view.at(x, y, 14), (15 - n * 1.4) * view.scale(x), Paint()..color = Colors.white.withValues(alpha: 0.4 - n * 0.04));
      }
      if (b.high > 4) {
        final x = _far(b.x + b.vx * b.high), y = _right(b.y + b.vy * b.high);
        if (x > view.nearest) _there(canvas, x, y, () => canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 40.0 + b.high * 1.6, height: 16 + b.high * 0.7), Paint()..color = const Color(0xffffe066)..style = PaintingStyle.stroke..strokeWidth = 6));
      }
    }
    _there(canvas, far, right, () {
      canvas
        ..scale(1.2)
        ..drawOval(Rect.fromCenter(center: Offset.zero, width: 30, height: 12), Paint()..color = Colors.black26)
        ..translate(0, -15 - high)
        ..rotate((b.x + b.y) / Football.one / 16);
      canvas
        ..drawCircle(Offset.zero, 16, Paint()..color = Colors.white)
        ..drawCircle(Offset.zero, 16, Paint()..color = const Color(0xff30363b)..style = PaintingStyle.stroke..strokeWidth = 2.5);
      for (var i = 0; i < 5; i++) {
        canvas.drawCircle(Offset.fromDirection(i * pi * 2 / 5, 11), 3.4, Paint()..color = const Color(0xff30363b));
      }
      canvas.drawCircle(Offset.zero, 4, Paint()..color = const Color(0xff30363b));
    });
  }

  void _player(Canvas canvas, int i) => _there(canvas, _far(game.players[i].x), _right(game.players[i].y), () {
        final p = game.players[i], round = p.fighter?.radius ?? p.mate?.radius ?? keeperRadius, tall = p.fighter?.foot ?? p.mate?.foot ?? keeperFoot, seat = teamSeats[p.team], color = brawlColors[seat], runs = p.vx.abs() + p.vy.abs() > 120, side = p.fy * _way, up = p.fx * _way;
        final foot = tall * 0.85, middle = -foot - 2;
        canvas
          ..scale(0.9)
          ..drawOval(Rect.fromCenter(center: Offset.zero, width: 60, height: 22), Paint()..color = Colors.black26)
          // Whose side it is on.
          ..drawOval(Rect.fromCenter(center: Offset.zero, width: 68, height: 26), Paint()..color = color.withValues(alpha: 0.45))
          ..drawOval(Rect.fromCenter(center: Offset.zero, width: 68, height: 26), Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 6);
        final by = game.at.indexOf(i);
        if (i == _target) canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 92, height: 38), Paint()..color = const Color(0xffffe066)..style = PaintingStyle.stroke..strokeWidth = 7);
        if (by == me) canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 84, height: 34), Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 4);
        if (by == me && view._since < 24) {
          // Look, here: another one is steered now.
          final t = view._since / 24;
          canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 84 + 150 * (1 - t), height: 34 + 60 * (1 - t)), Paint()..color = Colors.white.withValues(alpha: t)..style = PaintingStyle.stroke..strokeWidth = 7);
        }
        if (by == me && p.breath < Football.lungs) {
          canvas
            ..drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-32, 24, 64, 9), const Radius.circular(5)), Paint()..color = Colors.black45)
            ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-32, 24, 64 * max(0, p.breath) / Football.lungs, 9), const Radius.circular(5)), Paint()..color = const Color(0xff7fe3ff));
        }
        if (p.gold > 0) {
          // Blinks when it's nearly over.
          final light = p.gold < 120 && p.gold ~/ 8 % 2 == 0 ? 0.25 : 0.85;
          for (var n = 0; n < 7; n++) {
            final up = (game.time * 0.02 + n / 7) % 1;
            canvas.drawCircle(Offset(cos(n * 2.4) * 40, -up * 110), 7 * (1 - up) + 2, Paint()..color = const Color(0xffffd23f).withValues(alpha: light * (1 - up * 0.6)));
          }
          canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: 100, height: 42), Paint()..color = const Color(0xffffd23f).withValues(alpha: light)..style = PaintingStyle.stroke..strokeWidth = 7);
        }
        if (p.quick > 20) {
          for (var n = -1; n < 2; n++) {
            canvas.drawLine(Offset(n * 18.0 - side * 22, up * 12.0), Offset(n * 18.0 - side * 46, up * 34.0), Paint()..color = const Color(0xffffe066)..strokeWidth = 5..strokeCap = StrokeCap.round);
          }
        }
        final floats = p.trick > 0 && p.fighter == Fighter.twinkle ? sin(pi * p.trick / 65) * 75 : p.trick > 0 && p.fighter == Fighter.cigo ? sin(pi * p.trick / 55) * 85 : p.trick > 0 && p.fighter == Fighter.roo ? sin(pi * p.trick / 26) * 95 : 0.0;
        if (p.trick > 0 && p.fighter == Fighter.whirl) {
          for (var n = 0; n < 4; n++) {
            canvas.drawOval(Rect.fromCenter(center: Offset(sin(game.time * 0.5 + n) * 8, -n * 22.0), width: 70 + n * 34, height: 24 + n * 9), Paint()..color = Colors.white60..style = PaintingStyle.stroke..strokeWidth = 4);
          }
        }
        final hop = floats + (runs && p.stands ? sin(game.time * 0.45 + i).abs() * 7 : 0) + (game.cheer > 0 && p.team == game.players[game.scorer].team ? sin(game.cheer * 0.25 + i).abs() * 30 : 0);
        canvas
          ..save()
          ..translate(0, middle - hop);
        if (p.down > 0) {
          canvas
            ..translate(0, foot * 0.4)
            ..rotate(pi / 2 * (i.isEven ? -1 : 1));
        } else if (p.trick > 0 && p.fighter == Fighter.dot) {
          canvas.rotate(p.trick * 0.5);
        } else if (p.trick > 0 && p.fighter == Fighter.plank) {
          canvas.rotate((side == 0 ? 1 : side) * sin(pi * p.trick / 20) * 1.4);
        } else if (p.lunge > 0) {
          canvas.rotate(side == 0 ? 0.3 * up : side * 0.75);
        }
        // Nobody knows where to, not even itself.
        if (p.trick > 0 && p.fighter == Fighter.shiraz) canvas.rotate(sin(p.trick * 0.45) * 0.5);
        canvas.scale(0.85);
        final t = game.time.toDouble(), cheers = game.cheer > 0 && p.team == game.players[game.scorer].team;
        final pose = p.down > 0 || p.ice > 0 || p.ring > 0
            ? Pose.hurt(p.down > 0 ? t : 0)
            : cheers
                ? Pose(lead: const Offset(0.1, -1.5), other: const Offset(-0.1, -1.7), mood: Mood.wild)
                : p.lunge > 0
                    ? const Pose(front: Offset(1.1, 0), back: Offset(-0.2, -0.1), lead: Offset(-0.3, -0.7), other: Offset(-0.5, -0.5), mood: Mood.wild)
                    : p.charge > 0
                        ? Pose.shoot(-p.charge / Football.charged)
                        : runs
                            ? Pose.run(t + i * 4)
                            : p.role == 0
                                ? const Pose(lead: Offset(0.4, -0.9), other: Offset(-0.4, -0.9), front: Offset(0.2, 0), back: Offset(-0.2, 0), squash: 0.05)
                                : Pose.stand(t + i * 20);
        if (p.mate case final mate?) {
          paintMate(canvas, mate, seat, facing: side < 0 ? -1 : 1, pose: pose, time: t);
        } else {
          paintFighter(canvas, p.fighter, seat, facing: side < 0 ? -1 : 1, pose: pose, time: t);
        }
        if (p.ice > 0) {
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: round * 2 + 26, height: tall * 2 + 24), const Radius.circular(12)), Paint()..color = const Color(0xaab8e6ff));
        }
        if (p.ring > 0) {
          for (final y in const [-12.0, 14.0]) {
            canvas.drawOval(Rect.fromCenter(center: Offset(0, y), width: round * 2 + 34, height: 26), Paint()..color = brawlColors[teamSeats[1 - p.team]]..style = PaintingStyle.stroke..strokeWidth = 9);
          }
        }
        canvas.restore();
        final top = Offset(0, middle - foot - 34);
        // What is the matter with it.
        final signs = [if (p.magnet > 0) '🧲', if (p.slow > 0 && p.knack != Knack.steady) '🐌', if (p.quick > 20) '⚡', if (p.down > 0 || p.ring > 0) '💫'];
        for (final (n, sign) in signs.indexed) {
          emoji(canvas, sign, top + Offset((n - (signs.length - 1) / 2) * 28, -8), 24);
        }
        if (by == me || i == _target) {
          // The one that is steered, and the one who gets the pass.
          final tip = top + Offset(0, (signs.isEmpty && p.charge == 0 ? 12 : -26) + sin(game.time * 0.18) * 5), big = by == me ? 1.0 : 0.75;
          final arrow = Path()..addPolygon([tip, tip + Offset(-22 * big, -26 * big), tip + Offset(22 * big, -26 * big)], true);
          canvas
            ..drawPath(arrow, Paint()..color = by == me ? Colors.white : const Color(0xffffe066))
            ..drawPath(arrow, Paint()..color = const Color(0xff2a2430)..style = PaintingStyle.stroke..strokeWidth = 5..strokeJoin = StrokeJoin.round);
        }
        if (p.charge > 0 || p.push > 6) {
          final full = p.charge > 0 ? p.charge / Football.charged : p.push / Football.pushed;
          canvas
            ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-32, top.dy - 6, 64, 10), const Radius.circular(5)), Paint()..color = Colors.black45)
            ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-32, top.dy - 6, 64 * full, 10), const Radius.circular(5)), Paint()..color = p.charge == Football.charged && p.power >= Football.full ? Colors.white : Color.lerp(const Color(0xffffe066), const Color(0xffe53935), p.charge > 0 ? full : 0)!);
        }
        final stands = by < 0 && i < game.seats && game.away(i);
        if ((p.bot || stands ? i : by) case final who when who >= 0 && who < names.length && names[who].isNotEmpty) nameTag(canvas, names[who], top - Offset(0, by == me ? 52 : 28), 20, color: color, away: stands ? game.time : null);
      });

  @override
  bool shouldRepaint(PitchPainter old) => true;
}
