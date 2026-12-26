import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/football.dart' show Mate;
import '../../words/tr.dart';
import '../brawl/painter.dart';

const _ink = Color(0xff2a2430), _white = Color(0xfffffdf5);

/// What it is called, and what is odd about it.
(String, String) mateAbout(Mate m) => switch (m) {
    Mate.sock => (tr('Sock'), tr('Fast, and falls over when you look at it')),
    Mate.bucket => (tr('Bucket'), tr('Slow, and its tackles hurt')),
    Mate.cone => (tr('Cone'), tr('Won’t be pushed aside, and stops the hardest shots')),
    Mate.duck => (tr('Duck'), tr('Tackle it, and the ball flies off somewhere')),
    Mate.cactus => (tr('Cactus'), tr('Whoever tackles it goes down too')),
    Mate.spring => (tr('Spring'), tr('Passes high over everybody')),
    };

/// One of the mates of a captain, with the middle at zero and the feet at
/// [Mate.foot], held like a character.
void paintMate(Canvas canvas, Mate mate, int seat, {int facing = 1, Pose? pose, double time = 0}) {
  final by = pose ?? Pose.stand(time), color = brawlColors[seat % brawlColors.length], w = mate.radius * 0.86, h = mate.radius * 1.05, tall = mate.foot.toDouble();
  final skin = switch (mate) {
    Mate.sock => const Color(0xfff4efe4),
    Mate.bucket => const Color(0xffa9b8c4),
    Mate.cone => const Color(0xffff7a2f),
    Mate.duck => const Color(0xffffd23f),
    Mate.cactus => const Color(0xff4f9d5a),
    Mate.spring => const Color(0xffb7c0cc),
  };
  void shape(Path path, Color fill, [double edge = 4.5]) => canvas
    ..drawPath(path, Paint()..color = fill)
    ..drawPath(path, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = edge..strokeJoin = StrokeJoin.round);
  void round(Offset at, double r, Color fill, [double edge = 4]) => shape(Path()..addOval(Rect.fromCircle(center: at, radius: r)), fill, edge);
  void limb(Offset from, Offset to, double bend, double wide, Color fill) {
    final path = Path()..moveTo(from.dx, from.dy)..quadraticBezierTo((from.dx + to.dx) / 2 + bend, (from.dy + to.dy) / 2, to.dx, to.dy);
    for (final (tint, more) in [(_ink, 8.0), (fill, 0.0)]) {
      canvas.drawPath(path, Paint()..color = tint..style = PaintingStyle.stroke..strokeWidth = wide + more..strokeCap = StrokeCap.round);
    }
  }

  canvas
    ..save()
    ..scale(facing.toDouble(), 1);
  for (final (side, off) in [(-1, by.back), (1, by.front)]) {
    final foot = Offset(side * w * 0.42 + off.dx * w, tall + off.dy * w);
    limb(Offset(side * w * 0.36, h * 0.7), foot - const Offset(0, 7), 3, 5, skin);
    shape(Path()..addRRect(RRect.fromLTRBAndCorners(foot.dx - 8, foot.dy - 11, foot.dx + 14, foot.dy, topLeft: const Radius.circular(6), topRight: const Radius.circular(9), bottomRight: const Radius.circular(3), bottomLeft: const Radius.circular(3))), color, 3.5);
  }
  canvas
    ..save()
    ..translate(0, h * 0.8)
    ..rotate(by.lean)
    ..scale(1 + by.squash, 1 - by.squash)
    ..translate(0, -h * 0.8);
  final far = Offset(-w * 1.2 + by.other.dx * w, h * 0.36 + by.other.dy * w);
  limb(Offset(-w * 0.88, h * 0.12), far, -5, 5, skin);
  round(far, 7.5, _white);
  // Where the eyes are, and how far apart.
  var eyes = Offset(w * 0.2, -h * 0.26);
  switch (mate) {
    case Mate.sock:
      shape(
          Path()
            ..moveTo(-w * 0.76, -h * 1.5)
            ..lineTo(w * 0.7, -h * 1.5)
            ..quadraticBezierTo(w * 0.66, -h * 0.4, w * 0.8, h * 0.1)
            ..quadraticBezierTo(w * 1.7, h * 0.3, w * 1.5, h * 0.8)
            ..quadraticBezierTo(w * 1.3, h, w * 0.7, h)
            ..lineTo(-w * 0.4, h)
            ..quadraticBezierTo(-w * 1.1, h * 0.9, -w * 0.9, h * 0.1)
            ..quadraticBezierTo(-w * 0.7, -h * 0.4, -w * 0.76, -h * 1.5)
            ..close(),
          skin);
      for (final y in const [-1.28, -0.98]) {
        canvas.drawLine(Offset(-w * 0.68, h * y), Offset(w * 0.62, h * y), Paint()..color = color..strokeWidth = 6);
      }
      // It has been used before.
      shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(-w * 0.36, h * 0.52), width: 15, height: 12), const Radius.circular(3))), const Color(0xffe9b65b), 2.5);
      eyes = Offset(w * 0.02, -h * 0.4);
    case Mate.bucket:
      // The handle hangs over its head.
      canvas.drawArc(Rect.fromCenter(center: Offset(0, -h * 0.8), width: w * 2.1, height: h * 1.3), pi, pi, false, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 5);
      shape(Path()..addPolygon([Offset(-w * 1.16, -h * 0.9), Offset(w * 1.16, -h * 0.9), Offset(w * 0.8, h), Offset(-w * 0.8, h)], true), skin);
      canvas.drawLine(Offset(-w * 0.92, h * 0.46), Offset(w * 0.92, h * 0.46), Paint()..color = color..strokeWidth = 10);
      shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(-w * 1.26, -h * 1.02, w * 1.26, -h * 0.76), const Radius.circular(5))), const Color(0xffd3dde4), 4);
    case Mate.cone:
      shape(Path()..addPolygon([Offset(-w * 0.24, -h * 1.55), Offset(w * 0.24, -h * 1.55), Offset(w * 0.94, h * 0.8), Offset(-w * 0.94, h * 0.8)], true), skin);
      for (final (y, high) in const [(-0.98, 0.3), (0.3, 0.32)]) {
        double half(double at) => w * (0.24 + (at + 1.55) / 2.35 * 0.7) - 2;
        canvas.drawPath(Path()..addPolygon([Offset(-half(y), h * y), Offset(half(y), h * y), Offset(half(y + high), h * (y + high)), Offset(-half(y + high), h * (y + high))], true), Paint()..color = _white);
      }
      shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(-w * 1.24, h * 0.72, w * 1.24, h), const Radius.circular(4))), color, 4);
      eyes = Offset(w * 0.1, -h * 0.26);
    case Mate.duck:
      shape(Path()..moveTo(-w * 0.8, h * 0.1)..lineTo(-w * 1.5, -h * 0.16)..lineTo(-w * 1.1, h * 0.6)..close(), skin);
      shape(Path()..addOval(Rect.fromLTRB(-w * 1.14, -h * 0.1, w * 1.06, h)), skin);
      round(Offset(w * 0.18, -h * 0.5), w * 0.8, skin, 4.5);
      canvas.drawOval(Rect.fromLTRB(-w * 0.8, h * 0.0, w * 0.8, h * 0.34), Paint()..color = skin);
      shape(Path()..moveTo(w * 0.86, -h * 0.5)..quadraticBezierTo(w * 1.6, -h * 0.5, w * 1.5, -h * 0.24)..quadraticBezierTo(w * 1.1, -h * 0.08, w * 0.8, -h * 0.24)..close(), const Color(0xffff8a2a), 4);
      canvas.drawLine(Offset(-w * 0.5, h * 0.16), Offset(w * 0.76, h * 0.16), Paint()..color = color..strokeWidth = 7..strokeCap = StrokeCap.round);
      eyes = Offset(w * 0.3, -h * 0.62);
    case Mate.cactus:
      shape(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(-w * 0.82, -h * 1.35, w * 0.82, h * 0.7), Radius.circular(w * 0.8))), skin);
      for (final (x, y) in const [(-0.5, -0.7), (-0.56, 0.0), (0.0, -1.0), (0.56, -0.84), (0.6, 0.2), (-0.1, 0.28)]) {
        canvas.drawLine(Offset(w * x - 4, h * y - 4), Offset(w * x + 4, h * y + 4), Paint()..color = _white..strokeWidth = 2.6);
        canvas.drawLine(Offset(w * x + 4, h * y - 4), Offset(w * x - 4, h * y + 4), Paint()..color = _white..strokeWidth = 2.6);
      }
      // One flower, for those who look closely.
      for (var i = 0; i < 5; i++) {
        round(Offset(-w * 0.2, -h * 1.42) + Offset.fromDirection(i * pi * 0.4, 6), 4.5, const Color(0xffff6fae), 2);
      }
      eyes = Offset(w * 0.08, -h * 0.34);
      shape(Path()..addPolygon([Offset(-w, h * 0.42), Offset(w, h * 0.42), Offset(w * 0.78, h), Offset(-w * 0.78, h)], true), color, 4);
    case Mate.spring:
      // Never quite still.
      final up = sin(time * 0.3) * 2;
      for (var i = 0; i < 4; i++) {
        final y = h * (0.86 - i * 0.3) - up * i * 0.5;
        for (final (tint, wide) in [(_ink, 14.0), (skin, 7.0)]) {
          canvas.drawLine(Offset(-w * 0.72, y), Offset(w * 0.72, y - h * 0.15), Paint()..color = tint..strokeWidth = wide..strokeCap = StrokeCap.round);
        }
      }
      round(Offset(w * 0.05, -h * 0.72 - up * 2), w * 0.92, _white, 4.5);
      canvas.drawArc(Rect.fromCircle(center: Offset(w * 0.05, -h * 0.72 - up * 2), radius: w * 0.76), pi * 1.08, pi * 0.84, false, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 7);
      eyes = Offset(w * 0.24, -h * 0.72 - up * 2);
  }
  final gap = mate == Mate.cone ? w * 0.27 : w * 0.34;
  for (final side in const [-1, 1]) {
    final at = eyes + Offset(side * gap, 0);
    if (by.mood == Mood.hurt) {
      for (final turn in const [-1, 1]) {
        canvas.drawLine(at + Offset(-5, -5.0 * turn), at + Offset(5, 5.0 * turn), Paint()..color = _ink..strokeWidth = 3.4..strokeCap = StrokeCap.round);
      }
      continue;
    }
    round(at, w * 0.24, Colors.white, 3);
    canvas.drawCircle(at + Offset(w * 0.08, 0.5), w * 0.11, Paint()..color = _ink);
    if (by.mood == Mood.wild) canvas.drawLine(at + Offset(-side * 5.0, -w * 0.18), at + Offset(side * 7.0, -w * 0.4), Paint()..color = _ink..strokeWidth = 4..strokeCap = StrokeCap.round);
  }
  if (mate != Mate.duck) {
    final mouth = Rect.fromCenter(center: eyes + Offset(w * 0.06, w * 0.42), width: w * 0.5, height: w * (by.mood == Mood.calm ? 0.22 : 0.44));
    canvas.drawArc(mouth, 0.1, pi - 0.2, by.mood != Mood.calm, Paint()..color = _ink..style = by.mood == Mood.calm ? PaintingStyle.stroke : PaintingStyle.fill..strokeWidth = 3.4..strokeCap = StrokeCap.round);
  }
  final near = Offset(w * 1.2 + by.lead.dx * w, h * 0.36 + by.lead.dy * w);
  limb(Offset(w * 0.88, h * 0.12), near, 5, 5, skin);
  round(near, 7.5, _white);
  canvas
    ..restore()
    ..restore();
}

/// A mate by itself, to choose one.
class MateView extends StatelessWidget {
  const MateView(this.mate, this.seat, {super.key, this.size = 56});
  final Mate mate;
  final int seat;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _MatePainter(mate, seat));
}

class _MatePainter extends CustomPainter {
  _MatePainter(this.mate, this.seat);
  final Mate mate;
  final int seat;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width / 118);
    paintMate(canvas, mate, seat);
  }

  @override
  bool shouldRepaint(_MatePainter old) => (old.mate, old.seat) != (mate, seat);
}
