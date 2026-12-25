import 'dart:convert';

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
  sunset('Sunset'),
  ocean('Ocean'),
  forest('Forest'),
  nordic('Nordic'),
  candy('Candy'),
  mono('Mono');

  const Look(this.title);
  final String title;
}

enum Pattern { none, rules, grid, dots }

/// The shapes that bubbles can have in any theme. Kept by name too.
enum Shape {
  round('Round', 20),
  tailed('With a tail', 18, tail: true),
  soft('Soft', 10),
  square('Square', 2);

  const Shape(this.title, this.radius, {this.tail = false});
  final String title;
  final double radius;
  final bool tail;
}

/// How chats look: a theme, and what is taken from elsewhere instead.
@immutable
class Style {
  const Style({this.look = Look.classic, this.bubbles, this.background, this.shape});
  final Look look;

  /// Whose colours the bubbles have, and whose background is behind them. Null
  /// for the theme's own, as with [shape].
  final Look? bubbles, background;
  final Shape? shape;

  Style withBubbles(Look? bubbles) => Style(look: look, bubbles: bubbles, background: background, shape: shape);
  Style withBackground(Look? background) => Style(look: look, bubbles: bubbles, background: background, shape: shape);
  Style withShape(Shape? shape) => Style(look: look, bubbles: bubbles, background: background, shape: shape);

  /// 'Aurora', or 'Aurora, changed'.
  String get title => bubbles == null && background == null && shape == null ? look.title : '${look.title}, changed';

  Map<String, String> toJson() => {'look': look.name, 'bubbles': ?bubbles?.name, 'background': ?background?.name, 'shape': ?shape?.name};

  /// What this version doesn't know is the theme's own.
  static Style fromJson(Object? json) {
    if (json is! Map) return const Style();
    final looks = Look.values.asNameMap();
    return Style(
      look: looks[json['look']] ?? Look.classic,
      bubbles: looks[json['bubbles']],
      background: looks[json['background']],
      shape: Shape.values.asNameMap()[json['shape']],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Style && other.look == look && other.bubbles == bubbles && other.background == background && other.shape == shape;
  @override
  int get hashCode => Object.hash(look, bubbles, background, shape);
}

/// From 1, the same, to 21, black on white.
double contrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance() + 0.05, b.computeLuminance() + 0.05);
  return x > y ? x / y : y / x;
}

/// How chats look: what a colour scheme has no words for.
@immutable
class ChatLook extends ThemeExtension<ChatLook> {
  const ChatLook({
    required this.mine,
    required this.onMine,
    required this.theirs,
    required this.onTheirs,
    required this.accent,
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

  /// Names and the like, on theirs.
  final Color accent;
  final Color? mineEdge;
  final Color? theirsEdge;
  final double radius;

  /// The last message of a few in a row points to its side.
  final bool tail;

  /// Behind the messages: nothing special, one colour, or two from top to bottom.
  final List<Color> background;
  final Pattern pattern;
  final bool fixedWidth;

  /// This one, with parts of others. [surface] is behind the messages when the
  /// background is nothing special.
  ChatLook mixed({required ChatLook bubbles, required ChatLook background, required Color surface, Shape? shape}) {
    final behind = background.background.isEmpty ? [surface] : background.background;
    // A line around bubbles that would be lost on it.
    Color? edge(Color? own, List<Color> colors, Color ink) =>
        own ?? (colors.any((c) => behind.any((b) => contrast(c, b) < 1.06)) ? ink.withValues(alpha: 0.25) : null);
    return ChatLook(
        mine: bubbles.mine,
        onMine: bubbles.onMine,
        theirs: bubbles.theirs,
        onTheirs: bubbles.onTheirs,
        accent: bubbles.accent,
        mineEdge: edge(bubbles.mineEdge, bubbles.mine, bubbles.onMine),
        theirsEdge: edge(bubbles.theirsEdge, [bubbles.theirs], bubbles.onTheirs),
        radius: shape?.radius ?? radius,
        tail: shape?.tail ?? tail,
        background: background.background,
        pattern: background.pattern,
        fixedWidth: fixedWidth,
      );
  }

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
    if (pattern == Pattern.dots) {
      final dot = Paint()..color = line.withValues(alpha: line.a * 2);
      for (var y = step / 2; y < size.height; y += step) {
        for (var x = step / 2; x < size.width; x += step) {
          canvas.drawCircle(Offset(x, y), 1.5, dot);
        }
      }
      return;
    }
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

/// What was chosen on this device: for all chats, and for some their own, by
/// the key of who they are with.
typedef Chosen = ({Style style, ThemeMode mode, Map<String, Style> chats});

class ChosenLook extends AsyncNotifier<Chosen> {
  // The first is from when there were only whole themes.
  static const _look = 'look', _mode = 'look_mode', _style = 'look_style', _chats = 'look_chats';

  @override
  Future<Chosen> build() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      style: switch (_read(prefs.getString(_style))) {
        null => Style(look: Look.values.asNameMap()[prefs.getString(_look)] ?? Look.classic),
        final json => Style.fromJson(json),
      },
      mode: ThemeMode.values.asNameMap()[prefs.getString(_mode)] ?? ThemeMode.system,
      chats: {
        if (_read(prefs.getString(_chats)) case final Map all)
          for (final MapEntry(:key, :value) in all.entries) '$key': Style.fromJson(value),
      },
    );
  }

  static Object? _read(String? kept) {
    try {
      return kept == null ? null : jsonDecode(kept);
    } on FormatException {
      return null;
    }
  }

  Future<void> setMode(ThemeMode mode) async {
    final was = await future;
    state = AsyncData((style: was.style, mode: mode, chats: was.chats));
    await (await SharedPreferences.getInstance()).setString(_mode, mode.name);
  }

  /// For [chat], or for all without one of their own. A chat goes back to that
  /// with null.
  Future<void> set(Style? style, {String? chat}) async {
    final was = await future;
    final prefs = await SharedPreferences.getInstance();
    if (chat == null) {
      final now = style ?? const Style();
      state = AsyncData((style: now, mode: was.mode, chats: was.chats));
      await prefs.setString(_style, jsonEncode(now));
      return;
    }
    final chats = {...was.chats}..remove(chat);
    if (style != null) chats[chat] = style;
    state = AsyncData((style: was.style, mode: was.mode, chats: chats));
    await prefs.setString(_chats, jsonEncode(chats));
  }
}

final lookProvider = AsyncNotifierProvider<ChosenLook, Chosen>(ChosenLook.new);
