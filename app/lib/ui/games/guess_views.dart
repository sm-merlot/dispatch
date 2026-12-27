import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/guessing.dart';
import '../../words/tr.dart';

/// Draw and guess: the drawing, what was tried, and a box to guess in.
class DrawingView extends StatelessWidget {
  const DrawingView(this.game, {super.key, required this.guessers, required this.mine, this.onGuess});
  final Drawing game;

  /// Who made each guess, by name.
  final List<String> guessers;
  final bool mine;
  final void Function(String)? onGuess;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 340), child: AspectRatio(aspectRatio: 1, child: SketchView(game.sketch, draws: !mine && !game.found))),
          if (mine) Text(tr('You drew: {0}', [game.word]), style: Theme.of(context).textTheme.titleMedium),
          if (game.tried.isNotEmpty)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (i, guess) in game.tried.indexed)
                  Chip(
                    label: Text('${guessers[i]}: $guess'),
                    visualDensity: VisualDensity.compact,
                    avatar: sameWord(guess, game.word) ? const Icon(Icons.check) : null,
                  ),
              ],
            ),
          if (onGuess case final guess?) GuessField(hint: tr('What is it?'), onGuess: guess),
        ],
      );
}

/// A drawing on its paper.
class SketchView extends StatelessWidget {
  const SketchView(this.sketch, {super.key, this.draws = false});
  final Sketch sketch;

  /// It appears line by line, as it was drawn.
  final bool draws;

  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: tr('A drawing'),
        child: ClipRRect(borderRadius: BorderRadius.circular(12), child: TweenAnimationBuilder(
            tween: Tween(begin: draws && !MediaQuery.disableAnimationsOf(context) ? 0.0 : 1.0, end: 1.0),
            duration: Duration(milliseconds: min(4000, 600 + sketch.points * 8)),
            builder: (_, done, _) => CustomPaint(size: Size.infinite, painter: SketchPainter(sketch.strokes, (sketch.points * done).ceil())),
          ),
        ),
      );
}

class SketchPainter extends CustomPainter {
  const SketchPainter(this.strokes, this.points);
  final List<Stroke> strokes;

  /// How many of them are there already.
  final int points;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF))
      ..scale(size.width / 255, size.height / 255);
    var left = points;
    for (final all in strokes) {
      if (left <= 0) break;
      final s = Stroke(all.colour, all.width, all.points.take(left).toList());
      left -= all.points.length;
      final pen = Paint()
        ..color = Color(Sketch.colours[s.colour])
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = Sketch.widths[s.width];
      Offset at(Point<int> p) => Offset(p.x.toDouble(), p.y.toDouble());
      if (s.points.length == 1) {
        canvas.drawCircle(at(s.points.single), Sketch.widths[s.width] / 2, Paint()..color = pen.color);
        continue;
      }
      // Through the middle of each two points, so that it bends smoothly.
      final path = Path()..moveTo(at(s.points.first).dx, at(s.points.first).dy);
      for (var i = 1; i < s.points.length - 1; i++) {
        final p = at(s.points[i]), middle = (p + at(s.points[i + 1])) / 2;
        path.quadraticBezierTo(p.dx, p.dy, middle.dx, middle.dy);
      }
      path.lineTo(at(s.points.last).dx, at(s.points.last).dy);
      canvas.drawPath(path, pen);
    }
  }

  @override
  bool shouldRepaint(SketchPainter old) => true;
}

class GuessField extends StatefulWidget {
  const GuessField({super.key, required this.hint, required this.onGuess});
  final String hint;
  final void Function(String) onGuess;

  @override
  State<GuessField> createState() => _GuessFieldState();
}

class _GuessFieldState extends State<GuessField> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    widget.onGuess(text);
    _text.clear();
    _focus.requestFocus(); // for the next one
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: TextField(
          controller: _text,
          focusNode: _focus,
          maxLength: Drawing.longest,
          textInputAction: TextInputAction.send,
          onSubmitted: (_) => _send(),
          decoration: InputDecoration(
            hintText: widget.hint,
            counterText: '',
            isDense: true,
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(onPressed: _send, tooltip: tr('Guess'), icon: const Icon(Icons.send)),
          ),
        ),
      );
}
