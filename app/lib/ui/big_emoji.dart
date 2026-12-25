import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../emoji/big.dart';

/// In a chat. It pops in with a wiggle when it is [fresh], and again when it
/// is tapped.
class BigEmojiView extends StatefulWidget {
  const BigEmojiView(this.emoji, {super.key, required this.fresh});
  final BigEmoji emoji;
  final bool fresh;

  @override
  State<BigEmojiView> createState() => _BigEmojiViewState();
}

class _BigEmojiViewState extends State<BigEmojiView> with SingleTickerProviderStateMixin {
  late final _move = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100), value: 1);
  bool _shown = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_shown && widget.fresh) _play();
    _shown = true;
  }

  void _play() {
    if (!MediaQuery.disableAnimationsOf(context)) _move.forward(from: 0);
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: _play,
        child: AnimatedBuilder(
          animation: _move,
          builder: (_, child) {
            final t = _move.value;
            return Transform.rotate(
              // Ever smaller swings.
              angle: 0.28 * sin(t * 5 * pi) * (1 - t),
              child: Transform.scale(scale: 0.4 + 0.6 * Curves.elasticOut.transform(t), child: child),
            );
          },
          child: Text(widget.emoji.text, style: TextStyle(fontSize: widget.emoji.fontSize, height: 1.2), textScaler: TextScaler.noScaling),
        ),
      );
}

/// Grows an emoji above the finger that holds it, and says how large it got
/// when that lets go. Sliding away cancels.
class HoldToGrow extends StatefulWidget {
  const HoldToGrow({super.key, required this.emoji, required this.onSend, required this.child});
  final String emoji;
  final void Function(BigEmoji) onSend;
  final Widget child;

  @override
  State<HoldToGrow> createState() => _HoldToGrowState();
}

class _HoldToGrowState extends State<HoldToGrow> with SingleTickerProviderStateMixin {
  static const _far = 90.0;
  late final _grow = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) HapticFeedback.heavyImpact();
    });
  OverlayEntry? _over;

  int get _size => 1 + (_grow.value * (BigEmoji.most - 1)).round();

  void _start(LongPressStartDetails d) {
    HapticFeedback.selectionClick();
    final overlay = Overlay.of(context, rootOverlay: true);
    final at = (overlay.context.findRenderObject()! as RenderBox).globalToLocal(d.globalPosition);
    _over = OverlayEntry(builder: (_) => _Growing(widget.emoji, _grow, at));
    overlay.insert(_over!);
    _grow.forward(from: 0);
  }

  void _stop({required bool send}) {
    if (_over == null) return;
    final big = BigEmoji(widget.emoji, _size);
    _over!
      ..remove()
      ..dispose();
    _over = null;
    _grow.stop();
    if (send) widget.onSend(big);
  }

  @override
  void dispose() {
    _stop(send: false);
    _grow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onLongPressStart: _start,
        onLongPressMoveUpdate: (d) {
          if (d.offsetFromOrigin.distance > _far) _stop(send: false);
        },
        onLongPressEnd: (_) => _stop(send: true),
        onLongPressCancel: () => _stop(send: false),
        child: widget.child,
      );
}

class _Growing extends StatelessWidget {
  const _Growing(this.emoji, this.grow, this.at);
  final String emoji;
  final AnimationController grow;
  final Offset at;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: CustomSingleChildLayout(
          delegate: _Above(at),
          child: _Shake(
            grow: grow,
            child: AnimatedBuilder(
              animation: grow,
              builder: (_, _) => Text(
                emoji,
                style: TextStyle(
                  inherit: false,
                  fontSize: 30 + (BigEmoji('', BigEmoji.most).fontSize - 30) * Curves.easeOut.transform(grow.value),
                  height: 1.2,
                ),
                textScaler: TextScaler.noScaling,
              ),
            ),
          ),
        ),
      );
}

/// Trembles, the more the closer [grow] is to its end, and goes on after it.
class _Shake extends StatefulWidget {
  const _Shake({required this.grow, required this.child});
  final AnimationController grow;
  final Widget child;

  @override
  State<_Shake> createState() => _ShakeState();
}

class _ShakeState extends State<_Shake> with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 160));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MediaQuery.disableAnimationsOf(context)) _beat.repeat();
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _beat,
        builder: (_, child) => Transform.rotate(
          angle: 0.09 * pow(widget.grow.value, 3) * sin(_beat.value * 2 * pi),
          child: child,
        ),
        child: widget.child,
      );
}

/// Above the finger, within the screen.
class _Above extends SingleChildLayoutDelegate {
  const _Above(this.at);
  final Offset at;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
        (at.dx - child.width / 2).clamp(0, max(0, size.width - child.width)),
        max(0, at.dy - child.height - 24),
      );

  @override
  bool shouldRelayout(_Above old) => old.at != at;
}
