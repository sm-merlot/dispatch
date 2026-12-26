import 'package:flutter/material.dart';

/// A chess piece, by its letter: white's are capitals.
class PiecePainter extends CustomPainter {
  const PiecePainter(this.piece);
  final String piece;

  /// In a square of 45.
  static final _shapes = {
    'p': _joined([
      Path()..addOval(Rect.fromCircle(center: const Offset(22.5, 14), radius: 5.6)),
      Path()..addPolygon(const [Offset(16, 19), Offset(29, 19), Offset(26.5, 22), Offset(31, 35), Offset(14, 35), Offset(18.5, 22)], true),
      _base(12),
    ]),
    'r': _joined([
      Path()
        ..addPolygon(const [
          Offset(11, 9), Offset(15.5, 9), Offset(15.5, 12), Offset(20, 12), Offset(20, 9), Offset(25, 9), Offset(25, 12), Offset(29.5, 12), //
          Offset(29.5, 9), Offset(34, 9), Offset(34, 16), Offset(30, 19), Offset(31, 35), Offset(14, 35), Offset(15, 19), Offset(11, 16),
        ], true),
      _base(10),
    ]),
    'b': _joined([
      Path()..addOval(Rect.fromCircle(center: const Offset(22.5, 7.5), radius: 2.6)),
      Path()
        ..moveTo(22.5, 9)
        ..cubicTo(31, 15, 32, 23, 27, 27)
        ..lineTo(30, 35)
        ..lineTo(15, 35)
        ..lineTo(18, 27)
        ..cubicTo(13, 23, 14, 15, 22.5, 9),
      _base(10),
    ]),
    'n': _joined([
      Path()
        ..moveTo(13, 35)
        ..cubicTo(13, 27, 21, 25, 21, 19.5)
        ..cubicTo(18, 21, 15.5, 21.5, 13.5, 24)
        ..cubicTo(11.5, 25.5, 9, 23.5, 9.5, 21)
        ..cubicTo(11, 16.5, 13.5, 13, 16.5, 10.5)
        ..lineTo(16.5, 6)
        ..lineTo(21, 9)
        ..cubicTo(31, 9.5, 35, 20, 33, 35)
        ..close(),
      _base(10),
    ]),
    'q': _joined([
      Path()
        ..addPolygon(const [
          Offset(8, 13), Offset(14.5, 23), Offset(15, 10), Offset(20, 21.5), Offset(22.5, 8), Offset(25, 21.5), Offset(30, 10), Offset(30.5, 23), //
          Offset(37, 13), Offset(32.5, 30), Offset(32, 35), Offset(13, 35), Offset(12.5, 30),
        ], true),
      for (final c in const [Offset(8, 12), Offset(15, 9), Offset(22.5, 7), Offset(30, 9), Offset(37, 12)]) Path()..addOval(Rect.fromCircle(center: c, radius: 2.3)),
      _base(10),
    ]),
    'k': _joined([
      Path()..addRect(const Rect.fromLTRB(21, 3.5, 24, 15)),
      Path()..addRect(const Rect.fromLTRB(18, 6.2, 27, 9.2)),
      Path()
        ..moveTo(13, 35)
        ..lineTo(12.5, 30)
        ..cubicTo(4, 22, 10, 13, 18, 16)
        ..cubicTo(20, 12, 25, 12, 27, 16)
        ..cubicTo(35, 13, 41, 22, 32.5, 30)
        ..lineTo(32, 35)
        ..close(),
      _base(10),
    ]),
  };

  static Path _joined(List<Path> parts) => parts.reduce((a, b) => Path.combine(PathOperation.union, a, b));
  static Path _base(double left) => Path()..addRRect(RRect.fromLTRBR(left, 34, 45 - left, 39.5, const Radius.circular(2)));

  @override
  void paint(Canvas canvas, Size size) {
    final white = piece == piece.toUpperCase(), kind = piece.toLowerCase();
    final shape = _shapes[kind]!;
    final fill = white ? const Color(0xFFFFFFFF) : const Color(0xFF2E2A2B), line = white ? const Color(0xFF2E2A2B) : const Color(0xFFE9E4DE);
    final pen = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = white ? 1.7 : 1.1;
    canvas
      ..save()
      ..scale(size.width / 45, size.height / 45)
      ..drawPath(shape, Paint()..color = fill)
      ..drawPath(shape, pen);
    switch (kind) {
      case 'n':
        canvas.drawCircle(const Offset(17.5, 15), 1.3, Paint()..color = line);
      case 'b':
        canvas
          ..drawLine(const Offset(22.5, 15), const Offset(22.5, 22), pen)
          ..drawLine(const Offset(19, 18.5), const Offset(26, 18.5), pen);
      case 'q' || 'k':
        canvas.drawLine(const Offset(14, 30.5), const Offset(31, 30.5), pen);
      case 'r':
        canvas.drawLine(const Offset(15.5, 19), const Offset(29.5, 19), pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(PiecePainter old) => old.piece != piece;
}
