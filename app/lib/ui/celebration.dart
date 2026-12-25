import 'dart:math';

import 'package:flutter/material.dart';

/// What falls over a chat for a message with [text]: confetti for a party,
/// null for nothing, else the heart in it.
String? celebrates(String text) {
  if (_party.hasMatch(text)) return confetti;
  return _heart.firstMatch(text)?[0];
}

const confetti = '🎉';
final _party = RegExp('🎉|🎊|🥳', unicode: true);
final _heart = RegExp('(?:❤|🩷|🧡|💛|💚|💙|🩵|💜|🤎|🖤|🩶|🤍|💕|💞|💓|💗|💖|💘|💝)\u{FE0F}?', unicode: true);

/// Lies over a chat, and has something fall once for its [newest] message when
/// that just came in.
class Celebration extends StatefulWidget {
  const Celebration({super.key, required this.newest});
  final ({String id, String text, DateTime at})? newest;

  @override
  State<Celebration> createState() => _CelebrationState();
}

class _CelebrationState extends State<Celebration> with SingleTickerProviderStateMixin {
  late final _fall = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));
  String? _what;
  String? _seen;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _look();
  }

  @override
  void didUpdateWidget(Celebration old) {
    super.didUpdateWidget(old);
    _look();
  }

  void _look() {
    final m = widget.newest;
    if (m == null || m.id == _seen) return;
    _seen = m.id;
    if (DateTime.now().difference(m.at).inSeconds.abs() >= 10 || MediaQuery.disableAnimationsOf(context)) return;
    if (celebrates(m.text) case final what?) {
      _what = what;
      _fall.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _fall.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _fall,
          builder: (_, _) => _fall.isAnimating
              ? RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _Falling(_what!, _fall.value)))
              : const SizedBox.expand(),
        ),
      );
}

typedef _Bit = ({double x, double start, double speed, double sway, double turn, double size, Color color});

class _Falling extends CustomPainter {
  _Falling(this.what, this.t);
  final String what;
  final double t;

  static const _colors = [Color(0xFFFF5A5F), Color(0xFFFFB02E), Color(0xFF3EDC97), Color(0xFF4DA3FF), Color(0xFFB57BFF), Color(0xFFFF7AC6)];
  static final _bits = () {
    final r = Random(7);
    return <_Bit>[
      for (var i = 0; i < 70; i++)
        (
          x: r.nextDouble(),
          start: r.nextDouble() * 0.35,
          speed: 0.8 + r.nextDouble() * 0.6,
          sway: r.nextDouble() * 2 * pi,
          turn: (r.nextDouble() - 0.5) * 14,
          size: r.nextDouble(),
          color: _colors[i % _colors.length],
        ),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final hearts = what != confetti;
    // One drawing for all: laying out text is slow.
    final heart = hearts ? (TextPainter(text: TextSpan(text: what, style: const TextStyle(fontSize: 34)), textDirection: TextDirection.ltr)..layout()) : null;
    for (final b in hearts ? _bits.take(28) : _bits) {
      final fallen = (t - b.start) / 0.65 * b.speed;
      if (fallen <= 0 || fallen > 1.1) continue;
      canvas
        ..save()
        ..translate(b.x * size.width + sin(b.sway + fallen * 7) * 18, -30 + fallen * (size.height + 60));
      if (heart != null) {
        canvas
          ..rotate(sin(b.sway + fallen * 6) * 0.35)
          ..scale(0.5 + b.size * 0.7);
        heart.paint(canvas, Offset(-heart.width / 2, -heart.height / 2));
      } else {
        canvas
          ..rotate(b.sway + b.turn * fallen)
          // Turns over as it falls.
          ..scale(1, cos(b.sway + fallen * 18));
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: 6 + b.size * 5, height: 10 + b.size * 5), Paint()..color = b.color);
      }
      canvas.restore();
    }
    heart?.dispose();
  }

  @override
  bool shouldRepaint(_Falling old) => old.t != t || old.what != what;
}

/// Its child pops when it is [fresh], and when [count] goes up.
class Pop extends StatefulWidget {
  const Pop({super.key, required this.fresh, required this.count, required this.child});
  final bool fresh;
  final int count;
  final Widget child;

  @override
  State<Pop> createState() => _PopState();
}

class _PopState extends State<Pop> with SingleTickerProviderStateMixin {
  late final _pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 700), value: 1);
  late final _size = Tween(begin: 0.2, end: 1.0).animate(CurvedAnimation(parent: _pop, curve: Curves.elasticOut));
  bool _shown = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_shown && widget.fresh) _play();
    _shown = true;
  }

  @override
  void didUpdateWidget(Pop old) {
    super.didUpdateWidget(old);
    if (widget.count > old.count) _play();
  }

  void _play() {
    if (!MediaQuery.disableAnimationsOf(context)) _pop.forward(from: 0);
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(scale: _size, child: widget.child);
}
