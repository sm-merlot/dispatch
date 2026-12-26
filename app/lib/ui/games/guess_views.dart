import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/guessing.dart';

/// Hangman: the drawing so far, the word, and the letters to try.
class HangmanView extends StatelessWidget {
  const HangmanView(this.game, {super.key, required this.mine, this.onGuess});
  final Hangman game;

  /// The user set the word.
  final bool mine;

  /// Null when there is nothing to guess.
  final void Function(String)? onGuess;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final over = game.found || game.lost;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: '${game.wrong} of ${Hangman.lives} wrong',
          child: SizedBox(width: 150, height: 130, child: CustomPaint(painter: GallowsPainter(game.wrong, scheme.onSurface, scheme.error))),
        ),
        const SizedBox(height: 10),
        Semantics(
          label: [for (final c in game.shown) c ?? 'blank'].join(' '),
          excludeSemantics: true,
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 5,
            runSpacing: 6,
            children: [
              for (final (i, c) in game.shown.indexed)
                if (c == ' ')
                  const SizedBox(width: 14)
                else
                  Container(
                    width: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(width: 2, color: scheme.onSurface))),
                    child: Text(
                      c ?? (mine || over ? game.word[i].toUpperCase() : ' '),
                      style: theme.textTheme.titleLarge?.copyWith(color: c == null ? scheme.outline : null, fontWeight: FontWeight.w600),
                    ),
                  ),
            ],
          ),
        ),
        if (game.tried.where((t) => t.length > 1).toList() case final words when words.isNotEmpty && !game.solved)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('Not ${words.join(', ')}', style: theme.textTheme.bodySmall)),
        if (!over) ...[
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final letter in Hangman.alphabet)
                SizedBox(
                  width: 36,
                  height: 40,
                  child: Material(
                    color: !game.tried.contains(letter)
                        ? scheme.surfaceContainerHighest
                        : game.has(letter) ? scheme.primaryContainer : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: onGuess == null || game.tried.contains(letter) ? null : () => onGuess!(letter),
                      child: Center(
                        child: Text(letter, style: theme.textTheme.titleMedium?.copyWith(color: game.tried.contains(letter) && !game.has(letter) ? scheme.outlineVariant : null)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (onGuess case final guess?) ...[
            const SizedBox(height: 10),
            GuessField(hint: 'The whole word', onGuess: guess),
          ],
        ],
      ],
    );
  }
}

class GallowsPainter extends CustomPainter {
  const GallowsPainter(this.wrong, this.wood, this.figure);
  final int wrong;
  final Color wood, figure;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 150, size.height / 130);
    final pen = Paint()
      ..color = wood
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    void line(double x1, double y1, double x2, double y2) => canvas.drawLine(Offset(x1, y1), Offset(x2, y2), pen);
    line(20, 124, 100, 124);
    if (wrong > 0) {
      line(40, 124, 40, 8);
      line(40, 8, 95, 8);
      line(40, 30, 60, 8);
    }
    if (wrong > 1) line(95, 8, 95, 22);
    pen.color = figure;
    if (wrong > 2) canvas.drawCircle(const Offset(95, 34), 12, pen);
    if (wrong > 3) line(95, 46, 95, 84);
    if (wrong > 4) line(95, 56, 78, 70);
    if (wrong > 5) line(95, 56, 112, 70);
    if (wrong > 6) line(95, 84, 80, 106);
    if (wrong > 7) line(95, 84, 110, 106);
  }

  @override
  bool shouldRepaint(GallowsPainter old) => old.wrong != wrong || old.wood != wood || old.figure != figure;
}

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
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 340), child: AspectRatio(aspectRatio: 1, child: SketchView(game.sketch))),
          if (mine) Text('You drew: ${game.word}', style: Theme.of(context).textTheme.titleMedium),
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
          if (onGuess case final guess?) GuessField(hint: 'What is it?', onGuess: guess),
        ],
      );
}

/// A drawing on its paper.
class SketchView extends StatelessWidget {
  const SketchView(this.sketch, {super.key});
  final Sketch sketch;

  @override
  Widget build(BuildContext context) => Semantics(
        image: true,
        label: 'A drawing',
        child: ClipRRect(borderRadius: BorderRadius.circular(12), child: CustomPaint(size: Size.infinite, painter: SketchPainter(sketch.strokes))),
      );
}

class SketchPainter extends CustomPainter {
  const SketchPainter(this.strokes);
  final List<Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF))
      ..scale(size.width / 255, size.height / 255);
    for (final s in strokes) {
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
            suffixIcon: IconButton(onPressed: _send, tooltip: 'Guess', icon: const Icon(Icons.send)),
          ),
        ),
      );
}
