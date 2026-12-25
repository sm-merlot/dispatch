import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'code.dart' show codeStyle;

/// The themes to choose from. Kept by name: don't rename them.
enum Look {
  classic('Classic'),
  aurora('Aurora'),
  paper('Paper'),
  terminal('Terminal'),
  sunset('Sunset');

  const Look(this.title);
  final String title;
}

enum Pattern { none, rules, grid }

/// How chats look: what a colour scheme has no words for.
@immutable
class ChatLook extends ThemeExtension<ChatLook> {
  const ChatLook({
    required this.mine,
    required this.onMine,
    required this.theirs,
    required this.onTheirs,
    this.mineEdge,
    this.theirsEdge,
    this.radius = 16,
    this.tail = false,
    this.background = const [],
    this.pattern = Pattern.none,
    this.fixedWidth = false,
  });

  /// One colour, or two that run into each other.
  final List<Color> mine;
  final Color onMine;
  final Color theirs;
  final Color onTheirs;
  final Color? mineEdge;
  final Color? theirsEdge;
  final double radius;

  /// The last message of a few in a row points to its side.
  final bool tail;

  /// Behind the messages: nothing special, one colour, or two from top to bottom.
  final List<Color> background;
  final Pattern pattern;
  final bool fixedWidth;

  static ChatLook of(BuildContext context) => Theme.of(context).extension<ChatLook>()!;

  Color ink({required bool mine}) => mine ? onMine : onTheirs;

  /// The text of messages.
  TextStyle text(Color ink) => fixedWidth
      ? codeStyle.copyWith(color: ink, fontSize: 13.5, height: 1.4)
      : TextStyle(color: ink, fontSize: 15, height: 1.35);

  /// A message's own shape and colour. [lit] is the line around one that was
  /// looked up.
  Decoration bubble({required bool mine, required bool last, Color? lit}) {
    final colors = mine ? this.mine : [theirs];
    final edge = mine ? mineEdge : theirsEdge;
    return ShapeDecoration(
      color: colors.length == 1 ? colors.single : null,
      gradient: colors.length == 1 ? null : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
      shape: BubbleShape(
        radius: radius,
        tail: !tail || !last ? null : mine ? TextDirection.ltr : TextDirection.rtl,
        side: lit != null
            ? BorderSide(color: lit, width: 2, strokeAlign: BorderSide.strokeAlignOutside)
            : edge != null
                ? BorderSide(color: edge)
                : BorderSide.none,
      ),
    );
  }

  @override
  ChatLook copyWith() => this;

  @override
  ChatLook lerp(ChatLook? other, double t) => t < 0.5 ? this : other ?? this;
}

/// A rounded box, with a tail at the bottom on the side where [tail] ends:
/// ltr on the right.
class BubbleShape extends ShapeBorder {
  const BubbleShape({required this.radius, this.tail, this.side = BorderSide.none});
  static const _tail = 7.0;
  final double radius;
  final TextDirection? tail;
  final BorderSide side;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  ShapeBorder scale(double t) => BubbleShape(radius: radius * t, tail: tail, side: side.scale(t));

  Path _path(Rect r, double radius) {
    final corner = Radius.circular(radius.clamp(0, r.shortestSide / 2));
    if (tail == null) return Path()..addRRect(RRect.fromRectAndRadius(r, corner));
    // Drawn with the tail on the right.
    final c = corner.x;
    final path = Path()
      ..moveTo(r.left + c, r.top)
      ..lineTo(r.right - c, r.top)
      ..arcToPoint(Offset(r.right, r.top + c), radius: corner)
      ..lineTo(r.right, r.bottom - c)
      ..quadraticBezierTo(r.right, r.bottom - 1, r.right + _tail, r.bottom)
      ..lineTo(r.left + c, r.bottom)
      ..arcToPoint(Offset(r.left, r.bottom - c), radius: corner)
      ..lineTo(r.left, r.top + c)
      ..arcToPoint(Offset(r.left + c, r.top), radius: corner)
      ..close();
    if (tail == TextDirection.ltr) return path;
    return path.transform((Matrix4.identity()
          ..translateByDouble(r.left + r.right, 0, 0, 1)
          ..scaleByDouble(-1, 1, 1, 1))
        .storage);
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect, radius);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect, radius);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    final out = side.strokeOffset / 2;
    canvas.drawPath(_path(rect.inflate(out), radius + out), side.toPaint());
  }

  @override
  bool operator ==(Object other) => other is BubbleShape && other.radius == radius && other.tail == tail && other.side == side;

  @override
  int get hashCode => Object.hash(radius, tail, side);
}

/// What is behind the messages.
class ChatBackground extends StatelessWidget {
  const ChatBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = ChatLook.of(context);
    if (look.background.isEmpty) return child;
    return CustomPaint(
      painter: _Background(look.background, look.pattern, Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.045)),
      child: child,
    );
  }
}

class _Background extends CustomPainter {
  const _Background(this.colors, this.pattern, this.line);
  final List<Color> colors;
  final Pattern pattern;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      colors.length == 1
          ? (Paint()..color = colors.single)
          : (Paint()
            ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors).createShader(all)),
    );
    if (pattern == Pattern.none) return;
    final paint = Paint()..color = line;
    const step = 28.0;
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    if (pattern != Pattern.grid) return;
    for (var x = step / 2; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_Background old) => old.colors != colors || old.pattern != pattern || old.line != line;
}

/// What was chosen on this device.
typedef Chosen = ({Look look, ThemeMode mode});

class ChosenLook extends AsyncNotifier<Chosen> {
  static const _look = 'look', _mode = 'look_mode';

  @override
  Future<Chosen> build() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      look: Look.values.asNameMap()[prefs.getString(_look)] ?? Look.classic,
      mode: ThemeMode.values.asNameMap()[prefs.getString(_mode)] ?? ThemeMode.system,
    );
  }

  Future<void> set({Look? look, ThemeMode? mode}) async {
    final was = await future;
    final now = (look: look ?? was.look, mode: mode ?? was.mode);
    state = AsyncData(now);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_look, now.look.name);
    await prefs.setString(_mode, now.mode.name);
  }
}

final lookProvider = AsyncNotifierProvider<ChosenLook, Chosen>(ChosenLook.new);
