import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/brawl.dart';
import '../fast/sparks.dart';
import 'character.dart';

export 'character.dart' show Pose, Mood, keeperRadius, keeperFoot, paintCube, paintPlate;

const brawlColors = [
  Color(0xffe5533a), Color(0xff18a294), Color(0xffd68c00), Color(0xff8a5ad8), //
  Color(0xff3d80e6), Color(0xffd5458f), Color(0xff6aa84f), Color(0xff8c6a56),
];

/// Bits that fly around after a hit.
class Spark {
  Spark(this.at, this.speed, this.color, this.size);
  Offset at, speed;
  final Color color;
  final double size;
  double life = 1;
}

/// What is only there for the eyes: where the camera is, sparks and shaking.
class Show extends Sparks {
  Rect? camera;

  /// Once for each frame of the fight.
  void watch(Brawl g, double shape, List<Bang> bangs) {
    follow(bangs);
    final all = [
      for (final b in g.bodies)
        // Whose shot it is doesn't matter any more once it flies.
        if (b.here && (g.from == null || b.bag)) g.contest == Contest.longShot ? Offset(b.x / Brawl.one, b.y / Brawl.one) : Offset((b.x / Brawl.one).clamp(-820, 820), (b.y / Brawl.one).clamp(-620, 330)),
      for (final (x, y) in g.targets) Offset(x.toDouble(), y.toDouble()),
    ];
    if (all.isEmpty) return;
    var box = Rect.fromCenter(center: all.first, width: 0, height: 0);
    for (final p in all.skip(1)) {
      box = box.expandToInclude(Rect.fromCenter(center: p, width: 0, height: 0));
    }
    // No target behind the buttons.
    final side = g.targets.isEmpty ? 210 : 420;
    box = Rect.fromLTRB(box.left - side, box.top - 190, box.right + side, box.bottom + 150);
    // The shape of the screen, and never too near.
    final w = max(max(box.width, box.height * shape), 760.0);
    final to = Rect.fromCenter(center: box.center, width: w, height: w / shape);
    camera = camera == null ? to : Rect.lerp(camera, to, g.from == null ? 0.075 : 0.2);
  }
}

class BrawlPainter extends CustomPainter {
  BrawlPainter(this.game, this.show, {required this.dark, required this.me, this.names = const [], super.repaint});

  /// Of the people, to be told apart.
  final List<String> names;
  final Brawl game;
  final Show show;
  final bool dark;
  final int me;

  @override
  void paint(Canvas canvas, Size size) {
    final sky = Offset.zero & size;
    canvas
      ..clipRect(sky)
      ..drawRect(
          sky,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: switch (game.place) {
                Place.meadow => dark ? const [Color(0xff15183a), Color(0xff4a2c66), Color(0xff94506e)] : const [Color(0xff79c5ee), Color(0xffc4e6f2), Color(0xffffe6bf)],
                Place.outback => dark ? const [Color(0xff1a1030), Color(0xff5b2440), Color(0xffb5502f)] : const [Color(0xff58b4e0), Color(0xffffd9a0), Color(0xffff9d5c)],
                Place.roofs => dark ? const [Color(0xff10142e), Color(0xff2f3566), Color(0xff7a5a8c)] : const [Color(0xff9cb8e8), Color(0xfff3cfe0), Color(0xffffe2c4)],
              },
            ).createShader(sky));
    final camera = show.camera;
    if (camera == null) return;
    final scale = size.width / camera.width;
    switch (game.place) {
      case Place.meadow:
        _hills(canvas, size, camera, scale);
      case Place.outback:
        _desert(canvas, size, camera, scale);
      case Place.roofs:
        _city(canvas, size, camera, scale);
    }
    canvas
      ..save()
      ..translate(size.width / 2 + sin(game.time * 1.9) * show.shake, size.height / 2 + cos(game.time * 2.3) * show.shake)
      ..scale(scale)
      ..translate(-camera.center.dx, -camera.center.dy);
    if (game.place == Place.roofs) _balloon(canvas);
    game.contest == Contest.longShot ? _field(canvas, camera) : _stage(canvas);
    if (game.devil case (final x, final way)?) _devil(canvas, x.toDouble(), way);
    for (final (x, y) in game.targets) {
      final at = Offset(x.toDouble(), y.toDouble());
      for (final (r, color) in const [(26.0, Colors.white), (20.0, Color(0xffe5533a)), (13.0, Colors.white), (7.0, Color(0xffe5533a))]) {
        canvas.drawCircle(at, r, Paint()..color = color);
      }
    }
    for (final s in game.shots) {
      final at = Offset(s.x / Brawl.one, s.y / Brawl.one), color = brawlColors[s.by % brawlColors.length];
      if (s.what == Attack.boomerang) {
        paintBoomerang(canvas, at, s.size * 1.1, game.time * 0.55 * s.vx.sign, color);
        continue;
      }
      if (s.what == Attack.hoop) {
        canvas
          ..drawOval(Rect.fromCenter(center: at, width: s.size * 2, height: s.size * 2 * (0.55 + 0.45 * cos(game.time * 0.5).abs())), Paint()..color = Color.lerp(color, Colors.black, 0.35)!..style = PaintingStyle.stroke..strokeWidth = 13)
          ..drawOval(Rect.fromCenter(center: at, width: s.size * 2, height: s.size * 2 * (0.55 + 0.45 * cos(game.time * 0.5).abs())), Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 8);
        continue;
      }
      if (s.what != Attack.shot) {
        _thrown(canvas, s, at, color);
        continue;
      }
      canvas
        ..drawLine(at, at - Offset(s.vx.sign * 38, 0), Paint()..color = color.withValues(alpha: 0.4)..strokeWidth = s.size * 1.0..strokeCap = StrokeCap.round)
        ..drawCircle(at, s.size * 1.0, Paint()..color = color)
        ..drawCircle(at, s.size / 2, Paint()..color = Colors.white);
    }
    for (final (i, b) in game.bodies.indexed) {
      if (b.here) _body(canvas, b, i);
    }
    show.paint(canvas);
    canvas.restore();
    _outside(canvas, size, camera, scale);
  }

  void _thrown(Canvas canvas, Shot s, Offset at, Color color) {
    final edge = Paint()..color = const Color(0xff2a2430)..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round, r = s.size.toDouble();
    if (s.what == Attack.note) {
      // Sound, that gets wider on its way.
      for (var i = 0; i < 3; i++) {
        final arc = Rect.fromCenter(center: at - Offset(s.vx.sign * i * 13, 0), width: r * 0.9, height: r * (2.2 - i * 0.4));
        canvas.drawArc(arc, s.vx > 0 ? -pi / 2 : pi / 2, pi, false, Paint()..color = Color.lerp(color, Colors.white, i * 0.25)!.withValues(alpha: 0.9 - i * 0.2)..style = PaintingStyle.stroke..strokeWidth = 7..strokeCap = StrokeCap.round);
      }
      return emoji(canvas, '🎵', at, 28);
    }
    if (s.what == Attack.cube) {
      final lies = s.vx == 0 && s.vy == 0;
      paintCube(canvas, at - Offset(0, lies ? r * 0.9 : 0), r, lies ? 0 : game.time * 0.25 * s.vx.sign);
      if (lies) {
        for (final x in const [-7.0, 7.0]) {
          final y = at.dy - r * 2.2 - (game.time * 0.3 + x) % 8;
          canvas.drawPath(Path()..moveTo(at.dx + x, y)..cubicTo(at.dx + x - 5, y - 5, at.dx + x + 5, y - 9, at.dx + x, y - 14), Paint()..color = const Color(0xaa8fbf3f)..style = PaintingStyle.stroke..strokeWidth = 3..strokeCap = StrokeCap.round);
        }
      }
      return;
    }
    if (s.what == Attack.shards) {
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(game.time * 0.45 * s.vx.sign);
      final piece = Path()..addPolygon([Offset(-r, r * 0.5), Offset(-r * 0.3, -r), Offset(r * 1.1, -r * 0.2), Offset(r * 0.2, r * 0.9)], true);
      canvas
        ..drawPath(piece, Paint()..color = const Color(0xfffbf6e9))
        ..drawLine(Offset(-r * 0.4, r * 0.4), Offset(r * 0.5, -r * 0.3), Paint()..color = const Color(0xff2f5fb3)..strokeWidth = 4)
        ..drawPath(piece, edge)
        ..restore();
      return;
    }
    if (_called(canvas, s, at, color, edge, r)) return;
    if (s.what == Attack.salt) {
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate(game.time * 0.5)
        ..drawRect(Rect.fromCircle(center: Offset.zero, radius: r * 0.8), Paint()..color = Colors.white)
        ..drawRect(Rect.fromCircle(center: Offset.zero, radius: r * 0.8), edge)
        ..restore();
      return;
    }
    if (s.what == Attack.bundle) return paintBundle(canvas, at, r, brawlColors[s.by % brawlColors.length]);
    if (s.what == Attack.splash) {
      for (final (dx, dy, k) in const [(0.0, 0.0, 1.0), (-1.1, 0.3, 0.6), (-1.9, -0.2, 0.4), (0.6, -0.9, 0.4)]) {
        final drop = at + Offset(dx * s.vx.sign, dy) * r;
        canvas
          ..drawCircle(drop, r * k, Paint()..color = const Color(0xffa6203f))
          ..drawCircle(drop, r * k, edge);
      }
      canvas.drawCircle(at + Offset(-r * 0.3, -r * 0.35), r * 0.25, Paint()..color = Colors.white70);
      return;
    }
    if (s.what == Attack.stink) {
      // It hangs in the air, and gets thinner.
      final fade = min(1.0, s.left / 30);
      for (var i = 0; i < 7; i++) {
        canvas.drawCircle(at + Offset(cos(i * 2.4 + game.time * 0.05) * r * 0.62, sin(i * 1.9 + game.time * 0.07) * r * 0.5), r * (0.42 + i % 3 * 0.1), Paint()..color = (i.isEven ? const Color(0xff9ccc3c) : const Color(0xffc6d94f)).withValues(alpha: 0.5 * fade));
      }
      return emoji(canvas, '🤢', at, 26);
    }
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(game.time * 0.4 * s.vx.sign);
    if (s.what == Attack.croissant) {
      final bow = Path()
        ..moveTo(-r * 1.2, r * 0.5)
        ..cubicTo(-r * 1.1, -r * 1.0, r * 1.1, -r * 1.0, r * 1.2, r * 0.5)
        ..quadraticBezierTo(r * 0.8, r * 0.3, r * 0.5, r * 0.25)
        ..quadraticBezierTo(0, -r * 0.05, -r * 0.5, r * 0.25)
        ..quadraticBezierTo(-r * 0.8, r * 0.3, -r * 1.2, r * 0.5);
      canvas.drawPath(bow, Paint()..color = const Color(0xffe3a24e));
      for (final x in const [-0.6, -0.2, 0.2, 0.6]) {
        canvas.drawLine(Offset(x * r, -r * 0.55 + x.abs() * r * 0.3), Offset(x * r * 0.75, r * 0.12), Paint()..color = const Color(0xffa86a25)..strokeWidth = 2.5);
      }
      canvas
        ..drawPath(bow, edge)
        ..restore();
      return;
    }
    if (s.what == Attack.axe) {
      final blade = Path()
        ..moveTo(-4, -r)
        ..lineTo(8, -r)
        ..lineTo(24, -r - 8)
        ..quadraticBezierTo(31, -r + 9, 24, -r + 27)
        ..lineTo(8, -r + 15)
        ..lineTo(-4, -r + 15)
        ..close();
      canvas
        ..drawLine(Offset(0, -r), Offset(0, r + 4), Paint()..color = const Color(0xff2a2430)..strokeWidth = 11..strokeCap = StrokeCap.round)
        ..drawLine(Offset(0, -r), Offset(0, r + 4), Paint()..color = const Color(0xffb07a43)..strokeWidth = 6..strokeCap = StrokeCap.round)
        ..drawPath(blade, Paint()..color = const Color(0xffdfe7ef))
        ..drawPath(blade, edge);
    } else {
      final flask = Path()..addPolygon([Offset(-5, -r - 6), Offset(5, -r - 6), Offset(5, -4), Offset(r, r), Offset(-r, r), const Offset(-5, -4)], true);
      canvas
        ..drawPath(flask, Paint()..color = const Color(0xffe6fbff))
        ..drawPath(Path()..addPolygon([Offset(-r * 0.55, r * 0.25), Offset(r * 0.55, r * 0.25), Offset(r, r), Offset(-r, r)], true), Paint()..color = const Color(0xff9dff57))
        ..drawPath(flask, edge);
    }
    canvas.restore();
  }

  /// Far away, so they move less.
  void _hills(Canvas canvas, Size size, Rect camera, double scale) {
    for (final (far, color, height) in [
      (0.12, dark ? const Color(0xff3a2a5e) : const Color(0xffa8d8c8), 0.52),
      (0.25, dark ? const Color(0xff2b2150) : const Color(0xff7fc1a4), 0.66),
    ]) {
      final path = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width + 12; x += 12) {
        final w = x + camera.center.dx * far * scale;
        path.lineTo(x, size.height * height + sin(w / 90 + far * 40) * 22 + sin(w / 37) * 7 - camera.center.dy * far * scale * 0.5);
      }
      canvas.drawPath(path..lineTo(size.width, size.height), Paint()..color = color);
    }
  }

  /// Grass without an end, and a flag every twenty metres.
  void _field(Canvas canvas, Rect camera) {
    canvas
      ..drawRect(Rect.fromLTRB(camera.left - 40, 0, camera.right + 40, max(camera.bottom + 40, 1)), Paint()..color = dark ? const Color(0xff5b4152) : const Color(0xff9a6f4e))
      ..drawRect(Rect.fromLTRB(camera.left - 40, 0, camera.right + 40, 18), Paint()..color = dark ? const Color(0xff5fae6b) : const Color(0xff62b35a));
    final from = (game.from ?? 0) / Brawl.one, each = 20.0 * Brawl.metre;
    if (game.from == null) return;
    for (var n = ((camera.left - from) / each).floor(); n <= ((camera.right - from) / each).ceil(); n++) {
      final x = from + n * each;
      canvas
        ..drawLine(Offset(x, 0), Offset(x, -70), Paint()..color = Colors.white..strokeWidth = 4)
        ..drawPath(Path()..addPolygon([Offset(x, -70), Offset(x + 34, -58), Offset(x, -46)], true), Paint()..color = n == 0 ? Colors.white : const Color(0xffe5533a));
      final words = TextPainter(text: TextSpan(text: '${n.abs() * 20}', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)), textDirection: TextDirection.ltr)..layout();
      words.paint(canvas, Offset(x - words.width / 2, 24));
    }
  }

  void _stage(Canvas canvas) {
    final (top, side, under) = switch (game.place) {
      Place.meadow => dark ? (const Color(0xff5fae6b), const Color(0xff5b4152), const Color(0xff432f42)) : (const Color(0xff62b35a), const Color(0xff9a6f4e), const Color(0xff7d573c)),
      Place.outback => dark ? (const Color(0xffc9743c), const Color(0xff7a3226), const Color(0xff57221f)) : (const Color(0xfff0a04b), const Color(0xffc2512b), const Color(0xff9a3a20)),
      Place.roofs => dark ? (const Color(0xff8794b0), const Color(0xff56607e), const Color(0xff454e6a)) : (const Color(0xffa9b8cc), const Color(0xff7c8ca6), const Color(0xff64738e)),
    };
    final grass = Paint()..color = top, earth = Paint()..color = side, deep = Paint()..color = under;
    for (final l in game.ledges) {
      final at = Rect.fromLTRB(l.left.toDouble(), l.y.toDouble(), l.right.toDouble(), l.y + (l.solid ? 70 : 18));
      if (game.place == Place.roofs) {
        l.solid ? _house(canvas, at, grass, earth, deep) : l == game.ledges.last ? _basket(canvas, at) : _dormer(canvas, at, grass, earth);
        continue;
      }
      if (l.solid) {
        final below = Path()
          ..moveTo(at.left, at.top + 20)
          ..lineTo(at.left + 10, at.bottom)
          ..quadraticBezierTo(at.left * 0.55, at.bottom + 60, at.left * 0.3, at.bottom + 150)
          ..quadraticBezierTo(0, at.bottom + 200, at.right * 0.3, at.bottom + 150)
          ..quadraticBezierTo(at.right * 0.55, at.bottom + 60, at.right - 10, at.bottom)
          ..lineTo(at.right, at.top + 20)
          ..close();
        canvas
          ..drawPath(below, deep)
          ..drawRRect(RRect.fromRectAndRadius(at, const Radius.circular(18)), earth);
        for (var i = 0; i < 13; i++) {
          canvas.drawCircle(Offset(at.left + 50 + i * 78, at.top + 38 + (i * 37 % 20)), 5 + i % 3 * 2, deep);
        }
      } else {
        canvas.drawRRect(RRect.fromRectAndRadius(at, const Radius.circular(9)), earth);
      }
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(at.left - 4, at.top, at.right + 4, at.top + (l.solid ? 18 : 10)), const Radius.circular(9)), grass);
      if (game.place == Place.outback && l.solid) {
        // Dry grass, at the back where nobody stands on it.
        final blade = Paint()..color = dark ? const Color(0xff9a8a4a) : const Color(0xffc7b45a)..strokeWidth = 4..strokeCap = StrokeCap.round;
        for (final x in const [-455.0, -250.0, 90.0, 330.0, 480.0]) {
          for (var i = -3; i < 4; i++) {
            canvas.drawLine(Offset(x + i * 2, 2), Offset(x + i * 6 + sin(game.time * 0.04 + x) * 2, -20.0 + i.abs() * 4), blade);
          }
        }
      }
    }
  }

  static const _ink = Color(0xff2a2430);

  /// Far away, so they move less.
  double _far(Rect camera, double far, double scale) => camera.center.dx * far * scale;

  /// The red rock in the evening sun, and sand as far as one can see.
  void _desert(Canvas canvas, Size size, Rect camera, double scale) {
    final w = size.width, h = size.height, down = camera.center.dy * scale * 0.06;
    final sun = Offset(w * 0.76 - _far(camera, 0.03, scale), h * 0.3 - down);
    if (dark) {
      for (var i = 0; i < 40; i++) {
        canvas.drawCircle(Offset(i * 97 % 101 / 101 * w, i * 61 % 53 / 53 * h * 0.5), i % 3 * 0.5 + 0.8, Paint()..color = Colors.white70);
      }
      canvas.drawCircle(sun, h * 0.06, Paint()..color = const Color(0xfffdf3d0));
    } else {
      canvas
        ..drawCircle(sun, h * 0.13, Paint()..color = const Color(0x55fff0b0))
        ..drawCircle(sun, h * 0.09, Paint()..color = const Color(0xfffff0b0));
    }
    final x = w * 0.36 - _far(camera, 0.08, scale), y = h * 0.62 - down, r = h * 0.62;
    final rock = Path()
      ..moveTo(x - r, y)
      ..quadraticBezierTo(x - r * 0.93, y - r * 0.36, x - r * 0.68, y - r * 0.4)
      ..quadraticBezierTo(x - r * 0.1, y - r * 0.5, x + r * 0.5, y - r * 0.38)
      ..quadraticBezierTo(x + r * 0.85, y - r * 0.33, x + r, y)
      ..close();
    canvas.drawPath(rock, Paint()..color = dark ? const Color(0xff6e2a2c) : const Color(0xffd1593a));
    for (final d in const [-0.62, -0.34, -0.1, 0.18, 0.44, 0.68]) {
      canvas.drawLine(Offset(x + r * d, y - r * 0.36 + d.abs() * r * 0.1), Offset(x + r * (d * 1.08), y - r * 0.05), Paint()..color = dark ? const Color(0xff52202a) : const Color(0xffb3452e)..strokeWidth = r * 0.022..strokeCap = StrokeCap.round);
    }
    for (final (far, color, height) in [
      (0.12, dark ? const Color(0xff7d3a2c) : const Color(0xfff0a860), 0.6),
      (0.25, dark ? const Color(0xff5c2a28) : const Color(0xffe58a48), 0.72),
    ]) {
      final path = Path()..moveTo(0, h);
      for (var px = 0.0; px <= w + 12; px += 12) {
        final at = px + _far(camera, far, scale);
        path.lineTo(px, h * height + sin(at / 130 + far * 30) * 12 - down);
      }
      canvas.drawPath(path..lineTo(w, h), Paint()..color = color);
    }
  }

  /// Dust that dances. Nothing to be afraid of, but it takes you along.
  void _devil(Canvas canvas, double x, int way) {
    for (var i = 0; i < 13; i++) {
      final up = i / 12, wide = 26 + up * 78, sway = sin(game.time * 0.16 + i * 0.6) * (6 + up * 12);
      canvas.drawArc(
        Rect.fromCenter(center: Offset(x + sway - way * up * 26, -6 - up * Brawl.devilHigh), width: wide * 2 * 0.62, height: 12 + up * 18),
        game.time * 0.4 * way + i * 0.9,
        pi * 1.45,
        false,
        Paint()..color = (dark ? const Color(0xffe0a070) : const Color(0xffb5613a)).withValues(alpha: 0.75 - up * 0.35)..style = PaintingStyle.stroke..strokeWidth = 7 - up * 2..strokeCap = StrokeCap.round,
      );
    }
    for (var i = 0; i < 6; i++) {
      final up = (game.time * 0.02 + i / 6) % 1;
      canvas.drawCircle(Offset(x + cos(game.time * 0.25 + i * 2) * (20 + up * 40), -up * Brawl.devilHigh), 4, Paint()..color = const Color(0xff9a3a20));
    }
  }

  /// Roofs behind roofs, and what everybody looks for.
  void _city(Canvas canvas, Size size, Rect camera, double scale) {
    final w = size.width, h = size.height, down = camera.center.dy * scale * 0.06;
    final x = w * 0.68 - _far(camera, 0.06, scale), foot = h * 0.78 - down, r = h * 0.66;
    final iron = Paint()..color = dark ? const Color(0xffd9a441) : const Color(0xff8b7fa6);
    final tower = Path()..moveTo(x - r * 0.21, foot);
    for (final (dx, dy) in const [(-0.1, 0.34), (-0.045, 0.62), (-0.012, 0.95), (0.0, 1.04), (0.012, 0.95), (0.045, 0.62), (0.1, 0.34), (0.21, 0.0), (0.12, 0.0)]) {
      tower.lineTo(x + r * dx, foot - r * dy);
    }
    tower
      ..quadraticBezierTo(x, foot - r * 0.3, x - r * 0.12, foot)
      ..close();
    canvas.drawPath(tower, iron);
    for (final (dx, dy) in const [(0.115, 0.33), (0.058, 0.61)]) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, foot - r * dy), width: r * dx * 2.3, height: r * 0.035), const Radius.circular(2)), iron);
    }
    if (dark) {
      // It glitters at night.
      for (var i = 0; i < 16; i++) {
        final up = (i * 37 % 100) / 100, half = 0.2 * (1 - up) * (1 - up);
        if ((game.time ~/ 9 + i) % 3 == 0) canvas.drawCircle(Offset(x + r * half * (i % 5 - 2) / 2, foot - r * up), 2, Paint()..color = Colors.white);
      }
    }
    for (final (far, height, color, seed) in [
      (0.13, 0.66, dark ? const Color(0xff2c3158) : const Color(0xffb9b2d2), 3),
      (0.25, 0.77, dark ? const Color(0xff1f2444) : const Color(0xff9a96bd), 7),
    ]) {
      final wide = h * 0.24, shift = _far(camera, far, scale), first = (shift / wide).floor() - 1;
      for (var i = first; i * wide - shift < w; i++) {
        final left = i * wide - shift, tall = h * (height + ((i * seed) % 5) * 0.018) - down;
        // The slope of the roof, a chimney, and some light.
        canvas
          ..drawPath(Path()..addPolygon([Offset(left, h), Offset(left, tall + h * 0.07), Offset(left + wide * 0.12, tall), Offset(left + wide * 0.88, tall), Offset(left + wide, tall + h * 0.07), Offset(left + wide, h)], true), Paint()..color = color)
          ..drawRect(Rect.fromLTWH(left + wide * (0.2 + (i * seed) % 3 * 0.2), tall - h * 0.045, wide * 0.16, h * 0.05), Paint()..color = color);
        for (var n = 0; n < 3; n++) {
          final lit = dark && (i * 5 + n * seed) % 3 == 0;
          canvas.drawRect(Rect.fromLTWH(left + wide * (0.2 + n * 0.25), tall + h * 0.09, wide * 0.1, h * 0.045), Paint()..color = lit ? const Color(0xffffd98a) : Colors.black.withValues(alpha: 0.13));
        }
      }
    }
  }

  /// A top floor in the clouds.
  void _house(Canvas canvas, Rect at, Paint light, Paint zinc, Paint seams) {
    final wall = Rect.fromLTRB(at.left + 26, at.bottom - 4, at.right - 26, at.bottom + 130);
    canvas
      ..drawRect(wall, Paint()..color = dark ? const Color(0xff9c8f94) : const Color(0xfff2e4cc))
      ..drawRect(Rect.fromLTRB(wall.left - 8, wall.top, wall.right + 8, wall.top + 12), Paint()..color = dark ? const Color(0xff84787f) : const Color(0xffddc9a8));
    for (var x = wall.left + 48; x < wall.right - 50; x += 97) {
      final window = Rect.fromLTWH(x, wall.top + 30, 46, 74);
      canvas
        ..drawRect(window.inflate(5), Paint()..color = Colors.white70)
        ..drawRect(window, Paint()..color = dark ? const Color(0xffffd98a) : const Color(0xff7fa3bd))
        ..drawLine(window.topCenter, window.bottomCenter, Paint()..color = Colors.white..strokeWidth = 4);
      final rail = Paint()..color = _ink..strokeWidth = 3;
      canvas.drawLine(window.bottomLeft + const Offset(-10, -26), window.bottomRight + const Offset(10, -26), rail);
      for (var i = 0; i < 7; i++) {
        canvas.drawLine(window.bottomLeft + Offset(-8.0 + i * 10.3, -26), window.bottomLeft + Offset(-8.0 + i * 10.3, 2), rail);
      }
      // Somebody takes care of them.
      for (var i = 0; i < 4; i++) {
        canvas.drawCircle(window.bottomLeft + Offset(4.0 + i * 13, -28), 6, Paint()..color = i.isEven ? const Color(0xffe5533a) : const Color(0xff4c9a5b));
      }
    }
    for (var i = 0; i < 15; i++) {
      canvas.drawCircle(Offset(at.left + i * 74, wall.bottom + 14 + sin(i * 2.1 + game.time * 0.012) * 7), 52 + i % 3 * 9, Paint()..color = dark ? const Color(0xff555a86) : const Color(0xfffdf6fb));
    }
    canvas.drawPath(Path()..addPolygon([at.topLeft, at.topRight, at.bottomRight, at.bottomLeft], true), zinc);
    for (var x = at.left + 40; x < at.right; x += 40) {
      canvas.drawLine(Offset(x, at.top + 14), Offset(x, at.bottom), seams..strokeWidth = 4);
    }
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(at.left - 6, at.top, at.right + 6, at.top + 15), const Radius.circular(7)), light);
  }

  /// A window in a roof, with chimney pots beside it.
  void _dormer(Canvas canvas, Rect at, Paint light, Paint zinc) {
    final wall = Rect.fromLTRB(at.left + 30, at.bottom - 4, at.right - 30, -2);
    final window = Rect.fromCenter(center: wall.center + const Offset(0, 8), width: 54, height: 78);
    canvas
      ..drawRect(wall, Paint()..color = dark ? const Color(0xff7d7280) : const Color(0xffe3d2b6))
      ..drawRect(window.inflate(5), Paint()..color = Colors.white60)
      ..drawRect(window, Paint()..color = dark ? const Color(0xffffd98a) : const Color(0xff8fb2c9))
      ..drawLine(window.topCenter, window.bottomCenter, Paint()..color = Colors.white..strokeWidth = 4)
      ..drawLine(window.centerLeft, window.centerRight, Paint()..color = Colors.white..strokeWidth = 4)
      ..drawRRect(RRect.fromRectAndRadius(at, const Radius.circular(5)), zinc)
      ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(at.left - 4, at.top, at.right + 4, at.top + 10), const Radius.circular(5)), light);
  }

  /// Hangs over the basket, behind who stands in it.
  void _balloon(Canvas canvas) {
    final (bx, by) = game.balloon;
    final at = Offset(bx.toDouble(), by - 215.0), r = 112.0;
    final skin = Path()
      ..moveTo(at.dx - 34, at.dy + r * 1.22)
      ..cubicTo(at.dx - r * 1.35, at.dy + r * 0.4, at.dx - r * 1.1, at.dy - r, at.dx, at.dy - r)
      ..cubicTo(at.dx + r * 1.1, at.dy - r, at.dx + r * 1.35, at.dy + r * 0.4, at.dx + 34, at.dy + r * 1.22)
      ..close();
    final rope = Paint()..color = const Color(0xff7a6a58)..strokeWidth = 3;
    for (final side in const [-1.0, 1.0]) {
      canvas.drawLine(at + Offset(side * 32, r * 1.2), Offset(bx + side * 68, by.toDouble()), rope);
    }
    canvas
      ..save()
      ..clipPath(skin);
    const colors = [Color(0xff3d5fb8), Color(0xfffaf3e6), Color(0xffe5533a)];
    canvas.drawRect(Rect.fromCircle(center: at, radius: r * 1.4), Paint()..color = colors[1]);
    canvas
      ..drawOval(Rect.fromLTRB(at.dx - r * 1.5, at.dy - r * 1.3, at.dx - r * 0.3, at.dy + r * 1.7), Paint()..color = colors[0])
      ..drawOval(Rect.fromLTRB(at.dx + r * 0.3, at.dy - r * 1.3, at.dx + r * 1.5, at.dy + r * 1.7), Paint()..color = colors[2])
      ..drawRect(Rect.fromLTRB(at.dx - r * 1.4, at.dy + r * 0.12, at.dx + r * 1.4, at.dy + r * 0.24), Paint()..color = const Color(0xffffc93c))
      ..restore()
      ..drawPath(skin, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 4);
  }

  void _basket(Canvas canvas, Rect at) {
    final basket = Path()..addPolygon([at.topLeft, at.topRight, Offset(at.right - 14, at.top + 40), Offset(at.left + 14, at.top + 40)], true);
    canvas.drawPath(basket, Paint()..color = const Color(0xffb07a43));
    final weave = Paint()..color = const Color(0xff8a5a2f)..strokeWidth = 3;
    for (var i = 1; i < 8; i++) {
      canvas.drawLine(Offset(at.left + i * 18.7, at.top + 6), Offset(at.left + 12 + i * 15.7, at.top + 39), weave);
    }
    canvas
      ..drawLine(Offset(at.left + 8, at.top + 22), Offset(at.right - 8, at.top + 22), weave)
      ..drawPath(basket, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3)
      ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(at.left - 4, at.top - 1, at.right + 4, at.top + 9), const Radius.circular(5)), Paint()..color = const Color(0xffd9a566));
  }

  void _bag(Canvas canvas, Body b) {
    final r = b.fighter.radius.toDouble(), line = Paint()..color = const Color(0xff7a5a33)..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.round;
    canvas
      ..save()
      ..translate(b.x / Brawl.one, b.y / Brawl.one)
      ..rotate(b.ground && b.vx.abs() < 200 ? 0 : b.x / Brawl.one / r);
    final sack = Path()
      ..moveTo(-r * 0.35, -r * 0.8)
      ..cubicTo(-r * 1.3, -r * 0.2, -r * 1.1, r, -r * 0.7, r)
      ..lineTo(r * 0.7, r)
      ..cubicTo(r * 1.1, r, r * 1.3, -r * 0.2, r * 0.35, -r * 0.8)
      ..lineTo(r * 0.5, -r * 1.15)
      ..lineTo(-r * 0.5, -r * 1.15)
      ..close();
    canvas
      ..drawPath(sack, Paint()..color = Color.lerp(const Color(0xffd9b47a), const Color(0xffe5533a), (b.harm / 300).clamp(0, 0.7))!)
      ..drawPath(sack, line)
      ..drawLine(Offset(-r * 0.4, -r * 0.8), Offset(r * 0.4, -r * 0.8), line);
    for (final side in const [-1, 1]) {
      final at = Offset(side * r * 0.32, 0), d = r * 0.12;
      canvas
        ..drawLine(at + Offset(-d, -d), at + Offset(d, d), line)
        ..drawLine(at + Offset(-d, d), at + Offset(d, -d), line);
    }
    canvas
      ..drawLine(Offset(-r * 0.25, r * 0.45), Offset(r * 0.25, r * 0.45), line)
      ..restore();
  }

  /// What is called with special and down, and what is left on the ground.
  /// Whether it was one of these.
  bool _called(Canvas canvas, Shot s, Offset at, Color color, Paint edge, double r) {
    final t = game.time.toDouble(), way = s.vx < 0 ? -1.0 : 1.0;
    void shape(Path path, Color fill) => canvas
      ..drawPath(path, Paint()..color = fill)
      ..drawPath(path, edge);
    /// Drawn the size it has, and looking where it goes.
    void somebody(Fighter f, double scale, Offset middle, {double turn = 0, Pose? pose}) {
      canvas
        ..save()
        ..translate(middle.dx, middle.dy)
        ..rotate(turn)
        ..scale(scale);
      paintCharacter(canvas, f, color, pose ?? Pose.run(t), facing: way.toInt(), time: t, armed: false);
      canvas.restore();
    }

    switch (s.what) {
      case Attack.volley:
        canvas
          ..drawCircle(at, r, Paint()..color = const Color(0xffd3ea3a))
          ..drawArc(Rect.fromCircle(center: at + Offset(r * 1.1, 0), radius: r), pi * 0.7, pi * 0.6, false, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 2.5)
          ..drawCircle(at, r, edge);
      case Attack.starfall:
        // With a tail up to where it comes from.
        final tail = Rect.fromLTRB(at.dx - r * 0.8, at.dy - 420, at.dx + r * 0.8, at.dy);
        canvas.drawPath(Path()..addPolygon([tail.bottomLeft, tail.bottomRight, tail.topCenter], true), Paint()..shader = const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xffffe066), Color(0x00ffe066)]).createShader(tail));
        shape(Path()..addPolygon([for (var i = 0; i < 10; i++) at + Offset.fromDirection(pi * i / 5 - pi / 2 + t * 0.2, i.isEven ? r * 1.2 : r * 0.6)], true), const Color(0xffffcf33));
      case Attack.joey:
        somebody(Fighter.roo, 0.5, at - Offset(0, r * 1.35), pose: s.vy < 0 ? Pose.air(1000, t) : Pose.run(t));
      case Attack.roller:
        final c = at - Offset(0, r);
        canvas
          ..save()
          ..translate(c.dx, c.dy)
          ..rotate(t * 0.18 * way);
        canvas
          ..drawCircle(Offset.zero, r, Paint()..color = const Color(0xffc77f34))
          ..drawCircle(Offset.zero, r, edge)
          ..drawCircle(Offset.zero, r * 0.82, Paint()..color = const Color(0xffffd65c));
        for (final (x, y, k) in const [(-0.4, -0.3, 0.17), (0.35, -0.42, 0.12), (0.42, 0.28, 0.2), (-0.2, 0.45, 0.13), (0.02, -0.02, 0.09)]) {
          canvas.drawCircle(Offset(x, y) * r, k * r, Paint()..color = const Color(0xffd99a2b));
        }
        canvas.restore();
      case Attack.tower:
        _tower(canvas, at, min(1.0, min((34 - s.left) / 5, s.left / 7)) * Brawl.towerHigh);
      case Attack.cloud:
        for (var i = 0; i < 16; i++) {
          final x = (i * 37 % 100 / 50 - 1) * Brawl.cloudWide, y = (t * 9 + i * 61) % 240;
          canvas.drawLine(at + Offset(x, 10 + y), at + Offset(x, 24 + y), Paint()..color = const Color(0xffa6203f).withValues(alpha: 0.75 * (1 - y / 260))..strokeWidth = 4..strokeCap = StrokeCap.round);
        }
        for (final line in const [true, false]) {
          for (final (x, y, k) in const [(-46.0, 4.0, 24.0), (-16.0, -13.0, 32.0), (22.0, -9.0, 29.0), (50.0, 5.0, 22.0), (0.0, 8.0, 26.0)]) {
            canvas.drawCircle(at + Offset(x, y), k + (line ? 3 : 0), Paint()..color = line ? _ink : const Color(0xffc9566f));
          }
        }
      case Attack.gnome:
        final near = s.left < 60 && s.left ~/ 5 % 2 == 0;
        somebody(Fighter.zwerg, 0.62, at - const Offset(0, 27), pose: const Pose());
        // One can hear it, too.
        canvas
          ..drawLine(at - const Offset(8, 95), at - const Offset(8, 84), Paint()..color = _ink..strokeWidth = 3)
          ..drawCircle(at - const Offset(8, 98), near ? 9 : 5 + sin(t * 0.8) * 1.5, Paint()..color = near ? const Color(0xffff4f1a) : const Color(0xffffcf33));
      case Attack.flock:
        // White, with black at the ends, and in no hurry to stop.
        final beat = sin(t * 0.5 + at.dy) * 17;
        canvas
          ..save()
          ..translate(at.dx, at.dy)
          ..scale(way, 1);
        shape(Path()..moveTo(-4, -4)..quadraticBezierTo(-22, -24 - beat, -40, -14 - beat * 1.5)..quadraticBezierTo(-22, -4 - beat * 0.4, 6, 4)..close(), const Color(0xff33303c));
        shape(Path()..addOval(const Rect.fromLTRB(-24, -9, 16, 10)), const Color(0xfffaf7ee));
        shape(Path()..moveTo(26, -7)..lineTo(52, -1)..lineTo(26, 3)..close(), const Color(0xffef5b2f));
        shape(Path()..addOval(const Rect.fromLTRB(10, -12, 30, 6)), const Color(0xfffaf7ee));
        canvas
          ..drawCircle(const Offset(22, -5), 2.2, Paint()..color = _ink)
          ..drawLine(const Offset(-22, 4), const Offset(-44, 9), Paint()..color = const Color(0xffef5b2f)..strokeWidth = 4..strokeCap = StrokeCap.round);
        shape(Path()..moveTo(6, -4)..quadraticBezierTo(-12, -30 - beat * 1.3, -30, -26 - beat * 1.9)..quadraticBezierTo(-20, -8 - beat * 0.5, -8, 2)..close(), const Color(0xfffaf7ee));
        canvas.restore();
      case Attack.wave:
        // The ground itself.
        final far = 1 - s.left / 30, high = r * 2 * (1 - far * 0.5);
        for (var i = 0; i < 3; i++) {
          final x = at.dx - way * i * 17, h = high * (1 - i * 0.28);
          shape(Path()..addPolygon([Offset(x - 13, at.dy + 2), Offset(x + way * 7, at.dy - h), Offset(x + 13, at.dy + 2)], true), switch (game.place) { Place.outback => const Color(0xffc2512b), Place.roofs => const Color(0xff7c8ca6), _ => const Color(0xff9b6f4c) });
        }
      case Attack.embers:
        final big = min(1.0, s.left / 25);
        for (var i = 0; i < 9; i++) {
          final up = (t * 0.045 + i / 9) % 1;
          canvas.drawCircle(at + Offset(sin(i * 2.4 + t * 0.09) * r * 0.75, -up * r * 2.3 * big), r * (0.62 - up * 0.45) * big, Paint()..color = Color.lerp(const Color(0xffffc21a), const Color(0xffff3d0a), min(1, up * 1.6))!.withValues(alpha: 1 - up * 0.45));
        }
      case Attack.bits:
        final lies = s.vx == 0;
        canvas
          ..save()
          ..translate(at.dx, at.dy - (lies ? 6 : r))
          ..rotate(lies ? at.dx % 6 : t * 0.4);
        shape(Path()..addPolygon([Offset(-r, r * 0.5), Offset(-r * 0.2, -r), Offset(r, -r * 0.1), Offset(r * 0.3, r * 0.8)], true), const Color(0xfffbf6e9));
        canvas
          ..drawLine(Offset(-r * 0.4, r * 0.3), Offset(r * 0.4, -r * 0.3), Paint()..color = const Color(0xff2f5fb3)..strokeWidth = 4)
          ..restore();
      case Attack.goo:
        final wide = r * 1.3 * min(1.0, s.left / 40), pool = Rect.fromCenter(center: at + const Offset(0, 1), width: wide * 2, height: 15);
        canvas
          ..drawOval(pool, Paint()..color = const Color(0xff7fd957))
          ..drawOval(pool, edge)
          ..drawCircle(at + Offset(wide * 0.3, -3 - (t * 0.2) % 8), 4, Paint()..color = const Color(0xffb8f29b));
      default:
        return false;
    }
    return true;
  }

  /// Iron, in three storeys, [high] above the ground so far.
  void _tower(Canvas canvas, Offset at, double high) {
    if (high <= 0) return;
    const iron = Color(0xff8a6a4f);
    final edge = Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(at.dx - 80, at.dy - high - 40, at.dx + 80, at.dy))
      ..translate(at.dx, at.dy + Brawl.towerHigh - high);
    const h = Brawl.towerHigh + 0.0;
    final side = Path()
      ..moveTo(-46, 0)
      ..quadraticBezierTo(-14, -h * 0.45, -4, -h)
      ..lineTo(4, -h)
      ..quadraticBezierTo(14, -h * 0.45, 46, 0)
      ..lineTo(24, 0)
      ..quadraticBezierTo(0, -h * 0.26, -24, 0)
      ..close();
    canvas
      ..drawPath(side, Paint()..color = iron)
      ..save()
      ..clipPath(side);
    for (var i = 0; i < 12; i++) {
      canvas
        ..drawLine(Offset(-50, -i * 18), Offset(50, -i * 18 - 40), Paint()..color = const Color(0xff5f4736)..strokeWidth = 2.4)
        ..drawLine(Offset(50, -i * 18), Offset(-50, -i * 18 - 40), Paint()..color = const Color(0xff5f4736)..strokeWidth = 2.4);
    }
    canvas
      ..restore()
      ..drawPath(side, edge);
    for (final (y, wide) in const [(-0.28, 27.0), (-0.52, 17.0)]) {
      final floor = Rect.fromCenter(center: Offset(0, h * y), width: wide * 2, height: 8);
      canvas
        ..drawRect(floor, Paint()..color = iron)
        ..drawRect(floor, edge);
    }
    canvas.restore();
  }

  /// How far an attack is: from 0 to -1 while drawing back, 1 when it hits, and
  /// back to 0.
  static double _through(Body b) {
    final a = b.attack!;
    if (b.frame < a.before) return -min(1.0, (b.frame + 1) / min(a.before, 7));
    return b.hits ? min(1.0, (b.frame - a.before + 1) / 2) : 1 - (b.frame - a.before - a.on) / a.after;
  }

  /// Where what is in the hand points when it is held quietly, and how long it is.
  static (double, double) _tool(Fighter f) => switch (f) {
        Fighter.spike => (-0.95, 46),
        Fighter.plank => (-1.15, 34),
        Fighter.hoop => (-1.25, 26),
        Fighter.twinkle => (-1.8, 20),
        Fighter.blob => (-1.35, 18),
        Fighter.roo || Fighter.kip || Fighter.digger => (-1.2, 14),
        Fighter.zwerg => (-1.0, 40),
        _ => (0, 6),
      };

  static const _throws = {Attack.axe, Attack.flask, Attack.croissant, Attack.boomerang, Attack.splash, Attack.bundle, Attack.shards};

  Pose _pose(Body b, double t) {
    final f = b.fighter, a = b.attack;
    if (b.bound) return Pose(lead: const Offset(-0.9, 0), other: const Offset(0.8, 0), lean: sin(t * 0.8) * 0.12, mood: Mood.hurt);
    if (b.stun > 0) return Pose.hurt(t);
    if (b.hang > 0) return Pose(reach: Offset(f.radius + 4, -22), other: const Offset(1.4, -1.5), front: Offset(-0.1, sin(t * 0.1) * 0.12), back: Offset(0.1, -sin(t * 0.1) * 0.12));
    if (a == null) return !b.ground ? Pose.air(-b.vy.toDouble(), t) : b.vx.abs() > 200 ? Pose.run(t) : Pose.stand(t);
    final k = _through(b), out = max(0.0, k);
    if (a == Attack.rump) return Pose(front: Offset(0.3 * k, 0), back: Offset(-0.3 * k, 0), lead: const Offset(-0.2, -0.3), other: const Offset(0.2, -0.3), lean: 0.6 * k.abs(), mood: Mood.wild);
    // It hits with its tip, and has the hands on its back.
    if (f == Fighter.baton && a.normal && !a.around && a != f.down) {
      return const Pose(lead: Offset(-0.5, -1.2), other: Offset(-0.4, -1.2), front: Offset(0.3, 0), back: Offset(-0.4, 0), mood: Mood.wild);
    }
    if (_throws.contains(a)) {
      final arm = Pose.smash(k);
      return Pose(lead: arm.lead, other: arm.other, front: arm.front, back: arm.back, lean: arm.lean, swing: arm.swing, mood: Mood.wild, empty: k > 0);
    }
    final (rest, long) = _tool(f);
    final to = Offset((a.x + (a.x > 20 ? f.reach : 0)).toDouble(), a.y.toDouble()), way = to.distance < 1 ? 0.0 : to.direction;
    // The hand is there where it hits, with what it holds at the end of it.
    final hand = to - Offset.fromDirection(way, long);
    if (a == f.smashDown || a == f.down && b.ground || (f == Fighter.whirl || f == Fighter.roo) && (a == f.side || a == f.smashSide)) {
      final foot = a.around ? Offset(f.radius * 1.7, f.foot - 8.0) : to;
      return Pose(
        kick: k > 0 ? Offset.lerp(Offset(f.radius * 0.4, f.foot - 5.0), foot, out) : null,
        front: Offset(min(0, k) * 0.7, min(0, k) * 0.3),
        lead: Offset(-0.5 * out + 0.4 * min(0, k), -0.7),
        other: const Offset(-0.5, -0.7),
        lean: -0.3 * k,
        squash: 0.1,
        mood: Mood.wild,
      );
    }
    if (a.normal && a.around) return Pose(lead: Offset(0.75, -0.55 + 0.2 * k), other: Offset(-0.75, -0.55 + 0.2 * k), front: const Offset(0.3, 0), back: const Offset(-0.3, 0), swing: -rest, mood: Mood.wild);
    if (a.lifts) {
      return Pose(
        reach: k > 0 ? Offset(f.radius * 0.5, -f.foot - 16.0) : null,
        other: const Offset(-0.25, 0.25),
        front: Offset(0.05, 0.1 - out * 0.5),
        back: const Offset(-0.15, 0.1),
        squash: k < 0 ? 0.16 * -k : -0.12,
        swing: (-pi / 2 - rest) * out,
        mood: Mood.wild,
      );
    }
    if (a.normal || a == Attack.lasso || a == Attack.angling || a == Attack.pole) {
      if (k < 0) {
        final back = Pose.smash(a == f.jab ? k * 0.45 : k);
        // Down on its knees before it goes up.
        return a.y < -30 ? Pose(lead: Offset(-0.2 * -k, 0.5 * -k), other: Offset(0, 0.2 * -k), lean: 0.2 * k, squash: -0.16 * k, swing: 0.8 * -k, mood: Mood.wild) : back;
      }
      final body = Pose.smash(k), high = a.y < -30;
      return Pose(
        reach: Offset.lerp(Offset(f.radius * 1.2, 4), hand, k),
        other: high ? const Offset(-0.3, 0.1) : body.other,
        front: high ? const Offset(0.1, 0) : body.front,
        back: high ? const Offset(-0.2, 0) : body.back,
        lean: high ? 0.05 : body.lean * (a == f.jab ? 0.5 : 1),
        squash: high ? -0.12 * k : body.squash,
        swing: (way - rest) * k,
        mood: Mood.wild,
      );
    }
    return switch (a) {
      Attack.ram => Pose(lead: const Offset(-0.4, 0.1), other: const Offset(0.2, 0.1), front: Pose.run(t).front, back: Pose.run(t).back, lean: 0.75, mood: Mood.wild),
      Attack.flurry => Pose(lead: Offset(0.6 + sin(t * 1.3) * 0.7, -0.25), other: Offset(1.6 - sin(t * 1.3) * 0.8, -0.3), front: const Offset(0.35, 0), back: const Offset(-0.45, 0), lean: 0.25, mood: Mood.wild),
      Attack.shot || Attack.hoop || Attack.note || Attack.thrust => Pose(lead: Offset(0.9 * k, -0.3 * k.abs()), other: Offset(-0.5 * k, -0.1), front: Offset(0.4 * k, 0), back: Offset(-0.4 * k, 0), lean: 0.25 * k, swing: -rest * out, mood: Mood.wild),
      Attack.dropKick => const Pose(front: Offset(1.2, -0.9), back: Offset(1.5, -0.6), lead: Offset(-0.7, -0.4), other: Offset(-0.5, -0.6), lean: -0.7, mood: Mood.wild),
      Attack.cube => Pose(front: Offset(0.3 * k, 0), back: Offset(-0.3 * k, 0), lead: const Offset(-0.2, -0.3), other: const Offset(0.2, -0.3), lean: 0.55 * k.abs(), squash: 0.12 * k, mood: Mood.wild),
      Attack.bulldoze => Pose(lead: const Offset(-0.3, 0.2), other: const Offset(0.4, 0.2), front: Pose.run(t).front, back: Pose.run(t).back, lean: 0.65, mood: Mood.wild),
      Attack.stagger => Pose(lead: Offset(sin(t * 0.5) * 0.8, -0.8), other: Offset(-sin(t * 0.5) * 0.8, -0.8), front: Pose.run(t).front, back: Pose.run(t).back, lean: sin(t * 0.35) * 0.7, mood: Mood.wild),
      Attack.slide => const Pose(front: Offset(1.2, 0), back: Offset(0.9, -0.1), lead: Offset(-0.3, -0.8), other: Offset(-0.5, -0.8), lean: -0.45, mood: Mood.wild),
      Attack.cling => Pose(lead: Offset(0.9 + sin(t * 1.2) * 0.3, -0.5), other: Offset(1.7 - sin(t * 1.2) * 0.3, -0.6), front: const Offset(0.4, -0.3), back: const Offset(-0.3, -0.2), lean: 0.4, mood: Mood.wild),
      Attack.fleche => const Pose(lead: Offset(-0.4, -1.4), other: Offset(-0.3, -1.4), front: Offset(-0.2, 0), back: Offset(0.2, 0), mood: Mood.wild),
      Attack.nap => Pose(lead: const Offset(-0.5, -0.6), other: const Offset(0.7, -0.6), squash: sin(t * 0.09) * 0.07),
      Attack.stink => Pose(lead: Offset(0.3 * k, -0.9), other: Offset(-0.3 * k, -0.9), squash: 0.12 * k, mood: Mood.wild),
      // Up there it comes from.
      Attack.starfall || Attack.cloud || Attack.flock => Pose(lead: Offset(0.9, -2.0 + 0.1 * sin(t)), other: const Offset(-0.5, 0.2), front: const Offset(0.1, 0), back: const Offset(-0.1, 0), lean: -0.12, mood: Mood.wild),
      Attack.knot => Pose(lead: Offset(1.3 * k, -0.4), other: Offset(1.5 * k, 0.1), front: Offset(0.3 * k, 0), back: Offset(-0.4 * k, 0), lean: 0.3 * k, mood: Mood.wild),
      Attack.volley || Attack.joey || Attack.roller || Attack.gnome => Pose(lead: Offset(0.9 * k, 0.5 * k.abs()), other: Offset(0.7 * k, 0.3), front: Offset(0.3 * k, 0), back: Offset(-0.4 * k, 0), lean: 0.3 * k, squash: 0.1 * k.abs(), mood: Mood.wild),
      Attack.mirror || Attack.stone => const Pose(lead: Offset(-0.5, -0.3), other: Offset(0.6, -0.3), squash: 0.06, mood: Mood.wild),
      _ => const Pose(lead: Offset(0.4, -0.9), other: Offset(-0.4, -0.9), front: Offset(0.15, -0.3), back: Offset(-0.15, -0.3), mood: Mood.wild),
    };
  }

  /// Whether what one sees of a hit is in front of who does it.
  static bool _over(Attack a) => a.smash && !a.around || const {Attack.lasso, Attack.angling, Attack.flame}.contains(a);

  static const _grey = ColorFilter.matrix([0.3, 0.45, 0.1, 0, 14, 0.3, 0.45, 0.1, 0, 14, 0.3, 0.45, 0.1, 0, 20, 0, 0, 0, 1, 0]);

  void _body(Canvas canvas, Body b, int seat) {
    if (b.bag) return _bag(canvas, b);
    final at = Offset(b.x / Brawl.one, b.y / Brawl.one), r = b.fighter.radius.toDouble(), tall = b.fighter.foot.toDouble(), color = brawlColors[seat % brawlColors.length];
    if (b.hits && !_over(b.attack!)) _swing(canvas, b, at, color);
    if (b.attack == Attack.tornado && !b.hits || b.hits && b.attack == Attack.mirror) _around(canvas, b, at, color);
    // Stretched when it falls or flies, flat when it lands.
    final fast = (b.vy.abs() / 9000).clamp(0.0, 0.16);
    canvas
      ..save()
      ..translate(at.dx + (b.hold > 0 && b.stun > 0 ? sin(game.time * 3.0) * 4 : 0), at.dy)
      ..rotate(b.stun > 0
          ? game.time * 0.32 * (b.vx < 0 ? -1 : 1)
          : b.attack == Attack.dash
              ? game.time * 0.6 * b.facing
              : b.attack == Attack.comet && b.hits
                  ? game.time * 0.4 * b.facing
                  : 0)
      ..scale(1 - fast, 1 + fast);
    if (b.loads) {
      // The stronger it gets the more it shakes.
      final n = b.load / Brawl.loaded;
      canvas
        ..translate(sin(game.time * 2.6) * 5 * n, 0)
        ..drawCircle(Offset.zero, r * (1.3 + n * 0.7 + sin(game.time * 0.7) * 0.08), Paint()..color = Color.lerp(const Color(0xffffe066), const Color(0xffff5a36), n)!.withValues(alpha: 0.35 + n * 0.3));
    }
    switch (b.attack) {
      case Attack.topple:
        // Falls over its foot, lies there, and gets up again.
        final t = b.frame, lies = t < 9 ? -t / 60 : t < Attack.topple.before + 1 ? (t - 9) / 7 : t < 40 ? 1.0 : 1 - (t - 40) / 11;
        canvas
          ..translate(b.facing * r, tall)
          ..rotate(b.facing * lies.clamp(-0.2, 1) * pi / 2)
          ..translate(-b.facing * r, -tall);
      case Attack.nap:
        final lies = (b.frame < Attack.nap.before ? b.frame / Attack.nap.before : min(1.0, (Attack.nap.frames - b.frame) / Attack.nap.after)).clamp(0.0, 1.0);
        canvas
          ..translate(0, (tall - r * 1.15) * lies)
          ..rotate(-b.facing * lies * pi / 2);
      case Attack.salute || Attack.eiffel when b.hits:
        canvas
          ..translate(0, -tall * 0.3)
          ..scale(0.88, 1.3);
      case Attack.tap || Attack.rap when b.frame >= b.attack!.before - 3:
        canvas.rotate(b.facing * (b.attack == Attack.tap ? 0.9 : 1.35) * max(0.0, _through(b)));
      case Attack.burrow when b.frame < Attack.burrow.before:
        // Only the earth moves.
        for (var i = 0; i < 5; i++) {
          canvas.drawCircle(Offset((i - 2) * r * 0.42, tall - 3 - (i == 2 ? 5 : 0) + sin(game.time * 0.7 + i * 2) * 3), 11, Paint()..color = switch (game.place) { Place.outback => const Color(0xffc2512b), Place.roofs => const Color(0xff7c8ca6), _ => const Color(0xff9a6f4e) });
        }
        canvas
          ..clipRect(Rect.fromLTRB(-300, -400, 300, tall))
          ..translate(0, tall * 2.4 * min(1.0, b.frame / 8));
      case Attack.fleche || Attack.estoc when b.frame >= b.attack!.before - 3:
        // The whole of it is the sword.
        canvas.rotate(b.facing * (b.hits || b.frame < b.attack!.before ? 1.0 : max(0.0, _through(b))) * pi * 0.46);
      case Attack.moulinet || Attack.tailSpin || Attack.tantrum || Attack.spill || Attack.saucer || Attack.turntable || Attack.untwist || Attack.pirouette || Attack.lawn || Attack.tailSweep when b.hits:
        canvas.scale(cos(game.time * 0.9), 1);
      case Attack.souffle when b.hits:
        canvas.scale(1.3, 1.2);
      case Attack.leaven when b.hits:
        canvas.scale(0.85, 1.3);
      case Attack.wheel || Attack.wheelie || Attack.roll when b.hits:
        canvas.rotate(game.time * 0.7 * b.facing);
      case Attack.pole when b.hits:
        canvas
          ..translate(0, tall)
          ..scale(0.8, 1.55)
          ..translate(0, -tall);
      case Attack.puddle when b.frame < Attack.puddle.before + Attack.puddle.on:
        canvas
          ..translate(0, tall)
          ..scale(b.hits ? 0.8 : 1.5, b.hits ? 1.7 : 0.22)
          ..translate(0, -tall);
      case Attack.balloon when b.hits:
        canvas.scale(1.4, 1.3);
      case Attack.portal when b.frame < Attack.portal.before + 4:
        canvas.scale(0.4 + (b.frame - Attack.portal.before).abs() / 9, 1.2);
      case Attack.flip || Attack.cartwheel || Attack.soar when b.hits:
        canvas.rotate(game.time * 0.4 * b.facing);
      case Attack.headspin when b.hits:
        canvas.scale(cos(game.time * 0.9), -1);
      case Attack.spin || Attack.tornado || Attack.copter || Attack.buzz || Attack.blades || Attack.corkscrew || Attack.glide || Attack.windmill:
        canvas.scale(cos(game.time * 0.9), 1);
      case Attack.drill when b.hits:
        canvas.scale(1, -1);
      default:
    }
    if (b.safe > 0 && b.safe ~/ 6 % 2 == 0) {
      canvas.drawCircle(Offset.zero, r * 1.35, Paint()..color = Colors.white.withValues(alpha: 0.4));
    }
    final stone = b.attack == Attack.stone && b.hits;
    if (stone) canvas.saveLayer(null, Paint()..colorFilter = _grey);
    paintCharacter(canvas, b.fighter, color, _pose(b, game.time.toDouble()), facing: const {Attack.cube, Attack.rump}.contains(b.attack) ? -b.facing : b.facing, time: game.time.toDouble(), armed: b.fighter != Fighter.roo || !game.shots.any((s) => s.by == seat && s.what == Attack.boomerang), bites: b.harm ~/ (b.fighter == Fighter.faience ? 25 : 50));
    if (b.bound) {
      // Dough all around, and salted.
      for (final (y, tilt) in const [(-0.25, 0.12), (0.12, -0.1), (0.48, 0.08)]) {
        final band = Path()
          ..moveTo(-r * 1.08, tall * y - tilt * r)
          ..quadraticBezierTo(0, tall * y + 11, r * 1.08, tall * y + tilt * r);
        for (final (tint, wide) in const [(_ink, 15.0), (Color(0xffc9762f), 9.0)]) {
          canvas.drawPath(band, Paint()..color = tint..style = PaintingStyle.stroke..strokeWidth = wide..strokeCap = StrokeCap.round);
        }
        for (final x in const [-0.6, 0.1, 0.7]) {
          canvas.drawRect(Rect.fromCenter(center: Offset(r * x, tall * y + 6 - x.abs() * 4), width: 5, height: 3.4), Paint()..color = Colors.white);
        }
      }
    }
    if (b.tipsy > 0) {
      // Left is right, and the other way round.
      for (var i = 0; i < 4; i++) {
        final a = game.time * 0.12 + i * pi / 2;
        canvas.drawCircle(Offset(cos(a) * r * 0.95, -tall - 16 + sin(a) * 7), 5, Paint()..color = i.isEven ? const Color(0xffa6203f) : const Color(0xffff8fa3));
      }
    }
    if (b.stinks > 0) {
      // One sees that it smells.
      final wave = Paint()..color = const Color(0xff8fbf3f).withValues(alpha: min(1.0, b.stinks / 30) * 0.85)..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.round;
      for (var i = -1; i < 2; i++) {
        final x = i * r * 0.7, y = -tall * 0.75 - (game.time * 0.5 + i * 7) % 16;
        canvas.drawPath(Path()..moveTo(x, y)..cubicTo(x - 9, y - 8, x + 9, y - 16, x, y - 24), wave);
      }
      for (var i = 0; i < 3; i++) {
        final a = game.time * 0.17 + i * 2.1;
        canvas.drawCircle(Offset(cos(a) * r * 1.4, sin(a * 1.7) * tall * 0.6 - 8), 3.2, Paint()..color = _ink);
      }
    }
    if (b.attack == Attack.nap && b.hits) {
      // Above it, and upright, although it lies.
      canvas
        ..translate(b.facing * r * 1.6, -tall * 0.5)
        ..rotate(b.facing * pi / 2);
      emoji(canvas, '💤', Offset.zero, 30);
    }
    if (stone) canvas.restore();
    canvas.restore();
    if (b.hits && _over(b.attack!)) _swing(canvas, b, at, color);
    final name = seat < names.length ? names[seat] : '';
    if (name.isNotEmpty) {
      nameTag(canvas, name, at + Offset(0, -tall - (seat == me ? 86 : 62)), 19);
    }
    if (seat == me) {
      final top = at + Offset(0, -tall - 50);
      canvas.drawPath(Path()..addPolygon([top + const Offset(-10, -8), top + const Offset(10, -8), top + const Offset(0, 6)], true), Paint()..color = color);
    }
  }

  /// The wind that sucks in, or the shine of the mirror.
  void _around(Canvas canvas, Body b, Offset at, Color color) {
    if (b.attack == Attack.mirror) {
      canvas.drawCircle(at, 52, Paint()..color = Colors.white.withValues(alpha: 0.55)..style = PaintingStyle.stroke..strokeWidth = 6);
      return;
    }
    for (var i = 0; i < 5; i++) {
      final wide = 50.0 + i * 38 - (game.time * 3 % 38);
      canvas.drawOval(Rect.fromCenter(center: at + Offset(0, 24 - i * 22), width: wide * 2, height: 26), Paint()..color = color.withValues(alpha: 0.5 - i * 0.07)..style = PaintingStyle.stroke..strokeWidth = 5);
    }
  }

  /// Where it hits.
  void _swing(Canvas canvas, Body b, Offset at, Color color) {
    final a = b.attack!, done = (b.frame - a.before) / a.on;
    if (a.size == 0) return;
    final to = at + Offset(b.facing * (a.x + (a.x > 20 ? b.fighter.reach : 0)).toDouble(), a.y.toDouble()), size = a.size + b.load / 3;
    final glow = Paint()..color = Color.lerp(color, Colors.white, 0.55)!.withValues(alpha: 0.75 * (1 - done * 0.6));
    if (a == Attack.lasso) {
      // Around whoever is there, and back with them.
      final loop = Rect.fromCenter(center: to, width: size * 2, height: size * 0.9);
      for (final (tint, wide) in const [(Color(0xff2a2430), 8.0), (Color(0xffe8c07a), 4.0)]) {
        final rope = Paint()..color = tint..strokeWidth = wide..style = PaintingStyle.stroke..strokeCap = StrokeCap.round;
        canvas
          ..drawLine(at + Offset(b.facing * 60.0, a.y.toDouble()), Offset(to.dx - b.facing * size, to.dy), rope)
          ..drawOval(loop, rope);
      }
      return;
    }
    if (a == Attack.shatter) {
      // Pieces everywhere. The rest is glued together again.
      for (var i = 0; i < 12; i++) {
        final p = to + Offset.fromDirection(i * pi / 6, size * (0.35 + done * 0.75)), c = Offset.fromDirection(i * 2.1 + done * 4, 13);
        final piece = Path()..addPolygon([p + c, p + Offset(-c.dy, c.dx) * 0.9, p - c * 0.8, p + Offset(c.dy, -c.dx) * 0.6], true);
        canvas
          ..drawPath(piece, Paint()..color = i % 3 == 0 ? const Color(0xff2f5fb3) : const Color(0xfffbf6e9))
          ..drawPath(piece, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3);
      }
      return;
    }
    if (a == Attack.angling) {
      // A line, and a float at its end.
      final from = at + Offset(b.facing * 62.0, -34), low = Offset((from.dx + to.dx) / 2, to.dy + 14);
      canvas.drawPath(Path()..moveTo(from.dx, from.dy)..quadraticBezierTo(low.dx, low.dy, to.dx, to.dy), Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3);
      for (final (start, tint) in const [(0.0, Colors.white), (pi, Color(0xffe0352f))]) {
        canvas.drawArc(Rect.fromCircle(center: to, radius: 12), start, pi, true, Paint()..color = tint);
      }
      canvas.drawCircle(to, 12, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3);
      return;
    }
    if (a == Attack.flame) {
      // Out of its mouth, wider the farther it gets.
      final from = at + Offset(b.facing * b.fighter.radius * 1.15, -b.fighter.foot * 0.34);
      for (var i = 0; i < 16; i++) {
        final way = (game.time * 0.07 + i / 16) % 1, p = Offset.lerp(from, to + Offset(b.facing * size * 0.7, 0), way)! + Offset(0, sin(i * 2.4 + game.time * 0.4) * way * size * 0.6);
        canvas.drawCircle(p, 7 + way * size * 0.42, Paint()..color = Color.lerp(const Color(0xffffe066), const Color(0xffff4f1a), way)!.withValues(alpha: 0.9 - way * 0.55));
      }
      return;
    }
    if (a.normal && a.around) {
      // All around it.
      canvas.drawOval(Rect.fromCenter(center: to, width: size * (1.9 + done * 0.3), height: size * (a.y > 20 ? 0.8 : 1.9)), glow..style = PaintingStyle.stroke..strokeWidth = 10);
      return;
    }
    canvas.drawCircle(to, size * (0.75 + done * 0.35), glow..color = glow.color.withValues(alpha: glow.color.a * (a.normal ? 0.6 : 0.8)));
    if (!a.smash) return;
    // One hears it, nearly.
    for (var i = 0; i < 8; i++) {
      final ray = Offset.fromDirection(i * pi / 4 + 0.3);
      canvas.drawLine(to + ray * size * (0.8 + done * 0.4), to + ray * size * (1.15 + done * 0.6), Paint()..color = Colors.white.withValues(alpha: 1 - done)..strokeWidth = 6..strokeCap = StrokeCap.round);
    }
  }

  /// An arrow at the edge for who can't be seen.
  void _outside(Canvas canvas, Size size, Rect camera, double scale) {
    for (final (i, b) in game.bodies.indexed) {
      if (!b.here) continue;
      final at = (Offset(b.x / Brawl.one, b.y / Brawl.one) - camera.topLeft) * scale;
      if ((Offset.zero & size).inflate(10).contains(at)) continue;
      final edge = Offset(at.dx.clamp(22, size.width - 22), at.dy.clamp(22, size.height - 22));
      canvas
        ..drawCircle(edge, 16, Paint()..color = brawlColors[i % brawlColors.length])
        ..drawCircle(edge, 16, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 3);
    }
  }

  @override
  bool shouldRepaint(BrawlPainter old) => true;
}

/// A fighter by itself, with its middle at the middle.
void paintFighter(Canvas canvas, Fighter? fighter, int seat, {int facing = 1, Pose? pose, double time = 0, bool armed = false, bool hat = true}) =>
    paintCharacter(canvas, fighter, brawlColors[seat % brawlColors.length], pose ?? Pose.stand(time), facing: facing, time: time, armed: armed, hat: hat);

/// A fighter by itself, to choose one.
class FighterView extends StatelessWidget {
  const FighterView(this.fighter, this.seat, {super.key, this.size = 72});
  final Fighter fighter;
  final int seat;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _FighterPainter(fighter, seat));
}

class _FighterPainter extends CustomPainter {
  _FighterPainter(this.fighter, this.seat);
  final Fighter fighter;
  final int seat;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      // Room for a hat.
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width / (fighter.foot > 45 ? 156 : 122))
      ..translate(-4, 17);
    paintFighter(canvas, fighter, seat, armed: true);
  }

  @override
  bool shouldRepaint(_FighterPainter old) => (old.fighter, old.seat) != (fighter, seat);
}
