import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/brawl.dart';
import '../fast/sparks.dart';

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
              colors: dark ? const [Color(0xff15183a), Color(0xff4a2c66), Color(0xff94506e)] : const [Color(0xff79c5ee), Color(0xffc4e6f2), Color(0xffffe6bf)],
            ).createShader(sky));
    final camera = show.camera;
    if (camera == null) return;
    final scale = size.width / camera.width;
    _hills(canvas, size, camera, scale);
    canvas
      ..save()
      ..translate(size.width / 2 + sin(game.time * 1.9) * show.shake, size.height / 2 + cos(game.time * 2.3) * show.shake)
      ..scale(scale)
      ..translate(-camera.center.dx, -camera.center.dy);
    game.contest == Contest.longShot ? _field(canvas, camera) : _stage(canvas);
    for (final (x, y) in game.targets) {
      final at = Offset(x.toDouble(), y.toDouble());
      for (final (r, color) in const [(26.0, Colors.white), (20.0, Color(0xffe5533a)), (13.0, Colors.white), (7.0, Color(0xffe5533a))]) {
        canvas.drawCircle(at, r, Paint()..color = color);
      }
    }
    for (final s in game.shots) {
      final at = Offset(s.x / Brawl.one, s.y / Brawl.one), color = brawlColors[s.by % brawlColors.length];
      if (s.hoop) {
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
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(game.time * 0.4 * s.vx.sign);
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
    final grass = Paint()..color = dark ? const Color(0xff5fae6b) : const Color(0xff62b35a);
    final earth = Paint()..color = dark ? const Color(0xff5b4152) : const Color(0xff9a6f4e);
    final deep = Paint()..color = dark ? const Color(0xff432f42) : const Color(0xff7d573c);
    for (final l in game.ledges) {
      final at = Rect.fromLTRB(l.left.toDouble(), l.y.toDouble(), l.right.toDouble(), l.y + (l.solid ? 70 : 18));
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
    }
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

  void _body(Canvas canvas, Body b, int seat) {
    if (b.bag) return _bag(canvas, b);
    final at = Offset(b.x / Brawl.one, b.y / Brawl.one), r = b.fighter.radius.toDouble(), tall = b.fighter.foot.toDouble();
    final color = b.attack == Attack.stone && b.hits ? const Color(0xff8f9299) : brawlColors[seat % brawlColors.length];
    if (b.attack == Attack.tornado && !b.hits || b.hits && b.attack == Attack.mirror) _around(canvas, b, at, color);
    if (b.hits) _swing(canvas, b, at, color);
    // Stretched when it falls or flies, flat when it lands.
    final fast = (b.vy.abs() / 9000).clamp(0.0, 0.22);
    final walk = b.ground && b.vx.abs() > 200 ? sin(game.time * 0.45) : 0.0;
    canvas
      ..save()
      ..translate(at.dx + (b.hold > 0 && b.stun > 0 ? sin(game.time * 3.0) * 4 : 0), at.dy);
    // Feet first: they are behind.
    if (b.stun == 0 && !b.flat && b.fighter != Fighter.whirl && b.attack != Attack.topple) {
      for (final side in const [-1, 1]) {
        final lift = b.ground ? max(0.0, walk * side) * 9 : -5.0;
        canvas.drawOval(Rect.fromCenter(center: Offset(side * r * 0.42 + walk * side * 6, tall - r * 0.08 - lift), width: r * 0.5, height: r * 0.3), Paint()..color = Color.lerp(color, Colors.black, 0.35)!);
      }
    }
    canvas.rotate(b.stun > 0
        ? game.time * 0.32 * (b.vx < 0 ? -1 : 1)
        : b.attack == Attack.dash
            ? game.time * 0.6 * b.facing
            : b.attack == Attack.comet && b.hits
                ? game.time * 0.4 * b.facing
            : (b.vx / 1500 * 0.13).clamp(-0.25, 0.25));
    canvas.scale(1 - fast, 1 + fast);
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
      case Attack.haymaker || Attack.swing || Attack.stretch when b.frame < b.attack!.before:
        // Takes a swing.
        canvas.rotate(-b.facing * 0.35 * b.frame / b.attack!.before);
      case Attack.spin || Attack.tornado || Attack.copter || Attack.buzz || Attack.blades || Attack.corkscrew:
        canvas.scale(cos(game.time * 0.9), 1);
      case Attack.drill when b.hits:
        canvas.scale(1, -1);
      default:
    }
    if (b.safe > 0 && b.safe ~/ 6 % 2 == 0) {
      canvas.drawCircle(Offset.zero, r * 1.35, Paint()..color = Colors.white.withValues(alpha: 0.4));
    }
    final shape = switch (b.fighter) {
      Fighter.dot => Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r)),
      Fighter.brick => Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCircle(center: Offset.zero, radius: r * 0.94), Radius.circular(r * 0.24))),
      Fighter.plank => Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: r * 1.9, height: tall * 1.96), Radius.circular(r * 0.35))),
      Fighter.spike => _cone(r),
      Fighter.whirl => _cone(r).transform(Matrix4.diagonal3Values(1, -1, 1).storage),
      Fighter.hoop => Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(Rect.fromCircle(center: Offset.zero, radius: r))
        ..addOval(Rect.fromCircle(center: Offset(0, r * 0.42), radius: r * 0.34)),
      Fighter.twinkle => Path()
        ..addPolygon([for (var i = 0; i < 10; i++) Offset.fromDirection(pi * i / 5 - pi / 2, i.isEven ? r * 1.2 : r * 0.68)], true),
      Fighter.blob => Path()
        ..moveTo(-r, r * 0.95)
        ..cubicTo(-r * 1.25, -r * 0.2, -r * 0.6, -r, 0, -r)
        ..cubicTo(r * 0.6, -r, r * 1.25, -r * 0.2, r, r * 0.95)
        ..quadraticBezierTo(r * 0.75, r * 0.7, r * 0.5, r * 0.95)
        ..quadraticBezierTo(r * 0.25, r * 0.7, 0, r * 0.95)
        ..quadraticBezierTo(-r * 0.25, r * 0.7, -r * 0.5, r * 0.95)
        ..quadraticBezierTo(-r * 0.75, r * 0.7, -r, r * 0.95),
    };
    canvas
      ..drawPath(shape, Paint()..color = color)
      ..drawPath(
          shape,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..strokeJoin = StrokeJoin.round
            ..color = Color.lerp(color, Colors.black, 0.42)!);
    _face(canvas, b, r);
    canvas.restore();
    final name = seat < names.length && seat != me ? names[seat] : '';
    if (name.isNotEmpty) {
      nameTag(canvas, name, at + Offset(0, -tall - 38), 19);
    }
    if (seat == me) {
      final top = at + Offset(0, -tall - 26);
      canvas.drawPath(Path()..addPolygon([top + const Offset(-10, -8), top + const Offset(10, -8), top + const Offset(0, 6)], true), Paint()..color = color);
    }
  }

  static Path _cone(double r) => Path()
    ..moveTo(0, -r * 1.2)
    ..quadraticBezierTo(r * 0.35, -r * 0.5, r * 1.05, r * 0.7)
    ..quadraticBezierTo(r * 0.9, r * 0.98, 0, r)
    ..quadraticBezierTo(-r * 0.9, r * 0.98, -r * 1.05, r * 0.7)
    ..quadraticBezierTo(-r * 0.35, -r * 0.5, 0, -r * 1.2);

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

  void _face(Canvas canvas, Body b, double r) {
    final look = b.facing * r * 0.18, y = switch (b.fighter) { Fighter.spike => r * 0.18, Fighter.whirl => -r * 0.5, Fighter.hoop => -r * 0.45, Fighter.plank => -b.fighter.foot * 0.5, _ => -r * 0.08 };
    final ink = Paint()
      ..color = const Color(0xff26262b)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = r * 0.1;
    for (final side in const [-1, 1]) {
      final eye = Offset(side * r * 0.32 + look, y);
      if (b.stun > 0) {
        canvas
          ..drawLine(eye + Offset(-r * 0.12, -r * 0.12), eye + Offset(r * 0.12, r * 0.12), ink)
          ..drawLine(eye + Offset(-r * 0.12, r * 0.12), eye + Offset(r * 0.12, -r * 0.12), ink);
        continue;
      }
      canvas
        ..drawCircle(eye, r * 0.21, Paint()..color = Colors.white)
        ..drawCircle(eye + Offset(b.facing * r * 0.07, 0), r * 0.11, Paint()..color = const Color(0xff26262b));
      // Angry while hitting.
      if (b.attack != null) canvas.drawLine(eye + Offset(-side * r * 0.2, -r * 0.16), eye + Offset(side * r * 0.2, -r * 0.34), ink);
    }
    // Its hole is mouth enough.
    if (b.fighter == Fighter.hoop) return;
    final mouth = Offset(look, y + r * 0.42);
    if (b.stun > 0 || b.attack != null) {
      canvas.drawOval(Rect.fromCenter(center: mouth, width: r * 0.3, height: r * (b.stun > 0 ? 0.36 : 0.22)), Paint()..color = const Color(0xff26262b));
    } else {
      canvas.drawArc(Rect.fromCenter(center: mouth - Offset(0, r * 0.1), width: r * 0.5, height: r * 0.34), 0.4, 2.34, false, ink);
    }
  }

  /// Where it hits.
  void _swing(Canvas canvas, Body b, Offset at, Color color) {
    final a = b.attack!, done = (b.frame - a.before) / a.on;
    if (a.size == 0) return;
    final to = at + Offset(b.facing * (a.x + (a.x > 20 ? b.fighter.reach : 0)).toDouble(), a.y.toDouble()), size = a.size + b.load / 3;
    final glow = Paint()..color = Color.lerp(color, Colors.white, 0.55)!.withValues(alpha: 0.75 * (1 - done * 0.6));
    switch (a) {
      case _ when a.normal && a.around:
        // All around it.
        canvas
          ..drawCircle(to, size * (0.9 + done * 0.15), glow..style = PaintingStyle.stroke..strokeWidth = 14)
          ..drawCircle(to, size * 0.8, Paint()..color = Color.lerp(color, Colors.white, 0.4)!.withValues(alpha: 0.35));
      case _ when a.normal:
        canvas
          ..drawLine(at, to, Paint()..color = Color.lerp(color, Colors.black, 0.35)!..strokeWidth = 12..strokeCap = StrokeCap.round)
          ..drawCircle(to, size * (0.8 + done * 0.3), glow)
          ..drawCircle(to, size * 0.52, Paint()..color = Color.lerp(color, Colors.black, 0.2)!);
      default:
        canvas.drawCircle(to, size * (0.9 + 0.25 * sin(done * pi)), glow);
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
void paintFighter(Canvas canvas, Fighter fighter, int seat, {int facing = 1}) {
  final game = Brawl([fighter], seed: 1);
  BrawlPainter(game, Show(), dark: false, me: -1)._body(canvas, game.bodies.single..x = 0..y = 0..facing = facing, seat);
}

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
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width / (fighter.foot > 45 ? 128 : 100));
    paintFighter(canvas, fighter, seat);
  }

  @override
  bool shouldRepaint(_FighterPainter old) => (old.fighter, old.seat) != (fighter, seat);
}
