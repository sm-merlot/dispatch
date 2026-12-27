import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/brawl.dart' show Fighter;

/// How somebody holds themselves, looking to the right. Hands and feet are from
/// where they hang when standing, in halves of how wide the body is.
/// Where the line hangs on the rod, from the hand that holds it.
const rodTip = Offset(31.1, -42.3);

class Pose {
  const Pose({this.lead = Offset.zero, this.other = Offset.zero, this.front = Offset.zero, this.back = Offset.zero, this.lean = 0, this.squash = 0, this.swing = 0, this.mood = Mood.calm, this.reach, this.kick, this.empty = false, this.cast = false});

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

  /// The line is out, with what hangs on it.
  final bool cast;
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

  /// How often somebody had a bite of it, or how many cracks it has.
  final int bites;
  final Canvas canvas;
  final Fighter? f;
  final Color color;
  final Pose pose;
  final double time;

  late final double w = (f?.radius ?? keeperRadius) * (f == Fighter.plank || f == Fighter.baton ? 0.98 : 0.86), tall = (f?.foot ?? keeperFoot).toDouble();
  late final double legs = switch (f) { Fighter.plank || Fighter.baton => 30, Fighter.shiraz => 22, Fighter.digger => 15, Fighter.whirl || Fighter.roo => 24, Fighter.cigo => 40, Fighter.zwerg => 14, Fighter.klomp || Fighter.bath => 15, Fighter.fiets => 22, Fighter.melusine => 34, Fighter.freya => 22, Fighter.toro => 17, Fighter.nata || Fighter.nessie || Fighter.daruma => 14, Fighter.yaga => 38, Fighter.pinata || Fighter.kiwi => 24, Fighter.tuktuk => 13, Fighter.durian => 16, _ => 19 };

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
    Fighter.pretzel => const Color(0xffc9762f),
    Fighter.faience => const Color(0xfffbf6e9),
    Fighter.zwerg => const Color(0xfff3bd94),
    Fighter.cigo => const Color(0xfffaf7ee),
    Fighter.graoully => const Color(0xff4f9a5b),
    Fighter.tripel => const Color(0xffeef4f6),
    Fighter.klomp => const Color(0xffe9b44c),
    Fighter.fiets => const Color(0xffc99a5b),
    Fighter.bath => const Color(0xfff7f5ef),
    Fighter.pie => const Color(0xffd9974a),
    Fighter.melusine => const Color(0xfff6cfae),
    Fighter.freya => const Color(0xfff7d3b3),
    Fighter.moka => const Color(0xffc3cbd6),
    Fighter.toro => const Color(0xff6d4632),
    Fighter.nata => const Color(0xffe0a04e),
    Fighter.nessie => const Color(0xff4fa08c),
    Fighter.medusa => const Color(0xff9fce8a),
    Fighter.yaga => const Color(0xffa8703f),
    Fighter.daruma => const Color(0xffd8342c),
    Fighter.pinata => const Color(0xffff6fae),
    Fighter.poutine => const Color(0xfffbf6e9),
    Fighter.kiwi => const Color(0xff8a6242),
    Fighter.shizi => const Color(0xffe0352f),
    Fighter.dokkaebi => const Color(0xff6f9bdc),
    Fighter.bagh => const Color(0xfff2912f),
    Fighter.tuktuk => const Color(0xff2f8fd0),
    Fighter.pho => const Color(0xfffbf6e9),
    Fighter.durian => const Color(0xffb5b043),
    null => const Color(0xffdff3f0),
  };
  late final Color limb = switch (f) { Fighter.spike => const Color(0xffc9803a), Fighter.zwerg || Fighter.fiets => color, _ => skin };

  /// Of the legs, where they are of another colour.
  late final Color shank = switch (f) { Fighter.cigo => _beak, Fighter.zwerg => const Color(0xff4a6fa5), Fighter.bath => _gold, Fighter.yaga => const Color(0xfff0a830), Fighter.kiwi => _bill, Fighter.shizi => _gold, _ => limb };
  static const Color _bill = Color(0xffe8c79a);
  static const Color _beak = Color(0xffef5b2f);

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
    final thick = switch (f) { Fighter.brick || Fighter.digger || null => 13.0, Fighter.plank || Fighter.spike || Fighter.baton || Fighter.shiraz => 7.0, _ => 9.0 }, leg = f == Fighter.cigo ? 4.5 : f == Fighter.yaga ? 6.0 : thick;
    final hip = Offset(0, tall - legs - 4), stand = tall - 5;
    // The body turns around the hips, and the arms go with it.
    Offset turned(Offset p) {
      final d = p - hip;
      return hip + Offset(d.dx * cos(pose.lean) - d.dy * sin(pose.lean), d.dx * sin(pose.lean) + d.dy * cos(pose.lean));
    }

    final wide = f == Fighter.whirl ? 0.28 : 0.42;
    final front = pose.kick ?? Offset(w * wide, stand) + pose.front * w, back = Offset(-w * wide, stand) + pose.back * w;
    // At the sides, so that the arms don't hide what it is.
    final (out, down) = switch (f) { Fighter.spike => (0.76, 0.42), Fighter.whirl => (0.72, 0.05), Fighter.plank => (0.9, 0.16), Fighter.shiraz => (0.88, -0.05), Fighter.cigo => (0.8, 0.34), Fighter.zwerg => (0.88, 0.3), Fighter.pretzel => (1.08, 0.2), Fighter.nessie => (0.6, 0.5), Fighter.pinata => (0.9, 0.42), Fighter.kiwi => (0.92, 0.3), _ => (0.9, 0.14) };
    final near = turned(Offset(-w * out, middle + h * down)), far = turned(Offset(w * out, middle + h * down));
    final arm = f == Fighter.brick ? 0.62 : 0.5;
    final lead = pose.reach ?? far + Offset(w * 0.36, h * arm * (f == Fighter.spike ? 0.1 : 0.55)) + pose.lead * w, other = near + Offset(-w * 0.26, h * arm * (f == Fighter.spike ? 0.6 : 1)) + pose.other * w;

    _behind(turned);
    if (f == Fighter.fiets) {
      _wheels(turned, front, back);
    } else if (f == Fighter.melusine) {
      _fishtail(hip, front, back);
    } else {
      _hose(Offset(-w * 0.26, hip.dy), back, 5, leg, Color.lerp(shank, _ink, 0.3)!);
      _foot(back, dark: true);
      _hose(Offset(w * 0.26, hip.dy), front, -5, leg, shank);
      _foot(front);
    }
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

  /// Nobody was supposed to see it.
  void _fishtail(Offset hip, Offset front, Offset back) {
    final wag = sin(time * 0.13) * 4 + (front.dx + back.dx) * 0.5, end = Offset(-w * 0.75 + wag, min(front.dy, back.dy) - 1), green = Color.lerp(color, const Color(0xff2fae9a), 0.72)!;
    _shape(
      Path()
        ..moveTo(end.dx + 4, end.dy - 8)
        ..quadraticBezierTo(end.dx - 12, end.dy - 26, end.dx - 27, end.dy - 23)
        ..quadraticBezierTo(end.dx - 17, end.dy - 8, end.dx - 24, end.dy + 7)
        ..quadraticBezierTo(end.dx - 6, end.dy + 8, end.dx + 6, end.dy + 2)
        ..close(),
      Color.lerp(green, Colors.white, 0.3)!,
    );
    final tail = Path()
      ..moveTo(-w * 0.72, hip.dy - 8)
      ..quadraticBezierTo(-w * 0.5, tall - 12, end.dx, end.dy - 9)
      ..lineTo(end.dx + 2, end.dy + 4)
      ..quadraticBezierTo(w * 0.95, tall + 10, w * 0.72, hip.dy - 8)
      ..close();
    _shape(tail, green);
    canvas
      ..save()
      ..clipPath(tail);
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 5; j++) {
        canvas.drawArc(Rect.fromCircle(center: Offset(-w * 0.8 + j * 13 + (i.isEven ? 0 : 6), hip.dy - 2 + i * 8), radius: 6), 0.2, pi - 0.4, false, Paint()..color = _ink.withValues(alpha: 0.35)..style = PaintingStyle.stroke..strokeWidth = 2);
      }
    }
    canvas.restore();
  }

  /// It has no legs, but these. They turn as fast as it goes.
  void _wheels(Offset Function(Offset) turned, Offset front, Offset back) {
    const r = 17.0;
    final near = Offset(front.dx + w * 0.62, front.dy - r + 5), far = Offset(back.dx - w * 0.62, back.dy - r + 5), seat = turned(Offset(-w * 0.45, middle + h * 0.4)), neck = turned(Offset(w * 0.55, middle + h * 0.3)), low = Offset(0, tall - r);
    for (final at in [far, near]) {
      canvas.drawCircle(at, r, Paint()..color = const Color(0x44ffffff));
      for (var i = 0; i < 4; i++) {
        final spoke = Offset.fromDirection(at.dx * 0.06 + time * (pose.lean.abs() > 0.05 ? 0.35 : 0.02) + i * pi / 4, r);
        canvas.drawLine(at - spoke, at + spoke, Paint()..color = const Color(0xff9aa3ad)..strokeWidth = 1.6);
      }
      canvas.drawCircle(at, r, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 6.5);
    }
    final frame = Path()
      ..moveTo(far.dx, far.dy)
      ..lineTo(low.dx, low.dy)
      ..lineTo(neck.dx, neck.dy)
      ..moveTo(far.dx, far.dy)
      ..lineTo(seat.dx, seat.dy)
      ..lineTo(low.dx, low.dy)
      ..moveTo(neck.dx, neck.dy)
      ..lineTo(near.dx, near.dy);
    _line(frame, _ink, 10);
    _line(frame, color, 5);
    _round(low, 5.5, const Color(0xffcfd8e0), edge: 2.6);
  }

  Path _body() {
    final top = middle - h, low = middle + h;
    return switch (f) {
      Fighter.dot || Fighter.kip || Fighter.faience => Path()..addOval(Rect.fromCenter(center: Offset(0, middle), width: w * 2, height: h * 2)),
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
      Fighter.pretzel => Path()
        ..fillType = PathFillType.evenOdd
        ..moveTo(0, top + h * 0.34)
        ..cubicTo(w * 0.35, top - h * 0.22, w * 1.55, top - h * 0.14, w * 1.34, middle - h * 0.02)
        ..cubicTo(w * 1.2, middle + h * 0.6, w * 0.6, low, 0, low)
        ..cubicTo(-w * 0.6, low, -w * 1.2, middle + h * 0.6, -w * 1.34, middle - h * 0.02)
        ..cubicTo(-w * 1.55, top - h * 0.14, -w * 0.35, top - h * 0.22, 0, top + h * 0.34)
        ..addOval(Rect.fromCenter(center: Offset(-w * 0.64, middle - h * 0.2), width: w * 0.88, height: h * 0.84))
        ..addOval(Rect.fromCenter(center: Offset(w * 0.64, middle - h * 0.2), width: w * 0.88, height: h * 0.84))
        ..addOval(Rect.fromCenter(center: Offset(0, middle + h * 0.52), width: w * 0.8, height: h * 0.42)),
      Fighter.zwerg => Path()..addRRect(RRect.fromLTRBAndCorners(-w, top, w, low, topLeft: Radius.circular(w * 0.8), topRight: Radius.circular(w * 0.8), bottomLeft: Radius.circular(w * 0.4), bottomRight: Radius.circular(w * 0.4))),
      Fighter.tripel => Path()
        ..moveTo(-w * 1.02, top)
        ..cubicTo(-w * 1.12, middle + h * 0.35, -w * 0.62, middle + h * 0.62, -6, middle + h * 0.68)
        ..lineTo(-6, low - 6)
        ..quadraticBezierTo(-w * 0.7, low - 4, -w * 0.72, low + 3)
        ..lineTo(w * 0.72, low + 3)
        ..quadraticBezierTo(w * 0.7, low - 4, 6, low - 6)
        ..lineTo(6, middle + h * 0.68)
        ..cubicTo(w * 0.62, middle + h * 0.62, w * 1.12, middle + h * 0.35, w * 1.02, top)
        ..close(),
      // The heel, the opening, and a nose that points up.
      Fighter.klomp => Path()
        ..moveTo(-w * 1.05, top + h * 0.1)
        ..quadraticBezierTo(-w * 0.45, top + h * 0.34, w * 0.1, top + h * 0.02)
        ..cubicTo(w * 0.7, top + h * 0.1, w * 1.05, middle - h * 0.2, w * 1.62, middle - h * 0.42)
        ..cubicTo(w * 1.7, middle + h * 0.45, w * 1.1, low, w * 0.3, low)
        ..lineTo(-w * 0.7, low)
        ..cubicTo(-w * 1.15, low, -w * 1.2, middle, -w * 1.05, top + h * 0.1),
      Fighter.fiets => Path()..addRRect(RRect.fromLTRBAndCorners(-w * 0.95, top, w * 0.95, middle + h * 0.62, topLeft: Radius.circular(w * 0.14), topRight: Radius.circular(w * 0.14), bottomLeft: Radius.circular(w * 0.5), bottomRight: Radius.circular(w * 0.5))),
      Fighter.bath => Path()
        ..moveTo(-w * 1.28, top + h * 0.3)
        ..lineTo(w * 1.28, top + h * 0.3)
        ..cubicTo(w * 1.36, top + h * 0.5, w * 1.1, top + h * 0.5, w * 1.06, middle)
        ..cubicTo(w * 0.95, low, w * 0.6, low, 0, low)
        ..cubicTo(-w * 0.6, low, -w * 0.95, low, -w * 1.06, middle)
        ..cubicTo(-w * 1.1, top + h * 0.5, -w * 1.36, top + h * 0.5, -w * 1.28, top + h * 0.3),
      // A round head, and a dress below.
      Fighter.melusine || Fighter.freya || Fighter.medusa => Path()
        ..moveTo(0, top)
        ..cubicTo(w * 1.12, top, w * 1.06, middle + h * 0.02, w * 0.52, middle + h * 0.18)
        ..cubicTo(w * 0.66, middle + h * 0.44, w * (f == Fighter.freya ? 0.96 : 0.74), low - 4, w * (f == Fighter.freya ? 0.98 : 0.72), low)
        ..lineTo(-w * (f == Fighter.freya ? 0.98 : 0.72), low)
        ..cubicTo(-w * (f == Fighter.freya ? 0.96 : 0.74), low - 4, -w * 0.66, middle + h * 0.44, -w * 0.52, middle + h * 0.18)
        ..cubicTo(-w * 1.06, middle + h * 0.02, -w * 1.12, top, 0, top),
      // The head, a long neck, and what one takes for a wave.
      Fighter.nessie => Path()
        ..moveTo(-w * 0.1, top - 4)
        ..cubicTo(w * 0.5, top - 10, w * 1.3, top + 2, w * 1.24, top + h * 0.34)
        ..cubicTo(w * 1.2, top + h * 0.52, w * 0.7, top + h * 0.5, w * 0.42, top + h * 0.54)
        ..cubicTo(w * 0.34, middle, w * 0.8, middle + h * 0.2, w * 0.98, middle + h * 0.6)
        ..cubicTo(w * 1.05, low, w * 0.7, low, 0, low)
        ..cubicTo(-w * 0.8, low, -w * 1.2, low, -w * 1.1, middle + h * 0.56)
        ..cubicTo(-w * 0.9, middle + h * 0.1, -w * 0.32, middle + h * 0.2, -w * 0.34, middle - h * 0.2)
        ..cubicTo(-w * 0.4, top + h * 0.3, -w * 0.6, top, -w * 0.1, top - 4),
      Fighter.yaga => Path()..addRRect(RRect.fromLTRBR(-w, top + h * 0.3, w, low, Radius.circular(w * 0.14))),
      Fighter.daruma => Path()
        ..moveTo(0, top)
        ..cubicTo(w * 1.0, top, w * 1.18, middle - h * 0.1, w * 1.1, middle + h * 0.4)
        ..cubicTo(w * 0.98, low, w * 0.5, low + 2, 0, low + 2)
        ..cubicTo(-w * 0.5, low + 2, -w * 0.98, low, -w * 1.1, middle + h * 0.4)
        ..cubicTo(-w * 1.18, middle - h * 0.1, -w * 1.0, top, 0, top),
      // A donkey of paper, more or less.
      Fighter.pinata => Path()
        ..moveTo(-w * 0.5, top + h * 0.1)
        ..quadraticBezierTo(w * 0.1, top - 8, w * 0.72, top + h * 0.16)
        ..lineTo(w * 1.36, top + h * 0.5)
        ..quadraticBezierTo(w * 1.5, top + h * 0.86, w * 1.1, top + h * 0.98)
        ..lineTo(w * 0.72, top + h * 0.92)
        ..quadraticBezierTo(w * 0.78, middle + h * 0.3, w * 0.86, low)
        ..lineTo(-w * 1.0, low)
        ..quadraticBezierTo(-w * 1.16, middle + h * 0.3, -w * 0.66, middle)
        ..close(),
      // Mostly a head.
      Fighter.shizi => Path()
        ..moveTo(-w * 0.9, top + h * 0.3)
        ..cubicTo(-w * 0.8, top - 6, w * 0.8, top - 6, w * 1.0, top + h * 0.34)
        ..cubicTo(w * 1.3, middle - h * 0.1, w * 1.3, middle + h * 0.3, w * 0.98, middle + h * 0.52)
        ..quadraticBezierTo(w * 0.9, low, w * 0.4, low)
        ..lineTo(-w * 0.6, low)
        ..cubicTo(-w * 1.16, low, -w * 1.2, middle, -w * 0.9, top + h * 0.3),
      Fighter.dokkaebi => Path()
        ..moveTo(0, top)
        ..cubicTo(w * 0.94, top, w * 1.08, middle - h * 0.3, w * 0.8, middle + h * 0.1)
        ..cubicTo(w * 1.08, middle + h * 0.4, w * 0.9, low, w * 0.6, low)
        ..lineTo(-w * 0.6, low)
        ..cubicTo(-w * 0.9, low, -w * 1.08, middle + h * 0.4, -w * 0.8, middle + h * 0.1)
        ..cubicTo(-w * 1.08, middle - h * 0.3, -w * 0.94, top, 0, top),
      Fighter.bagh => Path()
        ..moveTo(0, top)
        ..cubicTo(w * 1.1, top, w * 1.24, middle - h * 0.2, w * 0.86, middle + h * 0.08)
        ..quadraticBezierTo(w * 1.06, middle + h * 0.6, w * 0.8, low)
        ..lineTo(-w * 0.8, low)
        ..quadraticBezierTo(-w * 1.06, middle + h * 0.6, -w * 0.86, middle + h * 0.08)
        ..cubicTo(-w * 1.24, middle - h * 0.2, -w * 1.1, top, 0, top),
      // The windscreen leans back, there is a bench behind.
      Fighter.tuktuk => Path()
        ..moveTo(-w * 1.16, top + h * 0.12)
        ..lineTo(w * 0.62, top + h * 0.12)
        ..lineTo(w * 1.0, middle + h * 0.12)
        ..quadraticBezierTo(w * 1.36, middle + h * 0.3, w * 1.26, low)
        ..lineTo(-w * 1.2, low)
        ..close(),
      Fighter.pho => Path()
        ..moveTo(-w * 1.2, middle - h * 0.3)
        ..lineTo(w * 1.2, middle - h * 0.3)
        ..cubicTo(w * 1.14, middle + h * 0.5, w * 0.8, low - 6, w * 0.5, low - 6)
        ..lineTo(w * 0.5, low)
        ..lineTo(-w * 0.5, low)
        ..lineTo(-w * 0.5, low - 6)
        ..cubicTo(-w * 0.8, low - 6, -w * 1.14, middle + h * 0.5, -w * 1.2, middle - h * 0.3)
        ..close(),
      // Whoever wants to hug it should think again.
      Fighter.durian => Path()
        ..addPolygon([
          for (var i = 0; i < 44; i++) Offset(cos(i * pi / 22) * w * (i.isEven ? 1.2 : 0.98), middle + sin(i * pi / 22) * h * (i.isEven ? 1.06 : 0.86)),
        ], true),
      // A pear with a small head.
      Fighter.kiwi => Path()
        ..moveTo(w * 0.12, top)
        ..cubicTo(w * 0.72, top, w * 0.94, top + h * 0.36, w * 0.8, top + h * 0.7)
        ..cubicTo(w * 1.16, middle + h * 0.14, w * 1.14, low, w * 0.3, low)
        ..cubicTo(-w * 1.0, low + 2, -w * 1.5, middle + h * 0.5, -w * 1.12, middle + h * 0.06)
        ..cubicTo(-w * 0.9, middle - h * 0.2, -w * 0.62, middle - h * 0.2, -w * 0.54, top + h * 0.5)
        ..cubicTo(-w * 0.5, top + h * 0.16, -w * 0.3, top, w * 0.12, top),
      Fighter.poutine => Path()
        ..moveTo(-w * 1.14, middle - h * 0.36)
        ..lineTo(w * 1.14, middle - h * 0.36)
        ..lineTo(w * 0.86, low)
        ..lineTo(-w * 0.86, low)
        ..close(),
      // Two halves, screwed together, and a spout.
      Fighter.moka => Path()
        ..moveTo(-w * 0.86, top)
        ..lineTo(w * 0.78, top)
        ..lineTo(w * 1.28, top + h * 0.12)
        ..lineTo(w * 0.72, top + h * 0.5)
        ..lineTo(w * 0.6, middle + h * 0.16)
        ..lineTo(w * 0.94, low)
        ..lineTo(-w * 0.94, low)
        ..lineTo(-w * 0.6, middle + h * 0.16)
        ..close(),
      Fighter.toro => Path()
        ..moveTo(0, top)
        ..cubicTo(w * 1.1, top - 2, w * 1.16, middle - h * 0.1, w * 1.02, middle + h * 0.4)
        ..cubicTo(w * 0.94, low, w * 0.5, low, 0, low)
        ..cubicTo(-w * 0.6, low, -w * 1.1, low, -w * 1.12, middle + h * 0.2)
        ..cubicTo(-w * 1.18, middle - h * 0.4, -w * 0.9, top - 4, 0, top),
      // Pastry that opens, with the best part on top.
      Fighter.nata => Path()
        ..moveTo(-w * 1.22, middle - h * 0.34)
        ..cubicTo(-w * 0.9, top - h * 0.06, w * 0.9, top - h * 0.06, w * 1.22, middle - h * 0.34)
        ..lineTo(w * 0.86, low)
        ..lineTo(-w * 0.86, low)
        ..close(),
      // A lid that bulges, a rim, and the tin.
      Fighter.pie => Path()
        ..moveTo(-w * 1.2, middle - h * 0.04)
        ..cubicTo(-w * 1.1, top - h * 0.12, w * 1.1, top - h * 0.12, w * 1.2, middle - h * 0.04)
        ..quadraticBezierTo(w * 1.32, middle + h * 0.12, w * 1.08, middle + h * 0.2)
        ..lineTo(w * 0.8, low)
        ..lineTo(-w * 0.8, low)
        ..lineTo(-w * 1.08, middle + h * 0.2)
        ..quadraticBezierTo(-w * 1.32, middle + h * 0.12, -w * 1.2, middle - h * 0.04),
      // The head, the neck, and an egg of a body.
      Fighter.cigo => Path()
        ..moveTo(w * 0.24, top - 6)
        ..cubicTo(w * 0.95, top - 6, w * 0.92, top + h * 0.62, w * 0.6, top + h * 0.78)
        ..cubicTo(w * 0.62, middle - h * 0.05, w * 1.05, middle + h * 0.1, w * 0.98, middle + h * 0.5)
        ..cubicTo(w * 0.9, low + 2, -w * 0.5, low + 4, -w * 1.15, middle + h * 0.62)
        ..cubicTo(-w * 1.1, middle, -w * 0.42, middle + h * 0.05, -w * 0.18, top + h * 0.8)
        ..cubicTo(-w * 0.55, top + h * 0.5, -w * 0.42, top - 6, w * 0.24, top - 6),
      Fighter.graoully => Path()
        ..moveTo(0, top)
        ..cubicTo(w * 0.85, top, w * 0.85, middle - h * 0.2, w * 0.92, middle + h * 0.2)
        ..cubicTo(w * 1.1, low, w * 0.6, low, 0, low)
        ..cubicTo(-w * 0.7, low, -w * 1.15, low, -w * 0.95, middle + h * 0.2)
        ..cubicTo(-w * 0.8, middle - h * 0.2, -w * 0.85, top, 0, top),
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
    if (f == Fighter.cigo) {
      // Black at the end, as if dipped into ink.
      for (final d in const [0.0, 9.0, 18.0]) {
        final from = turned(Offset(-w * 0.6, middle + h * 0.35));
        _shape(Path()..moveTo(from.dx, from.dy - 8)..quadraticBezierTo(-w * 1.5, middle + h * 0.2 + d, -w * 1.95 - blow * 0.4, middle + h * 0.62 + d)..quadraticBezierTo(-w * 1.2, middle + h * 0.8 + d, from.dx, from.dy + 12)..close(), const Color(0xff33303c), edge: 3);
      }
    }
    if (f == Fighter.graoully) {
      final from = turned(Offset(-w * 0.5, middle + h * 0.5)), wag = sin(time * 0.1) * 6 - blow;
      _shape(
        Path()
          ..moveTo(from.dx, from.dy - 12)
          ..quadraticBezierTo(-w * 1.5, tall - 14, -w * 2.0, tall - 34 + wag)
          ..quadraticBezierTo(-w * 1.9, tall + 6, from.dx + 6, from.dy + 14)
          ..close(),
        skin,
      );
      _shape(Path()..addPolygon([Offset(-w * 2.25, tall - 27 + wag), Offset(-w * 2.08, tall - 53 + wag), Offset(-w * 1.72, tall - 32 + wag)], true), color, edge: 3);
      // Wings of leather, that flap a little.
      final up = sin(time * 0.12) * 5 + pose.lean * 14, root = turned(Offset(-w * 0.45, middle - h * 0.05));
      _shape(
        Path()
          ..moveTo(root.dx, root.dy)
          ..lineTo(-w * 1.25, middle - h * 1.0 - up)
          ..lineTo(-w * 2.15, middle - h * 0.75 - up)
          ..quadraticBezierTo(-w * 1.8, middle - h * 0.45, -w * 1.95, middle - h * 0.05 - up * 0.5)
          ..quadraticBezierTo(-w * 1.5, middle - h * 0.2, -w * 1.4, middle + h * 0.22)
          ..quadraticBezierTo(-w * 1.0, middle + h * 0.02, root.dx, root.dy + 14)
          ..close(),
        color,
      );
      canvas.drawLine(root, Offset(-w * 1.25, middle - h * 1.0 - up), Paint()..color = _ink..strokeWidth = 3);
    }
    if (f == Fighter.melusine) {
      // Hair that always thinks it is under water.
      final wave = sin(time * 0.09) * 5 + blow, head = turned(Offset(0, middle - h * 0.45));
      _shape(
        Path()
          ..moveTo(head.dx + w * 0.7, head.dy - h * 0.5)
          ..cubicTo(head.dx - w * 1.2, head.dy - h * 0.9, head.dx - w * 1.5, head.dy + h * 0.2, -w * 1.35 - wave * 0.6, middle + h * 0.4)
          ..quadraticBezierTo(-w * 1.7 - wave, middle + h * 0.7, -w * 1.95 - wave, middle + h * 0.62)
          ..quadraticBezierTo(-w * 1.6 - wave, middle + h * 1.15, -w * 0.9 - wave * 0.5, middle + h * 0.95)
          ..quadraticBezierTo(-w * 0.2, middle + h * 0.8, head.dx, head.dy + h * 0.4)
          ..close(),
        const Color(0xffd9582b),
      );
    }
    if (f == Fighter.freya) {
      // The cloak of falcon feathers. With it she flies.
      final open = pose.lead.dy < -0.7 ? 1.0 : 0.0, flap = sin(time * 0.5) * 9 * open;
      for (final (i, tint) in const [Color(0xff7a5a3e), Color(0xffa27a52), Color(0xffd8bd92)].indexed) {
        for (final side in const [-1.0, 1.0]) {
          final root = turned(Offset(side * w * 0.35, middle + h * 0.16)), tip = Offset(root.dx + side * (w * (0.75 + open * 0.95) - i * 7) - blow, middle + h * (1.05 - open * 1.0) + flap - i * 9);
          _shape(Path()..moveTo(root.dx, root.dy)..quadraticBezierTo(root.dx + side * w * 0.8, root.dy - 5 + flap * 0.4, tip.dx, tip.dy)..quadraticBezierTo(root.dx + side * w * 0.5, tip.dy + 13, root.dx - side * 9, root.dy + h * 0.7)..close(), tint, edge: 3);
        }
      }
    }
    if (f == Fighter.shizi && hat) {
      // The other one of the two only ever sees the floor.
      for (final x in const [-2.1, -1.55]) {
        final step = sin(time * 0.1 + x * 4) * pose.front.dx * 6;
        _hose(Offset(w * x, tall - 26), Offset(w * x + step, tall - 5), 3, 9, _gold);
        _foot(Offset(w * x + step, tall - 5), dark: x < -2);
      }
      final back = Path()..moveTo(-w * 0.5, middle - h * 0.3)..cubicTo(-w * 1.2, middle - h * 0.7, -w * 2.6, middle - h * 0.5, -w * 2.4, tall - 22);
      for (var i = 1; i < 6; i++) {
        back.quadraticBezierTo(-w * 2.4 + (i - 0.5) * w * 0.38, tall - 12, -w * 2.4 + i * w * 0.38, tall - 22);
      }
      _shape(back..close(), skin);
      _line(Path()..moveTo(-w * 2.2, middle + h * 0.1)..quadraticBezierTo(-w * 1.5, middle - h * 0.3, -w * 0.7, middle), _gold, 6);
      _line(Path()..moveTo(-w * 2.4, middle + h * 0.2)..quadraticBezierTo(-w * 2.9, middle, -w * 2.75, middle - h * 0.5 + sin(time * 0.2) * 5), _ink, 12);
      _line(Path()..moveTo(-w * 2.4, middle + h * 0.2)..quadraticBezierTo(-w * 2.9, middle, -w * 2.75, middle - h * 0.5 + sin(time * 0.2) * 5), color, 6);
    }
    if (f == Fighter.bagh) {
      final tail = Path()..moveTo(-w * 0.7, middle + h * 0.7)..cubicTo(-w * 2.0, middle + h * 0.9, -w * 1.3, middle - h * 0.3, -w * 1.9, middle - h * 0.5 + sin(time * 0.12) * 6);
      _line(tail, _ink, 14);
      _line(tail, skin, 8);
      _round(Offset(-w * 1.9, middle - h * 0.5 + sin(time * 0.12) * 6), 6, const Color(0xff2b2b38), edge: 2);
    }
    if (f == Fighter.pho) {
      // Fresh herbs, and an egg that wasn't asked.
      for (final (x, a) in const [(-0.7, -0.5), (-0.35, -0.2), (0.75, 0.5)]) {
        final root = turned(Offset(w * x, middle - h * 0.3)), tip = turned(Offset(w * (x + a * 0.5), middle - h * 1.15));
        _line(Path()..moveTo(root.dx, root.dy)..lineTo(tip.dx, tip.dy), const Color(0xff3f8a3c), 4);
        _round(tip, 8, const Color(0xff57b04a), edge: 3);
        _round(Offset.lerp(root, tip, 0.6)! + const Offset(7, 0), 6, const Color(0xff57b04a), edge: 3);
      }
    }
    if (f == Fighter.nessie) {
      // The two behind it are on the photo, too.
      final bob = sin(time * 0.1) * 2;
      for (final (x, size) in const [(-1.95, 0.42), (-1.25, 0.62)]) {
        _shape(Path()..moveTo(w * x - w * size, tall)..quadraticBezierTo(w * x, tall - h * size * 2 - bob, w * x + w * size, tall)..close(), Color.lerp(skin, _ink, 0.12)!);
      }
    }
    if (f == Fighter.poutine) {
      // They look out at the back.
      for (final (x, lean, high) in const [(-0.85, -0.25, 1.0), (-0.5, -0.1, 1.25), (-0.15, 0.05, 1.1), (0.2, -0.05, 1.3), (0.52, 0.12, 1.05), (0.84, 0.25, 0.95)]) {
        final root = turned(Offset(w * x, middle - h * 0.2)), tip = turned(Offset(w * (x + lean), middle - h * high));
        _line(Path()..moveTo(root.dx, root.dy)..lineTo(tip.dx, tip.dy), _ink, 13);
        _line(Path()..moveTo(root.dx, root.dy)..lineTo(tip.dx, tip.dy), const Color(0xffffcf4a), 7.5);
      }
    }
    if (f == Fighter.moka) {
      final from = turned(Offset(-w * 0.72, middle - h * 0.72)), to = turned(Offset(-w * 1.34, middle + h * 0.1));
      final grip = Path()..moveTo(from.dx, from.dy)..quadraticBezierTo(to.dx - 4, from.dy - 4, to.dx, to.dy);
      _line(grip, _ink, 15);
      _line(grip, const Color(0xff3c3844), 9);
    }
    if (f == Fighter.toro) {
      final from = turned(Offset(-w * 0.95, middle)), wag = sin(time * 0.2) * 9;
      final tail = Path()..moveTo(from.dx, from.dy)..quadraticBezierTo(-w * 1.7, middle - h * 0.2, -w * 1.62 - blow, middle + h * 0.5 + wag);
      _line(tail, _ink, 10);
      _line(tail, skin, 5);
      _round(Offset(-w * 1.62 - blow, middle + h * 0.56 + wag), 7, const Color(0xff3b2a26));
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
      case Fighter.shizi:
        for (final x in const [-0.72, 0.66]) {
          _shape(Path()..addOval(Rect.fromCenter(center: Offset(w * x, top + 4 + sin(time * 0.17) * 2), width: 25, height: 19)), color);
        }
      case Fighter.bagh:
        for (final x in const [-0.68, 0.62]) {
          _round(Offset(w * x, top + 6), 11, skin);
          _round(Offset(w * x, top + 6), 5, const Color(0xfffff0dc), edge: 1.5);
        }
      case Fighter.pinata:
        for (final (x, a) in const [(-0.36, -0.45), (0.12, -0.1)]) {
          canvas
            ..save()
            ..translate(w * x, top + 6)
            ..rotate(a);
          _shape(Path()..addOval(const Rect.fromLTRB(-7, -32, 7, 6)), const Color(0xffffcf33));
          canvas.restore();
        }
      case Fighter.toro:
        for (final side in const [-1.0, 1.0]) {
          _shape(Path()..addOval(Rect.fromCenter(center: Offset(side * w * 1.02, top + h * 0.42), width: 25, height: 13)), Color.lerp(skin, _ink, 0.15)!, edge: 3);
          _shape(Path()..moveTo(side * w * 0.5, top + h * 0.24)..quadraticBezierTo(side * w * 1.35, top + h * 0.12, side * w * 1.2, top - h * 0.42)..quadraticBezierTo(side * w * 0.95, top - h * 0.08, side * w * 0.3, top + 2)..close(), const Color(0xfff2e3c0));
        }
      case Fighter.graoully:
        for (final (x, tip) in const [(-0.5, -1.0), (0.32, 0.3)]) {
          _shape(Path()..moveTo(w * x - 7, top + 9)..quadraticBezierTo(w * x - 8, top - 14, w * tip, top - 25)..quadraticBezierTo(w * x + 8, top - 10, w * x + 9, top + 7)..close(), const Color(0xfff2e3c0));
        }
        // And down the back.
        for (var i = 0; i < 4; i++) {
          final y = middle - h * (0.62 - i * 0.34), x = -w * (0.72 + i * 0.07);
          _shape(Path()..addPolygon([Offset(x + 4, y - 9), Offset(x - 11, y - 3), Offset(x + 2, y + 9)], true), color, edge: 3);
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
      case Fighter.pretzel:
        // How it is tied, and salt.
        for (final side in const [-1, 1]) {
          canvas.drawPath(Path()..moveTo(side * w * 0.12, top + h * 0.6)..quadraticBezierTo(side * w * 0.1, middle + h * 0.12, side * -w * 0.62, middle + h * 0.62), pen..color = dark..strokeWidth = 3);
        }
        for (final (x, y, a) in const [(-0.95, -0.62, 0.4), (-0.5, -0.86, 1.2), (0.42, -0.84, 0.2), (0.92, -0.66, 1.9), (1.04, -0.06, 0.7), (-1.04, 0.0, 2.3), (-0.62, 0.46, 0.9), (0.64, 0.42, 0.1), (-0.34, 0.84, 1.6), (0.3, 0.87, 0.5), (0.0, 0.06, 1.0)]) {
          canvas
            ..save()
            ..translate(w * x, middle + h * y)
            ..rotate(a)
            ..drawRect(const Rect.fromLTRB(-3, -2.2, 3, 2.2), Paint()..color = Colors.white)
            ..restore();
        }
      case Fighter.faience:
        // Blue flowers all around, and every one of them a little different.
        const blue = Color(0xff2f5fb3);
        for (final k in const [0.96, 0.66]) {
          canvas.drawOval(Rect.fromCenter(center: Offset(0, middle), width: w * 2 * k, height: h * 2 * k), pen..color = blue..strokeWidth = k > 0.9 ? 4 : 2.4);
        }
        for (var i = 0; i < 9; i++) {
          final a = i * pi * 2 / 9 - pi / 2, at = Offset(cos(a) * w * 0.8, middle + sin(a) * h * 0.8);
          if (i.isEven) {
            for (var p = 0; p < 5; p++) {
              canvas.drawCircle(at + Offset.fromDirection(p * pi * 2 / 5 + a, 3.4), 2.3, Paint()..color = i % 4 == 0 ? const Color(0xffc8423b) : blue);
            }
            canvas.drawCircle(at, 1.9, Paint()..color = _gold);
          } else {
            canvas
              ..drawOval(Rect.fromCenter(center: at + const Offset(-3, 1), width: 7, height: 4), Paint()..color = const Color(0xff4d8f5a))
              ..drawOval(Rect.fromCenter(center: at + const Offset(3, -1), width: 7, height: 4), Paint()..color = const Color(0xff4d8f5a));
          }
        }
        // It keeps count of what it went through.
        const cracks = [
          [(-1.0, -0.5), (-0.62, -0.42), (-0.5, -0.12), (-0.2, 0.02)],
          [(0.9, 0.6), (0.6, 0.38), (0.62, 0.12), (0.34, -0.02)],
          [(0.2, -1.0), (0.1, -0.7), (0.32, -0.5), (0.2, -0.26)],
          [(-0.5, 0.95), (-0.3, 0.62), (-0.42, 0.4), (-0.12, 0.2)],
        ];
        for (final crack in cracks.take(bites)) {
          final path = Path()..moveTo(w * crack[0].$1, middle + h * crack[0].$2);
          for (final (x, y) in crack.skip(1)) {
            path.lineTo(w * x, middle + h * y);
          }
          _line(path, _ink, 2.8);
        }
      case Fighter.tripel:
        // Gold, with small bubbles that never stop.
        canvas.drawRect(Rect.fromLTRB(-w * 1.2, top + h * 0.12, w * 1.2, middle + h * 0.66), Paint()..color = const Color(0xffefa52c));
        canvas.drawRect(Rect.fromLTRB(-w * 1.2, middle + h * 0.3, w * 1.2, middle + h * 0.66), Paint()..color = const Color(0x33a04a00));
        for (var i = 0; i < 7; i++) {
          final up = (time * 0.012 + i * 0.37) % 1;
          canvas.drawCircle(Offset((i * 0.29 - 0.85) * w, middle + h * (0.6 - up * 1.3)), 2.4, Paint()..color = const Color(0xccfff1c2));
        }
        canvas.drawLine(Offset(-w * 0.8, top + h * 0.3), Offset(-w * 0.62, middle + h * 0.24), pen..color = Colors.white70..strokeWidth = 5);
      case Fighter.klomp:
        // Rings of a tree, and dark inside.
        canvas.drawOval(Rect.fromLTRB(-w * 1.0, top - h * 0.12, w * 0.1, top + h * 0.32), Paint()..color = const Color(0xff7a4a24));
        for (var i = 0; i < 3; i++) {
          canvas.drawArc(Rect.fromCenter(center: Offset(-w * 0.4, low - 2), width: w * (1.0 + i * 0.5), height: h * (0.4 + i * 0.3)), pi * 1.1, pi * 0.6, false, pen..color = const Color(0x55a0641c)..strokeWidth = 3);
        }
      case Fighter.fiets:
        // Wicker.
        for (var i = 0; i < 6; i++) {
          final y = top + 6 + i * h * 0.28;
          for (var j = 0; j < 9; j++) {
            canvas.drawLine(Offset(-w + j * w * 0.25 + (i.isEven ? 0 : w * 0.12), y), Offset(-w + j * w * 0.25 + w * 0.13 + (i.isEven ? 0 : w * 0.12), y), pen..color = const Color(0x997a5228)..strokeWidth = 4);
          }
        }
      case Fighter.bath:
        canvas.drawRect(Rect.fromLTRB(w * 0.62, top, w * 1.4, low), Paint()..color = const Color(0x221c3a5a));
        canvas.drawLine(Offset(-w * 0.8, middle - h * 0.1), Offset(-w * 0.62, middle + h * 0.5), pen..color = Colors.white..strokeWidth = 6);
      case Fighter.pie:
        // The tin, and slits that steam comes out of.
        canvas.drawRect(Rect.fromLTRB(-w * 1.4, middle + h * 0.2, w * 1.4, low + 4), Paint()..color = const Color(0xffb9c3cf));
        for (var i = -4; i < 5; i++) {
          canvas.drawLine(Offset(i * w * 0.27, middle + h * 0.24), Offset(i * w * 0.2, low), pen..color = const Color(0xff8d99a8)..strokeWidth = 3);
        }
        for (final x in const [-0.34, 0.0, 0.34]) {
          canvas.drawLine(Offset(w * x - 3, top + h * 0.12), Offset(w * x + 3, top + h * 0.3), pen..color = const Color(0xff8a4f1c)..strokeWidth = 4);
        }
      case Fighter.nessie:
        canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.3, low), width: w * 1.2, height: h * 0.9), Paint()..color = const Color(0xffbfe3c8));
        for (final (x, y, r) in const [(-0.7, 0.62, 5.0), (-0.42, 0.42, 3.6), (-0.08, -0.1, 4.0), (0.02, 0.2, 3.0), (-0.1, -0.55, 3.4)]) {
          canvas.drawCircle(Offset(w * x, middle + h * y), r, Paint()..color = dark.withValues(alpha: 0.45));
        }
      case Fighter.medusa:
        canvas.drawCircle(Offset(-w * 0.36, middle - h * 0.24), 6, Paint()..color = const Color(0x7755a05a));
      case Fighter.yaga:
        // Logs, and a door that is never locked.
        for (var i = 0; i < 7; i++) {
          canvas.drawLine(Offset(-w, top + h * (0.52 + i * 0.24)), Offset(w, top + h * (0.52 + i * 0.24)), pen..color = const Color(0xff7a4c26)..strokeWidth = 3);
        }
      case Fighter.daruma:
        // The pale face, and gold down its sides.
        _shape(Path()..addOval(Rect.fromCenter(center: Offset(w * 0.14, middle - h * 0.16), width: w * 1.62, height: h * 1.02)), const Color(0xfffdf1dc), edge: 3);
        for (final side in const [-1.0, 1.0]) {
          for (var i = 0; i < 2; i++) {
            canvas.drawArc(Rect.fromCenter(center: Offset(side * w * (0.62 - i * 0.2), low - h * 0.1), width: w * 0.7, height: h * (0.9 - i * 0.3)), side > 0 ? -1.2 : pi - 0.4, 1.6, false, pen..color = _gold..strokeWidth = 3.4);
          }
        }
      case Fighter.pinata:
        // Paper, cut into fringes.
        for (final (i, tint) in const [Color(0xffff6fae), Color(0xffffcf33), Color(0xff35b8ae), Color(0xff8b5cf6), Color(0xffff8a2a), Color(0xff57c462)].indexed) {
          final y = top + h * (0.02 + i * 0.36);
          final row = Path()..moveTo(-w * 1.4, y - 8)..lineTo(w * 1.6, y - 8)..lineTo(w * 1.6, y + h * 0.3);
          for (var j = 0; j < 15; j++) {
            row
              ..lineTo(w * 1.6 - (j + 0.5) * w * 0.21, y + h * 0.42)
              ..lineTo(w * 1.6 - (j + 1) * w * 0.21, y + h * 0.3);
          }
          canvas
            ..save()
            ..drawPath(row..close(), Paint()..color = tint)
            ..restore();
        }
      case Fighter.shizi:
        // Fringes, as on a lampshade.
        for (final (i, tint) in const [_gold, Color(0xfffffdf5), _gold].indexed) {
          final y = middle + h * (0.5 + i * 0.2);
          for (var j = -4; j < 5; j++) {
            canvas.drawCircle(Offset(w * j * 0.3, y), w * 0.2, Paint()..color = tint);
          }
        }
        canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.3, middle - h * 0.24), width: w * 1.5, height: h * 0.64), Paint()..color = const Color(0xfffffdf5));
      case Fighter.dokkaebi:
        canvas.drawCircle(Offset(w * 0.6, middle - h * 0.14), 6, Paint()..color = const Color(0x88f08fa0));
      case Fighter.bagh:
        canvas
          ..drawOval(Rect.fromCenter(center: Offset(w * 0.34, middle - h * 0.2), width: w * 0.96, height: h * 0.5), Paint()..color = const Color(0xfffff0dc))
          ..drawOval(Rect.fromCenter(center: Offset(w * 0.2, middle - h * 0.52), width: w * 0.8, height: h * 0.34), Paint()..color = const Color(0xfffff0dc));
        for (final (x, y, long) in const [(-1.0, -0.5, 0.36), (-1.06, -0.24, 0.34), (-0.98, 0.0, 0.28), (1.1, -0.6, -0.24), (1.12, -0.36, -0.2)]) {
          canvas.drawLine(Offset(w * x, middle + h * y), Offset(w * (x + long), middle + h * (y + 0.04)), pen..color = const Color(0xff2b2b38)..strokeWidth = 5);
        }
        for (final x in const [-0.12, 0.1, 0.32]) {
          canvas.drawLine(Offset(w * x, top), Offset(w * (x * 0.6 + 0.04), top + h * 0.2), pen..color = const Color(0xff2b2b38)..strokeWidth = 4.5);
        }
      case Fighter.tuktuk:
        // Open at the side, as always.
        final window = Path()..addPolygon([Offset(-w * 0.94, top + h * 0.26), Offset(-w * 0.34, top + h * 0.26), Offset(-w * 0.34, middle + h * 0.1), Offset(-w * 0.94, middle + h * 0.1)], true);
        _shape(window, const Color(0xff33405a), edge: 3);
        _line(Path()..moveTo(-w * 0.9, middle - h * 0.04)..lineTo(-w * 0.4, middle - h * 0.04), const Color(0xffc9564a), 7);
        _shape(Path()..addPolygon([Offset(-w * 0.2, top + h * 0.26), Offset(w * 0.58, top + h * 0.26), Offset(w * 0.94, middle + h * 0.1), Offset(-w * 0.2, middle + h * 0.1)], true), const Color(0xffbfe6f7), edge: 3);
      case Fighter.pho:
        // Blue flowers, painted on.
        for (final x in const [-0.72, 0.0, 0.72]) {
          final at = Offset(w * x, middle + h * 0.52);
          for (var i = 0; i < 5; i++) {
            canvas.drawCircle(at + Offset.fromDirection(i * pi * 0.4, 5), 3.2, Paint()..color = const Color(0xff3f6fc0));
          }
          canvas.drawCircle(at, 2.4, Paint()..color = _gold);
        }
        canvas.drawLine(Offset(-w * 1.2, middle - h * 0.2), Offset(w * 1.2, middle - h * 0.2), pen..color = const Color(0xff3f6fc0)..strokeWidth = 3.4);
      case Fighter.durian:
        for (final (x, y) in const [(-0.7, -0.4), (-0.3, -0.62), (-0.76, 0.2), (0.76, 0.3), (-0.36, 0.7), (0.4, 0.74), (0.62, -0.62), (0.04, 0.84)]) {
          final at = Offset(w * x, middle + h * y);
          canvas.drawPath(Path()..addPolygon([at + const Offset(-6, 4), at + const Offset(0, -7), at + const Offset(6, 4)], false), pen..color = dark..strokeWidth = 3.2);
        }
      case Fighter.kiwi:
        // Feathers that look like fur.
        for (final (x, y) in const [(-0.86, 0.3), (-0.56, 0.12), (-0.62, 0.66), (0.3, -0.36), (-0.3, -0.3), (0.62, 0.0), (0.84, 0.5)]) {
          canvas.drawLine(Offset(w * x, middle + h * y), Offset(w * x - 3, middle + h * y + 9), pen..color = dark..strokeWidth = 3);
        }
      case Fighter.poutine:
        for (var i = -3; i < 4; i++) {
          canvas.drawLine(Offset(i * w * 0.36, middle - h * 0.3), Offset(i * w * 0.26, low), pen..color = const Color(0xffe6dcc4)..strokeWidth = 4);
        }
      case Fighter.melusine || Fighter.freya:
        for (final x in const [-0.38, 0.86]) {
          canvas.drawCircle(Offset(w * x, middle - h * 0.24), 6, Paint()..color = const Color(0x77ff7a7a));
        }
      case Fighter.moka:
        // Eight sides, and each shines differently.
        for (final (x, tint) in const [(-0.86, Color(0xff9aa5b4)), (-0.3, Color(0xffe6ebf1)), (0.42, Color(0xffaab4c2))]) {
          canvas.drawPath(Path()..addPolygon([Offset(w * x, top), Offset(w * (x + 0.36), top), Offset(w * (x + 0.36) * 0.7, middle + h * 0.16), Offset(w * (x + 0.36), low), Offset(w * x, low), Offset(w * x * 0.7, middle + h * 0.16)], true), Paint()..color = tint.withValues(alpha: 0.6));
        }
      case Fighter.toro:
        canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.05, low - 2), width: w * 1.3, height: h * 0.8), Paint()..color = light.withValues(alpha: 0.5));
      case Fighter.nata:
        // Burnt a little, that is how it has to be.
        canvas.drawPath(Path()..moveTo(-w * 1.3, middle - h * 0.3)..quadraticBezierTo(0, middle - h * 0.02, w * 1.3, middle - h * 0.3)..lineTo(w * 1.3, top - 9)..lineTo(-w * 1.3, top - 9)..close(), Paint()..color = const Color(0xffffcf4a));
        for (final (x, y, r) in const [(-0.6, -0.56, 7.0), (0.15, -0.74, 8.0), (0.7, -0.52, 6.0), (-0.2, -0.46, 4.0)]) {
          canvas.drawOval(Rect.fromCenter(center: Offset(w * x, middle + h * y), width: r * 2.4, height: r * 1.3), Paint()..color = const Color(0xff7a3f1c));
        }
        for (var i = -4; i < 5; i++) {
          canvas.drawLine(Offset(i * w * 0.29, middle - h * 0.14), Offset(i * w * 0.21, low), pen..color = const Color(0xffb8752e)..strokeWidth = 2.6);
        }
      case Fighter.zwerg:
        canvas.drawCircle(Offset(w * 0.75, middle - h * 0.1), 6, Paint()..color = const Color(0x66e0604a));
      case Fighter.cigo:
        // The wing, black at its end.
        canvas
          ..drawOval(Rect.fromCenter(center: Offset(-w * 0.85, middle + h * 0.62), width: w * 0.95, height: h * 0.5), Paint()..color = const Color(0xff33303c))
          ..drawArc(Rect.fromCenter(center: Offset(-w * 0.12, middle + h * 0.42), width: w * 1.3, height: h * 0.62), 0.1, pi * 0.8, false, pen..color = const Color(0xffcfc8b8)..strokeWidth = 3);
      case Fighter.graoully:
        // Plates on its belly.
        final belly = Path()..addOval(Rect.fromCenter(center: Offset(w * 0.2, middle + h * 0.6), width: w * 1.2, height: h * 1.25));
        canvas
          ..drawPath(belly, Paint()..color = const Color(0xfff2e3a8))
          ..save()
          ..clipPath(belly);
        for (var i = 0; i < 4; i++) {
          canvas.drawLine(Offset(-w, middle + h * (0.18 + i * 0.22)), Offset(w, middle + h * (0.18 + i * 0.22)), pen..color = const Color(0xffcdb972)..strokeWidth = 3);
        }
        canvas.restore();
        for (final (x, y) in const [(-0.6, -0.3), (-0.7, 0.2), (-0.62, 0.62), (0.05, -0.82)]) {
          canvas.drawCircle(Offset(w * x, middle + h * y), 3.4, Paint()..color = dark.withValues(alpha: 0.5));
        }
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
      case Fighter.tripel:
        // The coat of arms of the abbey.
        _shape(Path()..moveTo(-w * 0.32, middle + h * 0.2)..lineTo(w * 0.42, middle + h * 0.2)..quadraticBezierTo(w * 0.42, middle + h * 0.52, w * 0.05, middle + h * 0.62)..quadraticBezierTo(-w * 0.32, middle + h * 0.52, -w * 0.32, middle + h * 0.2)..close(), color, edge: 2.6);
      case Fighter.klomp:
        // Painted, as it should be.
        final stripe = Path()..moveTo(w * 0.62, middle - h - 4)..quadraticBezierTo(w * 0.5, middle, w * 0.86, low + 4)..lineTo(w * 1.2, low + 4)..quadraticBezierTo(w * 0.86, middle, w * 0.98, middle - h - 4)..close();
        _shape(stripe, color, edge: 2.6);
      case Fighter.fiets:
        // A checked cloth over the edge.
        band(-1.1, -0.72, color);
      case Fighter.bath:
        band(-0.72, -0.44, color);
      case Fighter.pie:
        band(0.56, 0.82, color);
      case Fighter.melusine:
        // A dress as a queen of the river wears it, and a pearl.
        band(0.24, 1.3, color);
        canvas.drawPath(Path()..moveTo(-w, low)..quadraticBezierTo(-w * 0.3, middle + h * 0.5, w * 0.6, low + 4)..close(), Paint()..color = bright);
        _round(Offset(w * 0.06, middle + h * 0.32), 4.5, _white, edge: 2.2);
      case Fighter.freya:
        // Mail and a skirt, and the necklace all dwarfs talk about.
        band(0.3, 0.72, const Color(0xffb9c3cf));
        for (var i = 0; i < 8; i++) {
          canvas.drawArc(Rect.fromCircle(center: Offset(-w * 0.9 + i * 8, middle + h * (i.isEven ? 0.44 : 0.54)), radius: 4.5), 0, pi, false, Paint()..color = const Color(0xff76818f)..style = PaintingStyle.stroke..strokeWidth = 2);
        }
        band(0.72, 1.3, color);
        band(0.66, 0.78, const Color(0xff6b4423));
        for (var i = -2; i < 3; i++) {
          _round(Offset(w * 0.04 + i * w * 0.23, middle + h * (0.36 - i.abs() * 0.045)), i == 0 ? 5.5 : 3.6, _gold, edge: 2);
        }
      case Fighter.nessie:
        // A tartan scarf, against the damp.
        final scarf = Path()..moveTo(-w * 0.6, middle - h * 0.2)..lineTo(w * 0.7, middle - h * 0.16)..lineTo(w * 0.8, middle + h * 0.06)..lineTo(-w * 0.6, middle + h * 0.02)..close();
        _shape(scarf, color, edge: 2.8);
        for (var i = 0; i < 5; i++) {
          canvas.drawLine(Offset(-w * 0.4 + i * 9, middle - h * 0.2), Offset(-w * 0.4 + i * 9, middle + h * 0.04), Paint()..color = Colors.white54..strokeWidth = 2);
        }
        canvas.drawLine(Offset(-w * 0.6, middle - h * 0.08), Offset(w * 0.8, middle - h * 0.05), Paint()..color = const Color(0x66000000)..strokeWidth = 2.4);
      case Fighter.medusa:
        // White, as in the museum.
        band(0.24, 1.3, _white);
        for (final x in const [-0.4, -0.1, 0.24]) {
          canvas.drawLine(Offset(w * x, middle + h * 0.6), Offset(w * x * 1.3, low), Paint()..color = const Color(0xffd8d0bd)..strokeWidth = 2.6);
        }
        band(0.46, 0.62, color);
        _round(Offset(w * 0.05, middle + h * 0.54), 4.5, _gold, edge: 2.2);
      case Fighter.yaga:
        band(0.6, 0.78, color);
      case Fighter.daruma:
        band(0.62, 0.8, color);
      case Fighter.pinata:
        _shape(Path()..addPolygon([Offset(-w * 0.86, middle + h * 0.2), Offset(w * 0.3, middle + h * 0.1), Offset(w * 0.4, middle + h * 0.56), Offset(-w * 0.86, middle + h * 0.66)], true), color, edge: 3);
      case Fighter.dokkaebi:
        // A skirt of straw, and a waistcoat.
        band(0.2, 0.6, color);
        canvas.drawLine(Offset(w * 0.12, middle + h * 0.2), Offset(w * 0.12, middle + h * 0.6), ink);
        band(0.6, 1.3, const Color(0xffe3c26a));
        for (var i = -5; i < 6; i++) {
          canvas.drawLine(Offset(i * 6.5, middle + h * 0.66), Offset(i * 7.4, low), Paint()..color = const Color(0xffb08a35)..strokeWidth = 2.4);
        }
      case Fighter.bagh:
        // A jumper for the long game.
        band(0.2, 1.3, const Color(0xfffbf6e9));
        _line(Path()..moveTo(-w * 0.3, middle + h * 0.18)..lineTo(w * 0.1, middle + h * 0.5)..lineTo(w * 0.5, middle + h * 0.18), color, 5);
        band(0.86, 1.3, shade);
      case Fighter.tuktuk:
        band(0.3, 0.52, color);
        // One lamp, that looks at you.
        _round(Offset(w * 1.1, middle + h * 0.68), 6.5, const Color(0xfffff2a8), edge: 3);
      case Fighter.pho:
        band(0.76, 0.92, color);
      case Fighter.durian:
        band(0.5, 0.7, color);
      case Fighter.kiwi:
        // All in black, with a white collar and a leaf.
        band(0.12, 0.8, const Color(0xff2b2b38));
        band(0.06, 0.16, _white);
        final stem = Offset(w * 0.1, middle + h * 0.66);
        _line(Path()..moveTo(stem.dx - 7, stem.dy)..quadraticBezierTo(stem.dx, stem.dy - 5, stem.dx + 9, stem.dy - 15), _white, 2.2);
        for (var i = 0; i < 4; i++) {
          final at = stem + Offset(-4 + i * 3.4, -2.0 - i * 3.4);
          _line(Path()..moveTo(at.dx - 5, at.dy - 4)..lineTo(at.dx, at.dy)..lineTo(at.dx + 6, at.dy + 1), _white, 2.2);
        }
      case Fighter.poutine:
        band(0.44, 0.76, color);
        // A maple leaf, or something like it.
        final leaf = Offset(w * 0.02, middle + h * 0.6);
        _shape(Path()..addPolygon([for (var i = 0; i < 10; i++) leaf + Offset.fromDirection(i * pi / 5 - pi / 2, i.isEven ? 7.5 : 3.6)], true), _white, edge: 1.6);
      case Fighter.moka:
        band(0.06, 0.26, color);
      case Fighter.toro:
        // A scarf, red or not: he can't tell.
        _shape(Path()..moveTo(-w * 1.2, middle + h * 0.36)..quadraticBezierTo(0, middle + h * 0.72, w * 1.2, middle + h * 0.36)..lineTo(w * 1.2, middle + h * 0.54)..quadraticBezierTo(0, middle + h * 0.92, -w * 1.2, middle + h * 0.54)..close(), color, edge: 3);
        _shape(Path()..addPolygon([Offset(-w * 0.62, middle + h * 0.62), Offset(-w * 0.3, middle + h * 0.7), Offset(-w * 0.5, low + 4), Offset(-w * 0.8, low - 4)], true), color, edge: 3);
      case Fighter.nata:
        band(0.46, 0.74, color);
      case Fighter.zwerg:
        // A coat with a belt.
        band(0.1, 1.3, color);
        band(0.62, 0.82, const Color(0xff4a2f1f));
        _shape(Path()..addRect(Rect.fromCenter(center: Offset(w * 0.1, middle + h * 0.72), width: 13, height: 11)), _gold, edge: 2.5);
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
      Fighter.gruyere || Fighter.baton || Fighter.shiraz || Fighter.pretzel || Fighter.faience || Fighter.tripel || Fighter.pie || Fighter.moka || Fighter.toro || Fighter.nata => const Color(0xff2b2b38),
      Fighter.freya => const Color(0xff7a5233),
      Fighter.melusine || Fighter.nessie => skin,
      Fighter.medusa => const Color(0xffb98a4a),
      Fighter.yaga => const Color(0xfff0a830),
      Fighter.daruma || Fighter.pinata || Fighter.poutine => const Color(0xff2b2b38),
      Fighter.kiwi => const Color(0xffd9ad78),
      Fighter.shizi => _gold,
      Fighter.dokkaebi || Fighter.bagh => Color.lerp(skin, _ink, 0.18)!,
      Fighter.tuktuk || Fighter.pho => const Color(0xff2b2b38),
      Fighter.durian => const Color(0xff6b4423),
      Fighter.klomp => const Color(0xffe9b44c),
      Fighter.bath => _gold,
      Fighter.fiets => _ink,
      Fighter.cigo => _beak,
      Fighter.graoully => Color.lerp(skin, _ink, 0.3)!,
      Fighter.digger || Fighter.zwerg => const Color(0xff7a5233),
      Fighter.spike || Fighter.hoop => const Color(0xff5a3420),
      Fighter.brick => const Color(0xffc98b3a),
      Fighter.plank => const Color(0xff6b4423),
      Fighter.whirl || Fighter.twinkle || Fighter.blob || null => color,
    };
    if (f == Fighter.tuktuk) {
      // Wheels, of course.
      _round(at + const Offset(0, -6), 11, fill, edge: 3);
      canvas.drawCircle(at + const Offset(0, -6), 5, Paint()..color = const Color(0xffcfd8e0));
      final spoke = Offset.fromDirection(at.dx * 0.1 + time * (pose.front.dx.abs() > 0.3 || pose.lean.abs() > 0.05 ? 0.4 : 0.02), 5);
      canvas.drawLine(at + const Offset(0, -6) - spoke, at + const Offset(0, -6) + spoke, Paint()..color = _ink..strokeWidth = 2);
      return;
    }
    final big = f == Fighter.brick || f == null, long = f == Fighter.roo ? 17.0 : big ? 15.0 : 12.0, high = big ? 10.0 : 8.0;
    final shoe = Path()
      ..moveTo(at.dx - long * 0.6, at.dy + 5)
      ..lineTo(at.dx - long * 0.6, at.dy - high * 0.7)
      ..lineTo(at.dx + long * 0.25, at.dy - high * 0.7)
      ..quadraticBezierTo(at.dx + long * 1.3, at.dy - 2, at.dx + long * 1.25, at.dy + 5)
      ..close();
    _shape(shoe, dark ? Color.lerp(fill, _ink, 0.25)! : fill, edge: 3);
    if (f == Fighter.bath) {
      for (final x in const [0.3, 0.75]) {
        canvas.drawLine(at + Offset(long * x, -1), at + Offset(long * x + 1, 4), Paint()..color = _ink..strokeWidth = 2);
      }
    }
    if (f == Fighter.yaga) {
      for (final toe in const [Offset(17, -1), Offset(13, 6), Offset(-11, 5)]) {
        _line(Path()..moveTo(at.dx, at.dy - 2)..lineTo(at.dx + toe.dx, at.dy + toe.dy), _ink, 9);
        _line(Path()..moveTo(at.dx, at.dy - 2)..lineTo(at.dx + toe.dx, at.dy + toe.dy), const Color(0xfff0a830), 4.5);
      }
    }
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
      case Fighter.cigo:
        // Feathers for fingers.
        for (final finger in const [Offset(-5, 7), Offset(3, 9), Offset(10, 5)]) {
          _line(Path()..moveTo(at.dx, at.dy)..lineTo(at.dx + finger.dx, at.dy + finger.dy), _ink, 9);
          _line(Path()..moveTo(at.dx, at.dy)..lineTo(at.dx + finger.dx, at.dy + finger.dy), const Color(0xff4a4656), 4);
        }
        _round(at, 7.5, skin, edge: 3);
      case Fighter.graoully:
        for (final claw in const [Offset(9, -8), Offset(14, 0), Offset(9, 8)]) {
          _line(Path()..moveTo(at.dx, at.dy)..lineTo(at.dx + claw.dx, at.dy + claw.dy), _ink, 7);
          _line(Path()..moveTo(at.dx, at.dy)..lineTo(at.dx + claw.dx, at.dy + claw.dy), const Color(0xfff2e3c0), 3);
        }
        _round(at, 10, skin);
      case Fighter.blob:
        _round(at, 9.5, skin);
        canvas.drawCircle(at + const Offset(-3, -3), 2.6, Paint()..color = light);
      default:
        _round(at, 9, _white);
    }
  }

  /// What is in the hand that leads, which is at zero.
  void _tulip(Offset from, Offset to, Color fill) {
    _line(Path()..moveTo(from.dx, from.dy)..lineTo(to.dx, to.dy), _ink, 7);
    _line(Path()..moveTo(from.dx, from.dy)..lineTo(to.dx, to.dy), const Color(0xff4f9a4a), 3.5);
    _shape(Path()..moveTo(to.dx - 9, to.dy - 14)..lineTo(to.dx - 4, to.dy - 8)..lineTo(to.dx, to.dy - 17)..lineTo(to.dx + 4, to.dy - 8)..lineTo(to.dx + 9, to.dy - 14)..quadraticBezierTo(to.dx + 11, to.dy + 5, to.dx, to.dy + 5)..quadraticBezierTo(to.dx - 11, to.dy + 5, to.dx - 9, to.dy - 14)..close(), fill, edge: 3);
  }

  void _holds() {
    final steel = Paint()..color = const Color(0xffdfe7ef)..strokeWidth = 4..strokeCap = StrokeCap.round;
    switch (f) {
      case Fighter.roo:
        paintBoomerang(canvas, const Offset(9, -4), 24, -1.85, color);
      case Fighter.tripel:
        // Who has the opener is never alone.
        _line(Path()..moveTo(0, 12)..lineTo(0, -14), _ink, 9);
        _line(Path()..moveTo(0, 12)..lineTo(0, -14), const Color(0xffcfd8e0), 5);
        canvas
          ..drawCircle(const Offset(0, -20), 8, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 8)
          ..drawCircle(const Offset(0, -20), 8, Paint()..color = const Color(0xffcfd8e0)..style = PaintingStyle.stroke..strokeWidth = 4);
      case Fighter.klomp:
        _tulip(const Offset(0, 14), const Offset(3, -26), color);
      case Fighter.fiets:
        // A pump, for flat tyres and flat jokes.
        _line(Path()..moveTo(0, 8)..lineTo(0, -34), _ink, 6);
        _shape(Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(-5, -26, 5, 4), const Radius.circular(3))), color, edge: 2.6);
        _line(Path()..moveTo(-8, -36)..lineTo(8, -36), _ink, 6);
      case Fighter.bath:
        // For the one place nobody can reach.
        _line(Path()..moveTo(0, 14)..lineTo(0, -42), _ink, 9);
        _line(Path()..moveTo(0, 14)..lineTo(0, -42), const Color(0xffb9773a), 5);
        for (var i = 0; i < 5; i++) {
          canvas.drawLine(Offset(6, -40.0 - i * 5), Offset(16, -41.0 - i * 5.4), Paint()..color = _white..strokeWidth = 3.4);
        }
        _shape(Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(-6, -66, 7, -36), const Radius.circular(6))), const Color(0xffb9773a), edge: 3);
      case Fighter.pie:
        // A ladle, never empty.
        _line(Path()..moveTo(0, 14)..lineTo(0, -24), _ink, 8);
        _line(Path()..moveTo(0, 14)..lineTo(0, -24), const Color(0xffcfd8e0), 4);
        _shape(Path()..addArc(Rect.fromCenter(center: const Offset(2, -32), width: 30, height: 28), 0, pi)..close(), const Color(0xffcfd8e0), edge: 3);
        _shape(Path()..addOval(Rect.fromCenter(center: const Offset(2, -32), width: 30, height: 10)), const Color(0xff7fae3a), edge: 3);
      case Fighter.melusine:
        // A comb, of gold.
        _shape(Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(-12, -24, 12, -14), const Radius.circular(4))), _gold, edge: 2.8);
        for (var i = -2; i < 3; i++) {
          canvas.drawLine(Offset(i * 5.0, -14), Offset(i * 5.0, -4), Paint()..color = const Color(0xffb98a1c)..strokeWidth = 2.6);
        }
      case Fighter.freya:
        _line(Path()..moveTo(0, 26)..lineTo(0, -46), _ink, 8);
        _line(Path()..moveTo(0, 26)..lineTo(0, -46), const Color(0xffb07a43), 4);
        _shape(Path()..addPolygon(const [Offset(0, -72), Offset(9, -50), Offset(0, -42), Offset(-9, -50)], true), _gold, edge: 3);
      case Fighter.moka:
        // One small one, black.
        _shape(Path()..moveTo(-10, -24)..lineTo(12, -24)..lineTo(8, -8)..lineTo(-6, -8)..close(), _white, edge: 3);
        canvas
          ..drawArc(Rect.fromCenter(center: const Offset(13, -17), width: 11, height: 10), -pi / 2, pi, false, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3)
          ..drawLine(const Offset(-8, -23), const Offset(10, -23), Paint()..color = const Color(0xff4a2a1a)..strokeWidth = 4);
      case Fighter.nata:
        // The stick of cinnamon that nobody eats.
        _line(Path()..moveTo(0, 12)..lineTo(0, -30), _ink, 11);
        _line(Path()..moveTo(0, 12)..lineTo(0, -30), const Color(0xff9a5a2b), 6);
        canvas.drawLine(const Offset(1, 8), const Offset(1, -28), Paint()..color = const Color(0xff6b3a18)..strokeWidth = 1.8);
      case Fighter.yaga:
        // The broom, for the housework.
        _line(Path()..moveTo(0, 20)..lineTo(0, -30), _ink, 8);
        _line(Path()..moveTo(0, 20)..lineTo(0, -30), const Color(0xffb07a43), 4);
        _shape(Path()..addPolygon(const [Offset(-4, -28), Offset(4, -28), Offset(12, -54), Offset(-12, -54)], true), const Color(0xffe0b85a), edge: 3);
      case Fighter.pinata:
        // The stick. Better in its own hand than in another.
        _line(Path()..moveTo(0, 14)..lineTo(0, -36), _ink, 10);
        _line(Path()..moveTo(0, 14)..lineTo(0, -36), color, 5.5);
        for (var i = 0; i < 4; i++) {
          canvas.drawLine(Offset(-2.6, 6 - i * 11.0), Offset(2.6, 2 - i * 11.0), Paint()..color = Colors.white..strokeWidth = 3);
        }
      case Fighter.dokkaebi:
        // Strike with it and say what you want.
        _shape(Path()..moveTo(-4, 16)..lineTo(4, 16)..lineTo(11, -34)..quadraticBezierTo(0, -46, -11, -34)..close(), const Color(0xff9a6a3c), edge: 3);
        for (final (x, y) in const [(-10.0, -28.0), (9.0, -22.0), (-7.0, -12.0), (8.0, -34.0), (0.0, -40.0)]) {
          _round(Offset(x, y), 3.4, const Color(0xffcfd8e0), edge: 2);
        }
      case Fighter.bagh:
        _line(Path()..moveTo(0, 17)..lineTo(0, -10), _ink, 9);
        _line(Path()..moveTo(0, 17)..lineTo(0, -8), color, 4.5);
        _shape(Path()..moveTo(-3, -7)..lineTo(3, -7)..lineTo(8.5, -14)..lineTo(8.5, -46)..quadraticBezierTo(0, -51, -8.5, -46)..lineTo(-8.5, -14)..close(), const Color(0xffe8c88a), edge: 3);
      case Fighter.pho:
        for (final x in const [-4.0, 4.0]) {
          _line(Path()..moveTo(x * 0.5, 14)..lineTo(x * 1.3, -36), _ink, 6.5);
          _line(Path()..moveTo(x * 0.5, 14)..lineTo(x * 1.3, -36), const Color(0xffb5603c), 3);
        }
      case Fighter.kiwi:
        // The only ball that counts.
        canvas
          ..save()
          ..translate(3, -10)
          ..rotate(0.5);
        _shape(Path()..moveTo(-19, 0)..quadraticBezierTo(0, -21, 19, 0)..quadraticBezierTo(0, 21, -19, 0)..close(), _white, edge: 3);
        for (final x in const [-9.0, 9.0]) {
          canvas.drawLine(Offset(x, -7), Offset(x, 7), Paint()..color = color..strokeWidth = 4);
        }
        canvas
          ..drawLine(const Offset(-4, 0), const Offset(4, 0), Paint()..color = _ink..strokeWidth = 2)
          ..restore();
      case Fighter.poutine:
        _line(Path()..moveTo(0, 16)..lineTo(0, -20), _ink, 7.5);
        for (final x in const [-6.0, 0.0, 6.0]) {
          _line(Path()..moveTo(0, -18)..quadraticBezierTo(x, -20, x, -38), _ink, 6);
        }
        _line(Path()..moveTo(0, 16)..lineTo(0, -20), const Color(0xffcfd8e0), 3.4);
        for (final x in const [-6.0, 0.0, 6.0]) {
          _line(Path()..moveTo(0, -18)..quadraticBezierTo(x, -20, x, -38), const Color(0xffcfd8e0), 2.6);
        }
      case Fighter.zwerg:
        // Whatever bites.
        canvas
          ..save()
          ..rotate(0.5);
        _line(Path()..moveTo(0, 14)..quadraticBezierTo(-1, -20, 7, -52), _ink, 6.5);
        _line(Path()..moveTo(0, 14)..quadraticBezierTo(-1, -20, 7, -52), const Color(0xffb07a43), 3);
        canvas.restore();
        if (pose.cast) break;
        const tip = rodTip;
        final fish = tip + Offset(sin(time * 0.1) * 3, 26);
        canvas.drawLine(tip, fish, Paint()..color = _ink..strokeWidth = 1.8);
        _shape(Path()..moveTo(fish.dx, fish.dy)..quadraticBezierTo(fish.dx + 9, fish.dy + 9, fish.dx, fish.dy + 18)..lineTo(fish.dx + 6, fish.dy + 25)..lineTo(fish.dx - 6, fish.dy + 25)..lineTo(fish.dx, fish.dy + 18)..quadraticBezierTo(fish.dx - 9, fish.dy + 9, fish.dx, fish.dy), const Color(0xff7cc4e8), edge: 2.4);
        canvas.drawCircle(fish + const Offset(1.5, 6), 1.5, Paint()..color = _ink);
      case Fighter.cigo:
        paintBundle(canvas, const Offset(2, 17), 13, color);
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
      // One in each hole.
      Fighter.pretzel => (0.0, middle - h * 0.2, w * 0.64, w * 0.23),
      Fighter.faience => (w * 0.1, middle - h * 0.14, w * 0.27, w * 0.2),
      Fighter.zwerg => (w * 0.18, middle - h * 0.38, w * 0.34, w * 0.2),
      Fighter.tripel => (w * 0.18, middle - h * 0.28, w * 0.36, w * 0.23),
      Fighter.klomp => (w * 0.12, middle + h * 0.02, w * 0.3, w * 0.21),
      Fighter.fiets => (w * 0.16, middle - h * 0.3, w * 0.34, w * 0.21),
      Fighter.bath => (w * 0.2, middle - h * 0.02, w * 0.3, w * 0.19),
      Fighter.pie => (w * 0.18, middle - h * 0.2, w * 0.34, w * 0.19),
      Fighter.melusine || Fighter.freya || Fighter.medusa => (w * 0.22, middle - h * 0.44, w * 0.32, w * 0.22),
      Fighter.moka => (w * 0.1, middle - h * 0.48, w * 0.3, w * 0.2),
      Fighter.toro => (w * 0.22, middle - h * 0.42, w * 0.34, w * 0.17),
      Fighter.nata => (w * 0.12, middle + h * 0.02, w * 0.36, w * 0.23),
      Fighter.nessie => (w * 0.42, middle - h * 0.8, w * 0.24, w * 0.17),
      Fighter.yaga => (w * 0.1, middle - h * 0.14, w * 0.38, w * 0.22),
      Fighter.daruma => (w * 0.14, middle - h * 0.24, w * 0.4, w * 0.24),
      Fighter.pinata => (w * 0.22, middle - h * 0.64, w * 0.26, w * 0.17),
      Fighter.poutine => (w * 0.14, middle + h * 0.0, w * 0.34, w * 0.2),
      Fighter.kiwi => (w * 0.24, middle - h * 0.58, w * 0.26, w * 0.18),
      Fighter.shizi => (w * 0.3, middle - h * 0.34, w * 0.4, w * 0.27),
      Fighter.dokkaebi => (w * 0.18, middle - h * 0.36, w * 0.36, w * 0.24),
      Fighter.bagh => (w * 0.22, middle - h * 0.48, w * 0.34, w * 0.19),
      Fighter.tuktuk => (w * 0.26, middle - h * 0.24, w * 0.27, w * 0.17),
      Fighter.pho => (w * 0.14, middle + h * 0.08, w * 0.34, w * 0.2),
      Fighter.durian => (w * 0.16, middle - h * 0.14, w * 0.36, w * 0.22),
      Fighter.cigo => (w * 0.36, middle - h * 0.76, w * 0.22, w * 0.17),
      Fighter.graoully => (w * 0.16, middle - h * 0.6, w * 0.3, w * 0.21),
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
      if (f == Fighter.twinkle || f == Fighter.melusine || f == Fighter.freya || f == Fighter.medusa) {
        for (var i = 0; i < 3; i++) {
          final a = -pi / 2 + side * (0.35 + i * 0.42);
          canvas.drawLine(eye + Offset.fromDirection(a, s), eye + Offset.fromDirection(a, s + 6), ink);
        }
      }
      final brow = switch (f) { Fighter.brick || null => 6.5, Fighter.spike || Fighter.dot || Fighter.gruyere => 4.0, Fighter.daruma => 7.0, Fighter.kip || Fighter.melusine || Fighter.freya || Fighter.medusa || Fighter.nessie => 0.0, Fighter.twinkle || Fighter.blob => 0.0, _ => 3.5 };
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
      case Fighter.pretzel:
        // The third hole is the mouth, and says so.
        if (wild) canvas.drawOval(Rect.fromCenter(center: Offset(0, middle + h * 0.52), width: w * 0.7, height: h * 0.36), Paint()..color = const Color(0xff7a1f2b));
      case Fighter.zwerg:
        // Older than the garden.
        final beard = Path()
          ..moveTo(-w * 0.86, y + size * 0.9)
          ..quadraticBezierTo(x, y + size * 1.9, w * 1.02, y + size * 0.9)
          ..quadraticBezierTo(w * 1.0, middle + h * 0.42, x, middle + h * 0.74)
          ..quadraticBezierTo(-w * 0.84, middle + h * 0.42, -w * 0.86, y + size * 0.9);
        _shape(beard, _white, edge: 3);
        canvas.drawOval(Rect.fromCenter(center: Offset(x, y + size * 3.1), width: size * 1.7, height: wild ? size * 1.5 : size * 0.6), Paint()..color = wild ? const Color(0xff7a1f2b) : _ink);
        _round(Offset(x + 3, y + size * 1.4), size * 0.95, const Color(0xffef9a78), edge: 3);
      case Fighter.cigo:
        // Long, red, and never quiet.
        final open = wild ? 7.0 + sin(time * 1.4) * 4 : 0.0, root = Offset(w * 0.74, y + size * 1.1);
        if (open > 0) _shape(Path()..moveTo(root.dx, root.dy + 1)..lineTo(root.dx + w * 1.35, root.dy + 9 + open)..lineTo(root.dx - 3, root.dy + 10)..close(), Color.lerp(_beak, _ink, 0.2)!, edge: 3);
        _shape(Path()..moveTo(root.dx - 2, root.dy - 7)..lineTo(root.dx + w * 1.5, root.dy + 7 - open)..lineTo(root.dx - 4, root.dy + 7)..close(), _beak, edge: 3);
      case Fighter.graoully:
        final nose = Offset(w * 0.72, y + size * 1.9);
        if (wild) _shape(Path()..addOval(Rect.fromCenter(center: nose + Offset(-w * 0.04, size * 1.2), width: w * 0.95, height: size * 2.0)), const Color(0xff7a1f2b), edge: 3);
        _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: nose, width: w * 1.2, height: size * 2.1), Radius.circular(size))), skin, edge: 3);
        for (final dx in const [0.24, 0.42]) {
          canvas.drawCircle(nose + Offset(w * dx, -size * 0.35), 2.4, Paint()..color = _ink);
        }
        for (final dx in const [-0.3, 0.0, 0.3]) {
          final tooth = nose + Offset(w * dx, size * 0.95);
          _shape(Path()..addPolygon([tooth + const Offset(-4, 0), tooth + const Offset(4, 0), tooth + const Offset(0, 8)], true), Colors.white, edge: 2);
        }
      case Fighter.shizi:
        // A mouth for red envelopes, and the beard below.
        _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(w * 0.0, y + size * 1.5, w * 1.16, y + size * (wild ? 3.6 : 2.4)), const Radius.circular(8))), const Color(0xff7a1f2b), edge: 3);
        canvas.drawRect(Rect.fromLTRB(w * 0.12, y + size * 1.6, w * 1.04, y + size * 1.9), Paint()..color = Colors.white);
        _round(Offset(w * 0.62, y + size * 1.2), 6, color, edge: 3);
      case Fighter.dokkaebi:
        // Two teeth, the wrong way round.
        final grin = Rect.fromCenter(center: Offset(x + size * 0.2, y + size * 1.7), width: size * 3.4, height: size * (wild ? 2.4 : 1.5));
        _shape(Path()..addArc(grin, 0, pi)..close(), const Color(0xff7a1f2b), edge: 3);
        for (final side in const [-0.9, 0.9]) {
          _shape(Path()..addPolygon([Offset(grin.center.dx + side * size - 4, grin.center.dy + 2), Offset(grin.center.dx + side * size, grin.center.dy - 8), Offset(grin.center.dx + side * size + 4, grin.center.dy + 2)], true), Colors.white, edge: 2);
        }
      case Fighter.bagh:
        _shape(Path()..addPolygon([Offset(w * 0.24, y + size * 1.2), Offset(w * 0.52, y + size * 1.2), Offset(w * 0.38, y + size * 1.8)], true), const Color(0xff2b2b38), edge: 2);
        if (wild) {
          _shape(Path()..addArc(Rect.fromCenter(center: Offset(w * 0.38, y + size * 1.9), width: w * 0.66, height: size * 2.6), 0, pi)..close(), const Color(0xff7a1f2b), edge: 3);
          for (final dx in const [-0.2, 0.2]) {
            canvas.drawPath(Path()..addPolygon([Offset(w * (0.38 + dx) - 3.5, y + size * 1.95), Offset(w * (0.38 + dx) + 3.5, y + size * 1.95), Offset(w * (0.38 + dx), y + size * 2.7)], true), Paint()..color = Colors.white);
          }
        } else {
          for (final side in const [-1.0, 1.0]) {
            canvas.drawArc(Rect.fromCenter(center: Offset(w * 0.38 + side * 5, y + size * 1.8), width: 10, height: 8), 0.1, pi - 0.2, false, ink);
          }
        }
        for (final side in const [-1.0, 1.0]) {
          for (final d in const [-3.0, 3.0]) {
            canvas.drawLine(Offset(w * 0.38 + side * 13, y + size * 1.7 + d * 0.4), Offset(w * 0.38 + side * 27, y + size * 1.6 + d * 1.6), Paint()..color = _ink..strokeWidth = 1.8);
          }
        }
      case Fighter.kiwi:
        // The nostrils are at the very end. No other bird has that.
        final tip = Offset(w * 1.72, y + size * (wild ? 2.2 : 3.4));
        if (wild) _shape(Path()..moveTo(w * 0.6, y + size * 1.6)..quadraticBezierTo(w * 1.1, y + size * 3.2, w * 1.46, y + size * 5.0)..quadraticBezierTo(w * 0.86, y + size * 4.4, w * 0.5, y + size * 2.6)..close(), const Color(0xffd9ad78), edge: 3);
        _shape(Path()..moveTo(w * 0.66, y + size * 0.4)..quadraticBezierTo(w * 1.3, y + size * 0.8, tip.dx, tip.dy)..quadraticBezierTo(w * 1.1, y + size * 2.3, w * 0.58, y + size * 2.4)..close(), _bill, edge: 3);
        canvas.drawCircle(tip + const Offset(-6, -3), 1.7, Paint()..color = _ink);
      case Fighter.nessie:
        for (final x in const [1.0, 1.12]) {
          canvas.drawCircle(Offset(w * x, y - 1), 2, Paint()..color = _ink);
        }
        wild
            ? _shape(Path()..addArc(Rect.fromCenter(center: Offset(w * 0.82, y + size * 1.3), width: w * 0.7, height: size * 2.2), 0, pi)..close(), const Color(0xff7a1f2b), edge: 3)
            : canvas.drawLine(Offset(w * 0.62, y + size * 1.7), Offset(w * 1.12, y + size * 1.3), ink);
      case Fighter.daruma:
        // Brows like cranes, a beard like a turtle. So it is said.
        for (final side in const [-1.0, 1.0]) {
          _line(Path()..moveTo(x + side * w * 0.18, y + size * 2.5)..quadraticBezierTo(x + side * w * 0.5, y + size * 2.2, x + side * w * 0.62, y + size * 3.0), _ink, 4.5);
        }
        canvas.drawArc(Rect.fromCenter(center: Offset(x, y + size * 2.1), width: size * 1.6, height: size), pi + 0.4, pi - 0.8, wild, wild ? (Paint()..color = const Color(0xff7a1f2b)) : ink);
      case Fighter.toro:
        // A muzzle, two nostrils, and a ring.
        final nose = Offset(x + w * 0.12, y + size * 2.6);
        _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: nose, width: w * 1.15, height: h * 0.46), Radius.circular(w * 0.24))), const Color(0xffd9a98a), edge: 3);
        for (final side in const [-1, 1]) {
          canvas.drawOval(Rect.fromCenter(center: nose + Offset(side * w * 0.28, -h * 0.04), width: 7, height: 9), Paint()..color = _ink);
        }
        canvas
          ..drawCircle(nose + Offset(0, h * 0.18), 7.5, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 7)
          ..drawCircle(nose + Offset(0, h * 0.18), 7.5, Paint()..color = _gold..style = PaintingStyle.stroke..strokeWidth = 3);
        if (wild) {
          for (final side in const [-1, 1]) {
            final puff = (time * 0.06) % 1;
            canvas.drawCircle(nose + Offset(side * (w * 0.5 + puff * 22), h * 0.08), 4 + puff * 5, Paint()..color = Colors.white.withValues(alpha: 0.8 * (1 - puff)));
          }
        }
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
      case Fighter.pretzel:
        // The big bow that women in Alsace used to wear.
        final knot = Offset(0, top + h * 0.06);
        for (final side in const [-1.0, 1.0]) {
          _shape(Path()..moveTo(knot.dx, knot.dy)..cubicTo(side * w * 0.5, knot.dy - 34, side * w * 1.35, knot.dy - 34, side * w * 1.3, knot.dy - 8)..cubicTo(side * w * 1.3, knot.dy + 8, side * w * 0.5, knot.dy + 9, knot.dx, knot.dy)..close(), color);
          canvas.drawLine(knot + Offset(side * 8, -3), knot + Offset(side * w * 0.72, -13), Paint()..color = shade..strokeWidth = 3.5..strokeCap = StrokeCap.round);
        }
        _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: knot, width: 14, height: 15), const Radius.circular(5))), shade, edge: 3);
      case Fighter.tripel:
        // More head than glass.
        for (final line in const [true, false]) {
          for (final (x, y, r) in const [(-0.82, 2.0, 12.0), (-0.36, -6.0, 15.0), (0.16, -9.0, 17.0), (0.62, -3.0, 14.0), (0.96, 4.0, 9.0), (-0.98, 13.0, 7.0)]) {
            canvas.drawCircle(Offset(w * x, top + y), r + (line ? 3.5 : 0), Paint()..color = line ? _ink : _white);
          }
        }
        canvas.drawArc(Rect.fromCenter(center: Offset(w * 0.1, top - 10), width: 20, height: 16), pi, pi * 0.6, false, Paint()..color = const Color(0xffe3dcc4)..style = PaintingStyle.stroke..strokeWidth = 3..strokeCap = StrokeCap.round);
      case Fighter.klomp:
        // Who else has a garden on the head.
        for (final (from, to, fill) in [(-0.72, const Offset(-10, -30), const Color(0xffffcf33)), (-0.2, const Offset(6, -30), const Color(0xffff7ab0)), (-0.45, const Offset(-1, -42), color)]) {
          final root = Offset(w * from, top + h * 0.16);
          _tulip(root, root + to, fill);
        }
      case Fighter.fiets:
        // Flowers in the basket, a handlebar and the bell.
        for (final (x, y, fill) in [(-0.62, -16.0, const Color(0xffffcf33)), (-0.2, -22.0, color), (0.24, -15.0, const Color(0xffff7ab0))]) {
          _tulip(Offset(w * x, top + 2), Offset(w * x, top + y), fill);
        }
        _line(Path()..moveTo(w * 0.62, top + 4)..lineTo(w * 0.86, top - 15)..lineTo(w * 1.32, top - 11), _ink, 9);
        _line(Path()..moveTo(w * 0.62, top + 4)..lineTo(w * 0.86, top - 15)..lineTo(w * 1.32, top - 11), const Color(0xffcfd8e0), 4);
        _shape(Path()..addArc(Rect.fromCircle(center: Offset(w * 0.9, top - 18), radius: 9), pi, pi)..close(), _gold, edge: 3);
      case Fighter.bath:
        // Foam, a laurel wreath, and the captain.
        for (final line in const [true, false]) {
          for (final (x, y, r) in const [(-0.95, 3.0, 9.0), (-0.6, -4.0, 13.0), (-0.12, -7.0, 14.0), (0.36, -4.0, 13.0), (0.82, 1.0, 11.0)]) {
            canvas.drawCircle(Offset(w * x, top + h * 0.22 + y), r + (line ? 3.5 : 0), Paint()..color = line ? _ink : const Color(0xffe2f3fb));
          }
        }
        final duck = Offset(w * 0.02, top - h * 0.12 + sin(time * 0.08) * 1.5);
        paintDuck(canvas, duck, 12);
      case Fighter.pie:
        // Very British.
        canvas
          ..save()
          ..translate(-w * 0.06, top + h * 0.06)
          ..rotate(-0.12);
        _shape(Path()..moveTo(-19, 0)..cubicTo(-21, -31, 21, -31, 19, 0)..close(), const Color(0xff2b2b38));
        _shape(Path()..addRect(const Rect.fromLTRB(-19, -9, 19, -2)), color, edge: 2.4);
        _shape(Path()..addOval(Rect.fromCenter(center: Offset.zero, width: 58, height: 11)), const Color(0xff2b2b38));
        canvas.restore();
      case Fighter.melusine:
        // The hair in front, and a crown of the river.
        _shape(Path()..moveTo(-w * 0.86, middle - h * 0.36)..cubicTo(-w * 1.1, top - h * 0.12, w * 1.0, top - h * 0.16, w * 0.92, middle - h * 0.52)..quadraticBezierTo(w * 0.55, top + h * 0.12, w * 0.05, top + h * 0.22)..quadraticBezierTo(-w * 0.55, top + h * 0.3, -w * 0.86, middle - h * 0.36)..close(), const Color(0xffd9582b));
        _shape(Path()..addPolygon([Offset(-w * 0.5, top + 2), Offset(-w * 0.62, top - 17), Offset(-w * 0.28, top - 9), Offset(0, top - 23), Offset(w * 0.28, top - 9), Offset(w * 0.62, top - 17), Offset(w * 0.5, top + 2)], true), _gold, edge: 3);
        _round(Offset(0, top - 7), 4, color, edge: 2);
      case Fighter.freya:
        // Two braids, down to the belt, and a helmet with wings.
        for (final side in const [-1.0, 1.0]) {
          for (var i = 0; i < 5; i++) {
            _shape(Path()..addOval(Rect.fromCenter(center: Offset(side * w * (0.84 - i * 0.035), middle - h * 0.28 + i * 10), width: 15 - i * 0.8, height: 13)), const Color(0xffffcf57), edge: 2.8);
          }
          _round(Offset(side * w * 0.67, middle - h * 0.28 + 50), 4, color, edge: 2.4);
        }
        _shape(Path()..moveTo(-w * 0.9, middle - h * 0.52)..quadraticBezierTo(-w * 0.4, top + h * 0.3, w * 0.1, top + h * 0.22)..quadraticBezierTo(w * 0.6, top + h * 0.26, w * 0.92, middle - h * 0.52)..quadraticBezierTo(w * 0.7, top - 6, 0, top - 6)..quadraticBezierTo(-w * 0.7, top - 6, -w * 0.9, middle - h * 0.52)..close(), const Color(0xffffcf57), edge: 3);
        for (final side in const [-1.0, 1.0]) {
          for (var i = 2; i >= 0; i--) {
            _shape(Path()..moveTo(side * w * 0.66, top + 7)..quadraticBezierTo(side * w * (1.25 + i * 0.12), top - 3 - i * 7, side * w * (1.05 + i * 0.1), top - 16.0 - i * 9)..quadraticBezierTo(side * w * 0.7, top - 12.0 - i * 5, side * w * 0.5, top)..close(), _white, edge: 2.8);
          }
        }
        _shape(Path()..moveTo(-w * 0.78, top + h * 0.16)..cubicTo(-w * 0.72, top - h * 0.34, w * 0.72, top - h * 0.34, w * 0.78, top + h * 0.16)..quadraticBezierTo(0, top + h * 0.02, -w * 0.78, top + h * 0.16)..close(), const Color(0xffcfd8e0));
        _round(Offset(0, top - 2), 4.5, color, edge: 2.4);
      case Fighter.moka:
        // It rattles before anything happens.
        final up = pose.mood == Mood.wild ? 4 + sin(time * 2.1) * 3 : 0.0;
        canvas.drawLine(Offset(0, top), Offset(0, top - up), Paint()..color = Colors.white70..strokeWidth = w * 1.3);
        _shape(Path()..addPolygon([Offset(-w * 0.94, top + 2 - up), Offset(-w * 0.3, top - 13 - up), Offset(w * 0.3, top - 13 - up), Offset(w * 0.9, top + 2 - up)], true), const Color(0xffdfe5ec));
        _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, top - 20 - up), width: 13, height: 15), const Radius.circular(4))), color, edge: 3);
      case Fighter.toro:
        // A curl, for all the vanity it has.
        _shape(Path()..moveTo(-w * 0.34, top + h * 0.22)..cubicTo(-w * 0.5, top - 14, w * 0.5, top - 14, w * 0.36, top + h * 0.22)..quadraticBezierTo(w * 0.18, top + h * 0.06, w * 0.04, top + h * 0.26)..quadraticBezierTo(-w * 0.1, top + h * 0.04, -w * 0.34, top + h * 0.22)..close(), const Color(0xff3b2a26), edge: 3);
      case Fighter.nata:
        // Dusted, and with a flag, so that everybody knows.
        _line(Path()..moveTo(-w * 0.2, top + h * 0.3)..lineTo(-w * 0.2, top - 24), _ink, 5);
        _shape(Path()..moveTo(-w * 0.2, top - 24)..quadraticBezierTo(w * 0.2, top - 31 + sin(time * 0.15) * 3, w * 0.62, top - 22)..lineTo(w * 0.62, top - 6)..quadraticBezierTo(w * 0.2, top - 14 + sin(time * 0.15) * 3, -w * 0.2, top - 7)..close(), color, edge: 3);
      case Fighter.nessie:
        // A bonnet with a bobble.
        canvas
          ..save()
          ..translate(w * 0.06, top - 5)
          ..rotate(-0.16);
        _shape(Path()..addOval(const Rect.fromLTRB(-25, -17, 23, 3)), color);
        _shape(Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTRB(-17, -4, 17, 5), const Radius.circular(3))), shade, edge: 2.8);
        _round(const Offset(0, -18), 6.5, const Color(0xffe0352f), edge: 3);
        canvas.restore();
      case Fighter.medusa:
        // They all want to see who is there.
        for (final (i, (from, dx, dy)) in const [(-0.8, -24.0, -2.0), (-0.52, -20.0, -24.0), (-0.16, -8.0, -35.0), (0.2, 10.0, -35.0), (0.54, 22.0, -23.0), (0.82, 24.0, -1.0)].indexed) {
          final wag = sin(time * 0.13 + i * 1.7) * 4, root = Offset(w * from, top + h * (0.1 + from.abs() * 0.34)), head = root + Offset(dx + wag, dy);
          final snake = Path()..moveTo(root.dx, root.dy)..cubicTo(root.dx + dx * 0.9 - wag, root.dy + dy * 0.2, root.dx - dx * 0.2, root.dy + dy * 0.8, head.dx, head.dy);
          final green = i.isEven ? const Color(0xff4f9a4a) : const Color(0xff6fb84e);
          _line(snake, _ink, 13);
          _line(snake, green, 7.5);
          _round(head, 7.5, green, edge: 3);
          canvas
            ..drawCircle(head + Offset(dx.sign * 2, -2), 2.4, Paint()..color = Colors.white)
            ..drawCircle(head + Offset(dx.sign * 2.6, -2), 1.2, Paint()..color = _ink);
        }
        _line(Path()..moveTo(-w * 0.84, middle - h * 0.52)..quadraticBezierTo(0, top + h * 0.12, w * 0.86, middle - h * 0.52), _ink, 9);
        _line(Path()..moveTo(-w * 0.84, middle - h * 0.52)..quadraticBezierTo(0, top + h * 0.12, w * 0.86, middle - h * 0.52), color, 4.5);
      case Fighter.yaga:
        // The roof, with moss, a chimney, and smoke from whatever cooks.
        final smoke = (time * 0.02) % 1;
        for (var i = 0; i < 3; i++) {
          final up = (smoke + i / 3) % 1;
          canvas.drawCircle(Offset(w * 0.5 + sin(up * 6) * 5, top - 22 - up * 30), 5 + up * 6, Paint()..color = const Color(0xffb79fd0).withValues(alpha: 0.8 * (1 - up)));
        }
        _shape(Path()..addRect(Rect.fromLTRB(w * 0.32, top - 22, w * 0.68, top + 12)), const Color(0xff8a8f9c));
        _shape(Path()..addPolygon([Offset(-w * 1.34, top + h * 0.4), Offset(0, top - h * 0.4), Offset(w * 1.34, top + h * 0.4)], true), color);
        _line(Path()..moveTo(-w * 1.0, top + h * 0.27)..lineTo(w * 1.0, top + h * 0.27), shade, 4);
        _line(Path()..moveTo(-w * 0.62, top + h * 0.05)..lineTo(w * 0.62, top + h * 0.05), shade, 4);
      case Fighter.pinata:
        // What it hangs on, when it hangs.
        _line(Path()..moveTo(-w * 0.1, top + 2)..quadraticBezierTo(-w * 0.2, top - 14, w * 0.02, top - 20), _ink, 6);
        _shape(Path()..addOval(Rect.fromCenter(center: Offset(-w * 0.1, top + 2), width: 50, height: 11)), const Color(0xffe0b85a));
        _shape(Path()..moveTo(-w * 0.1 - 13, top)..quadraticBezierTo(-w * 0.1, top - 25, -w * 0.1 + 13, top)..close(), const Color(0xffe0b85a));
        _line(Path()..moveTo(-w * 0.1 - 11, top - 3)..lineTo(-w * 0.1 + 11, top - 3), color, 4);
      case Fighter.shizi:
        // A horn, a mirror against bad spirits, and pompoms.
        _shape(Path()..moveTo(-w * 0.16, top + 4)..quadraticBezierTo(w * 0.1, top - 28, w * 0.34, top - 22)..quadraticBezierTo(w * 0.24, top - 6, w * 0.3, top + 5)..close(), _gold);
        for (final (x, y) in const [(-0.5, 0.06), (0.78, 0.1)]) {
          _round(Offset(w * x, top + h * y), 7.5, const Color(0xfffffdf5), edge: 3);
        }
        _round(Offset(w * 0.28, top + h * 0.2), 6, const Color(0xffcfe6f2), edge: 3);
      case Fighter.dokkaebi:
        // Hair that no comb has survived, a horn, and the hat.
        final hair = Path()..moveTo(-w * 0.98, middle - h * 0.24);
        for (final (x, y) in const [(-1.3, -0.5), (-0.94, -0.56), (-1.16, -0.86), (-0.7, -0.84)]) {
          hair.lineTo(w * x, middle + h * y);
        }
        _shape(hair..quadraticBezierTo(0, top - 8, w * 0.84, middle - h * 0.78)..quadraticBezierTo(0, top + h * 0.2, -w * 0.72, middle - h * 0.3)..close(), const Color(0xff2b2b38), edge: 3);
        _shape(Path()..addOval(Rect.fromCenter(center: Offset(0, top + 1), width: w * 2.5, height: 13)), const Color(0xff33333f));
        _shape(Path()..addPolygon([Offset(-w * 0.44, top), Offset(-w * 0.36, top - 25), Offset(w * 0.36, top - 25), Offset(w * 0.44, top)], true), const Color(0xff33333f));
        _line(Path()..moveTo(-w * 0.42, top - 4)..lineTo(w * 0.42, top - 4), color, 5);
        _shape(Path()..moveTo(w * 0.5, top + 4)..quadraticBezierTo(w * 0.7, top - 12, w * 0.98, top - 17)..quadraticBezierTo(w * 0.94, top, w * 0.76, top + 8)..close(), const Color(0xfffff0dc), edge: 3);
      case Fighter.bagh:
        // Against the sun, as it takes five days.
        _shape(Path()..moveTo(w * 0.3, top + 5)..quadraticBezierTo(w * 1.0, top - 3, w * 1.2, top + 8)..quadraticBezierTo(w * 0.8, top + 11, w * 0.3, top + 10)..close(), shade, edge: 3);
        _shape(Path()..moveTo(-w * 0.52, top + 8)..cubicTo(-w * 0.56, top - 17, w * 0.62, top - 17, w * 0.6, top + 8)..close(), color);
        canvas.drawCircle(Offset(w * 0.04, top - 10), 3, Paint()..color = _ink);
      case Fighter.tuktuk:
        // The roof, with a fringe and lights that blink.
        _shape(Path()..moveTo(-w * 1.34, top + h * 0.2)..quadraticBezierTo(-w * 1.3, top - 7, -w * 0.9, top - 7)..lineTo(w * 0.5, top - 7)..quadraticBezierTo(w * 0.86, top - 5, w * 0.98, top + h * 0.2)..close(), color);
        for (var i = 0; i < 9; i++) {
          canvas.drawCircle(Offset(-w * 1.16 + i * w * 0.26, top + h * 0.22), 3.4, Paint()..color = (i + time ~/ 12).isEven ? const Color(0xffffe066) : const Color(0xffff6fae));
        }
      case Fighter.pho:
        // Noodles, beef, and half an egg, in the steam.
        for (var i = 0; i < 3; i++) {
          final up = (time * 0.014 + i / 3) % 1;
          canvas.drawCircle(Offset(w * (i - 1) * 0.6 + sin(up * 7 + i) * 6, middle - h * 0.6 - up * 40), 4 + up * 6, Paint()..color = Colors.white.withValues(alpha: 0.75 * (1 - up)));
        }
        final soup = Path()..moveTo(-w * 1.12, middle - h * 0.32);
        for (var i = 0; i < 6; i++) {
          soup.relativeQuadraticBezierTo(w * 0.186, -h * (i.isEven ? 0.6 : 0.46), w * 0.373, 0);
        }
        _shape(soup..close(), const Color(0xfff6e2a6));
        for (var i = 0; i < 4; i++) {
          canvas.drawArc(Rect.fromCenter(center: Offset(w * (-0.72 + i * 0.44), middle - h * 0.34), width: w * 0.4, height: h * 0.34), pi, pi, false, Paint()..color = const Color(0xffc9a95a)..style = PaintingStyle.stroke..strokeWidth = 2.4);
        }
        _shape(Path()..addOval(Rect.fromCenter(center: Offset(w * 0.46, middle - h * 0.52), width: 24, height: 16)), Colors.white, edge: 3);
        canvas.drawCircle(Offset(w * 0.46, middle - h * 0.52), 5.5, Paint()..color = const Color(0xffffa928));
        _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(-w * 1.3, middle - h * 0.38, w * 1.3, middle - h * 0.22), const Radius.circular(5))), const Color(0xfffbf6e9));
      case Fighter.durian:
        _line(Path()..moveTo(0, top + 2)..quadraticBezierTo(2, top - 12, 11, top - 17), _ink, 12);
        _line(Path()..moveTo(0, top + 2)..quadraticBezierTo(2, top - 12, 11, top - 17), const Color(0xff8a5a2f), 6.5);
        _shape(Path()..moveTo(2, top - 7)..quadraticBezierTo(-12, top - 26, -30, top - 13)..quadraticBezierTo(-16, top - 1, 2, top - 7)..close(), color, edge: 3);
        // It can be seen, that smell.
        for (var i = 0; i < 2; i++) {
          final up = (time * 0.012 + i / 2) % 1, x0 = w * (i.isEven ? -0.8 : 0.9);
          canvas.drawPath(Path()..moveTo(x0, top - up * 20)..relativeQuadraticBezierTo(6, -6, 0, -11)..relativeQuadraticBezierTo(-6, -6, 0, -11), Paint()..color = const Color(0xff9aa832).withValues(alpha: 1 - up)..style = PaintingStyle.stroke..strokeWidth = 3.2..strokeCap = StrokeCap.round);
        }
      case Fighter.kiwi:
        // The cap that keeps the ears on.
        _line(Path()..moveTo(-w * 0.3, top + h * 0.3)..quadraticBezierTo(-w * 0.14, middle - h * 0.32, w * 0.2, middle - h * 0.22), _ink, 5);
        _shape(Path()..moveTo(-w * 0.52, top + h * 0.42)..cubicTo(-w * 0.56, top - 9, w * 0.62, top - 13, w * 0.78, top + h * 0.22)..quadraticBezierTo(w * 0.1, top + h * 0.02, -w * 0.52, top + h * 0.42)..close(), color);
        for (final (x, y) in const [(-0.2, 0.1), (0.14, 0.0), (0.46, 0.03)]) {
          canvas.drawCircle(Offset(w * x, top + h * y), 2.6, Paint()..color = shade);
        }
      case Fighter.poutine:
        // Gravy over everything, and curds in it.
        final gravy = Path()..moveTo(-w * 1.2, middle - h * 0.42);
        for (var i = 0; i < 6; i++) {
          final from = -w * 1.2 + i * w * 0.4;
          gravy.cubicTo(from, middle - h * (0.02 + i % 2 * 0.12), from + w * 0.36, middle - h * (0.02 + i % 2 * 0.12), from + w * 0.4, middle - h * 0.36);
        }
        gravy
          ..quadraticBezierTo(w * 1.1, middle - h * 0.72, w * 0.5, middle - h * 0.7)
          ..quadraticBezierTo(0, middle - h * 0.86, -w * 0.5, middle - h * 0.7)
          ..quadraticBezierTo(-w * 1.1, middle - h * 0.72, -w * 1.2, middle - h * 0.42)
          ..close();
        _shape(gravy, const Color(0xff7a4520));
        for (final (x, y) in const [(-0.72, -0.58), (-0.16, -0.72), (0.42, -0.62), (0.86, -0.5)]) {
          _shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w * x, middle + h * y), width: 15, height: 11), const Radius.circular(5))), const Color(0xfffff3cf), edge: 2.8);
        }
      case Fighter.daruma:
        // A headband with a knot: it means it.
        for (final d in const [-6.0, 6.0]) {
          _shape(Path()..moveTo(-w * 0.8, top + h * 0.3)..quadraticBezierTo(-w * 1.1, top + h * 0.2 + d, -w * 1.36, top + h * 0.26 + d + sin(time * 0.15 + d) * 3)..lineTo(-w * 1.28, top + h * 0.44 + d)..close(), _white, edge: 2.6);
        }
        _shape(Path()..moveTo(-w * 0.86, top + h * 0.24)..quadraticBezierTo(0, top + h * 0.06, w * 0.86, top + h * 0.24)..lineTo(w * 0.96, top + h * 0.42)..quadraticBezierTo(0, top + h * 0.24, -w * 0.96, top + h * 0.42)..close(), _white, edge: 3);
        _round(Offset(w * 0.12, top + h * 0.23), 5.5, const Color(0xffe0352f), edge: 1);
      case Fighter.faience:
        // The cup that belongs to it.
        canvas
          ..save()
          ..translate(w * 0.1, top + 5)
          ..rotate(0.12);
        _line(Path()..addArc(const Rect.fromLTRB(9, -21, 27, -5), -pi / 2, pi), _ink, 9);
        _line(Path()..addArc(const Rect.fromLTRB(9, -21, 27, -5), -pi / 2, pi), skin, 3.5);
        _shape(Path()..moveTo(-19, -24)..lineTo(19, -24)..quadraticBezierTo(18, 0, 8, 1)..lineTo(-8, 1)..quadraticBezierTo(-18, 0, -19, -24)..close(), skin);
        _line(Path()..moveTo(-15, -14)..quadraticBezierTo(0, -10, 15, -14), color, 5);
        canvas.restore();
      case Fighter.zwerg:
        // High, red, and bent by the rain.
        final red = Color.lerp(color, const Color(0xffd8262c), 0.75)!;
        _shape(Path()..moveTo(-w * 0.94, top + h * 0.3)..cubicTo(-w * 0.7, top - h * 0.6, -w * 0.3, top - h * 1.0, -w * 0.75 - pose.lean * 14, top - h * 1.35)..cubicTo(w * 0.4, top - h * 1.2, w * 0.85, top - h * 0.4, w * 0.98, top + h * 0.3)..quadraticBezierTo(0, top + h * 0.02, -w * 0.94, top + h * 0.3)..close(), red);
      case Fighter.graoully:
        // The stole that a bishop led it out of the town with.
        final y = middle - h * 0.06;
        _shape(Path()..moveTo(-w * 0.86, y - 5)..quadraticBezierTo(0, y + 9, w * 0.9, y - 5)..lineTo(w * 0.94, y + 6)..quadraticBezierTo(0, y + 20, -w * 0.9, y + 6)..close(), const Color(0xfff6f1e4), edge: 3);
        _shape(Path()..addPolygon([Offset(-w * 0.4, y + 11), Offset(-w * 0.02, y + 13), Offset(-w * 0.04, y + 38), Offset(-w * 0.42, y + 36)], true), const Color(0xfff6f1e4), edge: 3);
        canvas
          ..drawLine(Offset(-w * 0.22, y + 17), Offset(-w * 0.23, y + 31), Paint()..color = color..strokeWidth = 3.5)
          ..drawLine(Offset(-w * 0.34, y + 22), Offset(-w * 0.11, y + 23), Paint()..color = color..strokeWidth = 3.5);
      case Fighter.cigo:
        // Its nest, just in case.
        final y = top - 5;
        for (var i = 0; i < 7; i++) {
          final x = w * (0.24 + (i - 3) * 0.17);
          _line(Path()..moveTo(x - 9, y - 2 - i % 3 * 3)..lineTo(x + 9, y - 9 + i % 2 * 9), _ink, 6);
          _line(Path()..moveTo(x - 9, y - 2 - i % 3 * 3)..lineTo(x + 9, y - 9 + i % 2 * 9), i.isEven ? const Color(0xffa97c4a) : const Color(0xff7d5832), 2.8);
        }
        _line(Path()..moveTo(-w * 0.2, y + 3)..quadraticBezierTo(w * 0.24, y + 9, w * 0.7, y + 3), _ink, 8);
        _line(Path()..moveTo(-w * 0.2, y + 3)..quadraticBezierTo(w * 0.24, y + 9, w * 0.7, y + 3), color, 4);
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

/// A cloth with somebody in it, on its way to its parents.
void paintBundle(Canvas canvas, Offset at, double r, Color color) {
  final ink = Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round;
  final cloth = Path()..moveTo(at.dx, at.dy - r * 1.2)..cubicTo(at.dx + r * 1.5, at.dy - r * 0.6, at.dx + r * 1.3, at.dy + r, at.dx, at.dy + r)..cubicTo(at.dx - r * 1.3, at.dy + r, at.dx - r * 1.5, at.dy - r * 0.6, at.dx, at.dy - r * 1.2);
  canvas
    ..drawPath(cloth, Paint()..color = Color.lerp(color, Colors.white, 0.55)!)
    ..drawPath(cloth, ink)
    ..drawCircle(at, r * 0.58, Paint()..color = const Color(0xfff7c9a6))
    ..drawCircle(at, r * 0.58, ink..strokeWidth = 2);
  for (final side in const [-1, 1]) {
    canvas
      ..drawCircle(at + Offset(side * r * 0.22, -r * 0.06), r * 0.08, Paint()..color = _ink)
      ..drawOval(Rect.fromCenter(center: at + Offset(side * r * 0.24, -r * 1.35), width: r * 0.6, height: r * 0.36), Paint()..color = color)
      ..drawOval(Rect.fromCenter(center: at + Offset(side * r * 0.24, -r * 1.35), width: r * 0.6, height: r * 0.36), ink);
  }
  canvas.drawCircle(at + Offset(0, r * 0.22), r * 0.14, Paint()..color = const Color(0xffe0115f));
}

/// A plate that flies.
void paintPlate(Canvas canvas, Offset at, double r, double turn) {
  final ink = Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = max(2, r * 0.12);
  canvas
    ..save()
    ..translate(at.dx, at.dy)
    ..rotate(turn)
    ..drawCircle(Offset.zero, r, Paint()..color = const Color(0xfffbf6e9))
    ..drawCircle(Offset.zero, r, ink)
    ..drawCircle(Offset.zero, r * 0.6, Paint()..color = const Color(0xff2f5fb3)..style = PaintingStyle.stroke..strokeWidth = r * 0.09);
  for (var i = 0; i < 6; i++) {
    canvas.drawCircle(Offset.fromDirection(i * pi / 3, r * 0.8), r * 0.1, Paint()..color = i.isEven ? const Color(0xffc8423b) : const Color(0xff2f5fb3));
  }
  canvas.restore();
}

/// The captain of every bath.
void paintDuck(Canvas canvas, Offset at, double r) {
  final edge = Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = max(2.6, r * 0.13)..strokeJoin = StrokeJoin.round;
  final body = Path()..moveTo(at.dx - r * 1.35, at.dy - r * 0.3)..quadraticBezierTo(at.dx - r * 0.7, at.dy + r * 0.05, at.dx + r * 0.1, at.dy - r * 0.2)..cubicTo(at.dx + r * 1.3, at.dy - r * 0.2, at.dx + r * 1.2, at.dy + r, at.dx, at.dy + r)..cubicTo(at.dx - r * 1.1, at.dy + r, at.dx - r * 1.3, at.dy + r * 0.4, at.dx - r * 1.35, at.dy - r * 0.3)..close();
  final beak = Path()..moveTo(at.dx + r * 1.0, at.dy - r * 1.0)..lineTo(at.dx + r * 1.65, at.dy - r * 0.72)..lineTo(at.dx + r * 0.95, at.dy - r * 0.5)..close();
  canvas
    ..drawPath(body, Paint()..color = const Color(0xffffd23c))
    ..drawPath(body, edge)
    ..drawPath(beak, Paint()..color = const Color(0xffff8a2a))
    ..drawPath(beak, edge)
    ..drawCircle(at + Offset(r * 0.45, -r * 0.8), r * 0.68, Paint()..color = const Color(0xffffd23c))
    ..drawCircle(at + Offset(r * 0.45, -r * 0.8), r * 0.68, edge)
    ..drawCircle(at + Offset(r * 0.65, -r * 0.95), r * 0.13, Paint()..color = _ink)
    ..drawArc(Rect.fromCenter(center: at + Offset(-r * 0.2, r * 0.3), width: r, height: r * 0.7), 0, pi, false, edge);
}

/// A shoe of wood, that flies better than one thinks.
void paintClog(Canvas canvas, Offset at, double r, double turn, Color color) {
  final edge = Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = max(2, r * 0.15)..strokeJoin = StrokeJoin.round;
  final shoe = Path()..moveTo(-r * 1.1, -r * 0.6)..quadraticBezierTo(-r * 0.5, -r * 0.25, 0, -r * 0.7)..cubicTo(r * 0.6, -r * 0.6, r * 0.9, -r * 0.5, r * 1.5, -r * 0.8)..cubicTo(r * 1.6, r * 0.4, r, r * 0.7, r * 0.2, r * 0.7)..lineTo(-r * 0.9, r * 0.7)..quadraticBezierTo(-r * 1.3, r * 0.2, -r * 1.1, -r * 0.6)..close();
  canvas
    ..save()
    ..translate(at.dx, at.dy)
    ..rotate(turn)
    ..drawPath(shoe, Paint()..color = const Color(0xffe9b44c))
    ..drawOval(Rect.fromLTRB(-r, -r * 0.72, r * 0.05, -r * 0.3), Paint()..color = const Color(0xff7a4a24))
    ..drawCircle(Offset(r * 0.8, r * 0.05), r * 0.26, Paint()..color = color)
    ..drawPath(shoe, edge)
    ..restore();
}

/// One of the two that pull the cart of a goddess.
void paintCat(Canvas canvas, Offset at, double r, double time, Color color) {
  final edge = Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = max(2.4, r * 0.15)..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round;
  void shape(Path path, Color fill) => canvas
    ..drawPath(path, Paint()..color = fill)
    ..drawPath(path, edge);
  final tail = Path()..moveTo(at.dx - r * 1.2, at.dy)..quadraticBezierTo(at.dx - r * 2.2, at.dy - r * 0.2, at.dx - r * 2.0, at.dy - r * 1.3 + sin(time * 0.3) * r * 0.2);
  canvas
    ..drawPath(tail, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = r * 0.62..strokeCap = StrokeCap.round)
    ..drawPath(tail, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = r * 0.34..strokeCap = StrokeCap.round);
  for (final (x, phase) in const [(-0.9, 0.0), (-0.5, 1.6), (0.6, 3.1), (1.0, 4.7)]) {
    final foot = Offset(at.dx + r * x + sin(time * 0.9 + phase) * r * 0.55, at.dy + r * 1.25);
    canvas
      ..drawLine(at + Offset(r * x, r * 0.3), foot, Paint()..color = _ink..strokeWidth = r * 0.62..strokeCap = StrokeCap.round)
      ..drawLine(at + Offset(r * x, r * 0.3), foot, Paint()..color = color..strokeWidth = r * 0.34..strokeCap = StrokeCap.round);
  }
  shape(Path()..addOval(Rect.fromCenter(center: at, width: r * 2.9, height: r * 1.35)), color);
  final head = at + Offset(r * 1.45, -r * 0.62);
  for (final x in const [-0.62, 0.3]) {
    shape(Path()..addPolygon([head + Offset(r * x, -r * 0.35), head + Offset(r * (x + 0.08), -r * 1.25), head + Offset(r * (x + 0.6), -r * 0.6)], true), color);
  }
  shape(Path()..addOval(Rect.fromCircle(center: head, radius: r * 0.8)), color);
  canvas
    ..drawCircle(head + Offset(r * 0.1, -r * 0.1), r * 0.13, Paint()..color = _ink)
    ..drawCircle(head + Offset(r * 0.5, -r * 0.1), r * 0.13, Paint()..color = _ink)
    ..drawCircle(head + Offset(r * 0.4, r * 0.16), r * 0.12, Paint()..color = const Color(0xffff8fa3));
}
