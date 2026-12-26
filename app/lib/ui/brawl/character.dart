import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/brawl.dart' show Fighter;

/// How somebody holds themselves, looking to the right. Hands and feet are from
/// where they hang when standing, in halves of how wide the body is.
class Pose {
  const Pose({this.lead = Offset.zero, this.other = Offset.zero, this.front = Offset.zero, this.back = Offset.zero, this.lean = 0, this.squash = 0, this.swing = 0, this.mood = Mood.calm});

  /// Breathes, and shifts from one foot to the other.
  factory Pose.stand(double t) => Pose(lead: Offset(0, sin(t * 0.08) * 0.07), other: Offset(0, sin(t * 0.08 + 1) * 0.07), squash: sin(t * 0.08) * 0.025);

  factory Pose.run(double t) {
    final a = sin(t * 0.42), b = cos(t * 0.42);
    return Pose(
      front: Offset(a * 0.75, -max(0, b) * 0.42),
      back: Offset(-a * 0.75, -max(0, -b) * 0.42),
      lead: Offset(0.1 - a * 0.4, 0.12 - a.abs() * 0.1),
      other: Offset(a * 0.4 - 0.1, 0.08 - a.abs() * 0.1),
      lean: 0.2,
      squash: b.abs() * 0.05,
    );
  }

  /// Drawn far back, and then all of it into the blow: from -1 to 1.
  factory Pose.smash(double k) => k < 0
      ? Pose(lead: Offset(1.9 * k, 0.75 * k), other: Offset(-0.5 * k, 0.1 * k), front: Offset(-0.35 * k, 0), back: Offset(0.45 * k, 0), lean: 0.38 * k, squash: -0.1 * k, swing: 1.5 * k, mood: Mood.wild)
      : Pose(lead: Offset(1.15 * k, -0.35 * k), other: Offset(-0.7 * k, 0.05), front: Offset(0.6 * k, 0), back: Offset(-0.75 * k, 0), lean: 0.42 * k, squash: -0.06 * k, swing: 1.25 * k, mood: Mood.wild);

  final Offset lead, other, front, back;
  final double lean, squash;

  /// How far what is in the hand is turned forward.
  final double swing;
  final Mood mood;
}

enum Mood { calm, wild, hurt }

const _ink = Color(0xff2a2430), _white = Color(0xfffffdf5), _gold = Color(0xffffc93c);

/// One of the eight, with the middle at zero and the feet at [Fighter.foot].
void paintCharacter(Canvas canvas, Fighter fighter, Color color, Pose pose, {int facing = 1, double time = 0}) {
  canvas
    ..save()
    ..scale(facing.toDouble(), 1);
  _Character(canvas, fighter, color, pose, time).paint();
  canvas.restore();
}

class _Character {
  _Character(this.canvas, this.f, this.color, this.pose, this.time);
  final Canvas canvas;
  final Fighter f;
  final Color color;
  final Pose pose;
  final double time;

  late final double w = f.radius * (f == Fighter.plank ? 0.98 : 0.86), tall = f.foot.toDouble();
  late final double legs = f == Fighter.plank ? 30 : f == Fighter.whirl ? 24 : 19;

  /// Of the body alone: from its middle to its top.
  late final double h = tall - legs / 2, middle = -legs / 2;
  late final Color dark = Color.lerp(color, _ink, 0.35)!, light = Color.lerp(color, Colors.white, 0.35)!;

  void _shape(Path path, Color fill, {double edge = 3.5}) => canvas
    ..drawPath(path, Paint()..color = fill)
    ..drawPath(path, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = edge..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round);

  void _round(Offset at, double r, Color fill, {double edge = 3.5}) => _shape(Path()..addOval(Rect.fromCircle(center: at, radius: r)), fill, edge: edge);
  void _line(Path path, Color color, double wide) =>
      canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = wide..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);

  /// A limb like a hose, bent to one side.
  void _hose(Offset from, Offset to, double bend, double wide, Color fill) {
    final way = to - from, half = Offset.lerp(from, to, 0.5)!, across = way.distance < 1 ? Offset.zero : Offset(-way.dy, way.dx) / way.distance * bend;
    final path = Path()
      ..moveTo(from.dx, from.dy)
      ..quadraticBezierTo(half.dx + across.dx, half.dy + across.dy, to.dx, to.dy);
    _line(path, _ink, wide + 6);
    _line(path, fill, wide);
  }

  void paint() {
    final thick = switch (f) { Fighter.brick => 13.0, Fighter.plank || Fighter.spike => 7.0, _ => 9.0 };
    final hip = Offset(0, tall - legs - 4), stand = tall - 5;
    // The body turns around the hips, and the arms go with it.
    Offset turned(Offset p) {
      final d = p - hip;
      return hip + Offset(d.dx * cos(pose.lean) - d.dy * sin(pose.lean), d.dx * sin(pose.lean) + d.dy * cos(pose.lean));
    }

    final wide = f == Fighter.whirl ? 0.28 : 0.42;
    final front = Offset(w * wide, stand) + pose.front * w, back = Offset(-w * wide, stand) + pose.back * w;
    final near = turned(Offset(-w * 0.66, middle + h * 0.12)), far = turned(Offset(w * 0.66, middle + h * 0.12));
    final arm = f == Fighter.brick ? 0.62 : 0.5;
    final lead = far + Offset(w * 0.42, h * arm * 0.55) + pose.lead * w, other = near + Offset(-w * 0.34, h * arm) + pose.other * w;

    _behind(turned);
    _hose(Offset(-w * 0.26, hip.dy), back, 5, thick, dark);
    _foot(back, dark: true);
    _hose(Offset(w * 0.26, hip.dy), front, -5, thick, color);
    _foot(front);
    canvas
      ..save()
      ..translate(hip.dx, hip.dy)
      ..rotate(pose.lean)
      ..scale(1 + pose.squash, 1 - pose.squash)
      ..translate(-hip.dx, -hip.dy);
    final body = _body();
    _shape(body, color, edge: 4);
    canvas
      ..save()
      ..clipPath(body)
      ..drawOval(Rect.fromCenter(center: Offset(-w * 0.35, middle - h * 0.5), width: w * 0.8, height: h * 0.55), Paint()..color = light.withValues(alpha: 0.45));
    _clothes();
    canvas.restore();
    canvas.drawPath(body, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 4..strokeJoin = StrokeJoin.round);
    _face();
    _hat();
    canvas.restore();
    _hose(near, other, 9, thick, color);
    _hand(other);
    _hose(far, lead, f == Fighter.whirl ? 8 : -8, thick, color);
    canvas
      ..save()
      ..translate(lead.dx, lead.dy)
      ..rotate(pose.swing);
    _holds();
    canvas.restore();
    _hand(lead, lead: true);
  }

  Path _body() {
    final top = middle - h, low = middle + h;
    return switch (f) {
      Fighter.dot => Path()..addOval(Rect.fromCenter(center: Offset(0, middle), width: w * 2, height: h * 2)),
      Fighter.brick => Path()..addRRect(RRect.fromLTRBR(-w, top, w, low, Radius.circular(w * 0.2))),
      Fighter.plank => Path()..addRRect(RRect.fromLTRBR(-w, top, w, low, Radius.circular(w * 0.38))),
      Fighter.spike => Path()
        ..moveTo(0, top - h * 0.12)
        ..quadraticBezierTo(w * 0.42, middle - h * 0.1, w, low - h * 0.24)
        ..quadraticBezierTo(w * 0.9, low + 1, 0, low)
        ..quadraticBezierTo(-w * 0.9, low + 1, -w, low - h * 0.24)
        ..quadraticBezierTo(-w * 0.42, middle - h * 0.1, 0, top - h * 0.12),
      Fighter.whirl => Path()
        ..moveTo(0, low + h * 0.1)
        ..quadraticBezierTo(w * 0.42, middle + h * 0.2, w * 1.06, top + h * 0.38)
        ..quadraticBezierTo(w * 0.9, top, 0, top)
        ..quadraticBezierTo(-w * 0.9, top, -w * 1.06, top + h * 0.38)
        ..quadraticBezierTo(-w * 0.42, middle + h * 0.2, 0, low + h * 0.1),
      Fighter.hoop => Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(Rect.fromCenter(center: Offset(0, middle), width: w * 2, height: h * 2))
        ..addOval(Rect.fromCircle(center: Offset(w * 0.05, middle + h * 0.42), radius: w * 0.33)),
      Fighter.twinkle => Path()..addPolygon([for (var i = 0; i < 10; i++) Offset(0, middle + h * 0.06) + Offset.fromDirection(pi * i / 5 - pi / 2, i.isEven ? w * 1.22 : w * 0.72)], true),
      Fighter.blob => Path()
        ..moveTo(-w, low)
        ..cubicTo(-w * 1.25, middle, -w * 0.75, top, w * 0.05, top)
        ..cubicTo(w * 0.85, top, w * 1.2, middle, w, low)
        ..quadraticBezierTo(w * 0.72, low - h * 0.3, w * 0.42, low)
        ..quadraticBezierTo(w * 0.14, low - h * 0.26, -w * 0.12, low)
        ..quadraticBezierTo(-w * 0.55, low - h * 0.3, -w, low),
    };
  }

  /// Capes and tails, that lag behind.
  void _behind(Offset Function(Offset) turned) {
    final blow = pose.lean * 26 + sin(time * 0.1) * 3;
    void cape(Color fill, double top, double low, double wide) {
      final a = turned(Offset(w * 0.3, middle + top * h)), b = turned(Offset(-w * 0.55, middle + top * h));
      _shape(
        Path()
          ..moveTo(a.dx, a.dy)
          ..lineTo(b.dx, b.dy)
          ..quadraticBezierTo(b.dx - w * 0.5 - blow, middle, -w * wide - blow * 1.6, middle + low * h)
          ..quadraticBezierTo(-w * 0.5 - blow, middle + low * h - 9, w * 0.1 - blow * 0.6, middle + low * h + 3)
          ..close(),
        fill,
      );
    }

    if (f == Fighter.spike) cape(const Color(0xff6d2e8c), 0.0, 1.0, 1.5);
    if (f == Fighter.hoop) cape(const Color(0xffb3202c), 0.0, 1.25, 1.15);
    if (f == Fighter.twinkle) cape(const Color(0xffff8fc7), -0.1, 1.15, 1.35);
  }

  void _clothes() {
    final low = middle + h, all = Rect.fromLTRB(-w * 1.3, middle - h * 1.3, w * 1.3, low + 10);
    void band(double from, double to, Color fill) => canvas
      ..drawRect(Rect.fromLTRB(all.left, middle + h * from, all.right, middle + h * to), Paint()..color = fill)
      ..drawLine(Offset(all.left, middle + h * from), Offset(all.right, middle + h * from), Paint()..color = _ink..strokeWidth = 3);
    switch (f) {
      case Fighter.dot:
        // Shorts with a champion's belt.
        band(0.5, 1.2, const Color(0xff23395b));
        band(0.42, 0.62, _gold);
        canvas.drawLine(Offset(all.left, middle + h * 0.62), Offset(all.right, middle + h * 0.62), Paint()..color = _ink..strokeWidth = 3);
        _round(Offset(w * 0.15, middle + h * 0.53), w * 0.19, _white, edge: 3);
      case Fighter.spike:
        band(0.52, 0.68, const Color(0xff4a2c1a));
        _shape(Path()..addRect(Rect.fromCenter(center: Offset(w * 0.12, middle + h * 0.6), width: 13, height: 11)), _gold, edge: 2.5);
      case Fighter.brick:
        // A vest that everybody sees, and a belt for the tools.
        for (final side in const [-1, 1]) {
          canvas.drawRect(Rect.fromLTRB(side < 0 ? -w : w * 0.62, middle + h * 0.18, side < 0 ? -w * 0.62 : w, low), Paint()..color = const Color(0xffff7a1a));
          canvas.drawRect(Rect.fromLTRB(side < 0 ? -w : w * 0.62, middle + h * 0.42, side < 0 ? -w * 0.62 : w, middle + h * 0.54), Paint()..color = const Color(0xffe9ff70));
        }
        band(0.66, 0.86, const Color(0xff6b4423));
        canvas.drawLine(Offset(-w, middle + h * 0.86), Offset(w, middle + h * 0.86), Paint()..color = _ink..strokeWidth = 3);
        _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(-w * 0.45, middle + h * 0.84), width: 17, height: 17), const Radius.circular(3))), const Color(0xff8a5a30), edge: 2.5);
      case Fighter.plank:
        // A checked shirt.
        band(0.1, 1.2, const Color(0xffc0392b));
        for (var i = 0; i < 6; i++) {
          canvas.drawLine(Offset(-w + i * w * 0.4, middle + h * 0.1), Offset(-w + i * w * 0.4, low), Paint()..color = const Color(0x55000000)..strokeWidth = 5);
          canvas.drawLine(Offset(-w, middle + h * (0.2 + i * 0.16)), Offset(w, middle + h * (0.2 + i * 0.16)), Paint()..color = const Color(0x55000000)..strokeWidth = 5);
        }
        for (final x in const [-0.5, 0.5]) {
          canvas.drawLine(Offset(w * x, middle + h * 0.1), Offset(w * x, low), Paint()..color = const Color(0xff3b2a1a)..strokeWidth = 6);
        }
      case Fighter.whirl:
        for (var i = 0; i < 3; i++) {
          final y = middle + h * (0.2 + i * 0.28);
          canvas.drawLine(Offset(-w, y + 5), Offset(w, y - 6), Paint()..color = (i.isEven ? _gold : _white)..strokeWidth = 6);
        }
      case Fighter.hoop:
        break;
      case Fighter.twinkle:
        for (var i = 0; i < 9; i++) {
          canvas.drawCircle(Offset(cos(i * 2.4) * w * 0.8, middle + h * 0.45 + sin(i * 3.7) * h * 0.4), 2.6, Paint()..color = _white.withValues(alpha: 0.6 + 0.4 * sin(time * 0.15 + i)));
        }
      case Fighter.blob:
        // One sees what is swimming in there.
        for (var i = 0; i < 6; i++) {
          final up = (time * 0.006 + i * 0.31) % 1;
          canvas.drawCircle(Offset(sin(i * 2.6) * w * 0.7, low - up * h * 1.7), 3.0 + i % 3 * 2, Paint()..color = light.withValues(alpha: 0.75 * (1 - up)));
        }
    }
  }

  void _foot(Offset at, {bool dark = false}) {
    final fill = switch (f) {
      Fighter.dot => _white,
      Fighter.spike || Fighter.hoop => const Color(0xff4a2c1a),
      Fighter.brick => const Color(0xffc98b3a),
      Fighter.plank => const Color(0xff6b4423),
      Fighter.whirl => const Color(0xff2ec4b6),
      Fighter.twinkle => const Color(0xffff4fa3),
      Fighter.blob => color,
    };
    final long = f == Fighter.brick ? 15.0 : 12.0, high = f == Fighter.brick ? 10.0 : 8.0;
    final shoe = Path()
      ..moveTo(at.dx - long * 0.6, at.dy + 5)
      ..lineTo(at.dx - long * 0.6, at.dy - high * 0.7)
      ..lineTo(at.dx + long * 0.25, at.dy - high * 0.7)
      ..quadraticBezierTo(at.dx + long * 1.3, at.dy - 2, at.dx + long * 1.25, at.dy + 5)
      ..close();
    _shape(shoe, dark ? Color.lerp(fill, _ink, 0.25)! : fill, edge: 3);
    if (f == Fighter.whirl) canvas.drawLine(at + Offset(-long * 0.6, 4), at + Offset(long * 1.2, 4), Paint()..color = _white..strokeWidth = 3);
  }

  void _hand(Offset at, {bool lead = false}) {
    switch (f) {
      case Fighter.dot:
        // Boxing gloves.
        _round(at, 14.5, const Color(0xffd7263d));
        _round(at + const Offset(-5, -7), 6, const Color(0xffd7263d), edge: 2.5);
        canvas.drawCircle(at + const Offset(5, -5), 3.4, Paint()..color = Colors.white70);
      case Fighter.brick:
        _round(at, 14, const Color(0xffe0b070));
        for (var i = -1; i < 2; i++) {
          canvas.drawLine(at + Offset(5, i * 6.0), at + Offset(12, i * 6.0), Paint()..color = _ink..strokeWidth = 2.4);
        }
      case Fighter.blob:
        _round(at, 9.5, color);
        canvas.drawCircle(at + const Offset(-3, -3), 2.6, Paint()..color = light);
      default:
        _round(at, 9, _white);
    }
  }

  /// What is in the hand that leads, which is at zero.
  void _holds() {
    final steel = Paint()..color = const Color(0xffdfe7ef)..strokeWidth = 4..strokeCap = StrokeCap.round;
    switch (f) {
      case Fighter.spike:
        canvas
          ..save()
          ..rotate(-0.95)
          ..drawLine(const Offset(6, 0), const Offset(58, 0), Paint()..color = _ink..strokeWidth = 8..strokeCap = StrokeCap.round)
          ..drawLine(const Offset(6, 0), const Offset(57, 0), steel);
        _shape(Path()..addArc(const Rect.fromLTWH(0, -12, 18, 24), -pi / 2, pi), _gold, edge: 3);
        canvas.restore();
      case Fighter.plank:
        canvas
          ..save()
          ..rotate(0.42);
        _line(Path()..moveTo(0, 22)..lineTo(0, -40), _ink, 11);
        _line(Path()..moveTo(0, 22)..lineTo(0, -40), const Color(0xffb07a43), 6);
        _shape(
          Path()
            ..moveTo(-5, -46)
            ..lineTo(10, -46)
            ..quadraticBezierTo(24, -52, 27, -57)
            ..quadraticBezierTo(33, -39, 27, -20)
            ..quadraticBezierTo(22, -28, 10, -31)
            ..lineTo(-5, -31)
            ..close(),
          const Color(0xffdfe7ef),
        );
        canvas.restore();
      case Fighter.hoop:
        // The lasso, always turning.
        final rope = Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(6, -20, 14 + sin(time * 0.2) * 4, -34)
          ..addOval(Rect.fromCenter(center: Offset(14 + sin(time * 0.2) * 4, -44), width: 52, height: 19));
        _line(rope, _ink, 7.5);
        _line(rope, const Color(0xffe8c07a), 3.5);
      case Fighter.twinkle:
        canvas
          ..save()
          ..rotate(-0.25);
        _shape(Path()..addRRect(RRect.fromLTRBR(-4, -20, 4, 12, const Radius.circular(3))), const Color(0xff3a3340), edge: 2.5);
        _round(const Offset(0, -25), 8.5, const Color(0xffc9ced6), edge: 3);
        canvas.restore();
      case Fighter.blob:
        canvas
          ..save()
          ..rotate(0.2);
        final flask = Path()
          ..moveTo(-4, -34)
          ..lineTo(4, -34)
          ..lineTo(4, -23)
          ..lineTo(14, -5)
          ..quadraticBezierTo(15, 1, 9, 1)
          ..lineTo(-9, 1)
          ..quadraticBezierTo(-15, 1, -14, -5)
          ..lineTo(-4, -23)
          ..close();
        _shape(flask, const Color(0xffe6fbff), edge: 3);
        canvas
          ..save()
          ..clipPath(flask)
          ..drawRect(Rect.fromLTRB(-20, -12 + sin(time * 0.2) * 1.5, 20, 4), Paint()..color = const Color(0xff9dff57))
          ..restore();
        _line(flask, _ink, 3);
        canvas.restore();
      default:
    }
  }

  void _face() {
    final (x, y, apart, size) = switch (f) {
      Fighter.spike => (w * 0.12, middle + h * 0.04, w * 0.26, w * 0.21),
      Fighter.whirl => (w * 0.2, middle - h * 0.42, w * 0.3, w * 0.2),
      Fighter.hoop => (w * 0.2, middle - h * 0.36, w * 0.3, w * 0.2),
      Fighter.plank => (w * 0.2, middle - h * 0.52, w * 0.38, w * 0.27),
      Fighter.twinkle => (w * 0.12, middle - h * 0.12, w * 0.27, w * 0.21),
      Fighter.blob => (w * 0.2, middle - h * 0.2, w * 0.34, w * 0.22),
      _ => (w * 0.24, middle - h * 0.2, w * 0.32, w * 0.21),
    };
    final ink = Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3.2..strokeCap = StrokeCap.round;
    final wild = pose.mood == Mood.wild;
    for (final side in const [-1, 1]) {
      // One eye of the experiment came out bigger.
      final s = f == Fighter.blob && side < 0 ? size * 1.45 : size, eye = Offset(x + side * apart, y);
      if (pose.mood == Mood.hurt) {
        canvas
          ..drawLine(eye + Offset(-s * 0.6, -s * 0.6), eye + Offset(s * 0.6, s * 0.6), ink)
          ..drawLine(eye + Offset(-s * 0.6, s * 0.6), eye + Offset(s * 0.6, -s * 0.6), ink);
        continue;
      }
      _round(eye, s, Colors.white, edge: 2.6);
      canvas.drawCircle(eye + Offset(s * 0.35, s * 0.1), s * 0.5, Paint()..color = _ink);
      canvas.drawCircle(eye + Offset(s * 0.5, -s * 0.12), s * 0.17, Paint()..color = Colors.white);
      if (f == Fighter.plank && !wild) {
        // Hardly awake.
        final lid = Path()..addArc(Rect.fromCircle(center: eye, radius: s), pi, pi);
        canvas.drawPath(lid..close(), Paint()..color = dark);
        canvas.drawLine(eye - Offset(s, 0), eye + Offset(s, 0), ink);
      }
      if (f == Fighter.twinkle) {
        for (var i = 0; i < 3; i++) {
          final a = -pi / 2 + side * (0.35 + i * 0.42);
          canvas.drawLine(eye + Offset.fromDirection(a, s), eye + Offset.fromDirection(a, s + 6), ink);
        }
      }
      final brow = switch (f) { Fighter.brick => 6.5, Fighter.spike || Fighter.dot => 4.0, Fighter.twinkle || Fighter.blob => 0.0, _ => 3.5 };
      final frown = wild ? 0.55 : f == Fighter.brick ? 0.3 : f == Fighter.dot && side > 0 ? -0.5 : 0.0;
      if (brow > 0 || wild) {
        final m = eye - Offset(0, s * 1.5);
        canvas.drawLine(m + Offset(-s, side * -frown * s), m + Offset(s, side * -frown * -s), Paint()..color = _ink..strokeWidth = max(3.5, brow)..strokeCap = StrokeCap.round);
      }
    }
    final mouth = Offset(x + size * 0.3, y + size * 2.1);
    switch (f) {
      case Fighter.hoop:
        // The hole is the mouth. A bow tie below it.
        final tie = Offset(w * 0.05, middle + h * 0.98);
        _shape(Path()..addPolygon([tie, tie + const Offset(-13, -7), tie + const Offset(-13, 7), tie, tie + const Offset(13, -7), tie + const Offset(13, 7)], true), _gold, edge: 2.8);
      case Fighter.spike:
        if (wild) canvas.drawOval(Rect.fromCenter(center: mouth + const Offset(0, 5), width: 9, height: 7), Paint()..color = _ink);
        for (final side in const [-1, 1]) {
          _line(
            Path()
              ..moveTo(mouth.dx, mouth.dy - 1)
              ..quadraticBezierTo(mouth.dx + side * 9, mouth.dy + 5, mouth.dx + side * 15, mouth.dy - 6),
            _ink,
            4,
          );
        }
      case Fighter.plank:
        _shape(
          Path()
            ..moveTo(-w * 0.8, y + size * 1.4)
            ..quadraticBezierTo(x, y + size * 2.2, w * 0.95, y + size * 1.4)
            ..quadraticBezierTo(w * 1.1, y + size * 4.6, x, y + size * 5.4)
            ..quadraticBezierTo(-w * 0.8, y + size * 4.4, -w * 0.8, y + size * 1.4),
          const Color(0xff7a4a24),
          edge: 3,
        );
        canvas.drawOval(Rect.fromCenter(center: Offset(x, y + size * 2.9), width: size * 1.5, height: wild ? size * 1.2 : size * 0.5), Paint()..color = _ink);
      case _ when wild:
        final open = Path()..addArc(Rect.fromCenter(center: mouth - Offset(0, size * 0.4), width: size * 2.6, height: size * 2.2), 0, pi)..close();
        _shape(open, const Color(0xff7a1f2b), edge: 3);
        canvas.drawRect(Rect.fromCenter(center: mouth - Offset(0, size * 0.2), width: size * 1.9, height: size * 0.35), Paint()..color = Colors.white);
      case Fighter.brick:
        canvas.drawArc(Rect.fromCenter(center: mouth + Offset(0, size * 0.6), width: size * 2, height: size), pi + 0.35, pi - 0.7, false, ink);
        for (var i = 0; i < 7; i++) {
          canvas.drawCircle(mouth + Offset((i - 3) * 5.0, size * 0.95 + i % 2 * 4), 1.2, Paint()..color = _ink);
        }
      case Fighter.twinkle:
        _shape(
          Path()
            ..moveTo(mouth.dx - 8, mouth.dy - 2)
            ..quadraticBezierTo(mouth.dx - 3, mouth.dy - 7, mouth.dx, mouth.dy - 3)
            ..quadraticBezierTo(mouth.dx + 3, mouth.dy - 7, mouth.dx + 8, mouth.dy - 2)
            ..quadraticBezierTo(mouth.dx, mouth.dy + 7, mouth.dx - 8, mouth.dy - 2),
          const Color(0xffe0115f),
          edge: 2.2,
        );
      case Fighter.blob:
        // Stitched together.
        final a = mouth + const Offset(-12, -2), b = mouth + const Offset(12, 2);
        canvas.drawLine(a, b, ink);
        for (var i = 1; i < 5; i++) {
          final p = Offset.lerp(a, b, i / 5)!;
          canvas.drawLine(p - const Offset(0, 4), p + const Offset(0, 4), ink..strokeWidth = 2.4);
        }
      default:
        // A grin to one side.
        canvas.drawPath(Path()..moveTo(mouth.dx - size, mouth.dy)..quadraticBezierTo(mouth.dx + size * 0.4, mouth.dy + size, mouth.dx + size * 1.3, mouth.dy - size * 0.5), ink);
    }
  }

  void _hat() {
    final top = middle - h;
    switch (f) {
      case Fighter.dot:
        // A headband, with its ends in the wind.
        final y = middle - h * 0.62, half = w * 0.8;
        final band = Path()
          ..moveTo(-half, y - 4)
          ..quadraticBezierTo(0, y - 12, half, y - 4)
          ..lineTo(half * 1.09, y + 6)
          ..quadraticBezierTo(0, y - 2, -half * 1.09, y + 6)
          ..close();
        for (final d in const [-7.0, 5.0]) {
          _shape(Path()..moveTo(-half, y)..quadraticBezierTo(-half - 13, y + d, -half - 24, y + d + sin(time * 0.15 + d) * 4)..lineTo(-half - 20, y + d + 8)..close(), _white, edge: 2.6);
        }
        _shape(band, _white, edge: 3);
      case Fighter.spike:
        // A hat with a feather, on the tip.
        final y = top + h * 0.1;
        _shape(
          Path()
            ..moveTo(-6, y - 14)
            ..quadraticBezierTo(-30, y - 34, -36, y - 12)
            ..quadraticBezierTo(-24, y - 16, -6, y - 6)
            ..close(),
          const Color(0xffff6b6b),
          edge: 3,
        );
        _shape(Path()..moveTo(-15, y)..quadraticBezierTo(-13, y - 23, 0, y - 22)..quadraticBezierTo(13, y - 23, 15, y)..close(), const Color(0xff6d2e8c));
        _shape(Path()..addOval(Rect.fromCenter(center: Offset(2, y), width: 58, height: 13)), const Color(0xff6d2e8c));
      case Fighter.brick:
        final y = top + 5;
        _shape(Path()..moveTo(-w * 0.72, y)..cubicTo(-w * 0.72, y - 34, w * 0.72, y - 34, w * 0.72, y)..close(), const Color(0xffffd60a));
        _shape(Path()..addRRect(RRect.fromLTRBR(-w * 0.16, y - 30, w * 0.16, y, const Radius.circular(5))), const Color(0xffffe566), edge: 3);
        _shape(Path()..addRRect(RRect.fromLTRBR(-w * 0.8, y - 4, w * 1.08, y + 5, const Radius.circular(5))), const Color(0xffffd60a));
      case Fighter.plank:
        // A woolen one, with a bobble.
        _round(Offset(-1, top - 17), 7, _white, edge: 3);
        _shape(Path()..moveTo(-w * 0.95, top + 9)..cubicTo(-w, top - 17, w, top - 17, w * 0.95, top + 9)..close(), const Color(0xff2f6f4f));
        _shape(Path()..addRRect(RRect.fromLTRBR(-w * 1.08, top + 3, w * 1.08, top + 14, const Radius.circular(5))), const Color(0xff3f8f67), edge: 3);
      case Fighter.whirl:
        // Never without music.
        _line(Path()..addArc(Rect.fromLTRB(-w * 1.0, top - 13, w * 1.0, top + h * 1.0), pi, pi), _ink, 10);
        _line(Path()..addArc(Rect.fromLTRB(-w * 1.0, top - 13, w * 1.0, top + h * 1.0), pi, pi), const Color(0xffff9f1c), 5);
        for (final side in const [-1, 1]) {
          _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(side * w * 1.0, top + h * 0.44), width: 14, height: 25), const Radius.circular(6))), const Color(0xffff9f1c));
        }
      case Fighter.hoop:
        canvas
          ..save()
          ..translate(-w * 0.1, top + 5)
          ..rotate(-0.12);
        _shape(Path()..moveTo(-17, 0)..lineTo(-20, -31)..lineTo(20, -31)..lineTo(17, 0)..close(), const Color(0xff2b2b38));
        _shape(Path()..addRect(const Rect.fromLTRB(-18, -11, 18, -3)), const Color(0xffb3202c), edge: 2.4);
        _shape(Path()..addOval(Rect.fromCenter(center: Offset.zero, width: 62, height: 11)), const Color(0xff2b2b38));
        canvas.restore();
      case Fighter.twinkle:
        // A curl of hair that shines.
        _shape(
          Path()
            ..moveTo(-w * 0.34, top + h * 0.24)
            ..cubicTo(-w * 0.95, top - 14, -w * 0.05, top - 31, w * 0.3, top - 11)
            ..cubicTo(w * 0.72, top - 13, w * 0.72, top + 11, w * 0.38, top + h * 0.28)
            ..quadraticBezierTo(w * 0.1, top + h * 0.02, -w * 0.34, top + h * 0.24),
          const Color(0xffff4fa3),
        );
        canvas.drawArc(Rect.fromLTWH(-w * 0.3, top - 15, w * 0.6, 17), pi * 1.05, pi * 0.7, false, Paint()..color = Colors.white70..style = PaintingStyle.stroke..strokeWidth = 3.4..strokeCap = StrokeCap.round);
      case Fighter.blob:
        // Goggles, pushed up.
        final y = top + h * 0.26;
        _line(Path()..moveTo(-w * 0.78, y + 7)..quadraticBezierTo(0, y - 9, w * 0.8, y + 7), _ink, 9);
        _line(Path()..moveTo(-w * 0.78, y + 7)..quadraticBezierTo(0, y - 9, w * 0.8, y + 7), const Color(0xff8a5a30), 4.5);
        for (final x in const [-0.12, 0.42]) {
          _round(Offset(w * x, y - 3), 9.5, const Color(0xff8ee3f5));
          canvas.drawCircle(Offset(w * x - 3, y - 6), 2.6, Paint()..color = Colors.white);
        }
    }
  }
}
