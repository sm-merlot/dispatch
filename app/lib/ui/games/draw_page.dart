import 'dart:math' show Point;

import 'package:flutter/material.dart';

import '../../games/game.dart' show Level;
import '../../games/guessing.dart';
import '../../words/tr.dart';
import 'guess_views.dart' show SketchView;

/// Somewhere to draw, with a word to draw. Gives back the move that is.
class DrawPage extends StatefulWidget {
  const DrawPage(this.game, {super.key});
  final Drawings game;

  @override
  State<DrawPage> createState() => _DrawPageState();
}

class _DrawPageState extends State<DrawPage> {
  Level _level = Level.easy;

  /// One for each, and no other: the fun is in drawing what one was given.
  late final _words = {for (final l in Level.values) l: tr(widget.game.wordFor(l))};
  final _strokes = <Stroke>[];
  int _colour = 0, _width = 1;

  bool get _full => Sketch(_strokes).points >= Sketch.most;

  Point<int> _at(Offset at, double size) => Point((at.dx / size * 255).round().clamp(0, 255), (at.dy / size * 255).round().clamp(0, 255));

  void _begin(Offset at, double size) {
    if (_full) return;
    setState(() => _strokes.add(Stroke(_colour, _width, [_at(at, size)])));
  }

  void _move(Offset at, double size) {
    if (_strokes.isEmpty || _full) return;
    final p = _at(at, size), points = _strokes.last.points;
    // Closer together they only make the message longer.
    if (points.last.squaredDistanceTo(p) < 5) return;
    setState(() => points.add(p));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final word = _words[_level]!, ready = _strokes.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Draw')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: ready ? () => Navigator.of(context).pop(widget.game.draws(_level, word, Sketch([..._strokes]))) : null, child: Text(tr('Send'))),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                spacing: 12,
                children: [
                  SegmentedButton<Level>(
                    showSelectedIcon: false,
                    segments: [for (final l in Level.values) ButtonSegment(value: l, label: Text('${l.title} +${l.index + 1}'))],
                    selected: {_level},
                    // What is begun is a drawing of this word.
                    onSelectionChanged: _strokes.isNotEmpty ? null : (l) => setState(() => _level = l.single),
                  ),
                  Text(word, style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
                  Expanded(
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: LayoutBuilder(
                          builder: (context, box) => Listener(
                            // Not a gesture: nothing on this page is to take it away.
                            onPointerDown: (e) => _begin(e.localPosition, box.maxWidth),
                            onPointerMove: (e) => _move(e.localPosition, box.maxWidth),
                            child: DecoratedBox(
                              position: DecorationPosition.foreground,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: scheme.outlineVariant)),
                              child: SketchView(Sketch(_strokes)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_full) Text(tr('That\'s all that fits.')),
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      for (final (i, c) in Sketch.colours.indexed)
                        Semantics(
                          button: true,
                          selected: i == _colour,
                          label: [tr('Black'), tr('Red'), tr('Orange'), tr('Yellow'), tr('Green'), tr('Blue'), tr('Purple'), tr('Brown'), tr('White')][i],
                          child: InkResponse(
                            onTap: () => setState(() => _colour = i),
                            radius: 22,
                            child: Container(
                              width: 30,
                              height: 30,
                              margin: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Color(c),
                                shape: BoxShape.circle,
                                border: Border.all(color: i == _colour ? scheme.primary : scheme.outlineVariant, width: i == _colour ? 4 : 1),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final (i, name) in [tr('Thin'), tr('Medium'), tr('Thick')].indexed)
                        IconButton(
                          onPressed: () => setState(() => _width = i),
                          isSelected: i == _width,
                          tooltip: name,
                          style: IconButton.styleFrom(backgroundColor: i == _width ? scheme.secondaryContainer : null),
                          icon: Icon(Icons.circle, size: 7.0 + 7 * i),
                        ),
                      const SizedBox(width: 24),
                      IconButton(
                        onPressed: _strokes.isEmpty ? null : () => setState(_strokes.removeLast),
                        tooltip: tr('Undo'),
                        icon: const Icon(Icons.undo),
                      ),
                      IconButton(
                        onPressed: _strokes.isEmpty ? null : () => setState(_strokes.clear),
                        tooltip: tr('Start again'),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
