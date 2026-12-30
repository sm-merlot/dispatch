import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import '../words/tr.dart';

/// Something drawn on a picture. All places are in the picture's own pixels.
sealed class Mark {
  const Mark(this.color, this.size);
  final Color color;

  /// How thick a line is, or how high a text's letters.
  final double size;
}

class Line extends Mark {
  const Line(this.points, super.color, super.size);
  final List<Offset> points;
}

class Arrow extends Mark {
  const Arrow(this.from, this.to, super.color, super.size);
  final Offset from;
  final Offset to;
}

class Words extends Mark {
  const Words(this.text, this.at, super.color, super.size, {this.turns = 0});
  final String text;

  /// How the picture was turned when it was written, see [Edit].
  final int turns;

  /// Its middle.
  final Offset at;

  /// White or black around the letters, so that they can be read on anything.
  TextPainter _painter({bool edge = false}) => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: size,
            height: 1.15,
            fontWeight: FontWeight.w700,
            color: edge ? null : color,
            foreground: edge
                ? (Paint()
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = size * 0.16
                  ..strokeJoin = StrokeJoin.round
                  ..color = color.computeLuminance() > 0.4 ? Colors.black : Colors.white)
                : null,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout();

  Rect get box {
    final p = _painter();
    final r = Rect.fromCenter(center: at, width: turns.isOdd ? p.height : p.width, height: turns.isOdd ? p.width : p.height);
    p.dispose();
    return r;
  }
}

/// What was done to a picture so far. Last of all it is turned to the right, by
/// so many quarters.
typedef Edit = ({Rect crop, List<Mark> marks, int turns});

void paintMarks(Canvas canvas, List<Mark> marks) {
  for (final m in marks) {
    final pen = Paint()
      ..color = m.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = m.size
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (m) {
      case Line(:final points):
        final path = Path()..moveTo(points.first.dx, points.first.dy);
        // A dot is a line too.
        for (final p in points.length == 1 ? points : points.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, pen);
      case Arrow(:final from, :final to):
        final way = to - from;
        if (way.distance < 1) continue;
        final head = min(way.distance * 0.5, m.size * 5);
        final path = Path()
          ..moveTo(from.dx, from.dy)
          ..lineTo(to.dx, to.dy);
        for (final turn in [-0.55, 0.55]) {
          final end = to - Offset.fromDirection(way.direction + turn, head);
          path
            ..moveTo(to.dx, to.dy)
            ..lineTo(end.dx, end.dy);
        }
        canvas.drawPath(path, pen);
      case Words(:final at):
        canvas
          ..save()
          ..translate(at.dx, at.dy)
          ..rotate(-m.turns * pi / 2);
        for (final edge in [true, false]) {
          final p = m._painter(edge: edge);
          p.paint(canvas, Offset(-p.width / 2, -p.height / 2));
          p.dispose();
        }
        canvas.restore();
    }
  }
}

Future<ui.Image> decodePicture(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

const turnIcon = Icons.rotate_90_degrees_ccw_outlined;

/// [bytes], a quarter to the left.
Future<Uint8List> turnPicture(Uint8List bytes, {required bool png}) async {
  final image = await decodePicture(bytes);
  try {
    return await renderEdit(image, (crop: Offset.zero & Size(image.width.toDouble(), image.height.toDouble()), marks: const [], turns: 3), png: png);
  } finally {
    image.dispose();
  }
}

/// The largest side of an edited picture.
const _most = 2560;

/// The part of [image] in [edit]'s crop with its marks, as a new file: nothing
/// else of the old one, such as where it was taken, goes along. As a JPEG, or
/// a PNG with [png].
Future<Uint8List> renderEdit(ui.Image image, Edit edit, {required bool png}) async {
  final crop = edit.crop;
  final scale = min(1.0, _most / crop.longestSide);
  final (w, h) = (max(1, (crop.width * scale).round()), max(1, (crop.height * scale).round()));
  final recorder = ui.PictureRecorder();
  final odd = edit.turns.isOdd;
  final canvas = Canvas(recorder)
    ..translate((odd ? h : w) / 2, (odd ? w : h) / 2)
    ..rotate(edit.turns * pi / 2)
    ..scale(w / crop.width, h / crop.height)
    ..translate(-crop.center.dx, -crop.center.dy)
    ..drawImage(image, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
  paintMarks(canvas, edit.marks);
  final drawing = recorder.endRecording();
  final done = await drawing.toImage(odd ? h : w, odd ? w : h);
  try {
    if (png) return (await done.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    final raw = (await done.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    return await compute(_jpeg, (raw.buffer.asUint8List(), done.width, done.height));
  } finally {
    drawing.dispose();
    done.dispose();
  }
}

Uint8List _jpeg((Uint8List, int, int) raw) =>
    img.encodeJpg(img.Image.fromBytes(width: raw.$2, height: raw.$3, bytes: raw.$1.buffer, numChannels: 4), quality: 88);

/// Lets the user choose the part of a picture that shows in a round frame.
/// Null when they don't. In the picture's own pixels, a square.
Future<Rect?> chooseSquare(BuildContext context, Uint8List bytes) async {
  final image = await decodePicture(bytes);
  try {
    if (!context.mounted) return null;
    return await Navigator.of(context)
        .push(MaterialPageRoute<Rect>(fullscreenDialog: true, builder: (_) => _SquareScreen(image)));
  } finally {
    // The screen still shows it as it slides away.
    Timer(const Duration(seconds: 1), image.dispose);
  }
}

class _SquareScreen extends StatefulWidget {
  const _SquareScreen(this.image);
  final ui.Image image;

  @override
  State<_SquareScreen> createState() => _SquareScreenState();
}

class _SquareScreenState extends State<_SquareScreen> {
  static const _closest = 6.0;
  late final _size = Size(widget.image.width.toDouble(), widget.image.height.toDouble());
  late Offset _middle = _size.center(Offset.zero);
  double _zoom = 1;
  double _from = 1;

  double get _side => _size.shortestSide / _zoom;

  Rect get _part => Rect.fromCenter(center: _middle, width: _side, height: _side);

  void _to({Offset? middle, double? zoom}) => setState(() {
        _zoom = (zoom ?? _zoom).clamp(1, _closest);
        final (m, half) = (middle ?? _middle, _side / 2);
        // The frame is always full.
        _middle = Offset(m.dx.clamp(half, max(half, _size.width - half)), m.dy.clamp(half, max(half, _size.height - half)));
      });

  @override
  Widget build(BuildContext context) => DarkPage(
        child: Scaffold(
          appBar: AppBar(
            title: Text(tr('Move and zoom')),
            actions: [TextButton(onPressed: () => Navigator.pop(context, _part), child: Text(tr('Done'))), const SizedBox(width: 8)],
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: LayoutBuilder(builder: (context, box) {
                    final frame = max(80.0, box.biggest.shortestSide - 48);
                    return Listener(
                      onPointerSignal: (e) {
                        if (e is PointerScrollEvent) _to(zoom: _zoom * exp(-e.scrollDelta.dy / 300));
                      },
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onScaleStart: (_) => _from = _zoom,
                        onScaleUpdate: (d) =>
                            _to(middle: _middle - d.focalPointDelta * (_side / frame), zoom: d.scale == 1 ? null : _from * d.scale),
                        child: ClipRect(child: CustomPaint(size: Size.infinite, painter: _SquarePainter(widget.image, _part, frame))),
                      ),
                    );
                  }),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                  child: Row(
                    children: [
                      const Icon(Icons.photo_size_select_small),
                      Expanded(
                        child: Slider(
                          value: _zoom,
                          min: 1,
                          max: _closest,
                          semanticFormatterCallback: (v) => tr('Zoom {0}', [v.toStringAsFixed(1)]),
                          onChanged: (v) => _to(zoom: v),
                        ),
                      ),
                      const Icon(Icons.photo_size_select_large),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _SquarePainter extends CustomPainter {
  const _SquarePainter(this.image, this.part, this.frame);
  final ui.Image image;
  final Rect part;
  final double frame;

  @override
  void paint(Canvas canvas, Size size) {
    final hole = Rect.fromCenter(center: size.center(Offset.zero), width: frame, height: frame);
    canvas
      ..save()
      ..translate(hole.left, hole.top)
      ..scale(frame / part.width)
      ..translate(-part.left, -part.top)
      ..drawImage(image, Offset.zero, Paint()..filterQuality = FilterQuality.medium)
      ..restore()
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addOval(hole),
        Paint()..color = Colors.black.withValues(alpha: 0.6),
      )
      ..drawOval(
          hole,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_SquarePainter old) => old.part != part || old.frame != frame || old.image != image;
}

/// Colours that let a picture come out, in every theme.
class DarkPage extends StatelessWidget {
  const DarkPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
        data: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Theme.of(context).colorScheme.primary, brightness: Brightness.dark)
              .copyWith(surface: Colors.black),
        ),
        child: child,
      );
}

/// Lets the user cut a picture to size, turn it and draw on it, with [tool] at
/// hand. The new file, or null when they changed nothing.
Future<Uint8List?> editPicture(BuildContext context, Uint8List bytes, {required bool png, EditTool tool = EditTool.pen}) async {
  final image = await decodePicture(bytes);
  try {
    if (!context.mounted) return null;
    final edit = await Navigator.of(context)
        .push(MaterialPageRoute<Edit>(fullscreenDialog: true, builder: (_) => _EditScreen(image, tool)));
    return edit == null ? null : await renderEdit(image, edit, png: png);
  } finally {
    Timer(const Duration(seconds: 1), image.dispose);
  }
}

enum EditTool {
  crop('Crop', Icons.crop),
  pen('Pen', Icons.draw_outlined),
  arrow('Arrow', Icons.arrow_outward),
  words('Text', Icons.title);

  const EditTool(this._label, this.icon);
  final String _label;
  String get label => tr(_label);
  final IconData icon;
}

const _inks = {
  'Red': Color(0xFFFF3B30),
  'Yellow': Color(0xFFFFCC00),
  'Green': Color(0xFF34C759),
  'Blue': Color(0xFF0A84FF),
  'White': Colors.white,
  'Black': Colors.black,
};

class _EditScreen extends StatefulWidget {
  const _EditScreen(this.image, this.tool);
  final ui.Image image;
  final EditTool tool;

  @override
  State<_EditScreen> createState() => _EditScreenState();
}

class _EditScreenState extends State<_EditScreen> {
  late final _all = Offset.zero & Size(widget.image.width.toDouble(), widget.image.height.toDouble());
  late Edit _edit = (crop: _all, marks: const [], turns: 0);
  final _before = <Edit>[];
  late EditTool _tool = widget.tool;
  Color _ink = _inks.values.first;

  /// What a finger is doing now: the text it moves, or the sides of the crop.
  int? _moving;
  ({bool left, bool top, bool right, bool bottom})? _sides;
  Offset _last = Offset.zero;

  void _start(Edit now) {
    _before.add(_edit);
    _edit = now;
  }

  Edit _with(Mark m) => (crop: _edit.crop, marks: [..._edit.marks, m], turns: _edit.turns);

  Edit _swap(int i, Mark m) => (crop: _edit.crop, marks: [..._edit.marks]..[i] = m, turns: _edit.turns);

  int? _wordsAt(Offset p, double near) {
    final i = _edit.marks.lastIndexWhere((m) => m is Words && m.box.inflate(near).contains(p));
    return i < 0 ? null : i;
  }

  void _down(Offset p, double scale) {
    _last = p;
    setState(() {
      switch (_tool) {
        case EditTool.pen:
          _start(_with(Line([p], _ink, 5 / scale)));
        case EditTool.arrow:
          _start(_with(Arrow(p, p, _ink, 5 / scale)));
        case EditTool.words:
          _moving = _wordsAt(p, 12 / scale);
          if (_moving != null) _start(_edit);
        case EditTool.crop:
          final (c, near) = (_edit.crop, 32 / scale);
          bool by(double a, double b) => (a - b).abs() < near;
          if (!c.inflate(near).contains(p)) return;
          final (left, top) = (by(p.dx, c.left), by(p.dy, c.top));
          final sides = (left: left, top: top, right: !left && by(p.dx, c.right), bottom: !top && by(p.dy, c.bottom));
          // In the middle it moves as a whole.
          _sides = left || top || sides.right || sides.bottom ? sides : (left: true, top: true, right: true, bottom: true);
          _start(_edit);
      }
    });
  }

  void _move(Offset p, double scale) {
    final by = p - _last;
    _last = p;
    setState(() {
      switch (_tool) {
        case EditTool.pen || EditTool.arrow:
          final i = _edit.marks.length - 1;
          switch (_edit.marks.lastOrNull) {
            case Line(:final points, :final color, :final size) when _tool == EditTool.pen:
              _edit = _swap(i, Line([...points, p], color, size));
            case Arrow(:final from, :final color, :final size) when _tool == EditTool.arrow:
              _edit = _swap(i, Arrow(from, p, color, size));
            default:
          }
        case EditTool.words:
          if (_moving case final i?) {
            final w = _edit.marks[i] as Words;
            _edit = _swap(i, Words(w.text, w.at + by, w.color, w.size, turns: w.turns));
          }
        case EditTool.crop:
          final s = _sides;
          if (s == null) return;
          final c = _edit.crop;
          final Rect now;
          if (s.left && s.right) {
            now = c.shift(Offset(by.dx.clamp(-c.left, _all.right - c.right), by.dy.clamp(-c.top, _all.bottom - c.bottom)));
          } else {
            // No smaller than a finger can take hold of.
            final least = min(64 / scale, _all.shortestSide);
            now = Rect.fromLTRB(
              s.left ? p.dx.clamp(0, max(0, c.right - least)) : c.left,
              s.top ? p.dy.clamp(0, max(0, c.bottom - least)) : c.top,
              s.right ? p.dx.clamp(min(_all.right, c.left + least), _all.right) : c.right,
              s.bottom ? p.dy.clamp(min(_all.bottom, c.top + least), _all.bottom) : c.bottom,
            );
          }
          _edit = (crop: now, marks: _edit.marks, turns: _edit.turns);
      }
    });
  }

  void _up() {
    _moving = null;
    _sides = null;
    // A tap that moved nothing is nothing to undo.
    if (_before.lastOrNull == _edit) setState(_before.removeLast);
  }

  Future<void> _write(Offset p, double scale) async {
    final field = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Text')),
        content: TextField(
          controller: field,
          autofocus: true,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(context, field.text.trim()), child: Text(tr('Add'))),
        ],
      ),
    );
    if (text == null || text.isEmpty || !mounted) return;
    setState(() => _start(_with(Words(text, p, _ink, 28 / scale, turns: _edit.turns))));
  }

  @override
  Widget build(BuildContext context) => DarkPage(
        child: Scaffold(
          appBar: AppBar(
            leading: const CloseButton(),
            actions: [
              IconButton(
                onPressed: _before.isEmpty ? null : () => setState(() => _edit = _before.removeLast()),
                tooltip: tr('Undo'),
                icon: const Icon(Icons.undo),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, _before.isEmpty ? null : _edit),
                child: Text(tr('Done')),
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: LayoutBuilder(builder: (context, box) {
                    // A finger can take hold of an edge from outside too.
                    final room = (Offset.zero & box.biggest).deflate(20);
                    final shown = _tool == EditTool.crop ? _all : _edit.crop;
                    final turned = _edit.turns.isOdd ? shown.size.flipped : shown.size;
                    final scale = min(room.width / turned.width, room.height / turned.height);
                    Offset inside(Offset p) {
                      final d = (p - room.center) / scale;
                      return shown.center +
                          switch (_edit.turns) {
                            1 => Offset(d.dy, -d.dx),
                            2 => -d,
                            3 => Offset(-d.dy, d.dx),
                            _ => d,
                          };
                    }

                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      dragStartBehavior: DragStartBehavior.down,
                      onPanStart: (d) => _down(inside(d.localPosition), scale),
                      onPanUpdate: (d) => _move(inside(d.localPosition), scale),
                      onPanEnd: (_) => _up(),
                      onPanCancel: _up,
                      onTapUp: _tool != EditTool.words ? null : (d) => unawaited(_write(inside(d.localPosition), scale)),
                      child: CustomPaint(
                        key: const ValueKey('picture'),
                        size: Size.infinite,
                        painter: _EditPainter(widget.image, _edit, shown, scale, room.center, cropping: _tool == EditTool.crop),
                      ),
                    );
                  }),
                ),
                SizedBox(
                  height: 48,
                  child: _tool == EditTool.crop
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 16,
                          children: [
                            Flexible(child: Text(tr('Drag the edges'))),
                            TextButton.icon(
                              onPressed: () => setState(() => _start((crop: _edit.crop, marks: _edit.marks, turns: (_edit.turns + 3) % 4))),
                              icon: const Icon(turnIcon),
                              label: Text(tr('Rotate')),
                            ),
                          ],
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (final MapEntry(:key, value: c) in _inks.entries)
                              IconButton(
                                onPressed: () => setState(() => _ink = c),
                                tooltip: tr(key),
                                isSelected: c == _ink,
                                icon: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: c,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: c == _ink ? Colors.white : Colors.white38, width: c == _ink ? 3 : 1),
                                  ),
                                  child: c == _ink ? Icon(Icons.check, size: 16, color: c.computeLuminance() > 0.4 ? Colors.black : Colors.white) : null,
                                ),
                              ),
                          ],
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  child: SegmentedButton<EditTool>(
                    showSelectedIcon: false,
                    segments: [
                      for (final t in EditTool.values)
                        ButtonSegment(
                          value: t,
                          label: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(mainAxisSize: MainAxisSize.min, spacing: 2, children: [Icon(t.icon, size: 20), Text(t.label, maxLines: 1)]),
                          ),
                        ),
                    ],
                    selected: {_tool},
                    onSelectionChanged: (s) => setState(() => _tool = s.first),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _EditPainter extends CustomPainter {
  const _EditPainter(this.image, this.edit, this.shown, this.scale, this.middle, {required this.cropping});
  final ui.Image image;
  final Edit edit;
  final Rect shown;
  final double scale;
  final Offset middle;
  final bool cropping;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..rotate(edit.turns * pi / 2)
      ..save()
      ..scale(scale)
      ..translate(-shown.center.dx, -shown.center.dy)
      ..clipRect(shown)
      ..drawImage(image, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    paintMarks(canvas, edit.marks);
    canvas.restore();
    if (cropping) _paintCrop(canvas);
    canvas.restore();
  }

  void _paintCrop(Canvas canvas) {
    final corner = -shown.size.center(Offset.zero) * scale;
    final c = (edit.crop.topLeft * scale + corner) & edit.crop.size * scale;
    canvas
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(corner & shown.size * scale)
          ..addRect(c),
        Paint()..color = Colors.black.withValues(alpha: 0.6),
      )
      ..drawRect(
          c,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5);
    final grip = Paint()
      ..color = Colors.white
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final (corner, x, y) in [(c.topLeft, 1, 1), (c.topRight, -1, 1), (c.bottomLeft, 1, -1), (c.bottomRight, -1, -1)]) {
      canvas
        ..drawLine(corner, corner + Offset(18.0 * x, 0), grip)
        ..drawLine(corner, corner + Offset(0, 18.0 * y), grip);
    }
  }

  @override
  bool shouldRepaint(_EditPainter old) => old.edit != edit || old.shown != shown || old.scale != scale || old.middle != middle || old.cropping != cropping;
}
