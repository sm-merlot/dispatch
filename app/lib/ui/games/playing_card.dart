import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/cards.dart';
import '../../words/tr.dart';
import 'boards.dart';

String cardWords(int card) => tr('The {0} of {1}', [
      switch (Cards.rank(card)) { 0 => tr('Ace'), 10 => tr('Jack'), 11 => tr('Queen'), 12 => tr('King'), final r => '${r + 1}' },
      [tr('spades'), tr('hearts'), tr('diamonds'), tr('clubs')][Cards.suit(card)],
    ]);

/// A card, or with null its back.
class PlayingCard extends StatelessWidget {
  const PlayingCard(this.card, {super.key, this.marked = false});
  final int? card;

  /// It goes together with others.
  final bool marked;

  static const ratio = 0.7;

  @override
  Widget build(BuildContext context) {
    final colors = gameColors(context);
    return Semantics(
      label: card == null ? tr('A hidden card') : cardWords(card!),
      child: AspectRatio(
        aspectRatio: ratio,
        child: CustomPaint(
          painter: _CardPainter(card, marked ? colors.mark : null, colors.mine.first, Theme.of(context).textTheme.bodyMedium?.fontFamily),
        ),
      ),
    );
  }
}

class _CardPainter extends CustomPainter {
  _CardPainter(this.card, this.mark, this.back, this.font);
  final int? card;
  final Color? mark;
  final Color back;
  final String? font;

  static const _black = Color(0xff24202c), _red = Color(0xffc62840), _paper = Color(0xfffdfbf7);

  /// In a square of 1, as paths: as text some phones make emojis of them.
  static final _suits = [
    // Spade, a heart upside down with a foot.
    Path()
      ..moveTo(0.5, 0.04)
      ..cubicTo(0.6, 0.25, 0.95, 0.4, 0.95, 0.62)
      ..cubicTo(0.95, 0.84, 0.65, 0.86, 0.55, 0.68)
      ..lineTo(0.64, 0.96)
      ..lineTo(0.36, 0.96)
      ..lineTo(0.45, 0.68)
      ..cubicTo(0.35, 0.86, 0.05, 0.84, 0.05, 0.62)
      ..cubicTo(0.05, 0.4, 0.4, 0.25, 0.5, 0.04),
    Path()
      ..moveTo(0.5, 0.95)
      ..cubicTo(0.4, 0.72, 0.04, 0.58, 0.04, 0.32)
      ..cubicTo(0.04, 0.04, 0.42, 0.0, 0.5, 0.28)
      ..cubicTo(0.58, 0.0, 0.96, 0.04, 0.96, 0.32)
      ..cubicTo(0.96, 0.58, 0.6, 0.72, 0.5, 0.95),
    Path()..addPolygon(const [Offset(0.5, 0.02), Offset(0.88, 0.5), Offset(0.5, 0.98), Offset(0.12, 0.5)], true),
    Path()
      ..addOval(Rect.fromCircle(center: const Offset(0.5, 0.26), radius: 0.22))
      ..addOval(Rect.fromCircle(center: const Offset(0.26, 0.58), radius: 0.22))
      ..addOval(Rect.fromCircle(center: const Offset(0.74, 0.58), radius: 0.22))
      ..addPolygon(const [Offset(0.44, 0.35), Offset(0.56, 0.35), Offset(0.65, 0.96), Offset(0.35, 0.96)], true),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final shape = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w * 0.12));
    canvas.drawRRect(shape.shift(Offset(0, w * 0.02)), Paint()..color = const Color(0x40000000));
    final card = this.card;
    if (card == null) {
      canvas
        ..drawRRect(shape, Paint()..color = _paper)
        ..drawRRect(shape.deflate(w * 0.07), Paint()..color = back)
        ..save()
        ..clipRRect(shape.deflate(w * 0.07));
      final line = Paint()
        ..color = _paper.withValues(alpha: 0.35)
        ..strokeWidth = w * 0.03;
      for (var x = -size.height; x < w; x += w * 0.16) {
        canvas
          ..drawLine(Offset(x, 0), Offset(x + size.height, size.height), line)
          ..drawLine(Offset(x + size.height, 0), Offset(x, size.height), line);
      }
      canvas.restore();
      return;
    }
    final ink = Cards.red(card) ? _red : _black;
    canvas
      ..drawRRect(shape, Paint()..color = mark == null ? _paper : Color.lerp(_paper, mark, 0.28)!)
      ..drawRRect(
          shape.deflate(0.5),
          Paint()
            ..style = PaintingStyle.stroke
            ..color = const Color(0x33000000));
    final name = Cards.nameOf(card)[0];
    final text = TextPainter(
      text: TextSpan(text: name == 'T' ? '10' : name, style: TextStyle(fontFamily: font, fontSize: w * 0.4, height: 1, color: ink, fontWeight: FontWeight.w800, letterSpacing: name == 'T' ? -w * 0.03 : 0)),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, Offset(w * 0.08, w * 0.07));
    void suit(Offset at, double s) => canvas.drawPath(_suits[Cards.suit(card)].transform((Matrix4.identity()..translateByDouble(at.dx, at.dy, 0, 1)..scaleByDouble(s, s, 1, 1)).storage), Paint()..color = ink);
    // Under its number, where it shows when others lie on it.
    suit(Offset(w * 0.09, w * 0.5), w * 0.26);
    suit(Offset(w * 0.44, size.height - w * 0.56), w * 0.46);
    text.dispose();
  }

  @override
  bool shouldRepaint(_CardPainter old) => (old.card, old.mark, old.back, old.font) != (card, mark, back, font);
}

/// Cards of this [width] beside each other, on top of each other as far as
/// needed.
Widget cardFan(List<Widget> cards, double width) => LayoutBuilder(
      builder: (context, box) {
        final step = cards.length < 2 ? 0.0 : min(width + 4, (box.maxWidth - width) / (cards.length - 1));
        return SizedBox(
          width: width + step * max(0, cards.length - 1),
          height: width / PlayingCard.ratio,
          child: Stack(
            clipBehavior: Clip.none,
            children: [for (final (i, c) in cards.indexed) Positioned(left: i * step, width: width, height: width / PlayingCard.ratio, child: c)],
          ),
        );
      },
    );

/// Cards on a pile, with a line around it when one can be taken.
class CardPile extends StatelessWidget {
  const CardPile({super.key, required this.what, required this.child, this.onTap, this.under});

  /// What a tap does.
  final String what;
  final Widget? child;
  final VoidCallback? onTap;
  final String? under;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Semantics(
            button: onTap != null,
            hint: onTap == null ? null : what,
            child: GestureDetector(
              onTap: onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(width: 2.5, color: onTap == null ? Colors.transparent : Theme.of(context).colorScheme.primary),
                ),
                child: SizedBox(width: 62, height: 62 / PlayingCard.ratio, child: child),
              ),
            ),
          ),
          if (under case final under?) Text(under, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
}
