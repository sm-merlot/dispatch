import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/fast.dart';
import '../../games/football.dart';
import '../brawl/painter.dart';
import '../fast/sparks.dart';

/// The colors of the teams are those of these seats.
const teamSeats = [0, 4];

/// Follows the ball.
class PitchView extends Sparks {
  Rect? camera;

  void watch(Football g, int me, double shape, List<Bang> bangs) {
    follow(bangs);
    final ball = Offset(g.ball.x / Football.one, g.ball.y / Football.one), p = g.players[me];
    // Where the ball is, and never without who holds the phone.
    final mine = Offset(p.x / Football.one, p.y / Football.one), d = (ball - mine) * 0.5;
    const deep = 640.0;
    final w = min(deep * shape, 1560.0), h = w / shape;
    final middle = mine + Offset(d.dx.clamp(-w * 0.34, w * 0.34), d.dy.clamp(-h * 0.34, h * 0.34));
    const field = Rect.fromLTRB(-Football.wide - 90, -Football.deep - 70, Football.wide + 90, Football.deep + 40);
    double within(double at, double half, double from, double to) => to - from <= half * 2 ? (from + to) / 2 : at.clamp(from + half, to - half);
    final to = Rect.fromCenter(center: Offset(within(middle.dx, w / 2, field.left, field.right), within(middle.dy, h / 2, field.top, field.bottom)), width: w, height: h);
    camera = camera == null ? to : Rect.lerp(camera, to, 0.09);
  }
}

class PitchPainter extends CustomPainter {
  PitchPainter(this.game, this.view, {required this.names, required this.me, super.repaint});
  final Football game;
  final PitchView view;
  final List<String> names;
  final int me;

  static Offset _at(int x, int y) => Offset(x / Football.one, y / Football.one);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xff2f4a3a));
    final camera = view.camera;
    if (camera == null) return;
    canvas
      ..save()
      ..translate(size.width / 2 + sin(game.time * 1.9) * view.shake, size.height / 2 + cos(game.time * 2.3) * view.shake)
      ..scale(size.width / camera.width)
      ..translate(-camera.center.dx, -camera.center.dy);
    _pitch(canvas);
    for (final (x, y) in game.crates) {
      final at = Offset(x.toDouble(), y + sin(game.time * 0.07 + x) * 4);
      canvas
        ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: 46, height: 46), const Radius.circular(9)), Paint()..color = const Color(0xffffc94d))
        ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: 46, height: 46), const Radius.circular(9)), Paint()..color = const Color(0xffa86f13)..style = PaintingStyle.stroke..strokeWidth = 4);
      emoji(canvas, '🎁', at, 28);
    }
    for (final t in game.traps) {
      emoji(canvas, t.gift.sign, _at(t.x, t.y) - Offset(0, t.gift == Gift.bomb ? sin(pi * t.left / 40) * 60 : 0), 34);
    }
    // Who is further down is in front, the ball too.
    final order = [for (var i = 0; i < game.players.length; i++) i]..sort((a, b) => game.players[a].y.compareTo(game.players[b].y));
    var ball = false;
    for (final i in order) {
      if (!ball && game.ball.y <= game.players[i].y) {
        ball = true;
        _ball(canvas);
      }
      _player(canvas, i);
    }
    if (!ball) _ball(canvas);
    view.paint(canvas);
    canvas.restore();
    // Where the ball is, when it isn't on the screen.
    final at = (_at(game.ball.x, game.ball.y) - camera.topLeft) * (size.width / camera.width);
    if (!(Offset.zero & size).contains(at)) emoji(canvas, '⚽', Offset(at.dx.clamp(20, size.width - 20), at.dy.clamp(20, size.height - 20)), 26);
  }

  void _pitch(Canvas canvas) {
    const w = Football.wide * 1.0, d = Football.deep * 1.0, m = Football.mouth * 1.0;
    const all = Rect.fromLTRB(-w, -d, w, d);
    canvas.drawRRect(RRect.fromRectAndRadius(all.inflate(22), const Radius.circular(26)), Paint()..color = const Color(0xffe8e2d2));
    for (var i = 0; i < 14; i++) {
      canvas.drawRect(Rect.fromLTWH(-w + i * 100, -d, 100.5, d * 2), Paint()..color = i.isEven ? const Color(0xff5aa856) : const Color(0xff529c4f));
    }
    final line = Paint()..color = Colors.white.withValues(alpha: 0.75)..style = PaintingStyle.stroke..strokeWidth = 5;
    canvas
      ..drawRect(all.deflate(4), line)
      ..drawLine(const Offset(0, -d), const Offset(0, d), line)
      ..drawCircle(Offset.zero, 92, line)
      ..drawRect(const Rect.fromLTRB(-w, -190, -w + 170, 190), line)
      ..drawRect(const Rect.fromLTRB(w - 170, -190, w, 190), line);
    for (final (side, color) in [(-1, brawlColors[teamSeats[0]]), (1, brawlColors[teamSeats[1]])]) {
      final goal = Rect.fromPoints(Offset(side * w, -m), Offset(side * (w + 62), m));
      canvas.drawRect(goal, Paint()..color = const Color(0xff24382c));
      final net = Paint()..color = Colors.white38..strokeWidth = 1.5;
      for (var i = 1; i < 14; i++) {
        final y = -m + i * m * 2 / 14;
        canvas.drawLine(Offset(goal.left, y), Offset(goal.right, y), net);
      }
      for (var i = 1; i < 5; i++) {
        final x = goal.left + i * 62 / 5;
        canvas.drawLine(Offset(x, -m), Offset(x, m), net);
      }
      canvas.drawRect(goal, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 8);
    }
  }

  void _ball(Canvas canvas) {
    final b = game.ball, ground = _at(b.x, b.y), high = b.high > 0 ? min(b.high, 24) * 2.4 : 0.0, at = ground - Offset(0, high + 4);
    canvas.drawOval(Rect.fromCenter(center: ground + const Offset(0, 9), width: 26, height: 10), Paint()..color = Colors.black26);
    if (b.magic case final magic?) {
      final color = brawlColors[magic.index];
      for (var i = 6; i > 0; i--) {
        canvas.drawCircle(at - Offset(b.vx / Football.one, b.vy / Football.one) * (i * 1.6), 25 - i * 2.4, Paint()..color = (i.isEven ? color : Colors.white).withValues(alpha: 0.5 - i * 0.06));
      }
      canvas.drawCircle(at, 24, Paint()..color = color.withValues(alpha: 0.6));
    }
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate((b.x + b.y) / Football.one / 16)
      ..drawCircle(Offset.zero, 14, Paint()..color = Colors.white)
      ..drawCircle(Offset.zero, 14, Paint()..color = const Color(0xff30363b)..style = PaintingStyle.stroke..strokeWidth = 2.5);
    for (var i = 0; i < 5; i++) {
      canvas.drawCircle(Offset.fromDirection(i * pi * 2 / 5, 9.5), 3, Paint()..color = const Color(0xff30363b));
    }
    canvas
      ..drawCircle(Offset.zero, 3.6, Paint()..color = const Color(0xff30363b))
      ..restore();
  }

  void _player(Canvas canvas, int i) {
    final p = game.players[i], at = _at(p.x, p.y), seat = teamSeats[p.team], color = brawlColors[seat], runs = p.vx.abs() + p.vy.abs() > 120;
    canvas.drawOval(Rect.fromCenter(center: at + const Offset(0, 24), width: 54, height: 20), Paint()..color = Colors.black26);
    if (i == me) {
      canvas.drawOval(Rect.fromCenter(center: at + const Offset(0, 22), width: 74, height: 34), Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 4);
    }
    if (p.quick > 20) {
      for (var n = 1; n < 4; n++) {
        canvas.drawLine(at - Offset(p.fx * (26.0 + n * 10), p.fy * 20 - 14.0 + n * 7), at - Offset(p.fx * (44.0 + n * 14), p.fy * 34 - 14.0 + n * 7), Paint()..color = const Color(0xffffe066)..strokeWidth = 4..strokeCap = StrokeCap.round);
      }
    }
    canvas
      ..save()
      ..translate(at.dx, at.dy - (runs && p.stands ? sin(game.time * 0.45 + i).abs() * 6 : 0) - (game.cheer > 0 && p.team == game.players[game.scorer].team ? sin(game.cheer * 0.25 + i).abs() * 26 : 0));
    if (p.down > 0) {
      canvas
        ..translate(0, 14)
        ..rotate(pi / 2 * (p.vx < 0 ? -1 : 1));
    } else if (p.lunge > 0) {
      canvas.rotate(p.fx * 0.7);
    }
    canvas.scale(0.78);
    paintFighter(canvas, p.fighter, seat, facing: p.fx < 0 ? -1 : 1);
    if (p.role == 0) {
      // Gloves.
      for (final s in const [-1, 1]) {
        canvas.drawCircle(Offset(s * (p.fighter.radius + 10), 4), 11, Paint()..color = const Color(0xffffe066));
      }
    }
    if (p.ice > 0) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: p.fighter.radius * 2 + 26, height: p.fighter.foot * 2 + 24), const Radius.circular(12)), Paint()..color = const Color(0xaab8e6ff));
    }
    canvas.restore();
    final top = at - Offset(0, p.fighter.foot * 0.78 + 14);
    if (p.magnet > 0) emoji(canvas, '🧲', top - const Offset(0, 8), 22);
    if (p.charge > 0) {
      canvas
        ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(top.dx - 30, top.dy - 6, 60, 9), const Radius.circular(5)), Paint()..color = Colors.black45)
        ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(top.dx - 30, top.dy - 6, 60 * p.charge / 45, 9), const Radius.circular(5)), Paint()..color = Color.lerp(const Color(0xffffe066), const Color(0xffe53935), p.charge / 45)!);
    }
    if (i < names.length && i != me && names[i].isNotEmpty) nameTag(canvas, names[i], top - const Offset(0, 26), 18, color);
  }

  @override
  bool shouldRepaint(PitchPainter old) => true;
}
