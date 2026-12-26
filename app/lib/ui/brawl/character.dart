import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/brawl.dart' show Fighter;

/// How somebody holds themselves, looking to the right. Hands and feet are from
/// where they hang when standing, in halves of how wide the body is.
class Pose {
  const Pose({this.lead = Offset.zero, this.other = Offset.zero, this.front = Offset.zero, this.back = Offset.zero, this.lean = 0, this.squash = 0, this.swing = 0, this.mood = Mood.calm, this.reach, this.kick, this.empty = false});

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

  /// With the arms up, or out when it goes down.
  factory Pose.air(double up, double t) => up > 0
      ? const Pose(lead: Offset(0.1, -1.0), other: Offset(-0.1, -0.5), front: Offset(0.2, -0.5), back: Offset(-0.15, -0.15), squash: -0.05)
      : Pose(lead: Offset(0.35, -1.0 + sin(t * 0.5) * 0.12), other: Offset(-0.35, -1.0 - sin(t * 0.5) * 0.12), front: const Offset(0.1, -0.1), back: const Offset(-0.25, -0.3));

  factory Pose.hurt(double t) => Pose(
        lead: Offset(0.5, -0.9 + sin(t * 0.7) * 0.4),
        other: Offset(-0.5, -0.9 + cos(t * 0.6) * 0.4),
        front: Offset(0.5, -0.4 + sin(t * 0.6) * 0.3),
        back: Offset(-0.5, -0.4 + cos(t * 0.7) * 0.3),
        mood: Mood.hurt,
      );

  /// Something is in both hands.
  factory Pose.carry(Pose legs) => Pose(lead: const Offset(0, -0.35), other: const Offset(0.55, -0.3), front: legs.front, back: legs.back, lean: legs.lean * 0.5, squash: legs.squash);

  /// The kick of a ball: drawn back from -1, through it at 1.
  factory Pose.shoot(double k) => k < 0
      ? Pose(front: Offset(1.6 * k, 0.55 * k), lead: Offset(-0.3 * k, 0.6 * k), other: Offset(0.4 * k, 0.3 * k), lean: 0.25 * k, mood: Mood.wild)
      : Pose(front: Offset(1.25 * k, -0.7 * k), lead: Offset(-0.8 * k, -0.3), other: Offset(-0.5 * k, -0.6), lean: -0.2 * k, mood: Mood.wild);

  /// Where the hand that leads and the foot in front are, whatever else is said:
  /// from the middle, in steps.
  final Offset? reach, kick;

  /// What was in the hand is on its way.
  final bool empty;
  final Offset lead, other, front, back;
  final double lean, squash;

  /// How far what is in the hand is turned forward.
  final double swing;
  final Mood mood;
}

enum Mood { calm, wild, hurt }

const _ink = Color(0xff2a2430), _white = Color(0xfffffdf5), _gold = Color(0xffffc93c);

/// One of the eight things that came alive, with the middle at zero and the feet
/// at [Fighter.foot]. What it wears has the [color] of who plays it.
/// Not everywhere they are [armed], or have their own [hat] on.
///
/// Without a [fighter] it is the keeper, whom nobody can choose: a fridge.
void paintCharacter(Canvas canvas, Fighter? fighter, Color color, Pose pose, {int facing = 1, double time = 0, bool armed = true, bool hat = true, int bites = 0}) {
  canvas
    ..save()
    ..scale(facing.toDouble(), 1);
  _Character(canvas, fighter, color, pose, time, armed: armed && !pose.empty, hat: hat, bites: bites).paint();
  canvas.restore();
}

/// Of the keeper, like [Fighter.radius] and [Fighter.foot].
const keeperRadius = 40, keeperFoot = 54;

/// As it is held and as it flies.
void paintBoomerang(Canvas canvas, Offset at, double r, double turn, Color color) {
  final bow = Path()
    ..moveTo(-r, r * 0.55)
    ..quadraticBezierTo(-r * 0.2, -r * 0.35, 0, -r * 0.6)
    ..quadraticBezierTo(r * 0.2, -r * 0.35, r, r * 0.55)
    ..quadraticBezierTo(r * 0.75, r * 0.75, r * 0.6, r * 0.6)
    ..quadraticBezierTo(r * 0.2, r * 0.15, 0, r * 0.05)
    ..quadraticBezierTo(-r * 0.2, r * 0.15, -r * 0.6, r * 0.6)
    ..quadraticBezierTo(-r * 0.75, r * 0.75, -r, r * 0.55);
  canvas
    ..save()
    ..translate(at.dx, at.dy)
    ..rotate(turn)
    ..drawPath(bow, Paint()..color = const Color(0xffb9773a))
    ..drawPath(bow, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round);
  for (final side in const [-1, 1]) {
    canvas.drawLine(Offset(side * r * 0.42, -r * 0.02), Offset(side * r * 0.26, r * 0.2), Paint()..color = color..strokeWidth = 4..strokeCap = StrokeCap.round);
  }
  canvas.restore();
}

/// What a wombat leaves behind. It is true: they are cubes.
void paintCube(Canvas canvas, Offset at, double r, double turn) {
  canvas
    ..save()
    ..translate(at.dx, at.dy)
    ..rotate(turn);
  final edge = Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = r * 0.17..strokeJoin = StrokeJoin.round;
  for (final (points, color) in [
    (const [Offset(0, -1), Offset(0.95, -0.55), Offset(0, -0.1), Offset(-0.95, -0.55)], const Color(0xffa8784c)),
    (const [Offset(-0.95, -0.55), Offset(0, -0.1), Offset(0, 1), Offset(-0.95, 0.5)], const Color(0xff7d5433)),
    (const [Offset(0.95, -0.55), Offset(0, -0.1), Offset(0, 1), Offset(0.95, 0.5)], const Color(0xff653f25)),
  ]) {
    final side = Path()..addPolygon([for (final p in points) p * r], true);
    canvas
      ..drawPath(side, Paint()..color = color)
      ..drawPath(side, edge);
  }
  canvas.restore();
}

class _Character {
  _Character(this.canvas, this.f, this.color, this.pose, this.time, {required this.armed, required this.hat, required this.bites});
  final bool armed, hat;

  /// How often somebody had a bite of it.
  final int bites;
  final Canvas canvas;
  final Fighter? f;
  final Color color;
  final Pose pose;
  final double time;

  late final double w = (f?.radius ?? keeperRadius) * (f == Fighter.plank || f == Fighter.baton ? 0.98 : 0.86), tall = (f?.foot ?? keeperFoot).toDouble();
  late final double legs = switch (f) { Fighter.plank || Fighter.baton => 30, Fighter.shiraz => 22, Fighter.digger => 15, Fighter.whirl || Fighter.roo => 24, _ => 19 };

  /// Of the body alone: from its middle to its top.
  late final double h = tall - legs / 2, middle = -legs / 2;
  late final Color dark = Color.lerp(skin, _ink, 0.3)!, light = Color.lerp(skin, Colors.white, 0.4)!;
  late final Color shade = Color.lerp(color, _ink, 0.3)!, bright = Color.lerp(color, Colors.white, 0.35)!;

  /// What it is made of.
  late final Color skin = switch (f) {
    Fighter.dot => const Color(0xffd3ea3a),
    Fighter.spike => const Color(0xffffc94d),
    Fighter.brick => const Color(0xffb9573d),
    Fighter.plank => const Color(0xffdcaa6b),
    Fighter.whirl => const Color(0xff35b8ae),
    Fighter.hoop => const Color(0xffdf9f55),
    Fighter.twinkle => const Color(0xffffcf33),
    Fighter.blob => const Color(0xff7fd957),
    Fighter.roo => const Color(0xffc98a52),
    Fighter.kip => const Color(0xff9fa9b6),
    Fighter.gruyere => const Color(0xffffd65c),
    Fighter.baton => const Color(0xffdf9c48),
    Fighter.digger => const Color(0xff94785f),
    Fighter.shiraz => const Color(0xffe3edf4),
    null => const Color(0xffdff3f0),
  };
  late final Color limb = f == Fighter.spike ? const Color(0xffc9803a) : skin;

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
    final thick = switch (f) { Fighter.brick || Fighter.digger || null => 13.0, Fighter.plank || Fighter.spike || Fighter.baton || Fighter.shiraz => 7.0, _ => 9.0 };
    final hip = Offset(0, tall - legs - 4), stand = tall - 5;
    // The body turns around the hips, and the arms go with it.
    Offset turned(Offset p) {
      final d = p - hip;
      return hip + Offset(d.dx * cos(pose.lean) - d.dy * sin(pose.lean), d.dx * sin(pose.lean) + d.dy * cos(pose.lean));
    }

    final wide = f == Fighter.whirl ? 0.28 : 0.42;
    final front = pose.kick ?? Offset(w * wide, stand) + pose.front * w, back = Offset(-w * wide, stand) + pose.back * w;
    // At the sides, so that the arms don't hide what it is.
    final (out, down) = switch (f) { Fighter.spike => (0.76, 0.42), Fighter.whirl => (0.72, 0.05), Fighter.plank => (0.9, 0.16), Fighter.shiraz => (0.88, -0.05), _ => (0.9, 0.14) };
    final near = turned(Offset(-w * out, middle + h * down)), far = turned(Offset(w * out, middle + h * down));
    final arm = f == Fighter.brick ? 0.62 : 0.5;
    final lead = pose.reach ?? far + Offset(w * 0.36, h * arm * (f == Fighter.spike ? 0.1 : 0.55)) + pose.lead * w, other = near + Offset(-w * 0.26, h * arm * (f == Fighter.spike ? 0.6 : 1)) + pose.other * w;

    _behind(turned);
    _hose(Offset(-w * 0.26, hip.dy), back, 5, thick, Color.lerp(limb, _ink, 0.3)!);
    _foot(back, dark: true);
    _hose(Offset(w * 0.26, hip.dy), front, -5, thick, limb);
    _foot(front);
    canvas
      ..save()
      ..translate(hip.dx, hip.dy)
      ..rotate(pose.lean)
      ..scale(1 + pose.squash, 1 - pose.squash)
      ..translate(-hip.dx, -hip.dy);
    _ears();
    final body = _body();
    _shape(body, f == Fighter.blob ? skin.withValues(alpha: 0.85) : skin, edge: 4);
    canvas
      ..save()
      ..clipPath(body)
      ..drawOval(Rect.fromCenter(center: Offset(-w * 0.35, middle - h * 0.5), width: w * 0.8, height: h * 0.55), Paint()..color = light.withValues(alpha: 0.45));
    _stuff();
    _clothes();
    canvas.restore();
    canvas.drawPath(body, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 4..strokeJoin = StrokeJoin.round);
    _face();
    if (hat) _hat();
    canvas.restore();
    _hose(near, other, 9, thick, limb);
    _hand(other);
    _hose(far, lead, f == Fighter.whirl ? 8 : -8, thick, limb);
    canvas
      ..save()
      ..translate(lead.dx, lead.dy)
      ..rotate(pose.swing);
    if (armed) _holds();
    canvas.restore();
    _hand(lead);
  }

  Path _body() {
    final top = middle - h, low = middle + h;
    return switch (f) {
      Fighter.dot || Fighter.kip => Path()..addOval(Rect.fromCenter(center: Offset(0, middle), width: w * 2, height: h * 2)),
      Fighter.brick || null => Path()..addRRect(RRect.fromLTRBR(-w, top, w, low, Radius.circular(w * 0.2))),
      Fighter.plank => Path()..addRRect(RRect.fromLTRBR(-w, top, w, low, Radius.circular(w * 0.38))),
      Fighter.digger => Path()..addRRect(RRect.fromLTRBAndCorners(-w * 1.08, top + 2, w * 1.02, low, topLeft: Radius.circular(w * 0.75), topRight: Radius.circular(w * 0.6), bottomLeft: Radius.circular(w * 0.6), bottomRight: Radius.circular(w * 0.5))),
      Fighter.shiraz => Path()
        ..moveTo(-w * 0.78, top - 4)
        ..cubicTo(-w * 1.25, middle - h * 0.1, -w * 1.0, middle + h * 0.62, -5, middle + h * 0.66)
        ..lineTo(-5, low - 5)
        ..quadraticBezierTo(-w * 0.62, low - 3, -w * 0.62, low + 3)
        ..lineTo(w * 0.62, low + 3)
        ..quadraticBezierTo(w * 0.62, low - 3, 5, low - 5)
        ..lineTo(5, middle + h * 0.66)
        ..cubicTo(w * 1.0, middle + h * 0.62, w * 1.25, middle - h * 0.1, w * 0.78, top - 4)
        ..close(),
      Fighter.baton => Path()
        ..moveTo(0, top - 16)
        ..cubicTo(w * 0.5, top - 4, w, top + h * 0.1, w, top + h * 0.5)
        ..lineTo(w, low - h * 0.4)
        ..cubicTo(w, low - 6, w * 0.5, low + 2, 0, low + 6)
        ..cubicTo(-w * 0.5, low + 2, -w, low - 6, -w, low - h * 0.4)
        ..lineTo(-w, top + h * 0.5)
        ..cubicTo(-w, top + h * 0.1, -w * 0.5, top - 4, 0, top - 16),
      Fighter.roo => Path()
        ..moveTo(0, top)
        ..cubicTo(w * 0.8, top, w * 0.62, middle - h * 0.1, w * 0.86, middle + h * 0.3)
        ..cubicTo(w * 1.15, low, w * 0.5, low, 0, low)
        ..cubicTo(-w * 0.6, low, -w * 1.2, low, -w * 0.88, middle + h * 0.3)
        ..cubicTo(-w * 0.62, middle - h * 0.1, -w * 0.8, top, 0, top),
      Fighter.gruyere => Path()..addPolygon([Offset(-w * 1.2, middle - h * 0.02), Offset(w * 0.86, top), Offset(w * 1.02, top + h * 0.1), Offset(w * 1.02, low), Offset(-w * 1.2, low)], true),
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

    if (f == Fighter.spike) cape(shade, 0.0, 1.0, 1.5);
    if (f == Fighter.roo) {
      // What it leans on.
      final from = turned(Offset(-w * 0.5, middle + h * 0.45)), wag = sin(time * 0.12) * 5 - blow;
      _shape(
        Path()
          ..moveTo(from.dx, from.dy - 10)
          ..quadraticBezierTo(-w * 1.5, tall - 20, -w * 2.3, tall - 16 + wag)
          ..quadraticBezierTo(-w * 1.6, tall + 2, from.dx + 6, from.dy + 14)
          ..close(),
        Color.lerp(skin, _ink, 0.12)!,
      );
    }
    if (f == Fighter.hoop) cape(shade, 0.0, 1.25, 1.15);
    if (f == Fighter.twinkle) cape(shade, -0.1, 1.15, 1.35);
  }

  /// What stands out behind the head, also under another hat.
  void _ears() {
    final top = middle - h;
    switch (f) {
      case Fighter.roo:
        for (final (x, a) in const [(-0.5, -0.5), (0.28, 0.12)]) {
          canvas
            ..save()
            ..translate(w * x, top + 6)
            ..rotate(a + pose.lean * -0.5);
          _shape(Path()..addOval(const Rect.fromLTRB(-7.5, -33, 7.5, 6)), skin);
          canvas
            ..drawOval(const Rect.fromLTRB(-3.5, -26, 3.5, 0), Paint()..color = const Color(0xffffb9a8))
            ..restore();
        }
      case Fighter.kip:
        for (final side in const [-1, 1]) {
          final at = Offset(side * w * 0.86, top + h * 0.22);
          // Fluffy all around.
          for (var i = 0; i < 7; i++) {
            _round(at + Offset.fromDirection(i * pi * 2 / 7, 10), 7, skin, edge: 5);
          }
          canvas
            ..drawCircle(at, 14, Paint()..color = skin)
            ..drawCircle(at, 8.5, Paint()..color = const Color(0xfff6e3e6));
        }
      case Fighter.digger:
        for (final side in const [-1, 1]) {
          final at = Offset(side * w * 0.62, top + 5);
          _shape(Path()..addOval(Rect.fromCircle(center: at, radius: 10)), skin);
          canvas.drawCircle(at + const Offset(0, 1), 5, Paint()..color = const Color(0xffe8b8a8));
        }
      case Fighter.gruyere:
        // One can smell it from here.
        for (var i = 0; i < 3; i++) {
          final x = -w * (1.05 - i * 0.38), y = middle - h * (0.3 + i * 0.24) - (time * 0.35 + i * 9) % 16, fade = 1 - (time * 0.35 + i * 9) % 16 / 16;
          canvas.drawPath(
            Path()
              ..moveTo(x, y)
              ..cubicTo(x - 7, y - 7, x + 7, y - 12, x, y - 19),
            Paint()..color = const Color(0xff8fbf3f).withValues(alpha: 0.25 + fade * 0.6)..style = PaintingStyle.stroke..strokeWidth = 3.5..strokeCap = StrokeCap.round,
          );
        }
      default:
    }
  }

  /// What one sees of the thing itself.
  void _stuff() {
    final top = middle - h, low = middle + h, pen = Paint()..style = PaintingStyle.stroke..strokeCap = StrokeCap.round;
    switch (f) {
      case null:
        // The freezer above, the big door below, and what hangs on it.
        final gap = middle - h * 0.42;
        canvas
          ..drawRect(Rect.fromLTRB(w * 0.72, top, w, low), Paint()..color = dark.withValues(alpha: 0.35))
          ..drawLine(Offset(-w, gap), Offset(w, gap), pen..color = _ink..strokeWidth = 3.5);
        for (final (from, to) in [(gap - h * 0.36, gap - h * 0.14), (gap + h * 0.14, gap + h * 0.6)]) {
          _line(Path()..moveTo(-w * 0.76, from)..lineTo(-w * 0.76, to), _ink, 8);
          _line(Path()..moveTo(-w * 0.76, from)..lineTo(-w * 0.76, to), const Color(0xffb9c7cf), 3.5);
        }
        // Frost.
        for (var i = 0; i < 3; i++) {
          final at = Offset(w * (0.05 + i * 0.28), gap - h * (0.2 + i % 2 * 0.1));
          for (var a = 0; a < 3; a++) {
            final arm = Offset.fromDirection(a * pi / 3, 4.5);
            canvas.drawLine(at - arm, at + arm, pen..color = const Color(0xff7cc4e8)..strokeWidth = 2);
          }
        }
      case Fighter.dot:
        // The seam of a tennis ball, and its fluff.
        for (final side in const [-1, 1]) {
          canvas.drawArc(Rect.fromCenter(center: Offset(side * w * 1.35, middle), width: w * 1.7, height: h * 1.9), 0, pi * 2, false, pen..color = Colors.white..strokeWidth = 5);
        }
        for (var i = 0; i < 26; i++) {
          final at = Offset(cos(i * 2.4), sin(i * 2.4)) * (w * sqrt(i / 26));
          canvas.drawLine(at + Offset(0, middle), at + Offset(3, middle - 2), pen..color = dark.withValues(alpha: 0.35)..strokeWidth = 1.6);
        }
      case Fighter.roo:
        // A light belly, and a pouch with somebody in it.
        canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.12, middle + h * 0.62), width: w * 1.35, height: h * 1.25), Paint()..color = const Color(0xfff3d9b1));
        final rim = Offset(w * 0.14, middle + h * 0.56), up = sin(time * 0.06) * 2;
        _round(rim + Offset(-1, -4 + up), 7, light, edge: 2.4);
        for (final side in const [-1, 1]) {
          _round(rim + Offset(side * 5.0 - 1, -12 + up), 2.6, light, edge: 2);
          canvas.drawCircle(rim + Offset(side * 2.4, -5 + up), 1.3, Paint()..color = _ink);
        }
        final pouch = Path()
          ..moveTo(rim.dx - w * 0.5, rim.dy)
          ..quadraticBezierTo(rim.dx, rim.dy + 6, rim.dx + w * 0.5, rim.dy)
          ..quadraticBezierTo(rim.dx + w * 0.42, low + 2, rim.dx, low + 2)
          ..quadraticBezierTo(rim.dx - w * 0.42, low + 2, rim.dx - w * 0.5, rim.dy);
        _shape(pouch, const Color(0xffe8c391), edge: 2.6);
      case Fighter.kip:
        canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.1, middle + h * 0.66), width: w * 1.25, height: h * 0.95), Paint()..color = const Color(0xffe9edf2));
      case Fighter.digger:
        canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.1, low - 2), width: w * 1.4, height: h * 1.0), Paint()..color = light);
      case Fighter.shiraz:
        // The wine stays level, whatever the glass does.
        final y = middle - h * 0.42, tilt = tan(-pose.lean.clamp(-0.9, 0.9)) * w, wave = sin(time * 0.13) * 3;
        canvas
          ..drawPath(Path()..addPolygon([Offset(-w * 1.3, y - tilt + wave), Offset(w * 1.3, y + tilt - wave), Offset(w * 1.3, middle + h * 0.66), Offset(-w * 1.3, middle + h * 0.66)], true), Paint()..color = const Color(0xffa6203f))
          ..drawLine(Offset(-w * 1.3, y - tilt + wave), Offset(w * 1.3, y + tilt - wave), pen..color = const Color(0xffd65570)..strokeWidth = 4)
          // Light on the glass.
          ..drawArc(Rect.fromCenter(center: Offset(0, middle - h * 0.1), width: w * 1.75, height: h * 1.35), pi * 0.8, pi * 0.4, false, pen..color = Colors.white70..strokeWidth = 5);
      case Fighter.gruyere:
        // The cut side, the rind at the back, and air.
        canvas.drawPath(Path()..addPolygon([Offset(-w * 1.2, middle - h * 0.02), Offset(w * 0.86, top), Offset(w * 0.86, top + h * 0.3), Offset(-w * 1.2, middle + h * 0.2)], true), Paint()..color = const Color(0xffffe89a));
        canvas.drawLine(Offset(-w * 1.2, middle + h * 0.2), Offset(w * 0.86, top + h * 0.3), pen..color = dark.withValues(alpha: 0.5)..strokeWidth = 2.4);
        _shape(Path()..addRect(Rect.fromLTRB(w * 0.86, top - 4, w * 1.3, low + 4)), const Color(0xffc77f34), edge: 3);
        for (final (x, y, r) in const [(-0.82, 0.5, 0.17), (-0.42, 0.84, 0.13), (0.62, 0.72, 0.15), (-0.5, 0.3, 0.09), (0.68, -0.52, 0.09), (0.12, 0.92, 0.09)]) {
          final hole = Offset(w * x, middle + h * y);
          canvas
            ..drawCircle(hole, w * r, Paint()..color = const Color(0xffd99a2b))
            ..drawArc(Rect.fromCircle(center: hole, radius: w * r), pi * 0.9, pi * 0.9, false, pen..color = const Color(0xff9c6a17)..strokeWidth = 2.4);
        }
      case Fighter.baton:
        // Cut before it went into the oven, and floured.
        for (var i = 0; i < 5; i++) {
          final y = top + h * (0.2 + i * 0.44);
          final slash = Path()
            ..moveTo(-w * 0.72, y + 11)
            ..quadraticBezierTo(-w * 0.1, y - 7, w * 0.76, y - 6)
            ..quadraticBezierTo(w * 0.2, y + 8, -w * 0.72, y + 11);
          canvas
            ..drawPath(slash, Paint()..color = const Color(0xfffbe3b0))
            ..drawPath(slash, pen..color = const Color(0xffa86a25)..strokeWidth = 2);
        }
      case Fighter.spike:
        // Cheese, salami, basil and the crust.
        for (final (x, y, r) in const [(-0.02, -0.52, 0.17), (-0.46, 0.4, 0.22), (0.55, 0.42, 0.2)]) {
          canvas
            ..drawCircle(Offset(w * x, middle + h * y), w * r, Paint()..color = const Color(0xffd8432f))
            ..drawCircle(Offset(w * x, middle + h * y), w * r, pen..color = const Color(0xffa32b1d)..strokeWidth = 2.4);
        }
        for (final (x, y, a) in const [(0.24, -0.26, 0.6), (-0.2, 0.02, -0.7)]) {
          canvas
            ..save()
            ..translate(w * x, middle + h * y)
            ..rotate(a)
            ..drawOval(Rect.fromCenter(center: Offset.zero, width: 12, height: 6), Paint()..color = const Color(0xff3f9142))
            ..restore();
        }
        final crust = Path()
          ..moveTo(-w * 1.1, low - h * 0.36)
          ..quadraticBezierTo(0, low - h * 0.1, w * 1.1, low - h * 0.36)
          ..lineTo(w * 1.1, low + 6)
          ..lineTo(-w * 1.1, low + 6)
          ..close();
        canvas
          ..drawPath(crust, Paint()..color = const Color(0xffd08a3e))
          ..drawPath(crust, pen..color = const Color(0xff9a5a22)..strokeWidth = 3);
      case Fighter.brick:
        // Rough, with cement left on it and a corner gone.
        for (var i = 0; i < 30; i++) {
          canvas.drawCircle(Offset(sin(i * 12.9) * w * 0.95, middle + sin(i * 7.3 + 1) * h * 0.95), 1.2 + i % 3, Paint()..color = (i.isEven ? dark : light).withValues(alpha: 0.5));
        }
        canvas
          ..drawPath(Path()..addPolygon([Offset(-w, top), Offset(-w * 0.45, top), Offset(-w * 0.62, top + 9), Offset(-w * 0.8, top + 10), Offset(-w * 0.84, top + 22), Offset(-w, top + 27)], true), Paint()..color = const Color(0xffcfc8bd))
          ..drawRect(Rect.fromLTRB(w * 0.84, top, w, low), Paint()..color = dark.withValues(alpha: 0.6));
        final crack = Path()..addPolygon([Offset(w * 0.8, middle + h * 0.02), Offset(w * 0.62, middle + h * 0.1), Offset(w * 0.68, middle + h * 0.24)], false);
        canvas.drawPath(crack, pen..color = dark..strokeWidth = 2.6);
      case Fighter.plank:
        // Grain around a knot, and a bent nail.
        for (var i = -3; i < 4; i++) {
          final x = i * w * 0.32;
          canvas.drawPath(
            Path()
              ..moveTo(x, top)
              ..cubicTo(x + 4, middle - h * 0.3, x + (i < 0 ? -7 : 7), middle + h * 0.2, x, low),
            pen..color = dark.withValues(alpha: 0.55)..strokeWidth = 2.2,
          );
        }
        final knot = Offset(-w * 0.35, middle + h * 0.68);
        canvas
          ..drawOval(Rect.fromCenter(center: knot, width: 15, height: 21), Paint()..color = const Color(0xffa8703a))
          ..drawOval(Rect.fromCenter(center: knot, width: 15, height: 21), pen..color = const Color(0xff7a4a24)..strokeWidth = 2.4)
          ..drawOval(Rect.fromCenter(center: knot, width: 6, height: 10), Paint()..color = const Color(0xff7a4a24));
      case Fighter.whirl:
        // Painted in rings, that seem to turn.
        for (var i = 0; i < 6; i++) {
          final y = top + h * (0.36 + i * 0.32);
          canvas.drawPath(
            Path()
              ..moveTo(-w * 1.1, y)
              ..quadraticBezierTo(0, y + 13, w * 1.1, y),
            pen..color = const [Color(0xffff6f59), Color(0xfffff3d6), Color(0xffffc93c)][i % 3]..strokeWidth = 7,
          );
        }
        _shape(Path()..addPolygon([Offset(-9, low - h * 0.12), Offset(9, low - h * 0.12), Offset(0, low + h * 0.12)], true), const Color(0xffcfd6de), edge: 3);
      case Fighter.hoop:
        // Icing that runs down, and sprinkles.
        final icing = Path()..moveTo(-w * 1.1, top - 4);
        icing.lineTo(-w * 1.1, middle + h * 0.28);
        for (var i = 0; i < 6; i++) {
          final x = -w * 1.1 + (i + 1) * w * 2.2 / 6;
          icing.quadraticBezierTo(x - w * 0.18, middle + h * (i.isEven ? 0.92 : 0.6), x, middle + h * 0.36);
        }
        icing
          ..lineTo(w * 1.1, top - 4)
          ..close();
        canvas
          ..drawPath(icing, Paint()..color = const Color(0xffff8ec4))
          ..drawPath(icing, pen..color = const Color(0xffd45a97)..strokeWidth = 2.6);
        for (var i = 0; i < 22; i++) {
          final at = Offset(sin(i * 5.1) * w * 0.88, middle - h * 0.12 + sin(i * 3.3 + 2) * h * 0.72);
          if (at.dy > middle + h * 0.35) continue;
          canvas.drawLine(at, at + Offset.fromDirection(i * 1.9, 6), pen..color = const [Color(0xff4cc9f0), Color(0xfffff3b0), Color(0xff80ed99), Color(0xff7b2cbf), Colors.white][i % 5]..strokeWidth = 3.2);
        }
      case Fighter.twinkle:
        // Cut like glass, one side of each ray in the light.
        final heart = Offset(0, middle + h * 0.06);
        for (var i = 0; i < 5; i++) {
          final a = pi * 2 * i / 5 - pi / 2;
          canvas.drawPath(Path()..addPolygon([heart, heart + Offset.fromDirection(a, w * 1.3), heart + Offset.fromDirection(a + pi / 5, w * 0.76)], true), Paint()..color = const Color(0xffe39a12).withValues(alpha: 0.5));
        }
        for (var i = 0; i < 14; i++) {
          canvas.drawCircle(heart + Offset.fromDirection(i * 2.4, w * 0.25 * sqrt(i + 1)), 2.3, Paint()..color = Colors.white.withValues(alpha: 0.5 + 0.5 * sin(time * 0.15 + i * 1.7)));
        }
      case Fighter.blob:
        // Out of a mould, with bubbles and a cherry in it.
        for (var i = -2; i < 3; i++) {
          canvas.drawPath(
            Path()
              ..moveTo(i * w * 0.16, top)
              ..quadraticBezierTo(i * w * 0.56, middle, i * w * 0.46, low),
            pen..color = (i.isEven ? dark : light).withValues(alpha: 0.5)..strokeWidth = 5,
          );
        }
        final cherry = Offset(-w * 0.45, middle + h * 0.45 + sin(time * 0.07) * 3);
        canvas
          ..drawCircle(cherry, 7, Paint()..color = const Color(0xffc81d3a).withValues(alpha: 0.8))
          ..drawCircle(cherry - const Offset(2, 2), 2, Paint()..color = Colors.white70);
        for (var i = 0; i < 6; i++) {
          final up = (time * 0.006 + i * 0.31) % 1;
          canvas.drawCircle(Offset(sin(i * 2.6) * w * 0.7, low - up * h * 1.7), 2.5 + i % 3 * 1.6, Paint()..color = Colors.white.withValues(alpha: 0.6 * (1 - up)));
        }
        canvas.drawPath(Path()..moveTo(-w * 0.82, middle + h * 0.3)..quadraticBezierTo(-w * 0.86, middle - h * 0.4, -w * 0.45, middle - h * 0.68), pen..color = Colors.white70..strokeWidth = 5.5);
    }
  }

  void _clothes() {
    final low = middle + h, ink = Paint()..color = _ink..strokeWidth = 3;
    void band(double from, double to, Color fill) => canvas
      ..drawRect(Rect.fromLTRB(-w * 1.3, middle + h * from, w * 1.3, middle + h * to), Paint()..color = fill)
      ..drawLine(Offset(-w * 1.3, middle + h * from), Offset(w * 1.3, middle + h * from), ink)
      ..drawLine(Offset(-w * 1.3, middle + h * to), Offset(w * 1.3, middle + h * to), ink);
    switch (f) {
      case null:
        // The shirt, and the number that is always the keeper's.
        band(0.5, 1.3, color);
        final one = Offset(w * 0.14, middle + h * 0.74);
        _line(Path()..moveTo(one.dx - 5, one.dy - 4)..lineTo(one.dx, one.dy - 8)..lineTo(one.dx, one.dy + 8), _white, 4.5);
      case Fighter.dot:
        // Shorts with a champion's belt.
        band(0.52, 1.3, shade);
        band(0.44, 0.62, _gold);
        _round(Offset(w * 0.15, middle + h * 0.53), w * 0.17, _white, edge: 3);
      case Fighter.kip:
        // Pyjamas, all day long.
        band(0.56, 1.3, color);
        for (var i = -3; i < 4; i++) {
          canvas.drawLine(Offset(i * w * 0.32, middle + h * 0.6), Offset(i * w * 0.32, low), Paint()..color = Colors.white60..strokeWidth = 3);
        }
      case Fighter.digger:
        // Dungarees.
        band(0.36, 1.3, color);
        for (final x in const [-0.52, 0.52]) {
          _round(Offset(w * x, middle + h * 0.42), 3.5, _gold, edge: 2);
        }
      case Fighter.gruyere:
        // The sash of an emperor.
        final sash = Path()..addPolygon([Offset(-w * 0.62, low), Offset(-w * 0.2, low), Offset(w * 0.86, middle + h * 0.38), Offset(w * 0.86, middle + h * 0.08)], true);
        _shape(sash, color, edge: 2.6);
        _round(Offset(w * 0.3, middle + h * 0.52), 5, _gold, edge: 2.4);
      case Fighter.baton:
        // Striped, of course, with a scarf.
        band(0.2, 0.72, _white);
        for (var i = 0; i < 3; i++) {
          canvas.drawRect(Rect.fromLTRB(-w, middle + h * (0.31 + i * 0.13), w, middle + h * (0.37 + i * 0.13)), Paint()..color = color);
        }
        band(0.12, 0.24, shade);
      case Fighter.brick:
        // A vest that everybody sees, and a belt for the tools.
        for (final side in const [-1, 1]) {
          final from = side < 0 ? -w : w * 0.6, to = side < 0 ? -w * 0.6 : w;
          canvas
            ..drawRect(Rect.fromLTRB(from, middle + h * 0.2, to, low), Paint()..color = color)
            ..drawRect(Rect.fromLTRB(from, middle + h * 0.38, to, middle + h * 0.5), Paint()..color = const Color(0xffe9ff70));
        }
        band(0.66, 0.86, const Color(0xff6b4423));
        _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w * 0.1, middle + h * 0.76), width: 15, height: 12), const Radius.circular(2))), _gold, edge: 2.5);
      case Fighter.plank:
        // A checked shirt with braces, and the wood looks out below.
        band(0.12, 0.56, color);
        canvas
          ..save()
          ..clipRect(Rect.fromLTRB(-w, middle + h * 0.13, w, middle + h * 0.55));
        for (var i = 0; i < 6; i++) {
          canvas
            ..drawLine(Offset(-w + i * w * 0.4, middle), Offset(-w + i * w * 0.4, low), Paint()..color = const Color(0x44000000)..strokeWidth = 5)
            ..drawLine(Offset(-w, middle + h * (0.18 + i * 0.13)), Offset(w, middle + h * (0.18 + i * 0.13)), Paint()..color = const Color(0x44000000)..strokeWidth = 5);
        }
        canvas.restore();
      default:
    }
  }

  void _foot(Offset at, {bool dark = false}) {
    final fill = switch (f) {
      Fighter.dot => _white,
      Fighter.roo || Fighter.kip => Color.lerp(skin, _ink, 0.18)!,
      Fighter.gruyere || Fighter.baton || Fighter.shiraz => const Color(0xff2b2b38),
      Fighter.digger => const Color(0xff7a5233),
      Fighter.spike || Fighter.hoop => const Color(0xff5a3420),
      Fighter.brick => const Color(0xffc98b3a),
      Fighter.plank => const Color(0xff6b4423),
      Fighter.whirl || Fighter.twinkle || Fighter.blob || null => color,
    };
    final big = f == Fighter.brick || f == null, long = f == Fighter.roo ? 17.0 : big ? 15.0 : 12.0, high = big ? 10.0 : 8.0;
    final shoe = Path()
      ..moveTo(at.dx - long * 0.6, at.dy + 5)
      ..lineTo(at.dx - long * 0.6, at.dy - high * 0.7)
      ..lineTo(at.dx + long * 0.25, at.dy - high * 0.7)
      ..quadraticBezierTo(at.dx + long * 1.3, at.dy - 2, at.dx + long * 1.25, at.dy + 5)
      ..close();
    _shape(shoe, dark ? Color.lerp(fill, _ink, 0.25)! : fill, edge: 3);
    if (f == Fighter.whirl) canvas.drawLine(at + Offset(-long * 0.6, 4), at + Offset(long * 1.2, 4), Paint()..color = _white..strokeWidth = 3);
  }

  void _hand(Offset at) {
    switch (f) {
      case Fighter.dot:
        // Boxing gloves.
        _round(at, 14.5, color);
        _round(at + const Offset(-5, -7), 6, color, edge: 2.5);
        canvas.drawCircle(at + const Offset(5, -5), 3.4, Paint()..color = Colors.white70);
      case Fighter.brick:
        _round(at, 14, const Color(0xffe0b070));
        for (var i = -1; i < 2; i++) {
          canvas.drawLine(at + Offset(5, i * 6.0), at + Offset(12, i * 6.0), Paint()..color = _ink..strokeWidth = 2.4);
        }
      case null:
        // Gloves that nothing gets past.
        for (final finger in const [Offset(-9, -10), Offset(0, -14), Offset(9, -10)]) {
          _round(at + finger, 5.5, const Color(0xffffe066), edge: 3);
        }
        _round(at, 13, const Color(0xffffe066));
        canvas.drawCircle(at, 6, Paint()..color = color);
      case Fighter.roo:
        // Wrapped for a fight.
        _round(at, 9.5, skin);
        canvas.drawLine(at + const Offset(-5, 5), at + const Offset(5, -6), Paint()..color = color..strokeWidth = 5);
      case Fighter.kip:
        // Those claws are not for sleeping.
        for (final claw in const [Offset(8, -7), Offset(12, 0), Offset(8, 7)]) {
          canvas.drawLine(at, at + claw * 1.15, Paint()..color = _ink..strokeWidth = 4.4..strokeCap = StrokeCap.round);
        }
        _round(at, 9.5, skin);
      case Fighter.blob:
        _round(at, 9.5, skin);
        canvas.drawCircle(at + const Offset(-3, -3), 2.6, Paint()..color = light);
      default:
        _round(at, 9, _white);
    }
  }

  /// What is in the hand that leads, which is at zero.
  void _holds() {
    final steel = Paint()..color = const Color(0xffdfe7ef)..strokeWidth = 4..strokeCap = StrokeCap.round;
    switch (f) {
      case Fighter.roo:
        paintBoomerang(canvas, const Offset(9, -4), 24, -1.85, color);
      case Fighter.digger:
        canvas
          ..save()
          ..rotate(0.35);
        _line(Path()..moveTo(0, 16)..lineTo(0, -24), _ink, 8);
        _line(Path()..moveTo(0, 16)..lineTo(0, -24), const Color(0xffb07a43), 4);
        _shape(Path()..moveTo(-10, -22)..lineTo(10, -22)..lineTo(9, -38)..quadraticBezierTo(0, -50, -9, -38)..close(), const Color(0xffcfd8e0), edge: 3);
        canvas.restore();
      case Fighter.shiraz:
        // The one with a screw loose.
        _line(Path()..moveTo(-11, -6)..lineTo(11, -6), _ink, 9);
        _line(Path()..moveTo(-11, -6)..lineTo(11, -6), const Color(0xffb07a43), 5);
        final screw = Path()..moveTo(0, -8);
        for (var i = 0; i < 5; i++) {
          screw.lineTo(i.isEven ? 5 : -5, -14.0 - i * 5);
        }
        _line(screw..lineTo(0, -40), _ink, 5);
        _line(screw, const Color(0xffdfe7ef), 2);
      case Fighter.kip:
        // A snack for later.
        _line(Path()..moveTo(-3, 8)..quadraticBezierTo(4, -12, 16, -26), _ink, 6);
        _line(Path()..moveTo(-3, 8)..quadraticBezierTo(4, -12, 16, -26), const Color(0xff8a6a44), 3);
        for (final (x, y, a) in const [(4.0, -14.0, -2.6), (10.0, -18.0, 0.1), (16.0, -27.0, -1.1)]) {
          canvas
            ..save()
            ..translate(x, y)
            ..rotate(a);
          _shape(Path()..moveTo(0, 0)..quadraticBezierTo(8, -7, 18, 0)..quadraticBezierTo(8, 7, 0, 0), const Color(0xff6fbf73), edge: 2.4);
          canvas.restore();
        }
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
      Fighter.roo => (w * 0.14, middle - h * 0.62, w * 0.28, w * 0.2),
      Fighter.digger => (w * 0.22, middle - h * 0.36, w * 0.4, w * 0.17),
      Fighter.shiraz => (w * 0.16, middle - h * 0.18, w * 0.34, w * 0.22),
      Fighter.kip => (w * 0.18, middle - h * 0.28, w * 0.42, w * 0.19),
      Fighter.gruyere => (w * 0.34, middle - h * 0.12, w * 0.28, w * 0.19),
      Fighter.baton => (w * 0.18, middle - h * 0.5, w * 0.4, w * 0.29),
      Fighter.twinkle => (w * 0.12, middle - h * 0.12, w * 0.27, w * 0.21),
      Fighter.blob => (w * 0.2, middle - h * 0.2, w * 0.34, w * 0.22),
      null => (w * 0.14, middle - h * 0.12, w * 0.3, w * 0.2),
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
      if ((f == Fighter.plank || f == Fighter.kip) && !wild) {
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
      final brow = switch (f) { Fighter.brick || null => 6.5, Fighter.spike || Fighter.dot || Fighter.gruyere => 4.0, Fighter.kip => 0.0, Fighter.twinkle || Fighter.blob => 0.0, _ => 3.5 };
      final frown = wild ? 0.55 : f == Fighter.brick ? 0.3 : f == Fighter.dot && side > 0 ? 0.5 : 0.0;
      if (brow > 0 || wild) {
        final m = eye - Offset(0, s * 1.5);
        canvas.drawLine(m + Offset(-s, side * frown * s), m + Offset(s, side * -frown * s), Paint()..color = _ink..strokeWidth = max(3.5, brow)..strokeCap = StrokeCap.round);
      }
    }
    final mouth = Offset(x + size * 0.3, y + size * 2.1);
    switch (f) {
      case Fighter.roo:
        // The long nose of its kind.
        final nose = Offset(w * 0.62, y + size * 1.9);
        _shape(Path()..addOval(Rect.fromCenter(center: nose, width: w * 0.95, height: size * 2.5)), const Color(0xfff3d9b1), edge: 3);
        _shape(Path()..addOval(Rect.fromCenter(center: nose + Offset(w * 0.36, -size * 0.55), width: 9, height: 7)), _ink, edge: 1);
        canvas.drawArc(Rect.fromCenter(center: nose + Offset(w * 0.08, size * 0.1), width: w * 0.55, height: size * 1.4), 0.2, pi - 0.7, wild, wild ? (Paint()..color = const Color(0xff7a1f2b)) : ink);
      case Fighter.digger:
        final nose = Offset(x + 2, y + size * 1.7);
        _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: nose, width: w * 0.62, height: w * 0.4), Radius.circular(w * 0.17))), const Color(0xff3b3036), edge: 2);
        canvas.drawOval(Rect.fromCenter(center: nose + Offset(-w * 0.12, -w * 0.08), width: 7, height: 4), Paint()..color = Colors.white38);
        // Those teeth never stop growing.
        final teeth = nose + Offset(0, w * 0.3);
        if (wild) canvas.drawOval(Rect.fromCenter(center: teeth + const Offset(0, 3), width: w * 0.5, height: w * 0.32), Paint()..color = const Color(0xff7a1f2b));
        _shape(Path()..addRect(Rect.fromCenter(center: teeth, width: 11, height: 9)), Colors.white, edge: 2.4);
        canvas.drawLine(teeth - const Offset(0, 4), teeth + const Offset(0, 4), Paint()..color = _ink..strokeWidth = 1.6);
      case Fighter.shiraz:
        // It has had a little.
        for (final side in const [-1, 1]) {
          canvas.drawOval(Rect.fromCenter(center: Offset(x + side * apart * 1.55, y + size * 1.5), width: size * 1.1, height: size * 0.7), Paint()..color = const Color(0xffff8fa3));
        }
        wild
            ? canvas.drawOval(Rect.fromCenter(center: mouth, width: size * 1.6, height: size * 1.5), Paint()..color = _ink)
            : canvas.drawPath(Path()..moveTo(mouth.dx - size * 1.1, mouth.dy - 2)..cubicTo(mouth.dx - size * 0.4, mouth.dy + 8, mouth.dx + size * 0.2, mouth.dy - 6, mouth.dx + size * 1.2, mouth.dy + 1), ink);
      case Fighter.kip:
        // The nose is most of it.
        _shape(Path()..addOval(Rect.fromCenter(center: Offset(x, y + size * 1.1), width: w * 0.42, height: w * 0.62)), const Color(0xff3b3442), edge: 2);
        canvas.drawOval(Rect.fromCenter(center: Offset(x - 2, y + size * 0.3), width: 5, height: 7), Paint()..color = Colors.white38);
        wild
            ? _shape(Path()..addArc(Rect.fromCenter(center: Offset(x, y + size * 3.0), width: size * 2.6, height: size * 2.2), 0, pi)..close(), const Color(0xff7a1f2b), edge: 3)
            : canvas.drawArc(Rect.fromCenter(center: Offset(x, y + size * 2.9), width: size * 1.7, height: size), 0.3, pi - 0.6, false, ink);
      case Fighter.baton:
        // It took years to grow.
        if (wild) canvas.drawOval(Rect.fromCenter(center: Offset(x, y + size * 2.7), width: 10, height: 8), Paint()..color = _ink);
        for (final side in const [-1, 1]) {
          final from = Offset(x, y + size * 1.75);
          _line(Path()..moveTo(from.dx, from.dy)..cubicTo(from.dx + side * 8, from.dy + 6, from.dx + side * 17, from.dy + 3, from.dx + side * 16, from.dy - 5)..quadraticBezierTo(from.dx + side * 13, from.dy - 8, from.dx + side * 11, from.dy - 4), _ink, 3.6);
        }
      case Fighter.hoop:
        // The hole is the mouth. A bow tie below it.
        final tie = Offset(w * 0.05, middle + h * 0.98);
        _shape(Path()..addPolygon([tie, tie + const Offset(-13, -7), tie + const Offset(-13, 7), tie, tie + const Offset(13, -7), tie + const Offset(13, 7)], true), color, edge: 2.8);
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
      case null:
        // A cap against the sun.
        _shape(Path()..moveTo(w * 0.3, top + 3)..quadraticBezierTo(w * 1.1, top - 5, w * 1.35, top + 5)..quadraticBezierTo(w * 0.9, top + 10, w * 0.3, top + 8)..close(), shade, edge: 3);
        _shape(Path()..moveTo(-w * 0.66, top + 6)..cubicTo(-w * 0.7, top - h * 0.5, w * 0.7, top - h * 0.5, w * 0.7, top + 6)..close(), color);
        canvas.drawCircle(Offset(0, top - h * 0.33), 3.5, Paint()..color = _ink);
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
          _shape(Path()..moveTo(-half, y)..quadraticBezierTo(-half - 13, y + d, -half - 24, y + d + sin(time * 0.15 + d) * 4)..lineTo(-half - 20, y + d + 8)..close(), color, edge: 2.6);
        }
        _shape(band, color, edge: 3);
      case Fighter.spike:
        // A hat with a feather, on the tip.
        final y = top + h * 0.1;
        _shape(
          Path()
            ..moveTo(-6, y - 14)
            ..quadraticBezierTo(-30, y - 34, -36, y - 12)
            ..quadraticBezierTo(-24, y - 16, -6, y - 6)
            ..close(),
          _white,
          edge: 3,
        );
        _shape(Path()..moveTo(-15, y)..quadraticBezierTo(-13, y - 23, 0, y - 22)..quadraticBezierTo(13, y - 23, 15, y)..close(), color);
        _shape(Path()..addOval(Rect.fromCenter(center: Offset(2, y), width: 58, height: 13)), color);
      case Fighter.brick:
        final y = top + 5;
        _shape(Path()..moveTo(-w * 0.72, y)..cubicTo(-w * 0.72, y - 34, w * 0.72, y - 34, w * 0.72, y)..close(), color);
        _shape(Path()..addRRect(RRect.fromLTRBR(-w * 0.16, y - 30, w * 0.16, y, const Radius.circular(5))), bright, edge: 3);
        _shape(Path()..addRRect(RRect.fromLTRBR(-w * 0.8, y - 4, w * 1.08, y + 5, const Radius.circular(5))), color);
      case Fighter.plank:
        // A woolen one, with a bobble.
        _round(Offset(-1, top - 17), 7, _white, edge: 3);
        _shape(Path()..moveTo(-w * 0.95, top + 9)..cubicTo(-w, top - 17, w, top - 17, w * 0.95, top + 9)..close(), shade);
        _shape(Path()..addRRect(RRect.fromLTRBR(-w * 1.08, top + 3, w * 1.08, top + 14, const Radius.circular(5))), color, edge: 3);
      case Fighter.roo:
        // Wide enough for the sun over there.
        final y = top + 3;
        _shape(Path()..moveTo(-w * 0.5, y)..cubicTo(-w * 0.5, y - 25, -w * 0.1, y - 17, 0, y - 17)..cubicTo(w * 0.1, y - 17, w * 0.6, y - 26, w * 0.56, y)..close(), const Color(0xff8a5a34));
        canvas.drawRect(Rect.fromLTRB(-w * 0.48, y - 8, w * 0.54, y - 1), Paint()..color = color);
        _shape(Path()..moveTo(-w * 1.15, y - 6)..quadraticBezierTo(0, y + 6, w * 1.2, y - 5)..quadraticBezierTo(0, y + 17, -w * 1.15, y - 6)..close(), const Color(0xff8a5a34));
      case Fighter.digger:
        // There is no light down there.
        final y = top + h * 0.2;
        _shape(Path()..moveTo(-w * 0.78, y)..cubicTo(-w * 0.8, y - 34, w * 0.8, y - 34, w * 0.78, y)..close(), const Color(0xffffc93c));
        _shape(Path()..addRRect(RRect.fromLTRBR(-w * 0.9, y - 5, w * 1.0, y + 4, const Radius.circular(5))), const Color(0xffffc93c));
        canvas.drawPath(Path()..addPolygon([Offset(w * 0.42, y - 17), Offset(w * 2.1, y - 30), Offset(w * 2.1, y + 6)], true), Paint()..color = const Color(0x44fff3b0));
        _round(Offset(w * 0.3, y - 15), 8, const Color(0xfffff3b0), edge: 3);
      case Fighter.shiraz:
        // Against flies, and out of what was left over.
        final y = top - 3;
        for (var i = -2; i < 3; i++) {
          final from = Offset(i * w * 0.52, y + 4 - i.abs() * 1.5), to = from + Offset(sin(time * 0.12 + i) * 3 - pose.lean * 8, 13.0 + i.abs() * 3);
          canvas.drawLine(from, to, Paint()..color = _ink..strokeWidth = 1.8);
          _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: to + const Offset(0, 4), width: 7, height: 9), const Radius.circular(2))), const Color(0xffd9a566), edge: 2);
        }
        _shape(Path()..moveTo(-w * 0.52, y)..cubicTo(-w * 0.5, y - 26, w * 0.5, y - 26, w * 0.52, y)..close(), const Color(0xffa98a5a));
        canvas.drawRect(Rect.fromLTRB(-w * 0.5, y - 9, w * 0.5, y - 2), Paint()..color = color);
        _shape(Path()..addOval(Rect.fromCenter(center: Offset(0, y + 1), width: w * 2.5, height: 11)), const Color(0xffa98a5a));
      case Fighter.kip:
        // Ready for bed.
        final sway = sin(time * 0.07) * 3;
        _shape(Path()..moveTo(-w * 0.6, top + h * 0.22)..cubicTo(-w * 0.5, top - 26, w * 0.4, top - 30, w * 1.05, top - 2 + sway)..quadraticBezierTo(w * 0.7, top - 6, w * 0.58, top + h * 0.2)..close(), color);
        _round(Offset(w * 1.08, top + 2 + sway), 6, _white, edge: 3);
        _shape(Path()..addRRect(RRect.fromLTRBR(-w * 0.72, top + h * 0.12, w * 0.7, top + h * 0.34, const Radius.circular(5))), _white, edge: 3);
      case Fighter.gruyere:
        // As worn at Austerlitz.
        canvas
          ..save()
          ..translate(w * 0.36, top + h * 0.12)
          ..rotate(-0.22);
        _shape(Path()..moveTo(-w * 1.0, 4)..quadraticBezierTo(-w * 0.6, -6, -w * 0.5, -17)..quadraticBezierTo(0, -33, w * 0.5, -17)..quadraticBezierTo(w * 0.6, -6, w * 1.0, 4)..quadraticBezierTo(0, 12, -w * 1.0, 4), const Color(0xff2b2b38));
        _line(Path()..moveTo(-w * 0.86, 1)..quadraticBezierTo(0, 8, w * 0.86, 1), _gold, 2.6);
        _round(const Offset(0, -9), 7, color, edge: 2.6);
        _round(const Offset(0, -9), 2.6, _white, edge: 1);
        canvas.restore();
      case Fighter.baton:
        // A beret, and nobody may touch it. The crusty tip sticks out, and gets
        // eaten first: everybody does that on the way home.
        final tip = Path()..moveTo(-w * 0.62, top - 6)..quadraticBezierTo(-w * 0.35, top - 27, w * 0.1, top - 40)..quadraticBezierTo(w * 0.5, top - 25, w * 0.62, top - 6)..close();
        if (bites < 3) {
          canvas.save();
          if (bites > 0) canvas.clipRect(Rect.fromLTRB(-w * 2, top - (bites == 1 ? 27 : 19), w * 2, top + 20));
          _shape(tip, skin);
          canvas
            ..drawLine(Offset(-w * 0.3, top - 14), Offset(w * 0.3, top - 22), Paint()..color = const Color(0xfffbe3b0)..strokeWidth = 4..strokeCap = StrokeCap.round)
            ..restore();
        }
        if (bites > 0) {
          // Where the teeth were.
          final y = top - (bites == 1 ? 27 : bites == 2 ? 19 : 12), half = w * (bites == 1 ? 0.3 : 0.48);
          for (var i = -1; i < 2; i++) {
            _round(Offset(i * half * 0.7, y), half * 0.42, const Color(0xfffbe9c6), edge: 2.4);
          }
        }
        _shape(Path()..moveTo(-w * 1.25, top + 5)..cubicTo(-w * 1.5, top - 14, w * 0.7, top - 21, w * 1.12, top + 3)..quadraticBezierTo(0, top + 14, -w * 1.25, top + 5)..close(), color);
      case Fighter.whirl:
        // Never without music.
        _line(Path()..addArc(Rect.fromLTRB(-w * 1.0, top - 13, w * 1.0, top + h * 1.0), pi, pi), _ink, 10);
        _line(Path()..addArc(Rect.fromLTRB(-w * 1.0, top - 13, w * 1.0, top + h * 1.0), pi, pi), color, 5);
        for (final side in const [-1, 1]) {
          _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(side * w * 1.0, top + h * 0.44), width: 14, height: 25), const Radius.circular(6))), color);
        }
      case Fighter.hoop:
        canvas
          ..save()
          ..translate(-w * 0.1, top + 5)
          ..rotate(-0.12);
        _shape(Path()..moveTo(-17, 0)..lineTo(-20, -31)..lineTo(20, -31)..lineTo(17, 0)..close(), const Color(0xff2b2b38));
        _shape(Path()..addRect(const Rect.fromLTRB(-18, -11, 18, -3)), color, edge: 2.4);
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
        _line(Path()..moveTo(-w * 0.78, y + 7)..quadraticBezierTo(0, y - 9, w * 0.8, y + 7), color, 4.5);
        for (final x in const [-0.12, 0.42]) {
          _round(Offset(w * x, y - 3), 9.5, const Color(0xff8ee3f5));
          canvas.drawCircle(Offset(w * x - 3, y - 6), 2.6, Paint()..color = Colors.white);
        }
    }
  }
}
