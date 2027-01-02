import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../chat/client.dart';
import '../../games/merge.dart' show Way;
import '../../games/snake.dart';
import '../../sound/sounds.dart';
import '../../words/tr.dart';
import 'result_picture.dart';
import 'solo.dart';

class SnakeScreen extends StatefulWidget {
  const SnakeScreen({super.key, required this.client});
  final ChatClient client;

  @override
  State<SnakeScreen> createState() => _SnakeScreenState();
}

class _SnakeScreenState extends State<SnakeScreen> with WidgetsBindingObserver {
  var _game = Snake();
  Timer? _next;
  int _best = 0, _steps = 0;
  bool _record = false;

  bool get _runs => _next != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(SoloStore.best('snake').then((best) => mounted ? setState(() => _best = best ?? 0) : null));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _next?.cancel();
    super.dispose();
  }

  /// It waits when one looks elsewhere.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed || !_runs) return;
    setState(_stop);
  }

  void _stop() {
    _next?.cancel();
    _next = null;
  }

  void _turn(Way way) {
    if (_game.over) return;
    _game.turn(way);
    if (!_runs) setState(() => _next = Timer(_game.pace, _step));
  }

  void _step() {
    final eaten = _game.eaten;
    _game.step();
    _steps++;
    if (_game.eaten > eaten) {
      unawaited(HapticFeedback.lightImpact());
      sounds.play(Sfx.pop);
    }
    if (_game.over) {
      _stop();
      unawaited(HapticFeedback.heavyImpact());
      sounds.play(Sfx.lose);
      if (_game.eaten > _best) {
        _best = _game.eaten;
        _record = true;
        unawaited(SoloStore.keepBest('snake', _best));
      }
    } else {
      _next = Timer(_game.pace, _step);
    }
    setState(() {});
  }

  void _again() => setState(() {
        _stop();
        _game = Snake();
        _record = false;
      });

  @override
  Widget build(BuildContext context) {
    final game = _game, scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(SoloKind.snake.title),
        actions: [if (_runs) IconButton(onPressed: () => setState(_stop), tooltip: tr('Pause'), icon: const Icon(Icons.pause))],
      ),
      body: SafeArea(
        child: Swipes(
          onWay: _turn,
          on: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              spacing: 12,
              children: [
                Text('🍎 ${game.eaten}   ${tr('Best: {0}', [_best])}', style: Theme.of(context).textTheme.titleMedium),
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: Snake.width / Snake.height,
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: SnakePainter(game, _steps, field: scheme.surfaceContainerHighest, line: scheme.surfaceContainerLow, body: game.over ? scheme.outline : const Color(0xff2e8b57)),
                        ),
                      ),
                    ),
                  ),
                ),
                if (game.over)
                  SoloEnd(
                    tr('Game over'),
                    more: _record ? tr('Your best yet!') : '',
                    onShare: () => shareResult(context, widget.client, SoloKind.snake, '🐍 ${tr('Snake')}: ${game.eaten} 🍎', ResultPicture.snake(game)),
                    onAgain: _again,
                  )
                else if (!_runs)
                  Text(tr('Swipe to steer')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SnakePainter extends CustomPainter {
  SnakePainter(this.game, this.steps, {required this.field, required this.line, required this.body});
  final Snake game;
  final int steps;
  final Color field, line, body;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / Snake.width;
    canvas
      ..clipRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(cell * 0.6)))
      ..drawRect(Offset.zero & size, Paint()..color = field);
    final dark = Paint()..color = line;
    for (var y = 0; y < Snake.height; y++) {
      for (var x = y % 2; x < Snake.width; x += 2) {
        canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), dark);
      }
    }
    Offset at(({int x, int y}) c) => Offset((c.x + 0.5) * cell, (c.y + 0.5) * cell);
    final path = Path()..moveTo(at(game.body.first).dx, at(game.body.first).dy);
    for (final c in game.body.skip(1)) {
      path.lineTo(at(c).dx, at(c).dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = body
        ..style = PaintingStyle.stroke
        ..strokeWidth = cell * 0.72
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    // Two eyes, that look where it goes.
    final head = at(game.body.first);
    final (dx, dy) = switch (game.way) { Way.left => (-1.0, 0.0), Way.right => (1.0, 0.0), Way.up => (0.0, -1.0), Way.down => (0.0, 1.0) };
    for (final side in const [-1, 1]) {
      final eye = head + Offset(dx * 0.12 - dy * 0.18 * side, dy * 0.12 + dx * 0.18 * side) * cell;
      canvas
        ..drawCircle(eye, cell * 0.13, Paint()..color = Colors.white)
        ..drawCircle(eye + Offset(dx, dy) * cell * 0.04, cell * 0.07, Paint()..color = Colors.black);
    }
    final apple = at(game.food);
    canvas
      ..drawCircle(apple, cell * 0.34, Paint()..color = const Color(0xffd9482b))
      ..drawLine(
          apple - Offset(0, cell * 0.28),
          apple - Offset(-cell * 0.1, cell * 0.48),
          Paint()
            ..color = const Color(0xff6b4a2b)
            ..strokeWidth = cell * 0.09
            ..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(SnakePainter old) => old.steps != steps || old.game != game || old.body != body || old.field != field;
}
