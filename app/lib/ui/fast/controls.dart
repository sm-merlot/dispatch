import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../games/brawl.dart';
import 'controller.dart';

/// What it means to steer that way: which of the four directions, and the angle
/// as in [Pressed.angle].
(int, int) wayOf(Offset way) {
  final a = way.direction;
  var press = 0;
  if (cos(a) > 0.42) press |= Press.right;
  if (cos(a) < -0.42) press |= Press.left;
  if (sin(a) < -0.6) press |= Press.up;
  if (sin(a) > 0.6) press |= Press.down;
  return (press, (a / pi * 16).round() % 32 + 1);
}

/// What is pressed now: on the glass, on the keyboard and on a controller.
class Pressed {
  int stick = 0, buttons = 0, keys = 0, _pad = 0, _padWay = 0;

  /// Where the stick points: 1 to 32, from the right over down, or 0.
  int get angle => glass != 0 ? glass : _padAngle;
  int glass = 0, _padAngle = 0;
  int get all => stick | buttons | keys | _pad | _padWay;
  void clear() => glass = _padAngle = stick = buttons = keys = _pad = _padWay = _tapped = 0;

  /// A controller is in use, so what is on the glass is only in the way.
  final padded = ValueNotifier(false);

  /// Let go again before anybody looked: it counts nevertheless.
  int _tapped = 0;
  void push(int now) {
    _tapped |= now & ~buttons;
    buttons = now;
  }

  void pushPad(int now) {
    _tapped |= now & ~_pad;
    _pad = now;
  }

  void steer(int way, int angle) {
    _padWay = way;
    _padAngle = angle;
  }

  /// For the next frame.
  int take() {
    final now = all | _tapped;
    _tapped = 0;
    return now;
  }

  static final _keys = {
    LogicalKeyboardKey.arrowLeft: Press.left,
    LogicalKeyboardKey.arrowRight: Press.right,
    LogicalKeyboardKey.arrowUp: Press.up,
    LogicalKeyboardKey.arrowDown: Press.down,
    LogicalKeyboardKey.space: Press.jump,
  };

  /// By their place, so that they are next to each other on every keyboard.
  static final _places = {
    PhysicalKeyboardKey.keyA: Press.left,
    PhysicalKeyboardKey.keyD: Press.right,
    PhysicalKeyboardKey.keyW: Press.up,
    PhysicalKeyboardKey.keyS: Press.down,
    PhysicalKeyboardKey.keyJ: Press.hit,
    PhysicalKeyboardKey.keyK: Press.special,
    PhysicalKeyboardKey.keyX: Press.hit,
    PhysicalKeyboardKey.keyC: Press.special,
    PhysicalKeyboardKey.keyL: 128,
    PhysicalKeyboardKey.keyV: 128,
    PhysicalKeyboardKey.keyI: 256,
    PhysicalKeyboardKey.keyB: 256,
    PhysicalKeyboardKey.shiftLeft: 512,
    PhysicalKeyboardKey.shiftRight: 512,
  };

  bool key(KeyEvent e) {
    final bit = _keys[e.logicalKey] ?? _places[e.physicalKey];
    if (bit == null) return false;
    e is KeyUpEvent ? keys &= ~bit : keys |= bit;
    return true;
  }
}

/// There are no thumbs on the glass, but keys: they are shown instead.
bool get _computer => switch (defaultTargetPlatform) { TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => true, _ => false };

/// A stick that is wherever the thumb comes down.
class Stick extends StatefulWidget {
  const Stick(this.pressed, {super.key});
  final Pressed pressed;

  @override
  State<Stick> createState() => _StickState();
}

class _StickState extends State<Stick> {
  static const _reach = 46.0;
  Offset? _from, _at;
  int? _finger;

  void _move(PointerEvent e) {
    if (e.pointer != _finger) return;
    final d = e.localPosition - _from!;
    // The middle follows the thumb, so that turning around is quick.
    if (d.distance > _reach) _from = e.localPosition - d / d.distance * _reach;
    final way = e.localPosition - _from!;
    var press = 0, angle = 0;
    if (way.distance > _reach * 0.25) {
      (press, angle) = wayOf(way);
    }
    widget.pressed
      ..stick = press
      ..glass = angle;
    setState(() => _at = e.localPosition);
  }

  void _end(PointerEvent e) {
    if (e.pointer != _finger) return;
    widget.pressed
      ..stick = 0
      ..glass = 0;
    setState(() => _finger = _from = _at = null);
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          widget.pressed.padded.value = false;
          if (_finger != null) return;
          setState(() {
            _finger = e.pointer;
            _from = _at = e.localPosition;
          });
        },
        onPointerMove: _move,
        onPointerUp: _end,
        onPointerCancel: _end,
        child: CustomPaint(size: Size.infinite, painter: _StickPainter(_from, _at)),
      );
}

class _StickPainter extends CustomPainter {
  _StickPainter(this.from, this.at);
  final Offset? from, at;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = from ?? Offset(min(110, size.width / 2), size.height - 90), faint = Colors.white.withValues(alpha: from == null ? 0.28 : 0.45);
    if (_computer && from == null) return _arrows(canvas, middle);
    canvas
      ..drawCircle(middle, 54, Paint()..color = Colors.black.withValues(alpha: 0.14))
      ..drawCircle(middle, 54, Paint()..color = faint..style = PaintingStyle.stroke..strokeWidth = 2.5)
      ..drawCircle(at ?? middle, 25, Paint()..color = faint);
  }

  void _arrows(Canvas canvas, Offset middle) {
    for (final (at, way) in const [(Offset(0, -23), -pi / 2), (Offset(-46, 23), pi), (Offset(0, 23), pi / 2), (Offset(46, 23), 0.0)]) {
      final key = RRect.fromRectAndRadius(Rect.fromCenter(center: middle + at, width: 40, height: 40), const Radius.circular(9));
      canvas
        ..drawRRect(key, Paint()..color = Colors.white.withValues(alpha: 0.26))
        ..drawRRect(key, Paint()..color = Colors.white.withValues(alpha: 0.6)..style = PaintingStyle.stroke..strokeWidth = 2)
        ..drawPath(Path()..addPolygon([for (final a in const [0.0, 2.3, -2.3]) middle + at + Offset.fromDirection(way + a, 9)], true), Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(_StickPainter old) => (old.from, old.at) != (from, at);
}

/// One of up to six, the first for the thumb where it rests. Pale while it
/// isn't [on].
typedef ArenaButton = ({int bit, Pad pad, IconData icon, String label, bool on});

/// A thumb can slide from one to the other.
class Buttons extends StatefulWidget {
  const Buttons(this.pressed, this.all, {super.key});
  final Pressed pressed;
  final List<ArenaButton> all;

  @override
  State<Buttons> createState() => _ButtonsState();
}

class _ButtonsState extends State<Buttons> {
  /// More than four need another order.
  bool get _many => widget.all.length > 4;
  Size get _size => _many ? const Size(286, 186) : const Size(210, 170);
  static const _places = [(at: Offset(108, 118), r: 42.0), (at: Offset(162, 52), r: 38.0), (at: Offset(66, 42), r: 34.0), (at: Offset(34, 106), r: 28.0)];
  static const _manyPlaces = [(at: Offset(186, 136), r: 42.0), (at: Offset(240, 66), r: 38.0), (at: Offset(100, 72), r: 30.0), (at: Offset(166, 44), r: 30.0), (at: Offset(94, 142), r: 36.0), (at: Offset(34, 104), r: 27.0)];
  List<({int bit, Offset at, double r, IconData icon, String label, bool on})> get _all =>
      [for (final (i, b) in widget.all.indexed) (bit: b.bit, at: (_many ? _manyPlaces : _places)[i].at, r: (_many ? _manyPlaces : _places)[i].r, icon: b.icon, label: b.label, on: b.on)];
  static const _keys = {Press.hit: 'J', Press.special: 'K', 128: 'L', 256: 'I', 512: '⇧'};
  final _fingers = <int, int>{};

  void _set(PointerEvent e, {bool up = false}) {
    if (up) {
      _fingers.remove(e.pointer);
    } else {
      // The nearest one, also when it is a little beside it.
      final near = _all.reduce((a, b) => (a.at - e.localPosition).distance - a.r <= (b.at - e.localPosition).distance - b.r ? a : b);
      (near.at - e.localPosition).distance < near.r + 22 ? _fingers[e.pointer] = near.bit : _fingers.remove(e.pointer);
    }
    final now = _fingers.values.fold(0, (a, b) => a | b);
    if (now & ~widget.pressed.buttons != 0) HapticFeedback.selectionClick();
    if (now != widget.pressed.buttons) setState(() => widget.pressed.push(now));
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          widget.pressed.padded.value = false;
          _set(e);
        },
        onPointerMove: _set,
        onPointerUp: (e) => _set(e, up: true),
        onPointerCancel: (e) => _set(e, up: true),
        child: SizedBox.fromSize(
          size: _size,
          child: Stack(
            children: [
              for (final b in _all)
                Positioned.fromRect(
                  rect: Rect.fromCircle(center: b.at, radius: b.r),
                  child: Semantics(
                    button: true,
                    label: b.label,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: widget.pressed.buttons & b.bit != 0 ? 0.6 : 0.26),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.6), width: 2.5),
                      ),
                      child: ExcludeSemantics(
                        child: Opacity(
                          opacity: b.on ? 1 : 0.35,
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(b.icon, color: Colors.white, size: b.r * (_computer ? 0.62 : 0.8)),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: b.r * 0.2),
                          child: FittedBox(fit: BoxFit.scaleDown, child: Text(b.label, style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.1, fontWeight: FontWeight.w800))),
                        ),
                        if (_computer)
                          _keys[b.bit] == null
                              ? const Icon(Icons.space_bar, color: Colors.white, size: 18)
                              : Text(_keys[b.bit]!, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.1, fontWeight: FontWeight.w900)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
}
