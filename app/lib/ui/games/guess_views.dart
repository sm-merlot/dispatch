import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/guessing.dart';
import 'draw_page.dart';
import '../../words/tr.dart';

/// Draw and guess, for who sits at [seat]. Without it one looks on.
class DrawingsView extends StatelessWidget {
  const DrawingsView(this.game, {super.key, required this.seat, required this.names, this.onPlay});
  final Drawings game;
  final int? seat;
  final List<String> names;

  /// Null when there is nothing to do for the user.
  final void Function(String move)? onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), play = onPlay, now = game.now;
    Widget paper(Drawing d, double size, {bool draws = false}) =>
        ConstrainedBox(constraints: BoxConstraints(maxWidth: size), child: AspectRatio(aspectRatio: 1, child: SketchView(d.sketch, key: ValueKey(d.word), draws: draws)));
    // Others see what was guessed only when they are done themselves.
    Widget guesses(Drawing d, bool Function(int seat) shown) => Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (i, tried) in d.tried.indexed)
              if (shown(i))
                for (final (n, guess) in tried.indexed)
                  if (guess != Drawing.passed)
                    Chip(
                      label: Text('${names[i]}: $guess'),
                      visualDensity: VisualDensity.compact,
                      avatar: n == tried.length - 1 && d.foundBy(i) ? const Icon(Icons.check) : null,
                    ),
          ],
        );
    final title = Text(tr('Round {0} of {1}', [min(game.round, game.ofRounds), game.ofRounds]), style: theme.textTheme.bodySmall);
    if (now != null) {
      final guessing = seat != null && play != null, own = seat == now.by, left = guessing ? game.triesLeft(seat!) : 0;
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          // Else it would be gone before the next one is drawn.
          if (game.last case final last? when now.tried.every((t) => t.isEmpty)) Text(_ended(last), textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
          if (guessing)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Flexible(child: Text('${title.data} · ${left == 1 ? tr('Last guess') : tr('{0} guesses left', [left])}')),
                TextButton(onPressed: () => play(game.passes), child: Text(tr('Pass'))),
              ],
            )
          else
            title,
          paper(now, guessing ? 300 : 340, draws: guessing),
          if (own) Text(tr('You drew: {0}', [now.word]), style: theme.textTheme.titleMedium)
          else if (seat != null && !guessing) Text(tr('It was {0}', [now.word]), style: theme.textTheme.titleMedium),
          guesses(now, (i) => !guessing || i == seat),
          if (guessing) GuessField(key: ValueKey(game.count), hint: tr('What is it?'), onGuess: (w) => play(game.says(w))),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        if (game.last case final last?) ...[
          paper(last, play == null ? 260 : 180),
          Text(_ended(last), textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
          guesses(last, (_) => true),
        ],
        if (game.end == null) title,
        if (play != null)
          FilledButton.icon(
            onPressed: () async {
              final made = await Navigator.of(context).push(MaterialPageRoute<String>(fullscreenDialog: true, builder: (_) => DrawPage(game)));
              if (made != null) play(made);
            },
            icon: const Icon(Icons.draw_outlined),
            label: Text(tr('Draw')),
          ),
      ],
    );
  }

  /// What it was, and who got points for it.
  String _ended(Drawing d) {
    final points = [for (final (i, name) in names.indexed) if (game.pointsFor(d, i) case final n when n > 0) '$name +$n'];
    return '${tr('It was {0}', [d.word])}\n${points.isEmpty ? tr('Nobody got it') : points.join(' · ')}';
  }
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
