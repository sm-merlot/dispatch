import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/party.dart';
import '../brawl/painter.dart';
import '../fast/sparks.dart';

class PartyPainter extends CustomPainter {
  PartyPainter(this.game, this.sparks, {required this.names, required this.me, super.repaint});
  final Party game;
  final Sparks sparks;
  final List<String> names;
  final int me;

  static const _tile = Party.tile * 1.0;
  static const _all = Rect.fromLTWH(0, 0, Party.wide * 1.0, Party.high * 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final deep = switch (game.game) { Mini.ice => const Color(0xff1d5f86), Mini.shove => const Color(0xff3a2352), Mini.light => const Color(0xff36506b), _ => const Color(0xff44365f) };
    canvas.drawRect(Offset.zero & size, Paint()..color = deep);
    final scale = min(size.width / _all.width, (size.height - 58) / _all.height);
    canvas
      ..translate(min((size.width - _all.width * scale) / 2, max(8, size.width - _all.width * scale - 148)), 56)
      ..translate(sin(game.time * 1.9) * sparks.shake * scale, 0)
      ..scale(scale);
    switch (game.game) {
      case Mini.shove: _platform(canvas);
      case Mini.light: _track(canvas);
      default: _floor(canvas);
    }
    for (final d in game.drops) {
      _drop(canvas, d);
    }
    // Who is further down is in front.
    final order = [for (var i = 0; i < game.guys.length; i++) i]..sort((a, b) => game.guys[a].y.compareTo(game.guys[b].y));
    for (final i in order) {
      _guy(canvas, i);
    }
    sparks.paint(canvas);
  }

  void _floor(Canvas canvas) {
    final mini = game.game;
    for (var i = 0; i < game.floor.length; i++) {
      final x = i % Party.across, y = i ~/ Party.across, state = game.floor[i], even = (x + y).isEven;
      final at = Rect.fromLTWH(x * _tile, y * _tile, _tile, _tile);
      if (mini == Mini.ice) {
        if (state >= Party.hole) continue;
        final gone = state / Party.cracks;
        final box = at.deflate(2 + gone * 6);
        canvas
          ..drawRRect(RRect.fromRectAndRadius(box.shift(const Offset(0, 7)), const Radius.circular(10)), Paint()..color = const Color(0xff7fb9d6))
          ..drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(10)), Paint()..color = Color.lerp(even ? const Color(0xffe4f6ff) : const Color(0xffd3eefb), const Color(0xff8cc4dd), gone)!);
        if (state > 0) {
          final line = Paint()..color = const Color(0xff3c7c9d)..strokeWidth = 3..strokeCap = StrokeCap.round;
          for (var n = 0; n < 2 + gone * 4; n++) {
            final way = Offset.fromDirection(i * 1.7 + n * 1.15, 14 + gone * 28);
            canvas.drawLine(box.center, box.center + way, line);
          }
        }
        continue;
      }
      canvas.drawRect(at.inflate(0.5), Paint()..color = even ? const Color(0xfff0e6f7) : const Color(0xffe2d5ee));
      if (mini == Mini.paint && state >= 0) {
        canvas.drawRRect(RRect.fromRectAndRadius(at.deflate(2), const Radius.circular(12)), Paint()..color = brawlColors[state].withValues(alpha: even ? 0.72 : 0.64));
      }
    }
  }

  void _platform(Canvas canvas) {
    final middle = _all.center, r = game.phase == Phase.intro ? 335.0 : game.radius * 1.0;
    canvas
      ..drawCircle(middle + const Offset(0, 22), r, Paint()..color = const Color(0xff8c5a2e))
      ..drawCircle(middle, r, Paint()..color = const Color(0xffffd98a));
    for (var n = 1; n < 4; n++) {
      canvas.drawCircle(middle, r * n / 4, Paint()..color = const Color(0xffeebb5c)..style = PaintingStyle.stroke..strokeWidth = 5);
    }
    canvas.drawCircle(middle, max(0, r - 5), Paint()..color = const Color(0xffe5533a)..style = PaintingStyle.stroke..strokeWidth = 10);
  }

  void _track(Canvas canvas) {
    canvas.drawRRect(RRect.fromRectAndRadius(_all, const Radius.circular(18)), Paint()..color = const Color(0xff7dbb6a));
    for (var i = 1; i < game.guys.length; i++) {
      final y = _all.height * i / game.guys.length;
      canvas.drawLine(Offset(20, y), Offset(_all.width - 20, y), Paint()..color = Colors.white30..strokeWidth = 3);
    }
    for (var i = 0; i < 28; i++) {
      canvas.drawRect(Rect.fromLTWH(Party.goal + (i.isEven ? 0.0 : 18), i * 25, 18, 25), Paint()..color = const Color(0xff2b2b33));
      canvas.drawRect(Rect.fromLTWH(Party.goal + (i.isEven ? 18.0 : 0), i * 25, 18, 25), Paint()..color = Colors.white);
    }
    // The eye.
    final at = Offset(_all.width - 36, _all.height / 2), open = game.red ? 1.0 : game.amber ? 0.45 : 0.08;
    final color = game.red ? const Color(0xffe53935) : game.amber ? const Color(0xffffb300) : const Color(0xff43a047);
    canvas
      ..drawCircle(at, 66, Paint()..color = color)
      ..drawCircle(at, 66, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 6)
      ..drawOval(Rect.fromCenter(center: at, width: 92, height: 76 * open), Paint()..color = Colors.white);
    if (open > 0.3) canvas.drawCircle(at - const Offset(14, 0), 17 * open, Paint()..color = const Color(0xff23232b));
    if (game.red) canvas.drawRect(_all, Paint()..color = const Color(0x1fe53935));
  }

  void _drop(Canvas canvas, Drop d) {
    final at = Offset(d.x * 1.0, d.y * 1.0), falls = max(0, d.left - Party.lies) / 55;
    canvas.drawOval(Rect.fromCenter(center: at + const Offset(0, 14), width: 56 - falls * 30, height: 24 - falls * 12), Paint()..color = d.worth == 0 ? const Color(0x77c62828) : Colors.black26);
    if (d.worth == 0) canvas.drawCircle(at, 95, Paint()..color = const Color(0x55e53935)..style = PaintingStyle.stroke..strokeWidth = 4);
    // About to go: it blinks.
    if (d.left < 60 && d.left ~/ 6 % 2 == 0) return;
    emoji(canvas, d.worth == 0 ? '💣' : d.worth == 1 ? '🪙' : '💎', at - Offset(0, falls * 420), d.worth == 1 ? 42 : 52);
  }

  void _guy(Canvas canvas, int i) {
    final g = game.guys[i], lost = g.out > 0 && game.game != Mini.light, since = game.phase == Phase.play ? game.time - g.out : 999;
    if (lost && since > 30) return;
    final fades = lost ? 1 - since / 30 : 1.0, at = Offset(g.x / Party.one, g.y / Party.one), runs = g.vx.abs() + g.vy.abs() > 150;
    if (!lost) canvas.drawOval(Rect.fromCenter(center: at + const Offset(0, 30), width: 62, height: 22), Paint()..color = Colors.black26);
    if (i == me && !lost) canvas.drawOval(Rect.fromCenter(center: at + const Offset(0, 28), width: 84, height: 38), Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 5);
    canvas
      ..save()
      ..translate(at.dx, at.dy - (g.lunge > 0 ? sin(pi * g.lunge / 11) * 20 : runs ? sin(game.time * 0.45 + i).abs() * 7 : 0))
      ..rotate(lost ? since * 0.25 : g.dizzy > 0 ? sin(game.time * 0.5) * 0.3 : g.lunge > 0 ? g.fx * 0.3 : 0)
      ..scale(0.88 * fades);
    final t = game.time.toDouble();
    final pose = lost || g.dizzy > 0
        ? Pose.hurt(t)
        : g.lunge > 0
            ? const Pose(lead: Offset(0.9, -0.5), other: Offset(1.3, -0.4), front: Offset(-0.3, -0.1), back: Offset(-0.8, -0.1), lean: 0.5, mood: Mood.wild)
            : game.game == Mini.potato && game.holder == i && game.phase == Phase.play
                ? Pose(lead: const Offset(-0.2, -1.7), other: const Offset(0.2, -1.9), front: runs ? Pose.run(t).front : Offset.zero, back: runs ? Pose.run(t).back : Offset.zero, mood: Mood.wild)
                : runs
                    ? Pose.run(t + i * 5)
                    : Pose.stand(t + i * 20);
    paintFighter(canvas, g.fighter, i, facing: g.fx < 0 ? -1 : 1, pose: pose, time: t);
    canvas.restore();
    if (lost) return;
    final top = at - Offset(0, g.fighter.foot * 0.88 + 34);
    if (g.dizzy > 0) emoji(canvas, '💫', top, 30);
    if (game.game == Mini.potato && game.holder == i && game.phase == Phase.play) {
      // The nearer the end, the quicker it throbs.
      final n = game.fuse;
      emoji(canvas, '💣', top - const Offset(0, 14), 46 + sin(n < 120 ? n * 0.7 : n * 0.25) * (n < 120 ? 9 : 4));
    }
    if (i < names.length && names[i].isNotEmpty) nameTag(canvas, names[i], top - const Offset(0, 28), 22, color: brawlColors[i], away: game.away(i) ? game.time : null);
  }

  @override
  bool shouldRepaint(PartyPainter old) => true;
}
