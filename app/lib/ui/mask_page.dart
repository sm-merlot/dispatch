import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../words/tr.dart';
import 'pictures.dart' show PictureView;

/// Lets the user paint over the part of [picture] that is to change. Gives back
/// a PNG of the same shape, white there and black where all stays. Null when
/// nothing was marked. Throws what keeps the picture from being read.
Future<Uint8List?> markArea(BuildContext context, Uint8List picture) async {
  final codec = await ui.instantiateImageCodec(picture);
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  try {
    if (!context.mounted) return null;
    return await Navigator.of(context).push(MaterialPageRoute<Uint8List>(fullscreenDialog: true, builder: (_) => MaskPage(image)));
  } finally {
    // The page still shows it while it closes.
    Future.delayed(const Duration(seconds: 1), image.dispose);
  }
}

/// A line of the finger, in parts of the picture's width, also downwards.
class _Line {
  _Line(this.width, this.erases, Offset at) : points = [at];
  final double width;
  final bool erases;
  final List<Offset> points;
}

class MaskPage extends StatefulWidget {
  const MaskPage(this.picture, {super.key});
  final ui.Image picture;

  @override
  State<MaskPage> createState() => _MaskPageState();
}

class _MaskPageState extends State<MaskPage> {
  final _lines = <_Line>[];
  double _width = 0.1;
  bool _erases = false, _inverted = false, _busy = false;

  /// The finger that paints: a second one does nothing.
  int? _finger;

  void _begin(PointerDownEvent e, double size) {
    if (_finger != null || _busy) return;
    _finger = e.pointer;
    setState(() => _lines.add(_Line(_width, _erases, e.localPosition / size)));
  }

  void _move(PointerMoveEvent e, double size) {
    if (e.pointer != _finger) return;
    setState(() => _lines.last.points.add(e.localPosition / size));
  }

  void _end(PointerEvent e) {
    if (e.pointer == _finger) _finger = null;
  }

  Future<void> _done() async {
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final (w, h) = (widget.picture.width, widget.picture.height);
    final scale = 1024 / (w > h ? w : h);
    final size = Size((w * scale).roundToDouble().clamp(1, 1024), (h * scale).roundToDouble().clamp(1, 1024));
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawRect(Offset.zero & size, Paint()..color = _inverted ? Colors.white : Colors.black);
    _paint(canvas, size.width, (erases) => Paint()..color = erases == _inverted ? Colors.white : Colors.black);
    final drawn = recorder.endRecording();
    final image = await drawn.toImage(size.width.toInt(), size.height.toInt());
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    drawn.dispose();
    image.dispose();
    if (navigator.mounted) navigator.pop(png?.buffer.asUint8List());
  }

  void _paint(Canvas canvas, double size, Paint Function(bool erases) paint) => _paintLines(canvas, size, _lines, paint);

  @override
  Widget build(BuildContext context) {
    final marked = _inverted || _lines.any((l) => !l.erases);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Mark an area')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: marked && !_busy ? _done : null, child: Text(tr('Done'))),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(tr('Paint over what is to change. The rest stays as it is.'), textAlign: TextAlign.center),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: widget.picture.width / widget.picture.height,
                    child: LayoutBuilder(
                      builder: (context, box) => Listener(
                        // Not a gesture: nothing on this page is to take it away.
                        behavior: HitTestBehavior.opaque,
                        onPointerDown: (e) => _begin(e, box.maxWidth),
                        onPointerMove: (e) => _move(e, box.maxWidth),
                        onPointerUp: _end,
                        onPointerCancel: _end,
                        child: Semantics(
                          label: tr('Picture'),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RawImage(image: widget.picture, fit: BoxFit.fill),
                              ClipRect(child: CustomPaint(painter: _MarkPainter(_lines, _lines.lastOrNull?.points.length ?? 0, _inverted))),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => setState(() => _erases = !_erases),
                      isSelected: _erases,
                      tooltip: tr('Eraser'),
                      icon: const Icon(Icons.auto_fix_normal_outlined),
                      selectedIcon: const Icon(Icons.auto_fix_normal),
                    ),
                    Expanded(
                      child: Slider(
                        value: _width,
                        min: 0.02,
                        max: 0.3,
                        label: tr('Brush size'),
                        semanticFormatterCallback: (v) => '${tr('Brush size')} ${(v * 100).round()}',
                        onChanged: (v) => setState(() => _width = v),
                      ),
                    ),
                    SizedBox.square(
                      dimension: 40,
                      child: Center(
                        child: Container(
                          width: 6 + 110 * _width,
                          height: 6 + 110 * _width,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: _erases ? null : _markColor, border: Border.all(color: _markColor, width: 2)),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => _inverted = !_inverted);
                      },
                      isSelected: _inverted,
                      tooltip: tr('Swap marked and unmarked'),
                      icon: const Icon(Icons.invert_colors),
                    ),
                    IconButton(
                      onPressed: _lines.isEmpty ? null : () => setState(_lines.removeLast),
                      tooltip: tr('Undo'),
                      icon: const Icon(Icons.undo),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _markColor = Color(0xffff2d95);

void _paintLines(Canvas canvas, double size, List<_Line> lines, Paint Function(bool erases) paint) {
  for (final line in lines) {
    final ink = paint(line.erases)
      ..style = PaintingStyle.stroke
      ..strokeWidth = line.width * size
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()..moveTo(line.points.first.dx * size, line.points.first.dy * size);
    for (final p in line.points) {
      path.lineTo(p.dx * size, p.dy * size);
    }
    canvas.drawPath(path, ink);
  }
}

class _MarkPainter extends CustomPainter {
  // The list is the page's own, and grows: only the numbers tell.
  _MarkPainter(this.lines, this.points, this.inverted) : count = lines.length;
  final List<_Line> lines;
  final int count, points;
  final bool inverted;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.saveLayer(Offset.zero & size, Paint()..color = const Color(0x8c000000));
    if (inverted) canvas.drawRect(Offset.zero & size, Paint()..color = _markColor);
    _paintLines(canvas, size.width, lines, (erases) => Paint()
      ..color = _markColor
      ..blendMode = erases == inverted ? BlendMode.srcOver : BlendMode.clear);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.count != count || old.points != points || old.inverted != inverted;
}

/// A picture that was sent to be changed in a part only, with that part in
/// colour. Without the picture just the part.
class MarkedPicture extends StatelessWidget {
  const MarkedPicture({super.key, required this.mask, this.picture});
  final String mask;
  final String? picture;

  @override
  Widget build(BuildContext context) => Semantics(
        label: tr('Marked area'),
        child: SizedBox.square(
          dimension: 150,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (picture case final url?) PictureView(url, fit: BoxFit.contain, width: 450, bare: true),
              ColorFiltered(
                // Its white as this colour, its black as nothing.
                colorFilter: const ColorFilter.matrix([0, 0, 0, 0, 255, 0, 0, 0, 0, 45, 0, 0, 0, 0, 149, 0.55, 0, 0, 0, 0]),
                child: PictureView(mask, fit: BoxFit.contain, width: 450, bare: true),
              ),
            ],
          ),
        ),
      );
}
