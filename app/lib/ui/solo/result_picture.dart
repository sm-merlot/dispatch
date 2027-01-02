import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../games/daily.dart';
import '../../games/merge.dart';
import '../../games/mines.dart';
import '../../games/snake.dart';
import '../../games/sudoku.dart';
import '../../games/word_duel.dart';
import '../games/playing_card.dart';
import '../games/tokens.dart';
import 'merge_screen.dart';
import 'mines_screen.dart';
import 'snake_screen.dart';

const _paper = Color(0xfffdfbf7), _ink = Color(0xff24202c), _field = Color(0xffe6e1d8), _open = Color(0xfff3efe8), _right = Color(0xff2e8b57);

/// How a game looked at its end, to share: the same colours whatever the theme,
/// and nothing of what others still have to find out.
class ResultPicture {
  const ResultPicture._(this._size, this._paint);
  final Size _size;
  final void Function(Canvas canvas, String? font) _paint;

  static const _margin = 36.0;

  /// The colours of the guesses, without the letters.
  factory ResultPicture.daily(Daily game) {
    const cell = 112.0;
    final columns = game.word.length;
    return ResultPicture._(Size(columns * cell, game.guesses.length * cell), (canvas, _) {
      for (final (y, guess) in game.guesses.indexed) {
        for (final (x, mark) in WordDuel.marks(game.word, guess).indexed) {
          final tile = _tile(x, y, cell);
          canvas.drawRRect(tile, _fill(switch (mark) { Mark.right => suitOf('t'), Mark.near => suitOf('a'), Mark.none => const Color(0xffb9b3aa) }));
          // As in the game: the colour alone doesn't tell.
          if (mark == Mark.near) canvas.drawRRect(tile.deflate(cell * 0.1), _line(Colors.white, cell * 0.05));
        }
      }
    });
  }

  factory ResultPicture.merge(Merge game) {
    const cell = 170.0;
    return ResultPicture._(const Size.square(Merge.side * cell), (canvas, font) {
      for (var c = 0; c < Merge.side * Merge.side; c++) {
        canvas.drawRRect(_tile(c % Merge.side, c ~/ Merge.side, cell), _fill(_field));
      }
      for (final t in game.tiles) {
        final tile = _tile(t.cell % Merge.side, t.cell ~/ Merge.side, cell);
        canvas.drawRRect(tile, _fill(mergeColour(t.value)));
        _write(canvas, '${t.value}', tile.center, cell * 0.4, mergeInk(t.value), font, most: cell * 0.78);
      }
    });
  }

  factory ResultPicture.snake(Snake game) {
    const size = Size(680, 680 * Snake.height / Snake.width);
    return ResultPicture._(size, (canvas, _) => SnakePainter(game, 0, field: _field, line: _open, body: _right).paint(canvas, size));
  }

  factory ResultPicture.mines(Mines game) {
    const cell = 64.0;
    return ResultPicture._(Size(game.width * cell, game.height * cell), (canvas, font) {
      for (var c = 0; c < game.width * game.height; c++) {
        final tile = _tile(c % game.width, c ~/ game.width, cell), open = game.open.contains(c), near = open ? game.near(c) : 0;
        canvas.drawRRect(tile, _fill(c == game.hit ? const Color(0xfff2a59b) : open ? _open : const Color(0xffc9d8ee)));
        final what = game.mines.contains(c) ? '💣' : game.flags.contains(c) ? '🚩' : near > 0 ? '$near' : '';
        if (what.isNotEmpty) _write(canvas, what, tile.center, cell * 0.54, minesColours[near], font);
      }
    });
  }

  /// What was given. What one found is only ticked off: somebody else may want
  /// to solve it.
  factory ResultPicture.sudoku(Sudoku game) {
    const cell = 76.0;
    return ResultPicture._(const Size.square(9 * cell), (canvas, font) {
      for (var c = 0; c < 81; c++) {
        final box = Rect.fromLTWH(c % 9 * cell, c ~/ 9 * cell, cell, cell);
        canvas.drawRect(box, _fill(game.given[c] == 0 ? const Color(0xffbfe3cd) : Colors.white));
        if (game.given[c] != 0) _write(canvas, '${game.given[c]}', box.center, cell * 0.58, _ink, font);
      }
      for (var i = 0; i <= 9; i++) {
        final line = _line(i % 3 == 0 ? _ink : const Color(0xffb9b3aa), i % 3 == 0 ? 5 : 2);
        canvas
          ..drawLine(Offset(i * cell, 0), Offset(i * cell, 9 * cell), line)
          ..drawLine(Offset(0, i * cell), Offset(9 * cell, i * cell), line);
      }
    });
  }

  /// The four kings, which come up last.
  factory ResultPicture.solitaire() {
    const size = Size(680, 400), card = Size(190, 190 / PlayingCard.ratio);
    return ResultPicture._(size, (canvas, font) {
      canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(28)), _fill(const Color(0xff2f7d5b)));
      for (var s = 0; s < 4; s++) {
        final lean = (s - 1.5) * 0.16;
        canvas
          ..save()
          ..translate(size.width / 2, size.height * 2.3)
          ..rotate(lean)
          ..translate(-card.width / 2, -size.height * 2.3 + (size.height - card.height) / 2);
        CardPainter(s * 13 + 12, _ink, font).paint(canvas, card);
        canvas.restore();
      }
    });
  }

  static RRect _tile(int x, int y, double cell) => RRect.fromRectAndRadius(Rect.fromLTWH(x * cell, y * cell, cell, cell).deflate(cell * 0.05), Radius.circular(cell * 0.14));
  static Paint _fill(Color color) => Paint()..color = color;
  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width;

  static void _write(Canvas canvas, String what, Offset middle, double size, Color color, String? font, {double most = double.infinity}) {
    final text = TextPainter(text: TextSpan(text: what, style: TextStyle(fontFamily: font, fontSize: size, height: 1, fontWeight: FontWeight.w800, color: color)), textDirection: TextDirection.ltr)..layout();
    final by = min(1.0, most / text.width);
    canvas
      ..save()
      ..translate(middle.dx, middle.dy)
      ..scale(by);
    text.paint(canvas, Offset(-text.width / 2, -text.height / 2));
    canvas.restore();
    text.dispose();
  }

  /// As a PNG. [font]: the app's.
  Future<Uint8List> png(String? font) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(_paper, BlendMode.src)
      ..translate(_margin, _margin);
    _paint(canvas, font);
    final drawing = recorder.endRecording();
    try {
      final image = await drawing.toImage((_size.width + 2 * _margin).ceil(), (_size.height + 2 * _margin).ceil());
      try {
        return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      drawing.dispose();
    }
  }
}
