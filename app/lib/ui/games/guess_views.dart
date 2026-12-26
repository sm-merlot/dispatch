import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/guessing.dart';
import '../celebration.dart' show Pop;
import '../../words/tr.dart';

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
          label: tr('{0} of {1} wrong', [game.wrong, Hangman.lives]),
          child: SizedBox(
            width: 150,
            height: 130,
            child: TweenAnimationBuilder(
              key: ValueKey((game.wrong, game.found)),
              tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1.0 : 0.0, end: 1.0),
              duration: Duration(milliseconds: game.found ? 1600 : 450),
              builder: (_, done, _) => CustomPaint(painter: GallowsPainter(game.wrong, scheme.onSurface, scheme.error, done: done, saved: game.found, glad: scheme.primary)),
            ),
          ),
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
                    child: Pop(
                      fresh: false,
                      count: c == null ? 0 : 1,
                      child: Text(
                        c ?? (mine || over ? game.word[i].toUpperCase() : ' '),
                        style: theme.textTheme.titleLarge?.copyWith(color: c == null ? scheme.outline : null, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
            ],
          ),
        ),
        if (game.tried.where((t) => t.length > 1).toList() case final words when words.isNotEmpty && !game.solved)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(tr('Not {0}', [words.join(', ')]), style: theme.textTheme.bodySmall)),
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
            GuessField(hint: tr('The whole word'), onGuess: guess),
          ],
        ],
      ],
    );
  }
}

/// [done]: how much of the last part is drawn. [saved]: the word was found, and
/// the figure jumps next to the gallows in the colour [glad].
class GallowsPainter extends CustomPainter {
  const GallowsPainter(this.wrong, this.wood, this.figure, {this.done = 1, this.saved = false, this.glad});
  final int wrong;
  final Color wood, figure;
  final double done;
  final bool saved;
  final Color? glad;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 150, size.height / 130);
    final pen = Paint()
      ..color = wood
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4;
    void line(int part, double x1, double y1, double x2, double y2) {
      if (wrong < part && !(saved && part > 2)) return;
      final to = part == wrong && !saved ? done : 1.0;
      canvas.drawLine(Offset(x1, y1), Offset.lerp(Offset(x1, y1), Offset(x2, y2), to)!, pen);
    }

    line(0, 20, 124, 100, 124);
    line(1, 40, 124, 40, 8);
    line(1, 40, 8, 95, 8);
    line(1, 40, 30, 60, 8);
    if (!saved) line(2, 95, 8, 95, 22);
    pen.color = saved ? glad ?? figure : figure;
    if (saved) canvas.translate(0, 17 - 16 * sin(done * 3 * pi).abs());
    if (wrong > 2 || saved) {
      canvas.drawArc(Rect.fromCircle(center: const Offset(95, 34), radius: 12), -pi / 2, 2 * pi * (wrong == 3 && !saved ? done : 1), false, pen);
      if (wrong > 3 || saved || done == 1) _face(canvas, pen.color);
    }
    line(4, 95, 46, 95, 84);
    // Up in the air when it is saved.
    line(5, 95, 56, 78, saved ? 42 : 70);
    line(6, 95, 56, 112, saved ? 42 : 70);
    line(7, 95, 84, 80, 106);
    line(8, 95, 84, 110, 106);
  }

  /// More worried with each part.
  void _face(Canvas canvas, Color color) {
    final fine = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.8;
    final lost = wrong >= Hangman.lives && !saved;
    for (final x in [90.5, 99.5]) {
      if (lost) {
        canvas
          ..drawLine(Offset(x - 2, 29), Offset(x + 2, 33), fine)
          ..drawLine(Offset(x + 2, 29), Offset(x - 2, 33), fine);
      } else {
        canvas.drawCircle(Offset(x, 31), 0.8, fine);
      }
    }
    if (saved) {
      canvas.drawArc(const Rect.fromLTRB(89, 31, 101, 41), 0.3, pi - 0.6, false, fine);
    } else if (wrong < 5) {
      canvas.drawLine(const Offset(91.5, 39), const Offset(98.5, 39), fine);
    } else if (lost || wrong < 7) {
      canvas.drawArc(const Rect.fromLTRB(90, 37.5, 100, 45), pi + 0.4, pi - 0.8, false, fine);
    } else {
      canvas.drawOval(const Rect.fromLTRB(92.5, 36.5, 97.5, 42), fine);
    }
  }

  @override
  bool shouldRepaint(GallowsPainter old) => old.wrong != wrong || old.done != done || old.saved != saved || old.wood != wood || old.figure != figure;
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
