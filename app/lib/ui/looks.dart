import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/shared_theme.dart';
import '../chat/state.dart';
import '../emoji/emoji.dart';
import 'code.dart' show codeStyle;

/// Whose colours bubbles can have: a theme's, or some of their own.
sealed class BubbleColours implements Enum {
  String get title;
}

/// What can be behind the messages: a theme's, or one of its own.
sealed class Backdrop implements Enum {
  String get title;
}

/// The themes to choose from. Kept by name: don't rename them, nor those below,
/// and give no two the same name.
enum Look implements BubbleColours, Backdrop {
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
  @override
  final String title;
}

/// Colours for bubbles that no theme has: one, or two that run into each other.
enum Tint implements BubbleColours {
  cherry('Cherry', [0xFFB3203A]),
  coral('Coral', [0xFFFFB4A2], darkInk: true),
  peach('Peach', [0xFFFFC27A, 0xFFFF9E8A], darkInk: true),
  sunflower('Sunflower', [0xFFFFD54A], darkInk: true),
  lime('Lime', [0xFFC5E85A], darkInk: true),
  mint('Mint', [0xFF9BE8C4], darkInk: true),
  teal('Teal', [0xFF0B7568]),
  sky('Sky', [0xFF9AD4FF], darkInk: true),
  royal('Royal blue', [0xFF2456C9]),
  lavender('Lavender', [0xFFD3C2FF], darkInk: true),
  grape('Grape', [0xFF7A2FB5]),
  berry('Berry', [0xFF9C1F78, 0xFF5B34B8]),
  cocoa('Cocoa', [0xFF6B4532]),
  rainbow('Rainbow', [0xFFFFB3BA, 0xFFFFE3A3, 0xFFB5F0C0, 0xFFB3DDFF, 0xFFDCC6FF], darkInk: true);

  const Tint(this.title, this.colours, {this.darkInk = false});
  @override
  final String title;
  final List<int> colours;
  final bool darkInk;
}

/// Backgrounds that no theme has: the colours from top to bottom, and the motif
/// when no other is chosen.
enum Scene implements Backdrop {
  hearts('Blush', [0xFFFFECF0, 0xFFFFE0EA], [0xFF2E1820, 0xFF26131F], Pattern.hearts),
  stars('Night sky', [0xFFEDF0FF, 0xFFE2E6FB], [0xFF10132B, 0xFF1B1433], Pattern.stars),
  blue('Blue sky', [0xFFCFE3FF, 0xFFE3EFFF], [0xFF0B2148, 0xFF0C1833], Pattern.clouds),
  waves('Lagoon', [0xFFE6F6FB, 0xFFD6EEF5], [0xFF0D2530, 0xFF0A1D29], Pattern.waves),
  confetti('Cream', [0xFFFFFBF0], [0xFF1F1E24], Pattern.confetti),
  honeycomb('Honey', [0xFFFFF4D6, 0xFFFFECC2], [0xFF2A2110, 0xFF22190B], Pattern.honeycomb),
  bubbles('Seafoam', [0xFFE4FAF4, 0xFFDDF1FC], [0xFF0F2824, 0xFF0F2230], Pattern.rings),
  stripes('Linen', [0xFFF4F1EC], [0xFF23211F], Pattern.stripes),
  zigzag('Lilac', [0xFFF1EBFF, 0xFFE9E0FC], [0xFF211A33, 0xFF1A1529], Pattern.zigzag),
  dawn('Dawn', [0xFFFFF0E0, 0xFFFFE3EC, 0xFFE8E4FF], [0xFF2E1D18, 0xFF2A1826, 0xFF1A1833], Pattern.none),
  northern('Northern lights', [0xFFE0F8EC, 0xFFE0F0FF, 0xFFF0E6FF], [0xFF0C2A22, 0xFF0F2036, 0xFF20153A], Pattern.none);

  const Scene(this.title, this.light, this.dark, this.pattern);
  @override
  final String title;
  final List<int> light, dark;
  final Pattern pattern;
}

/// What messages are written in. Kept by name.
enum Lettering {
  plain('Standard'),
  rounded('Rounded', family: 'Nunito'),
  serif('Book', family: 'Lora'),
  handwritten('Handwritten', family: 'PatrickHand', size: 17),
  typewriter('Typewriter');

  const Lettering(this.title, {this.family, this.size = 15});
  final String title;
  final String? family;
  final double size;
}

/// What is on a background, by the word it is kept by.
sealed class Motif {
  String get word;
}

/// A few emojis as the motif, drawn in one colour. Kept as they are.
class Emojis implements Motif {
  const Emojis._(this.word);
  Emojis(Iterable<String> emojis) : word = emojis.take(most).join();
  @override
  final String word;

  static const most = 5;

  /// Without what makes no difference to the drawing: colour and skin.
  static String _plain(String emoji) => emoji.replaceAll(RegExp('[\uFE0F\u{1F3FB}-\u{1F3FF}]', unicode: true), '');
  static final _known = {for (final e in allEmojis) _plain(e.text): e.text};

  /// Null when there is anything else in it.
  static Emojis? from(Object? word) {
    if (word is! String || word.isEmpty) return null;
    final all = [for (final c in word.characters) _known[_plain(c)]];
    return all.contains(null) ? null : Emojis(all.nonNulls);
  }

  List<String> get all => [...word.characters];

  @override
  bool operator ==(Object other) => other is Emojis && other.word == word;
  @override
  int get hashCode => word.hashCode;
}

/// The motifs that were drawn for this. Kept by name.
enum Pattern implements Motif {
  none('None'),
  trees('Trees'),
  leaves('Leaves'),
  flowers('Flowers'),
  hearts('Hearts'),
  stars('Stars'),
  moons('Moons'),
  clouds('Clouds'),
  snow('Snowflakes'),
  paws('Paw prints'),
  fish('Fish'),
  cats('Cats'),
  birds('Birds'),
  notes('Music notes'),
  film('Film'),
  cameras('Cameras'),
  paint('Paint'),
  kitchen('Kitchen'),
  tools('Tools'),
  houses('Houses'),
  stitches('Cross-stitch'),
  recycle('Recycling'),
  charts('Charts'),
  brass('Brass'),
  documents('Documents'),
  folders('Folders'),
  popcorn('Popcorn'),
  chat('Speech bubbles'),
  servers('Servers'),
  ticks('Ticks'),
  waves('Waves'),
  rings('Bubbles'),
  confetti('Confetti'),
  dots('Dots'),
  honeycomb('Honeycomb'),
  zigzag('Zigzag'),
  stripes('Stripes'),
  rules('Lines'),
  grid('Grid');

  const Pattern(this.title);
  final String title;
  @override
  String get word => name;
}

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
  const Style({this.look = Look.classic, this.bubbles, this.background, this.motif, this.shape, this.lettering});
  final Look look;

  /// Whose colours the bubbles have, and whose background is behind them. Null
  /// for the theme's own, as with [shape] and [lettering]. Without a [motif]
  /// there is the one that belongs to the background.
  final BubbleColours? bubbles;
  final Backdrop? background;
  final Motif? motif;
  final Shape? shape;
  final Lettering? lettering;

  Style copyWith({Look? look, BubbleColours? bubbles, Backdrop? background, Motif? motif, Shape? shape, Lettering? lettering}) => Style(
        look: look ?? this.look,
        bubbles: bubbles ?? this.bubbles,
        background: background ?? this.background,
        motif: motif ?? this.motif,
        shape: shape ?? this.shape,
        lettering: lettering ?? this.lettering,
      );

  static Style fromShared(SharedTheme theme) => fromJson({'look': theme.parts['theme'], ...theme.parts});
  SharedTheme shared(String name) => SharedTheme(name, {
        for (final MapEntry(:key, :value) in toJson().entries) key == 'look' ? 'theme' : key: value,
      });

  /// One of the ready themes, as it is.
  bool get ready => this == Style(look: look);

  Map<String, String> toJson() => {'look': look.name, 'bubbles': ?bubbles?.name, 'background': ?background?.name, 'motif': ?motif?.word, 'shape': ?shape?.name, 'font': ?lettering?.name};

  /// What this version doesn't know is the theme's own.
  static Style fromJson(Object? json) {
    if (json is! Map) return const Style();
    final looks = Look.values.asNameMap();
    return Style(
      look: looks[json['look']] ?? Look.classic,
      bubbles: looks[json['bubbles']] ?? Tint.values.asNameMap()[json['bubbles']],
      background: looks[json['background']] ?? Scene.values.asNameMap()[json['background']],
      motif: Pattern.values.asNameMap()[json['motif']] ?? Emojis.from(json['motif']),
      shape: Shape.values.asNameMap()[json['shape']],
      lettering: Lettering.values.asNameMap()[json['font']],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Style && other.look == look && other.bubbles == bubbles && other.background == background && other.motif == motif && other.shape == shape && other.lettering == lettering;
  @override
  int get hashCode => Object.hash(look, bubbles, background, motif, shape, lettering);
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
    this.lettering = Lettering.plain,
  });

  /// One colour, or more that run into each other.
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

  /// Behind the messages: nothing special, one colour, or more from top to bottom.
  final List<Color> background;
  final Motif pattern;
  final Lettering lettering;

  (List<Color>, Motif) get behind => (background, pattern);

  /// This one, with parts of others. [surface] is behind the messages when the
  /// background is nothing special.
  ChatLook mixed({required ChatLook bubbles, required (List<Color>, Motif) background, required Color surface, Motif? motif, Shape? shape, Lettering? lettering}) {
    final (colours, pattern) = background;
    final behind = colours.isEmpty ? [surface] : colours;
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
        background: colours,
        pattern: motif ?? pattern,
        lettering: lettering ?? this.lettering,
      );
  }

  static ChatLook of(BuildContext context) => Theme.of(context).extension<ChatLook>()!;

  Color ink({required bool mine}) => mine ? onMine : onTheirs;

  /// The text of messages.
  TextStyle text(Color ink) => lettering == Lettering.typewriter
      ? codeStyle.copyWith(color: ink, fontSize: 13.5, height: 1.4)
      : TextStyle(color: ink, fontFamily: lettering.family, fontSize: lettering.size, height: 1.35);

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
    if (look.background.isEmpty && look.pattern == Pattern.none) return child;
    return CustomPaint(
      painter: _Background(look.background.isEmpty ? [Theme.of(context).colorScheme.surface] : look.background, look.pattern, Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.045)),
      child: child,
    );
  }
}

class _Background extends CustomPainter {
  const _Background(this.colors, this.pattern, this.line);
  final List<Color> colors;
  final Motif pattern;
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
    final pattern = this.pattern;
    if (pattern is Emojis) return _emojis(canvas, size, pattern);
    if (pattern is! Pattern || pattern == Pattern.none) return;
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
    if (_lines(pattern, size) case final lines?) {
      canvas
        ..save()
        ..clipRect(all)
        ..drawPath(
            lines,
            Paint()
              ..color = line.withValues(alpha: line.a * 1.5)
              ..style = PaintingStyle.stroke
              ..strokeWidth = pattern == Pattern.stripes ? 6 : 1.4)
        ..restore();
      return;
    }
    if (_figure(pattern) case final figure?) {
      canvas.save();
      canvas.clipRect(all);
      _scatter(canvas, size, figure);
      canvas.restore();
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

  void _emojis(Canvas canvas, Size size, Emojis emojis) {
    final drawn = [
      for (final emoji in emojis.all)
        TextPainter(
          text: TextSpan(
            text: emoji,
            style: TextStyle(fontFamily: 'NotoEmoji', fontVariations: const [FontVariation.weight(600)], fontSize: 25, height: 1, color: line.withValues(alpha: line.a * 2.4)),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
    ];
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    _scatter(canvas, size, (canvas, i) {
      final one = drawn[i % drawn.length];
      canvas
        ..rotate(const [-0.2, 0.12, 0.0, 0.22, -0.08][i % 5])
        ..scale(i % 3 == 0 ? 1.12 : 0.92);
      one.paint(canvas, Offset(-one.width / 2, -one.height / 2));
    });
    canvas.restore();
    for (final one in drawn) {
      one.dispose();
    }
  }

  /// Draws the figure of a pattern around its middle; the number tells one from the next.
  void Function(Canvas, int)? _figure(Pattern pattern) {
    final full = Paint()..color = line.withValues(alpha: line.a * 1.5);
    final thin = Paint()
      ..color = line.withValues(alpha: line.a * 1.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    return switch (pattern) {
      Pattern.hearts => (canvas, i) => canvas
        ..rotate(i.isEven ? 0.25 : -0.3)
        ..scale(i % 3 == 0 ? 1.3 : 0.9)
        ..drawPath(
            Path()
              ..moveTo(0, 8)
              ..cubicTo(-14, -2, -7, -12, 0, -4)
              ..cubicTo(7, -12, 14, -2, 0, 8),
            full),
      Pattern.stars => (canvas, i) {
          final r = i % 3 == 0 ? 8.0 : 4.5, w = r * 0.22;
          canvas.drawPath(
              Path()
                ..moveTo(0, -r)
                ..lineTo(w, -w)
                ..lineTo(r, 0)
                ..lineTo(w, w)
                ..lineTo(0, r)
                ..lineTo(-w, w)
                ..lineTo(-r, 0)
                ..lineTo(-w, -w)
                ..close(),
              full);
        },
      Pattern.trees => (canvas, i) {
          canvas.scale(i % 3 == 0 ? 1.25 : 0.85);
          // Firs, and here and there a round one.
          final path = Path()..addRect(const Rect.fromLTRB(-1.6, 9, 1.6, 14));
          if (i % 4 == 1) {
            path.addOval(const Rect.fromLTRB(-9, -11, 9, 9.5));
          } else {
            for (final (top, wide) in const [(-14.0, 6.0), (-8.0, 8.5), (-1.5, 11.0)]) {
              path.addPolygon([Offset(0, top), Offset(wide, top + 11), Offset(-wide, top + 11)], true);
            }
          }
          canvas.drawPath(path, full);
        },
      Pattern.leaves => (canvas, i) {
          canvas
            ..rotate(i * 1.9)
            ..scale(i % 3 == 0 ? 1.2 : 0.85)
            ..drawPath(
                Path()
                  ..moveTo(0, -12)
                  ..quadraticBezierTo(11, -2, 0, 11)
                  ..quadraticBezierTo(-11, -2, 0, -12),
                full)
            ..drawLine(const Offset(0, -6), const Offset(0, 15), thin);
        },
      Pattern.flowers => (canvas, i) {
          canvas
            ..rotate(i * 0.7)
            ..scale(i % 3 == 0 ? 1.2 : 0.8);
          for (var p = 0; p < 5; p++) {
            canvas
              ..drawOval(const Rect.fromLTRB(-3.6, -12, 3.6, -3.6), full)
              ..rotate(math.pi * 2 / 5);
          }
          canvas.drawCircle(Offset.zero, 2.6, full);
        },
      Pattern.moons => (canvas, i) {
          if (i % 3 != 0) return canvas.drawCircle(Offset.zero, i.isEven ? 1.6 : 2.4, full);
          canvas
            ..rotate(-0.4)
            ..drawPath(
                Path.combine(PathOperation.difference, Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 10)),
                    Path()..addOval(Rect.fromCircle(center: const Offset(5, -2), radius: 8.5))),
                full);
        },
      Pattern.clouds => (canvas, i) => canvas
        ..scale(i % 3 == 0 ? 1.25 : 0.85)
        ..drawPath(
            Path()
              ..addOval(const Rect.fromLTRB(-14, -3, -3, 7))
              ..addOval(const Rect.fromLTRB(-8, -9, 6, 6))
              ..addOval(const Rect.fromLTRB(2, -4, 14, 7))
              ..addRect(const Rect.fromLTRB(-9, 0, 9, 7)),
            full),
      Pattern.snow => (canvas, i) {
          canvas
            ..rotate(i * 0.4)
            ..scale(i % 3 == 0 ? 1.2 : 0.75);
          for (var arm = 0; arm < 6; arm++) {
            canvas
              ..drawPath(
                  Path()
                    ..moveTo(0, -1.5)
                    ..lineTo(0, -12)
                    ..moveTo(-3.5, -11)
                    ..lineTo(0, -7.5)
                    ..lineTo(3.5, -11),
                  thin)
              ..rotate(math.pi / 3);
          }
        },
      Pattern.paws => (canvas, i) => canvas
        ..rotate(i.isEven ? 0.35 : -0.25)
        ..scale(i % 3 == 0 ? 1.15 : 0.85)
        ..drawPath(
            Path()
              ..addOval(const Rect.fromLTRB(-6.5, -1, 6.5, 9))
              ..addOval(const Rect.fromLTRB(-11, -5, -6, 2))
              ..addOval(const Rect.fromLTRB(-5.8, -10, -0.8, -2.5))
              ..addOval(const Rect.fromLTRB(0.8, -10, 5.8, -2.5))
              ..addOval(const Rect.fromLTRB(6, -5, 11, 2)),
            full),
      Pattern.fish => (canvas, i) => canvas
        ..scale(i % 4 < 2 ? 1 : -1, 1)
        ..scale(i % 3 == 0 ? 1.2 : 0.85)
        ..drawPath(
            Path()
              ..moveTo(-12, 0)
              ..quadraticBezierTo(-3, -9, 6, 0)
              ..lineTo(12, -5)
              ..lineTo(12, 5)
              ..lineTo(6, 0)
              ..quadraticBezierTo(-3, 9, -12, 0),
            full),
      Pattern.notes => (canvas, i) {
          // One with a flag, two under a beam, and one with neither.
          final kind = i % 3;
          canvas
            ..rotate(const [-0.12, 0.1, 0.2, 0.0][i % 4])
            ..scale(kind == 1 ? 1.1 : 0.95);
          void note(double x, double y) => canvas
            ..save()
            ..translate(x, y)
            ..rotate(-0.35)
            ..drawOval(const Rect.fromLTRB(-4.6, -3.3, 4.6, 3.3), full)
            ..restore();
          final stems = Path();
          if (kind == 1) {
            note(-8, 9);
            note(6, 6);
            stems.addPolygon(const [Offset(-5.4, 8), Offset(-5.4, -9), Offset(10.4, -12.4), Offset(10.4, 5), Offset(8.7, 5), Offset(8.7, -7.6), Offset(-3.7, -4.9), Offset(-3.7, 8)], true);
          } else {
            note(-3, 8);
            stems.addRect(const Rect.fromLTRB(-0.4, -12, 1.3, 7));
            if (kind == 0) {
              stems
                ..moveTo(1.3, -12)
                ..cubicTo(2, -6.5, 9.5, -5.5, 6.5, 2.5)
                ..cubicTo(7, -2.5, 3.5, -4.5, 1.3, -5)
                ..close();
            }
          }
          canvas.drawPath(stems, full);
        },
      Pattern.cats => (canvas, i) {
          canvas.scale(i % 4 < 2 ? 1 : -1, 1);
          Path head(Offset at, double r) => Path()
            ..addOval(Rect.fromCenter(center: at, width: r * 2.2, height: r * 1.9))
            ..addPolygon([at + Offset(-r * 1.08, 0), at + Offset(-r * 1.02, -r * 1.55), at + Offset(-r * 0.1, -r * 0.8)], true)
            ..addPolygon([at + Offset(r * 0.1, -r * 0.8), at + Offset(r * 1.02, -r * 1.55), at + Offset(r * 1.08, 0)], true);
          if (i.isEven) {
            // One that sits, seen from behind.
            final body = Path()
              ..moveTo(-3.5, -4)
              ..cubicTo(-7, 0, -9, 5, -8, 12)
              ..lineTo(8, 12)
              ..cubicTo(9, 5, 7, 0, 3.5, -4)
              ..close();
            canvas
              ..drawPath(Path.combine(PathOperation.union, head(const Offset(0, -7), 5), body), full)
              ..drawPath(
                  Path()
                    ..moveTo(7, 10.6)
                    ..cubicTo(15, 11, 15, 4, 12, 0),
                  thin);
          } else {
            // A face.
            final eyes = Path()
              ..addOval(const Rect.fromLTRB(-5, -1.5, -2.4, 2))
              ..addOval(const Rect.fromLTRB(2.4, -1.5, 5, 2))
              ..addPolygon(const [Offset(-1.4, 3.4), Offset(1.4, 3.4), Offset(0, 5)], true);
            canvas.drawPath(Path.combine(PathOperation.difference, head(const Offset(0, 1.5), 8), eyes), full);
            for (final side in const [-1.0, 1.0]) {
              canvas
                ..drawLine(Offset(side * 10.5, 2.5), Offset(side * 14, 1.5), thin)
                ..drawLine(Offset(side * 10.2, 5), Offset(side * 13.6, 5.8), thin);
            }
          }
        },
      Pattern.birds => (canvas, i) => canvas
        ..scale(i % 4 < 2 ? 1 : -1, 1)
        ..scale(i % 3 == 0 ? 1.15 : 0.85)
        ..drawPath(
            Path()
              // The body, from the beak to the tail.
              ..moveTo(15, -3)
              ..lineTo(10.5, -4.5)
              ..cubicTo(8, -9, 3, -7.5, 2, -3)
              ..lineTo(-15, 6)
              ..lineTo(-9, 6)
              ..lineTo(-11, 9)
              ..cubicTo(2, 9, 10.5, 7, 11, -1.5)
              ..close()
              // The wing.
              ..moveTo(1, -4)
              ..cubicTo(-2, -8, -7, -12, -10, -13)
              ..cubicTo(-11, -6, -9, -1, -6, 0)
              ..close(),
            full),
      Pattern.film => (canvas, i) {
          canvas
            ..rotate(i.isEven ? -0.12 : 0.1)
            ..scale(i % 3 == 0 ? 1.1 : 0.9);
          if (i % 2 == 0) {
            // A clapperboard, with its stick up.
            canvas
              ..drawRRect(RRect.fromLTRBR(-11, -3, 11, 11, const Radius.circular(2)), full)
              ..save()
              ..translate(-11, -4.5)
              ..rotate(-0.3);
            for (var x = 0.0; x < 20; x += 8) {
              canvas.drawPath(Path()..addPolygon([Offset(x, 0), Offset(x + 2, -4.5), Offset(x + 6.5, -4.5), Offset(x + 4.5, 0)], true), full);
            }
            canvas.restore();
          } else {
            // A piece of film.
            final strip = Path()
              ..fillType = PathFillType.evenOdd
              ..addRect(const Rect.fromLTRB(-12, -9, 12, 9))
              ..addRect(const Rect.fromLTRB(-7, -4.5, 7, 4.5));
            for (var x = -10.0; x < 11; x += 5) {
              strip
                ..addRect(Rect.fromLTWH(x, -7.8, 2.4, 2))
                ..addRect(Rect.fromLTWH(x, 5.8, 2.4, 2));
            }
            canvas.drawPath(strip, full);
          }
        },
      Pattern.cameras => (canvas, i) => canvas
        ..rotate(i.isEven ? -0.15 : 0.12)
        ..scale(i % 3 == 0 ? 1.15 : 0.85)
        ..drawPath(
            Path()
              ..fillType = PathFillType.evenOdd
              ..addRRect(RRect.fromLTRBR(-12, -6, 12, 9, const Radius.circular(3)))
              ..addPolygon(const [Offset(-5, -6), Offset(-3, -9.5), Offset(3, -9.5), Offset(5, -6)], true)
              ..addOval(Rect.fromCircle(center: const Offset(0, 1.5), radius: 5.2))
              ..addOval(Rect.fromCircle(center: const Offset(0, 1.5), radius: 3)),
            full),
      Pattern.paint => (canvas, i) {
          canvas.rotate(const [0.5, 0.0, -0.4][i % 3]);
          if (i % 3 == 1) {
            // A drop.
            canvas.drawPath(
                Path()
                  ..moveTo(0, -11)
                  ..cubicTo(4, -4, 7, -1, 7, 4)
                  ..cubicTo(7, 13, -7, 13, -7, 4)
                  ..cubicTo(-7, -1, -4, -4, 0, -11),
                full);
          } else {
            // A brush: the handle, the band and the hair.
            canvas.drawPath(
                Path()
                  ..addRRect(RRect.fromLTRBR(-1.4, -15, 1.4, 0, const Radius.circular(1.4)))
                  ..addRect(const Rect.fromLTRB(-3, 1, 3, 4.5))
                  ..moveTo(-3, 5.5)
                  ..lineTo(3, 5.5)
                  ..cubicTo(5, 10, 1.5, 11, 0, 15)
                  ..cubicTo(-1.5, 11, -5, 10, -3, 5.5),
                full);
          }
        },
      Pattern.kitchen => (canvas, i) {
          canvas.rotate(const [0.35, -0.3, 0.1][i % 3]);
          final path = Path();
          switch (i % 3) {
            case 0: // a fork
              path.addRRect(RRect.fromLTRBR(-1.4, -2, 1.4, 14, const Radius.circular(1.4)));
              for (final x in const [-4.6, -0.9, 2.8]) {
                path.addRRect(RRect.fromLTRBR(x, -13, x + 1.8, -3, const Radius.circular(0.9)));
              }
              path.addRRect(RRect.fromLTRBAndCorners(-4.6, -5, 4.6, 0, bottomLeft: const Radius.circular(4.5), bottomRight: const Radius.circular(4.5)));
            case 1: // a spoon
              path
                ..addOval(const Rect.fromLTRB(-4.6, -14, 4.6, -1))
                ..addRRect(RRect.fromLTRBR(-1.4, -3, 1.4, 14, const Radius.circular(1.4)));
            case _: // a pan with two ears
              path
                ..addRRect(RRect.fromLTRBAndCorners(-9, -3, 9, 9, bottomLeft: const Radius.circular(4), bottomRight: const Radius.circular(4)))
                ..addRRect(RRect.fromLTRBR(-13, -1.5, -8, 1.5, const Radius.circular(1.5)))
                ..addRRect(RRect.fromLTRBR(8, -1.5, 13, 1.5, const Radius.circular(1.5)))
                ..addRRect(RRect.fromLTRBR(-10, -6.5, 10, -4.2, const Radius.circular(1.2)))
                ..addOval(Rect.fromCircle(center: const Offset(0, -8.5), radius: 1.8));
          }
          canvas.drawPath(path, full);
        },
      Pattern.tools => (canvas, i) {
          canvas.rotate(const [0.6, -0.6, 0.2, -0.2][i % 4]);
          canvas.drawPath(
              i.isEven
                  // A hammer.
                  ? (Path()
                    ..addRRect(RRect.fromLTRBR(-1.7, -5, 1.7, 14, const Radius.circular(1.5)))
                    ..addPolygon(const [Offset(-8, -11), Offset(6, -11), Offset(6, -5.8), Offset(-2, -5.8), Offset(-8, -8)], true)
                    ..addRect(const Rect.fromLTRB(6.8, -12, 9.5, -4.8)))
                  // A spanner.
                  : Path.combine(
                      PathOperation.difference,
                      Path.combine(PathOperation.union, Path()..addOval(Rect.fromCircle(center: const Offset(0, -8), radius: 6)),
                          Path()..addRRect(RRect.fromLTRBR(-2.2, -5, 2.2, 14, const Radius.circular(2.2)))),
                      Path()..addRect(const Rect.fromLTRB(-2.2, -15, 2.2, -7.5))),
              full);
        },
      Pattern.houses => (canvas, i) => canvas
        ..scale(i % 3 == 0 ? 1.15 : 0.85)
        ..drawPath(
            Path()
              ..fillType = PathFillType.evenOdd
              ..addPolygon(const [
                Offset(0, -12), Offset(5, -7.4), Offset(5, -11), Offset(8, -11), Offset(8, -4.7), Offset(13, 0), Offset(9.5, 0), //
                Offset(9.5, 10), Offset(-9.5, 10), Offset(-9.5, 0), Offset(-13, 0),
              ], true)
              // The door, or two windows.
              ..addPath(
                  i.isEven
                      ? (Path()..addRect(const Rect.fromLTRB(-2.5, 2, 2.5, 10)))
                      : (Path()
                        ..addRect(const Rect.fromLTRB(-6, 0.5, -1.5, 5))
                        ..addRect(const Rect.fromLTRB(1.5, 0.5, 6, 5))),
                  Offset.zero),
            full),
      Pattern.stitches => (canvas, i) {
          // Small motifs in crosses, as on a pattern: a heart, a flower and a tree.
          const all = [
            ['.x.x.', 'xxxxx', 'xxxxx', '.xxx.', '..x..'],
            ['..x..', '.x.x.', 'x.x.x', '.x.x.', '..x..'],
            ['..x..', '.xxx.', 'xxxxx', '..x..', '..x..'],
          ];
          const cell = 5.2, arm = 1.7;
          final crosses = Path();
          for (final (y, row) in all[i % 3].indexed) {
            for (var x = 0; x < row.length; x++) {
              if (row[x] == '.') continue;
              final at = Offset((x - 2) * cell, (y - 2) * cell);
              crosses
                ..moveTo(at.dx - arm, at.dy - arm)
                ..lineTo(at.dx + arm, at.dy + arm)
                ..moveTo(at.dx + arm, at.dy - arm)
                ..lineTo(at.dx - arm, at.dy + arm);
            }
          }
          canvas.drawPath(crosses, thin);
        },
      Pattern.recycle => (canvas, i) {
          canvas
            ..rotate(i * 0.5)
            ..scale(i % 3 == 0 ? 1.15 : 0.9);
          // Three arrows, each after the next.
          Offset at(double angle, double r) => Offset.fromDirection(angle, r);
          for (var a = 0; a < 3; a++) {
            canvas
              ..drawPath(
                  Path()
                    ..addArc(Rect.fromCircle(center: Offset.zero, radius: 11), 0, 1.15)
                    ..arcTo(Rect.fromCircle(center: Offset.zero, radius: 7), 1.15, -1.15, false)
                    ..close()
                    ..addPolygon([at(1.15, 14), at(1.75, 9), at(1.15, 4)], true),
                  full)
              ..rotate(math.pi * 2 / 3);
          }
        },
      Pattern.charts => (canvas, i) {
          canvas.scale(i % 4 < 2 ? 1 : 0.85);
          switch (i % 3) {
            case 0: // bars
              final bars = Path();
              for (final (x, top) in const [(-11.0, 2.0), (-5.0, -4.0), (1.0, -1.0), (7.0, -11.0)]) {
                bars.addRRect(RRect.fromLTRBAndCorners(x, top, x + 4.4, 11, topLeft: const Radius.circular(1.2), topRight: const Radius.circular(1.2)));
              }
              canvas.drawPath(bars, full);
            case 1: // a line that goes up
              canvas
                ..drawPath(Path()..addPolygon(const [Offset(-12, -11), Offset(-12, 11), Offset(12, 11)], false), thin)
                ..drawPath(Path()..addPolygon(const [Offset(-8, 6), Offset(-3, 0), Offset(2, 3), Offset(10, -8)], false), thin);
              for (final dot in const [Offset(-8, 6), Offset(-3, 0), Offset(2, 3), Offset(10, -8)]) {
                canvas.drawCircle(dot, 2, full);
              }
            case _: // a pie, with a piece taken out
              canvas.drawPath(
                  Path()
                    ..moveTo(-1, 1)
                    ..arcTo(Rect.fromCircle(center: const Offset(-1, 1), radius: 11), 0, math.pi * 1.5, false)
                    ..close()
                    ..moveTo(1.5, -1.5)
                    ..arcTo(Rect.fromCircle(center: const Offset(1.5, -1.5), radius: 11), -math.pi / 2, math.pi / 2, false)
                    ..close(),
                  full);
          }
        },
      Pattern.brass => (canvas, i) {
          canvas.scale(i % 8 < 4 ? 1 : -1, 1);
          // A pipe that goes round: what is between two shapes.
          Path between(Path outer, Path inner) => Path.combine(PathOperation.difference, outer, inner);
          Path round(double left, double top, double right, double bottom, double r) => Path()..addRRect(RRect.fromLTRBR(left, top, right, bottom, Radius.circular(r)));
          final parts = <Path>[];
          switch (i % 4) {
            case 0: // a trumpet
              canvas
                ..rotate(-0.3)
                ..scale(1.05);
              parts.addAll([
                between(round(-9, -3.8, 6, 5, 4.4), round(-7.2, -2, 4.2, 3.2, 2.6)),
                Path()..addRect(const Rect.fromLTRB(-15, -3.8, 5, -2)),
                round(-16.5, -5.2, -14.4, -0.6, 0.8),
                Path()
                  ..moveTo(4, -3.8)
                  ..cubicTo(9, -4, 12, -5.5, 14, -10)
                  ..lineTo(15.5, -10)
                  ..lineTo(15.5, 4.2)
                  ..lineTo(14, 4.2)
                  ..cubicTo(12, -0.3, 9, -1.8, 4, -2)
                  ..close(),
                for (final x in const [-5.0, -2.0, 1.0])
                  Path()
                    ..addRect(Rect.fromLTRB(x, -6, x + 2, 6.5))
                    ..addRect(Rect.fromLTRB(x + 0.6, -8, x + 1.4, -6))
                    ..addRect(Rect.fromLTRB(x - 0.2, -9.2, x + 2.2, -8)),
              ]);
            case 1: // a trombone
              canvas.rotate(-0.35);
              parts.addAll([
                between(round(-14, -6.4, 2, 3.8, 4.8), round(-12.4, -4.8, 12, 2.2, 3.4)),
                Path()
                  ..moveTo(0, -6.4)
                  ..cubicTo(5, -6.6, 8, -8, 9.5, -11.5)
                  ..lineTo(11, -11.5)
                  ..lineTo(11, 0.3)
                  ..lineTo(9.5, 0.3)
                  ..cubicTo(8, -3.2, 5, -4.6, 0, -4.8)
                  ..close(),
                between(round(-7, 2.2, 17, 7.8, 2.7), round(-20, 3.8, 15.4, 6.2, 1.2)),
                Path()..addRect(const Rect.fromLTRB(0, 2.2, 1.5, 7.8)),
                round(-9, 5, -6.8, 9, 0.8),
              ]);
            case 2: // a tuba
              canvas.rotate(0.12);
              parts.addAll([
                between(round(-8, -5, 9, 14, 7.5), round(-5.4, -2.2, 4.8, 11.2, 4.8)),
                Path()
                  ..moveTo(4, 2)
                  ..cubicTo(4, -6, 2, -9, -1.5, -13)
                  ..lineTo(-1.5, -14.5)
                  ..lineTo(14, -14.5)
                  ..lineTo(14, -13)
                  ..cubicTo(10.5, -9, 9, -6, 9, 2)
                  ..close(),
                Path()..addRect(const Rect.fromLTRB(-12, -4.6, -2, -3)),
                round(-13.6, -6.2, -11.6, -1.4, 0.8),
                for (final x in const [-3.9, -1.2, 1.5]) round(x, 0, x + 1.9, 8.5, 0.6),
              ]);
            case _: // a French horn
              Path disc(double r) => Path()..addOval(Rect.fromCircle(center: const Offset(-2, -2), radius: r));
              parts.addAll([
                between(disc(10.5), disc(8.5)),
                between(disc(6.4), disc(4.8)),
                Path()
                  ..moveTo(1, 6.6)
                  ..cubicTo(4, 8, 5, 11, 3.5, 14.5)
                  ..lineTo(5, 15.5)
                  ..lineTo(15.5, 5)
                  ..lineTo(14.5, 3.5)
                  ..cubicTo(11, 5, 8, 4, 6.6, 1)
                  ..close(),
                Path()..addPolygon(const [Offset(-6, -11), Offset(-13.5, -13), Offset(-14, -11.4), Offset(-7, -9.4)], true),
                Path()..addPolygon(const [Offset(-13.4, -14.8), Offset(-15.4, -15.3), Offset(-16.4, -10.6), Offset(-14.4, -10)], true),
              ]);
          }
          canvas.drawPath(parts.reduce((a, b) => Path.combine(PathOperation.union, a, b)), full);
        },
      Pattern.documents => (canvas, i) {
          canvas
            ..rotate(const [-0.15, 0.12, 0.0][i % 3])
            ..scale(i % 3 == 0 ? 1.1 : 0.9);
          // A page with a corner turned down, and what is on it.
          final page = Path()
            ..fillType = PathFillType.evenOdd
            ..addPolygon(const [Offset(-9, -12), Offset(3, -12), Offset(3, -6), Offset(9, -6), Offset(9, 12), Offset(-9, 12)], true)
            ..addPolygon(const [Offset(4.4, -12), Offset(9, -7.4), Offset(4.4, -7.4)], true);
          if (i.isOdd) page.addRect(const Rect.fromLTRB(-6, -8.5, 0, -3));
          for (final (y, right) in i.isOdd ? const [(0.0, 6.0), (3.6, 6.0), (7.2, 2.0)] : const [(-7.5, 0.0), (-3.0, 6.0), (0.6, 6.0), (4.2, 6.0), (7.8, 1.0)]) {
            page.addRect(Rect.fromLTRB(-6, y, right, y + 1.5));
          }
          canvas.drawPath(page, full);
        },
      Pattern.folders => (canvas, i) {
          canvas
            ..rotate(i.isEven ? -0.08 : 0.1)
            ..scale(i % 3 == 0 ? 1.1 : 0.9);
          const round = Radius.circular(2);
          final folder = Path()
            ..addRRect(RRect.fromLTRBAndCorners(-13, -9, -2, -4.6, topLeft: round, topRight: round))
            ..addRRect(RRect.fromLTRBAndCorners(-13, -3.4, 13, 10, topRight: round, bottomLeft: round, bottomRight: round));
          // Every other one has a page in it.
          i.isEven ? folder.addRect(const Rect.fromLTRB(-0.8, -7, 13, -4.6)) : folder.addPolygon(const [Offset(0, -13), Offset(8, -13), Offset(11, -10), Offset(11, -4.6), Offset(0, -4.6)], true);
          canvas.drawPath(folder, full);
        },
      Pattern.popcorn => (canvas, i) {
          canvas.rotate(const [0.1, -0.35, 0.0][i % 3]);
          switch (i % 3) {
            case 0: // a tub, full
              final tub = Path();
              for (final (left, right, low, end) in const [(-10.0, -6.4, -7.0, -4.6), (-4.6, -1.0, -3.3, -0.8), (1.0, 4.6, 0.8, 3.3), (6.4, 10.0, 4.6, 7.0)]) {
                tub.addPolygon([Offset(left, -2), Offset(right, -2), Offset(end, 13), Offset(low, 13)], true);
              }
              for (final (at, r) in const [(Offset(-7, -5.6), 3.4), (Offset(-2.4, -6.4), 3.8), (Offset(2.8, -6), 3.6), (Offset(7.2, -5.4), 3.2), (Offset(-4.4, -10), 3.2), (Offset(0.6, -11.2), 3.4), (Offset(5, -9.8), 3.0)]) {
                tub.addOval(Rect.fromCircle(center: at, radius: r));
              }
              canvas.drawPath(tub, full);
            case 1: // a ticket
              final bites = Path()
                ..addOval(Rect.fromCircle(center: const Offset(-13, 0), radius: 3))
                ..addOval(Rect.fromCircle(center: const Offset(13, 0), radius: 3));
              for (var y = -6.0; y < 6; y += 3.2) {
                bites.addRect(Rect.fromLTWH(4.5, y, 1.2, 1.8));
              }
              canvas.drawPath(Path.combine(PathOperation.difference, Path()..addRRect(RRect.fromLTRBR(-13, -7, 13, 7, const Radius.circular(1.5))), bites), full);
            case _: // a television
              canvas
                ..drawPath(
                    Path()
                      ..fillType = PathFillType.evenOdd
                      ..addRRect(RRect.fromLTRBR(-12, -5, 12, 10, const Radius.circular(3)))
                      ..addRRect(RRect.fromLTRBR(-9.5, -2.5, 5, 7.5, const Radius.circular(2)))
                      ..addOval(Rect.fromCircle(center: const Offset(8.4, 0), radius: 1.3))
                      ..addOval(Rect.fromCircle(center: const Offset(8.4, 4), radius: 1.3)),
                    full)
                ..drawPath(Path()..addPolygon(const [Offset(-6, -13), Offset(0, -5.4), Offset(6, -13)], false), thin);
          }
        },
      Pattern.chat => (canvas, i) {
          canvas
            ..scale(i % 4 < 2 ? 1 : -1, 1)
            ..scale(i % 3 == 0 ? 1.1 : 0.9);
          if (i % 3 == 1) {
            // A paper plane.
            canvas
              ..rotate(-0.1)
              ..drawPath(
                  Path()
                    ..addPolygon(const [Offset(14, -10), Offset(-13, -1), Offset(-5, 2.6)], true)
                    ..addPolygon(const [Offset(14, -8.6), Offset(-3.4, 3.8), Offset(-3.4, 11), Offset(0.6, 6)], true)
                    ..addPolygon(const [Offset(14, -7.4), Offset(1.4, 5.4), Offset(8, 8.6)], true),
                  full);
          } else {
            canvas.drawPath(
                Path.combine(
                    PathOperation.difference,
                    Path.combine(PathOperation.union, Path()..addRRect(RRect.fromLTRBR(-12, -10, 12, 6, const Radius.circular(6))),
                        Path()..addPolygon(const [Offset(-8, 3), Offset(-9.5, 12), Offset(0, 5)], true)),
                    i.isEven
                        ? (Path()
                          ..addOval(Rect.fromCircle(center: const Offset(-5, -2), radius: 1.6))
                          ..addOval(Rect.fromCircle(center: const Offset(0, -2), radius: 1.6))
                          ..addOval(Rect.fromCircle(center: const Offset(5, -2), radius: 1.6)))
                        : (Path()
                          ..addRect(const Rect.fromLTRB(-7, -5.6, 7, -4))
                          ..addRect(const Rect.fromLTRB(-7, -1, 3, 0.6)))),
                full);
          }
        },
      Pattern.servers => (canvas, i) {
          canvas.scale(i % 4 < 2 ? 1 : 0.88);
          switch (i % 3) {
            case 0: // three in a rack
              final rack = Path()..fillType = PathFillType.evenOdd;
              for (final y in const [-12.0, -3.6, 4.8]) {
                rack
                  ..addRRect(RRect.fromLTRBR(-11, y, 11, y + 7.2, const Radius.circular(1.8)))
                  ..addOval(Rect.fromCircle(center: Offset(-7.2, y + 3.6), radius: 1.3))
                  ..addOval(Rect.fromCircle(center: Offset(-3.2, y + 3.6), radius: 1.3))
                  ..addRect(Rect.fromLTRB(1.5, y + 2.9, 8, y + 4.3));
              }
              canvas.drawPath(rack, full);
            case 1: // a plug
              canvas
                ..rotate(0.5)
                ..drawPath(
                    Path()
                      ..addRRect(RRect.fromLTRBR(-4.8, -13, -2.6, -5.5, const Radius.circular(1)))
                      ..addRRect(RRect.fromLTRBR(2.6, -13, 4.8, -5.5, const Radius.circular(1)))
                      ..addRRect(RRect.fromLTRBAndCorners(-8, -5, 8, 5, topLeft: const Radius.circular(1.5), topRight: const Radius.circular(1.5), bottomLeft: const Radius.circular(7), bottomRight: const Radius.circular(7)))
                      ..addRect(const Rect.fromLTRB(-1.1, 5, 1.1, 14)),
                    full);
            case _: // a network
              const hub = Offset(0, -8), ends = [Offset(-10, 8), Offset(0, 8), Offset(10, 8)];
              final wires = Path()
                ..moveTo(hub.dx, hub.dy + 4)
                ..lineTo(0, 4.6)
                ..moveTo(-10, 4.6)
                ..lineTo(-10, 0)
                ..lineTo(10, 0)
                ..lineTo(10, 4.6);
              final nodes = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: hub, width: 10, height: 8), const Radius.circular(1.5)));
              for (final end in ends) {
                nodes.addOval(Rect.fromCircle(center: end, radius: 3.4));
              }
              canvas
                ..drawPath(wires, thin)
                ..drawPath(nodes, full);
          }
        },
      Pattern.ticks => (canvas, i) {
          canvas
            ..rotate(i.isEven ? 0 : 0.12)
            ..scale(i % 3 == 0 ? 1.1 : 0.85);
          final tick = Path()..addPolygon(const [Offset(-6, 0.5), Offset(-3.6, -2), Offset(-1, 0.8), Offset(5, -5.4), Offset(7.2, -3), Offset(-1, 5.6)], true);
          i % 3 == 0
              ? canvas.drawPath(Path.combine(PathOperation.difference, Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 11)), tick), full)
              : canvas.drawPath(tick, full);
        },
      Pattern.confetti => (canvas, i) {
          final paint = Paint()..color = const [Color(0xFFE8506A), Color(0xFF2F9BE0), Color(0xFFE5A100), Color(0xFF35A26B), Color(0xFF8B5CF6)][i % 5].withValues(alpha: 0.3);
          canvas.rotate(i * 1.3);
          i % 3 == 0 ? canvas.drawCircle(Offset.zero, 3, paint) : canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: 9, height: 4), paint);
        },
      Pattern.rings => (canvas, i) => canvas.drawCircle(Offset.zero, const [5.0, 13.0, 8.0, 17.0, 3.5][i % 5], thin),
      _ => null,
    };
  }

  /// In rows, every other one shifted by half a step.
  void _scatter(Canvas canvas, Size size, void Function(Canvas, int) figure) {
    const step = 46.0;
    for (var row = 0; row * step < size.height + step; row++) {
      for (var column = 0; column * step < size.width + step; column++) {
        canvas
          ..save()
          ..translate((column + (row.isOdd ? 0.5 : 0)) * step, (row + 0.4) * step);
        figure(canvas, row * 7 + column * 11);
        canvas.restore();
      }
    }
  }

  /// The lines of a pattern that is made of them.
  Path? _lines(Pattern pattern, Size size) {
    final path = Path();
    switch (pattern) {
      case Pattern.waves:
        for (var y = 12.0; y < size.height + 12; y += 24) {
          path.moveTo(0, y);
          for (var x = 0.0; x < size.width; x += 48) {
            path.relativeQuadraticBezierTo(12, -10, 24, 0);
            path.relativeQuadraticBezierTo(12, 10, 24, 0);
          }
        }
      case Pattern.zigzag:
        for (var y = 14.0; y < size.height + 14; y += 26) {
          path.moveTo(0, y);
          for (var x = 0.0; x < size.width; x += 28) {
            path
              ..relativeLineTo(14, -10)
              ..relativeLineTo(14, 10);
          }
        }
      case Pattern.stripes:
        for (var x = -size.height; x < size.width; x += 22) {
          path
            ..moveTo(x, size.height)
            ..relativeLineTo(size.height, -size.height);
        }
      case Pattern.honeycomb:
        // Each cell draws three of its sides, its neighbours the others.
        const side = 18.0, half = side * 0.866;
        for (var row = 0; row * side * 1.5 < size.height + side * 2; row++) {
          for (var x = row.isOdd ? half : 0.0; x < size.width + half * 2; x += half * 2) {
            path
              ..moveTo(x - half, row * side * 1.5 - side / 2)
              ..relativeLineTo(half, -side / 2)
              ..relativeLineTo(half, side / 2)
              ..relativeLineTo(0, side);
          }
        }
      default:
        return null;
    }
    return path;
  }

  @override
  bool shouldRepaint(_Background old) => !listEquals(old.colors, colors) || old.pattern != pattern || old.line != line;
}

/// A theme in the user's list: made here, or sent by someone.
typedef OwnTheme = ({String name, Style style});

/// What was chosen: for all chats, and for some their own, by
/// the key of who they are with. Those can be in the list [own] or not. All but [mode] are the same on all devices of the account.
typedef Chosen = ({Style style, ThemeMode mode, Map<String, Style> chats, List<OwnTheme> own});

/// 'Aurora', or what the user called it.
String themeName(Chosen chosen, Style style) =>
    chosen.own.where((o) => o.style == style).firstOrNull?.name ?? (style.ready ? style.look.title : 'Not in your themes');

class ChosenLook extends AsyncNotifier<Chosen> {
  // The first is from when there were only whole themes.
  static const _look = 'look', _mode = 'look_mode', _style = 'look_style', _chats = 'look_chats', _own = 'look_own';
  static const _unsent = 'look_unsent', _account = 'look_account';

  /// Something was changed here that the account's other devices don't have yet.
  bool get unsent => _isUnsent;
  bool _isUnsent = false;
  int _change = 0;

  @override
  Future<Chosen> build() async {
    final prefs = await SharedPreferences.getInstance();
    _isUnsent = prefs.getBool(_unsent) ?? false;
    return _chosen(
      mode: ThemeMode.values.asNameMap()[prefs.getString(_mode)] ?? ThemeMode.system,
      style: _read(prefs.getString(_style)) ?? {'look': prefs.getString(_look)},
      chats: _read(prefs.getString(_chats)),
      own: _read(prefs.getString(_own)),
    );
  }

  /// From what was kept.
  static Chosen _chosen({required ThemeMode mode, required Object? style, required Object? chats, required Object? own}) {
    final all = Style.fromJson(style);
    final each = {
      if (chats case final Map chats)
        for (final MapEntry(:key, :value) in chats.entries) '$key': Style.fromJson(value),
    };
    final mine = <OwnTheme>[
      if (own case final List own)
        for (final o in own)
          if (o case {'name': final String name, 'style': final Object style}) (name: name, style: Style.fromJson(style)),
    ];
    return (style: all, mode: mode, chats: each, own: mine);
  }

  static Object? _read(String? kept) {
    try {
      return kept == null ? null : jsonDecode(kept);
    } on FormatException {
      return null;
    }
  }

  /// 'My theme', or 'My theme 2' when there is one.
  static String freeName(List<OwnTheme> own, [String wanted = 'My theme']) {
    final taken = {for (final o in own) o.name};
    for (var i = 1;; i++) {
      final name = i == 1 ? wanted : '$wanted $i';
      if (!taken.contains(name)) return name;
    }
  }

  static List<Object> _ownJson(Chosen c) => [for (final o in c.own) {'name': o.name, 'style': o.style}];

  /// What goes to the account's other devices.
  static String _text(Chosen c) => jsonEncode({'style': c.style, 'chats': c.chats, 'own': _ownJson(c)});

  /// [changed]: for the other devices too.
  Future<void> _keep(Chosen now, {bool changed = true}) async {
    if (changed) {
      _isUnsent = true;
      _change++;
    }
    state = AsyncData(now);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_mode, now.mode.name);
    await prefs.setString(_style, jsonEncode(now.style));
    await prefs.setString(_chats, jsonEncode(now.chats));
    await prefs.setString(_own, jsonEncode(_ownJson(now)));
    if (changed) await prefs.setBool(_unsent, true);
  }

  Future<void> setMode(ThemeMode mode) async {
    final was = await future;
    await _keep((style: was.style, mode: mode, chats: was.chats, own: was.own), changed: false);
  }

  static String _keptFor(String account) => 'look_kept:$account';

  /// [account] came in front: its themes, as they were here the last time.
  /// Those of the account before are kept, if it is still on this device.
  Future<void> turnTo(String account) async {
    final prefs = await SharedPreferences.getInstance();
    final was = await future;
    final before = prefs.getString(_account);
    if (before == null || before == account) return;
    if (ref.read(accountsProvider).value?.any((a) => a.address == before) ?? false) {
      await prefs.setString(_keptFor(before), jsonEncode({'themes': _text(was), 'unsent': _isUnsent}));
    }
    final kept = _read(prefs.getString(_keptFor(account)));
    final themes = switch (kept) { {'themes': final String text} => _read(text), _ => null };
    _isUnsent = kept is Map && kept['unsent'] == true;
    await prefs.setBool(_unsent, _isUnsent);
    await prefs.setString(_account, account);
    await prefs.remove(_keptFor(account));
    final all = themes is Map ? themes : const {};
    await _keep(_chosen(mode: was.mode, style: all['style'], chats: all['chats'], own: all['own']), changed: false);
  }

  /// Brings what [account] has together with what is here. [theirs] is null
  /// when it has nothing yet. Returns what it is to have instead, if anything,
  /// for [sent] to confirm.
  Future<({String text, int change})?> meet(String account, String? theirs) async {
    await turnTo(account);
    final prefs = await SharedPreferences.getInstance();
    final was = await future;
    final before = prefs.getString(_account);
    final read = switch (_read(theirs)) {
      final Map all => _chosen(mode: was.mode, style: all['style'], chats: all['chats'], own: all['own']),
      _ => null,
    };
    if (read == null) {
      // As it came, it is no choice that others should follow.
      if (_isUnsent || _text(was) != _text(_chosen(mode: was.mode, style: null, chats: null, own: null))) await _keep(was);
    } else if (before == null) {
      // The first time: what is chosen there wins, and nothing made here is lost.
      final own = [...read.own];
      for (final o in was.own) {
        if (!own.any((x) => x.style == o.style)) own.add((name: freeName(own, o.name), style: o.style));
      }
      final both = (style: read.style, mode: was.mode, chats: {...was.chats, ...read.chats}, own: own);
      await _keep(both, changed: _text(both) != _text(read));
    } else if (!_isUnsent && _text(read) != _text(was)) {
      await _keep(read, changed: false);
    }
    await prefs.setString(_account, account);
    return _isUnsent ? (text: _text(await future), change: _change) : null;
  }

  /// The account has it, as it was after [change].
  Future<void> sent(int change) async {
    if (change != _change) return;
    _isUnsent = false;
    await (await SharedPreferences.getInstance()).setBool(_unsent, false);
  }

  /// For [chat], or for all without one of their own. A chat goes back to that
  /// with null.
  Future<void> set(Style? style, {String? chat}) async {
    final was = await future;
    await _keep(_with(was, style, chat));
  }

  static Chosen _with(Chosen was, Style? style, String? chat) => chat == null
      ? (style: style ?? const Style(), mode: was.mode, chats: was.chats, own: was.own)
      : (style: was.style, mode: was.mode, chats: {...was.chats, chat: ?style}..removeWhere((c, _) => c == chat && style == null), own: was.own);

  /// Keeps a new theme and chooses it, for [chat] or for all, unless [choose] is false.
  Future<void> add(OwnTheme theme, {String? chat, bool choose = true}) async {
    final was = await future;
    // The same once more only gets another name.
    final own = [...was.own.where((o) => o.style != theme.style), theme];
    final now = (style: was.style, mode: was.mode, chats: was.chats, own: own);
    await _keep(choose ? _with(now, theme.style, chat) : now);
  }

  /// Changes one of the user's, wherever it is used.
  Future<void> change(OwnTheme from, OwnTheme to) async {
    final was = await future;
    await _keep(_instead(was, from.style, to.style, [
      for (final o in was.own)
        if (o == from) to else if (o.style != to.style) o,
    ]));
  }

  /// Takes some off the list. Where they are used, they stay.
  Future<void> remove(Set<OwnTheme> themes) async {
    final was = await future;
    await _keep((style: was.style, mode: was.mode, chats: was.chats, own: [...was.own.where((o) => !themes.contains(o))]));
  }

  static Chosen _instead(Chosen was, Style from, Style to, List<OwnTheme> own) {
    Style now(Style s) => s == from ? to : s;
    return (style: now(was.style), mode: was.mode, chats: was.chats.map((c, s) => MapEntry(c, now(s))), own: own);
  }
}

final lookProvider = AsyncNotifierProvider<ChosenLook, Chosen>(ChosenLook.new);
