import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../words/tr.dart';
import 'emoji_picker.dart';

/// What can be behind the emoji: light enough for all of them.
const emojiColors = [
  Color(0xFFFFE08A), Color(0xFFFFC9A3), Color(0xFFFFC2CF), Color(0xFFE3CBFA), //
  Color(0xFFC3D4FF), Color(0xFFB5E6F2), Color(0xFFBFEBC5), Color(0xFFE4E4E8), Color(0xFF3B3F4A),
];

/// Lets the user choose an emoji and a colour behind it. A PNG, or null when
/// they don't.
Future<Uint8List?> chooseEmojiPicture(BuildContext context) async {
  final emoji = await pickEmoji(context);
  if (emoji == null || !context.mounted) return null;
  final color = await showDialog<Color>(context: context, builder: (_) => _Behind(emoji));
  return color == null ? null : emojiPicture(emoji, color);
}

/// [emoji] on [color], as a square.
Future<Uint8List> emojiPicture(String emoji, Color color, {int size = 192}) async {
  // Drawn by itself first: fonts put emojis higher or lower on their line, and
  // only what is there can be put in the middle.
  final room = size * 2;
  final alone = await _draw(room, (canvas) {
    final text = TextPainter(text: TextSpan(text: emoji, style: TextStyle(fontSize: size * 0.8)), textDirection: TextDirection.ltr)..layout();
    text.paint(canvas, Offset((room - text.width) / 2, (room - text.height) / 2));
    text.dispose();
  });
  ui.Image? picture;
  try {
    final part = _drawn((await alone.toByteData())!, room);
    picture = await _draw(size, (canvas) {
      canvas.drawColor(color, BlendMode.src);
      if (part == null) return;
      final by = size * 0.62 / part.longestSide;
      final to = Rect.fromCenter(center: Offset(size / 2, size / 2), width: part.width * by, height: part.height * by);
      canvas.drawImageRect(alone, part, to, Paint()..filterQuality = FilterQuality.medium);
    });
    return (await picture.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  } finally {
    alone.dispose();
    picture?.dispose();
  }
}

Future<ui.Image> _draw(int size, void Function(Canvas) paint) async {
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder));
  final drawing = recorder.endRecording();
  try {
    return await drawing.toImage(size, size);
  } finally {
    drawing.dispose();
  }
}

/// Where something is in a square of bare pixels. Null when it is empty.
Rect? _drawn(ByteData pixels, int side) {
  var (left, top, right, bottom) = (side, side, -1, -1);
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      if (pixels.getUint8((y * side + x) * 4 + 3) < 16) continue;
      left = min(left, x);
      right = max(right, x);
      top = min(top, y);
      bottom = max(bottom, y);
    }
  }
  return right < 0 ? null : Rect.fromLTRB(left.toDouble(), top.toDouble(), right + 1.0, bottom + 1.0);
}

class _Behind extends StatefulWidget {
  const _Behind(this.emoji);
  final String emoji;

  @override
  State<_Behind> createState() => _BehindState();
}

class _BehindState extends State<_Behind> {
  Color _color = emojiColors.first;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      scrollable: true,
      title: Text(tr('Background')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 20,
        children: [
          CircleAvatar(
            radius: 48,
            backgroundColor: _color,
            child: Text(widget.emoji, textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 54, height: 1)),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final (i, c) in emojiColors.indexed)
                Semantics(
                  button: true,
                  selected: c == _color,
                  label: tr('Color {0}', [i + 1]),
                  child: InkResponse(
                    onTap: () => setState(() => _color = c),
                    radius: 24,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(width: c == _color ? 3 : 1, color: c == _color ? scheme.primary : scheme.outlineVariant),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(context, _color), child: Text(tr('Use'))),
      ],
    );
  }
}
