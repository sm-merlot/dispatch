import 'dart:async';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../words/tr.dart';

/// Like 0:07.5.
String trimTime(double ms) {
  final s = ms / 1000;
  return '${s ~/ 60}:${(s % 60).toStringAsFixed(1).padLeft(4, '0')}';
}

enum _Grip { start, end, place }

/// A video as a strip of [frames] between two lines, which cut off what is
/// outside them. What is under a finger shows above the strip.
class TrimBar extends StatefulWidget {
  const TrimBar({super.key, required this.player, required this.frames, required this.part, required this.onPart});

  /// Ready to play.
  final VideoPlayerController player;
  final List<Uint8List> frames;

  /// In milliseconds.
  final RangeValues part;
  final ValueChanged<RangeValues> onPart;

  /// No shorter than this.
  static const least = 500.0;

  @override
  State<TrimBar> createState() => _TrimBarState();
}

class _TrimBarState extends State<TrimBar> {
  static const _side = 24.0, _height = 52.0;
  double get _all => max(1, widget.player.value.duration.inMilliseconds.toDouble());

  _Grip? _held;

  /// Where the finger is in the video.
  double _at = 0;

  double? _next;
  bool _seeking = false;

  /// One at a time, and then the newest: a finger is faster than a video.
  Future<void> _seek(double ms) async {
    _next = ms;
    if (_seeking) return;
    _seeking = true;
    try {
      while (mounted && _next != null) {
        final to = _next!;
        _next = null;
        await widget.player.seekTo(Duration(milliseconds: to.round()));
      }
    } finally {
      _seeking = false;
    }
  }

  void _move(_Grip grip, double ms) {
    final RangeValues(:start, :end) = widget.part;
    final least = min(TrimBar.least, _all);
    final double to = switch (grip) {
      _Grip.start => ms.clamp(0.0, max(0.0, end - least)).toDouble(),
      _Grip.end => ms.clamp(min(_all, start + least), _all).toDouble(),
      _Grip.place => ms.clamp(start, end).toDouble(),
    };
    setState(() => _at = to);
    // At the very end there is no picture.
    unawaited(_seek(min(to, _all - 50)));
    if (grip == _Grip.start) widget.onPart(RangeValues(to, end));
    if (grip == _Grip.end) widget.onPart(RangeValues(start, to));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final width = box.maxWidth - 2 * _side;
        double x(double ms) => _side + width * (ms / _all).clamp(0, 1);
        double ms(double x) => (x - _side) / width * _all;
        final RangeValues(:start, :end) = widget.part;

        _Grip gripAt(double at) {
          final (a, b) = ((at - x(start)).abs(), (at - x(end)).abs());
          if (min(a, b) > 28) return _Grip.place;
          // Close together, each is taken from its own side.
          return a == b ? (at < x(start) ? _Grip.start : _Grip.end) : (a < b ? _Grip.start : _Grip.end);
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: (d) {
            if (gripAt(d.localPosition.dx) == _Grip.place) unawaited(_seek(ms(d.localPosition.dx).clamp(start, end)));
          },
          onHorizontalDragStart: (d) {
            unawaited(widget.player.pause());
            _held = gripAt(d.localPosition.dx);
            _move(_held!, _held == _Grip.place ? ms(d.localPosition.dx) : (_held == _Grip.start ? start : end));
          },
          onHorizontalDragUpdate: (d) => _move(_held!, ms(d.localPosition.dx)),
          onHorizontalDragEnd: (_) => setState(() => _held = null),
          onHorizontalDragCancel: () => setState(() => _held = null),
          child: SizedBox(
            height: _height + 16,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: _side,
                  right: _side,
                  top: 8,
                  height: _height,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: ColoredBox(
                      color: Colors.white12,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final f in widget.frames)
                            Expanded(
                              child: Image.memory(f,
                                  fit: BoxFit.cover, gaplessPlayback: true, excludeFromSemantics: true, errorBuilder: (_, _, _) => const SizedBox()),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                for (final (from, to) in [(_side, x(start)), (x(end), _side + width)])
                  Positioned(left: from, width: max(0, to - from), top: 8, height: _height, child: const ColoredBox(color: Color(0xB3000000))),
                if (_held == null || _held == _Grip.place)
                  ValueListenableBuilder(
                    valueListenable: widget.player,
                    builder: (_, v, _) => Positioned(
                      left: x((_held == null ? v.position.inMilliseconds.toDouble() : _at).clamp(start, end)) - 1,
                      width: 2,
                      top: 8,
                      height: _height,
                      child: const ColoredBox(color: Colors.white70),
                    ),
                  ),
                for (final (grip, at) in [(_Grip.start, start), (_Grip.end, end)])
                  Positioned(
                    left: x(at) - 12,
                    width: 24,
                    top: 0,
                    bottom: 0,
                    child: _Line(
                      label: grip == _Grip.start ? tr('Start') : tr('End'),
                      at: at,
                      all: _all,
                      onStep: (by) {
                        unawaited(widget.player.pause());
                        _move(grip, at + by * 100);
                      },
                    ),
                  ),
                if (_held != null) _bubble(x(_at), box.maxWidth),
              ],
            ),
          ),
        );
      });

  Widget _bubble(double x, double room) {
    final shape = widget.player.value.aspectRatio;
    final size = shape >= 1 ? Size(150, 150 / shape) : Size(120 * shape, 120);
    return Positioned(
      left: (x - size.width / 2).clamp(4, max(4, room - size.width - 4)),
      bottom: _height + 20,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 8)],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.fromSize(size: size, child: VideoPlayer(widget.player)),
              Padding(padding: const EdgeInsets.all(2), child: Text(trimTime(_at), style: const TextStyle(color: Colors.white, fontSize: 12))),
            ],
          ),
        ),
      ),
    );
  }
}

/// One end of the part. With the keyboard, the arrows move it.
class _Line extends StatefulWidget {
  const _Line({required this.label, required this.at, required this.all, required this.onStep});
  final String label;

  /// In milliseconds.
  final double at;
  final double all;
  final void Function(int by) onStep;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Semantics(
        slider: true,
        label: widget.label,
        value: trimTime(widget.at),
        increasedValue: trimTime(min(widget.at + 500, widget.all)),
        decreasedValue: trimTime(max(widget.at - 500, 0)),
        onIncrease: () => widget.onStep(5),
        onDecrease: () => widget.onStep(-5),
        child: Focus(
          onFocusChange: (on) => setState(() => _focused = on),
          onKeyEvent: (_, e) {
            final by = switch (e.logicalKey) {
              LogicalKeyboardKey.arrowLeft => -1,
              LogicalKeyboardKey.arrowRight => 1,
              _ => 0,
            };
            if (by == 0 || e is KeyUpEvent) return KeyEventResult.ignored;
            widget.onStep(by);
            return KeyEventResult.handled;
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeLeftRight,
            child: Center(
              child: Container(
                width: _focused ? 6 : 4,
                decoration: BoxDecoration(
                  color: _focused ? Theme.of(context).colorScheme.primary : Colors.white,
                  borderRadius: BorderRadius.circular(3),
                  boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 3)],
                ),
              ),
            ),
          ),
        ),
      );
}
