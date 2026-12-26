import 'package:flutter/material.dart';

import '../../words/tr.dart';

/// Each colour has a shape too, for who can't tell them apart.
({Color color, String name}) suitOf(String color) => switch (color) {
      'c' => (color: const Color(0xffd9482b), name: tr('coral')),
      't' => (color: const Color(0xff0c8577), name: tr('teal')),
      'a' => (color: const Color(0xffb87400), name: tr('amber')),
      _ => (color: const Color(0xff7446c4), name: tr('violet')),
    };

/// The colour of a player, by their seat, for up to four.
String colorOfSeat(int seat) => const ['c', 't', 'a', 'v'][seat % 4];

Path shapeOf(String color, Rect at) => switch (color) {
      'c' => Path()..addOval(at),
      't' => Path()..addPolygon([at.topCenter, at.bottomRight, at.bottomLeft], true),
      'a' => Path()..addRRect(RRect.fromRectAndRadius(at.deflate(at.width * 0.07), Radius.circular(at.width * 0.12))),
      _ => Path()..addPolygon([at.topCenter, at.centerRight, at.bottomCenter, at.centerLeft], true),
    };

class ShapeMark extends StatelessWidget {
  const ShapeMark(this.color, this.size, {super.key});
  final String color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _ShapePainter(color));
}

class _ShapePainter extends CustomPainter {
  _ShapePainter(this.color);
  final String color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(shapeOf(color, Offset.zero & size), Paint()..color = suitOf(color).color);

  @override
  bool shouldRepaint(_ShapePainter old) => old.color != color;
}
