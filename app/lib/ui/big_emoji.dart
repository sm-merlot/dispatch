import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../emoji/big.dart';

/// In a chat. When it is [fresh] it pops in with a wiggle, or slides in from the
/// finger that held it. It pops again when it is tapped.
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

  /// Still on its way here.
  bool _coming = false;

  /// Slid in: it only wiggles.
  bool _slid = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_shown && widget.fresh) {
      if (_Flight.claim(widget.emoji) case final flight?) {
        _coming = true;
        // Its place is known once it was laid out.
        WidgetsBinding.instance.addPostFrameCallback((_) => flight.land(_where, _landed));
      } else {
        _play();
      }
    }
    _shown = true;
  }

  Rect? _where() {
    final box = mounted ? context.findRenderObject() : null;
    return box is RenderBox && box.attached && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
  }

  void _landed() {
    if (!mounted) return;
    setState(() {
      _coming = false;
      _slid = true;
    });
    _play();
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
        onTap: () {
          _slid = false;
          _play();
        },
        child: Visibility.maintain(
          visible: !_coming,
          child: AnimatedBuilder(
          animation: _move,
          builder: (_, child) {
            final t = _move.value;
            return Transform.rotate(
              // Ever smaller swings.
              angle: 0.28 * sin(t * 5 * pi) * (1 - t),
              child: Transform.scale(scale: _slid ? 1 : 0.4 + 0.6 * Curves.elasticOut.transform(t), child: child),
            );
          },
          child: DrawnEmoji(widget.emoji.text, fontSize: widget.emoji.fontSize),
          ),
        ),
      );
}

/// Tells what is held in [child] where it will go: just above what has the key
/// [above].
class EmojiLanding extends InheritedWidget {
  const EmojiLanding({super.key, required this.above, required super.child});
  final GlobalKey above;

  @override
  bool updateShouldNotify(EmojiLanding old) => old.above != above;
}

/// Grows an emoji above the finger that holds it, which drifts towards its
/// place in the chat, and says how large it got when that lets go. Sliding away
/// cancels.
class HoldToGrow extends StatefulWidget {
  const HoldToGrow({super.key, required this.emoji, required this.onSend, required this.child});
  final String emoji;
  final void Function(BigEmoji) onSend;
  final Widget child;

  @override
  State<HoldToGrow> createState() => _HoldToGrowState();
}

class _HoldToGrowState extends State<HoldToGrow> {
  static const _far = 90.0;
  _Flight? _flight;

  void _start(LongPressStartDetails d) {
    HapticFeedback.selectionClick();
    final landing = context.getInheritedWidgetOfExactType<EmojiLanding>()?.above.currentContext?.findRenderObject();
    _flight = _Flight(widget.emoji, d.globalPosition, landing is RenderBox ? landing.localToGlobal(Offset.zero) & landing.size : null)
      ..show(Overlay.of(context, rootOverlay: true));
  }

  void _cancel() {
    _flight?.end();
    _flight = null;
  }

  void _send() {
    final flight = _flight;
    if (flight == null) return;
    _flight = null;
    final big = BigEmoji(widget.emoji, 1 + (flight.grown * (BigEmoji.most - 1)).round());
    if (MediaQuery.disableAnimationsOf(context)) {
      flight.end();
    } else {
      flight.letGo(big);
    }
    widget.onSend(big);
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onLongPressStart: _start,
        onLongPressMoveUpdate: (d) {
          if (d.offsetFromOrigin.distance > _far) _cancel();
        },
        onLongPressEnd: (_) => _send(),
        onLongPressCancel: _cancel,
        child: widget.child,
      );
}

/// An emoji on its way from the finger to its message.
class _Flight extends ChangeNotifier {
  _Flight(this.emoji, this.finger, this.landing);
  final String emoji;

  /// Where it is held, and what it lands just above, on the screen.
  final Offset finger;
  final Rect? landing;

  /// From 0 to 1.
  double grown = 0;

  /// Let go: the message that is to take it over.
  BigEmoji? sent;

  /// Where that is now. Null when it can't be seen any more.
  Rect? Function()? target;
  VoidCallback? _onLanded;
  Timer? _patience;
  OverlayEntry? _entry;

  /// The one that was let go, until its message is there.
  static _Flight? _waiting;

  void show(OverlayState overlay) => overlay.insert(_entry = OverlayEntry(builder: (_) => _Flying(this)));

  void letGo(BigEmoji big) {
    sent = big;
    _waiting?.end();
    _waiting = this;
    // The chat may be scrolled to somewhere else.
    _patience = Timer(const Duration(milliseconds: 500), end);
    notifyListeners();
  }

  /// For the message of [big], as it appears.
  static _Flight? claim(BigEmoji big) {
    final it = _waiting;
    if (it == null || it.sent!.message != big.message) return null;
    _waiting = null;
    return it;
  }

  void land(Rect? Function() target, VoidCallback onLanded) {
    if (_entry == null) return onLanded();
    _patience?.cancel();
    this.target = target;
    _onLanded = onLanded;
    notifyListeners();
  }

  void end() {
    final entry = _entry;
    if (entry == null) return;
    _entry = null;
    _patience?.cancel();
    if (identical(_waiting, this)) _waiting = null;
    entry
      ..remove()
      ..dispose();
    _onLanded?.call();
  }
}

class _Flying extends StatefulWidget {
  const _Flying(this.flight);
  final _Flight flight;

  @override
  State<_Flying> createState() => _FlyingState();
}

class _FlyingState extends State<_Flying> with TickerProviderStateMixin {
  static final _largest = const BigEmoji('', BigEmoji.most).fontSize;

  late final AnimationController _grow = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))
    ..addListener(() => widget.flight.grown = _grow.value)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) HapticFeedback.heavyImpact();
    });

  /// Trembles, the more the larger it is.
  late final _beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 160));
  late final _slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 340))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.flight.end();
    });
  late bool _still;

  @override
  void initState() {
    super.initState();
    widget.flight.addListener(_changed);
    _grow.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (!_still && widget.flight.sent == null) _beat.repeat();
  }

  void _changed() {
    _grow.stop();
    _beat.stop();
    if (widget.flight.target != null && _slide.isDismissed) _slide.forward();
  }

  @override
  void dispose() {
    widget.flight.removeListener(_changed);
    _grow.dispose();
    _beat.dispose();
    _slide.dispose();
    super.dispose();
  }

  /// The middle of it and its height, on the screen.
  (Offset, double) _place(Size screen) {
    final flight = widget.flight;
    final height = DrawnEmoji.height * (30 + (_largest - 30) * Curves.easeOut.transform(_grow.value));
    final half = height / 2;
    var at = Offset(flight.finger.dx, flight.finger.dy - half - 24);
    if (flight.landing case final landing? when !_still) {
      // The time is below it. The last bit is for when it is let go.
      final there = Offset(landing.right - 16 - half, landing.top - 28 - half);
      at = Offset.lerp(at, there, 0.75 * Curves.easeInOut.transform(_grow.value))!;
    }
    at = Offset(at.dx.clamp(half, max(half, screen.width - half)), max(half, at.dy));
    final target = flight.target?.call();
    if (target == null) return (at, height);
    final t = Curves.easeOutCubic.transform(_slide.value);
    return (Offset.lerp(at, target.center, t)!, height + (target.height - height) * t);
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: Listenable.merge([_grow, _beat, _slide]),
          builder: (context, child) {
            final (center, height) = _place(MediaQuery.sizeOf(context));
            final overlay = Overlay.of(context).context.findRenderObject()! as RenderBox;
            final at = overlay.globalToLocal(center);
            final trembling = 0.09 * pow(_grow.value, 3) * sin(_beat.value * 2 * pi) * (1 - _slide.value);
            return Stack(
              children: [
                Positioned(
                  left: at.dx,
                  top: at.dy,
                  height: height,
                  child: FractionalTranslation(
                    translation: const Offset(-0.5, -0.5),
                    child: Transform.rotate(angle: trembling, child: FittedBox(child: child)),
                  ),
                ),
              ],
            );
          },
          child: DrawnEmoji(widget.flight.emoji, fontSize: _largest),
        ),
      );
}

/// An emoji that can move and grow. Drawn as text, each size and angle of it
/// takes room of its own where the graphics chip keeps letters. Large ones fill
/// that within a second, and then an emoji isn't drawn at all. So it is drawn
/// as text once, and that picture moves.
class DrawnEmoji extends StatefulWidget {
  const DrawnEmoji(this.text, {super.key, required this.fontSize});
  final String text;
  final double fontSize;

  /// Of a line, by the size of the letters.
  static const height = 1.2;

  @override
  State<DrawnEmoji> createState() => _DrawnEmojiState();
}

class _DrawnEmojiState extends State<DrawnEmoji> {
  ui.Image? _picture;
  Size _size = Size.zero;

  /// What the picture is of, or the one that is being drawn.
  (String, double, double, Color)? _of;

  /// The colour is for a sign that has none of its own.
  TextStyle get _style =>
      TextStyle(inherit: false, fontSize: widget.fontSize, height: DrawnEmoji.height, color: Theme.of(context).colorScheme.onSurface);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    unawaited(_draw());
  }

  @override
  void didUpdateWidget(DrawnEmoji old) {
    super.didUpdateWidget(old);
    unawaited(_draw());
  }

  Future<void> _draw() async {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final of = (widget.text, widget.fontSize, ratio, Theme.of(context).colorScheme.onSurface);
    if (of == _of) return;
    _of = of;
    _picture?.dispose();
    _picture = null;
    final text = TextPainter(
      text: TextSpan(text: widget.text, style: _style),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    final size = text.size;
    final recorder = ui.PictureRecorder();
    text.paint(Canvas(recorder)..scale(ratio), Offset.zero);
    text.dispose();
    final drawing = recorder.endRecording();
    final picture = await drawing.toImage((size.width * ratio).ceil(), (size.height * ratio).ceil());
    drawing.dispose();
    if (!mounted || of != _of) return picture.dispose();
    setState(() {
      _picture = picture;
      _size = size;
    });
  }

  @override
  void dispose() {
    _picture?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch (_picture) {
        // For a moment.
        null => Text(widget.text, style: _style, textScaler: TextScaler.noScaling),
        final picture => Semantics(
            label: widget.text,
            child: RawImage(image: picture, width: _size.width, height: _size.height, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
          ),
      };
}
