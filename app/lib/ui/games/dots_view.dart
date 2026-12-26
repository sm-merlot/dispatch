import 'package:flutter/material.dart';

import '../../games/dots.dart';
import '../../words/tr.dart';
import 'tokens.dart';

/// Connect the dots. A tap draws the line that is nearest.
class DotsView extends StatelessWidget {
  const DotsView(this.round, {super.key, this.names = const [], this.onPlay});
  final Dots round;
  final List<String> names;

  /// Null when it isn't the user's turn.
  final void Function(String move)? onPlay;

  /// Around the outer dots, so that they fit.
  static const _edge = 0.16;

  /// Its middle, in boxes from the first dot.
  static Offset _middle(Dots round, int line) {
    final n = round.side, lying = n * (n + 1);
    return line < lying ? Offset(line % n + 0.5, (line ~/ n).toDouble()) : Offset(((line - lying) % (n + 1)).toDouble(), (line - lying) ~/ (n + 1) + 0.5);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final n = round.side, play = onPlay;
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(builder: (context, box) {
        final cell = box.maxWidth / (n + 2 * _edge);
        Offset at(int line) => (_middle(round, line) + const Offset(_edge, _edge)) * cell;
        return GestureDetector(
          onTapUp: play == null
              ? null
              : (tap) {
                  double far(int line) => (at(line) - tap.localPosition).distanceSquared;
                  final free = [for (final (i, who) in round.lines.indexed) if (who == null) i];
                  if (free.isEmpty) return;
                  final line = free.reduce((a, b) => far(a) <= far(b) ? a : b);
                  if (far(line) < cell * cell * 0.3) play(Dots.nameOf(line));
                },
          child: Stack(
            children: [
              // A box that was closed pops up.
              TweenAnimationBuilder(
                key: ValueKey(round.lines.where((l) => l != null).length),
                tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1.0 : 0.0, end: 1.0),
                duration: const Duration(milliseconds: 550),
                builder: (_, done, _) => CustomPaint(size: Size.square(box.maxWidth), painter: _DotsPainter(round, scheme.onSurface, scheme.outlineVariant, done)),
              ),
              for (final (i, who) in round.lines.indexed)
                Positioned.fromRect(
                  rect: Rect.fromCenter(center: at(i), width: cell * 0.5, height: cell * 0.5),
                  child: Semantics(
                    button: play != null && who == null,
                    onTap: play == null || who != null ? null : () => play(Dots.nameOf(i)),
                    label: who == null
                        ? tr('Line {0}', [i + 1])
                        : who < names.length
                            ? tr('Line {0}: {1}', [i + 1, names[who]])
                            : null,
                  ),
                ),
            ],
          ),
        );
      }),
    );
  }
}

class _DotsPainter extends CustomPainter {
  _DotsPainter(this.round, this.ink, this.faint, this.done);
  final Dots round;
  final Color ink, faint;

  /// How far what was done last is, from 0 to 1.
  final double done;

  @override
  void paint(Canvas canvas, Size size) {
    final n = round.side, cell = size.width / (n + 2 * DotsView._edge);
    Offset at(num x, num y) => Offset(x + DotsView._edge, y + DotsView._edge) * cell;
    for (final (b, who) in round.boxes.indexed) {
      if (who == null) continue;
      final grown = round.closed.contains(b) ? Curves.elasticOut.transform(done) : 1.0;
      _face(canvas, at(b % n + 0.5, b ~/ n + 0.5), cell * 0.62 * grown, colorOfSeat(who), cell);
    }
    for (final (i, who) in round.lines.indexed) {
      final middle = DotsView._middle(round, i), lies = i < n * (n + 1);
      final half = lies ? const Offset(0.5, 0) : const Offset(0, 0.5);
      final from = at(middle.dx - half.dx, middle.dy - half.dy), to = at(middle.dx + half.dx, middle.dy + half.dy);
      final last = i == round.last;
      canvas.drawLine(
          from,
          last ? Offset.lerp(from, to, Curves.easeOut.transform((done * 2).clamp(0, 1)))! : to,
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = cell * (who == null ? 0.025 : last ? 0.12 : 0.08)
            ..color = who == null ? faint : suitOf(colorOfSeat(who)).color);
    }
    for (var y = 0; y <= n; y++) {
      for (var x = 0; x <= n; x++) {
        canvas.drawCircle(at(x, y), cell * 0.075, Paint()..color = ink);
      }
    }
  }

  /// The shape of who has the box, quite pleased with it.
  void _face(Canvas canvas, Offset at, double size, String color, double cell) {
    final box = Rect.fromCenter(center: at, width: size, height: size);
    canvas
      ..drawRect(Rect.fromCenter(center: at, width: cell, height: cell), Paint()..color = suitOf(color).color.withValues(alpha: 0.16))
      ..drawPath(shapeOf(color, box), Paint()..color = suitOf(color).color);
    // The triangle has its middle further down.
    final face = at + Offset(0, color == 't' ? size * 0.16 : 0);
    final white = Paint()..color = Colors.white;
    for (final side in const [-1, 1]) {
      canvas.drawCircle(face + Offset(side * size * 0.12, -size * 0.07), size * 0.05, white);
    }
    canvas.drawArc(
        Rect.fromCenter(center: face + Offset(0, size * 0.03), width: size * 0.3, height: size * 0.24),
        0.35,
        2.44,
        false,
        white
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = size * 0.055);
  }

  @override
  bool shouldRepaint(_DotsPainter old) => (old.round, old.ink, old.faint, old.done) != (round, ink, faint, done);
}
