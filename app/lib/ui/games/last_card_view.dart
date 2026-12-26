import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/last_card.dart';
import '../../words/tr.dart';
import 'playing_card.dart';

/// Each colour has a shape too, for who can't tell them apart.
({Color color, String name}) _suit(String color) => switch (color) {
      'c' => (color: const Color(0xffd9482b), name: tr('coral')),
      't' => (color: const Color(0xff0c8577), name: tr('teal')),
      'a' => (color: const Color(0xffb87400), name: tr('amber')),
      _ => (color: const Color(0xff7446c4), name: tr('violet')),
    };

String _signWords(String card) => switch (card[1]) {
      'S' => tr('skip'),
      'R' => tr('turn around'),
      'D' => tr('draw two'),
      'W' => tr('any colour'),
      'F' => tr('any colour, draw four'),
      final n => n,
    };

/// A card of this game. With null its back.
class ColorCard extends StatelessWidget {
  const ColorCard(this.card, {super.key, this.dim = false});
  final String? card;

  /// It can't be put down now.
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final card = this.card;
    if (card == null) return const PlayingCard(null);
    return Semantics(
      label: LastCard.wild(card) ? _signWords(card) : '${_suit(card[0]).name} ${_signWords(card)}',
      child: AspectRatio(
        aspectRatio: PlayingCard.ratio,
        child: CustomPaint(painter: _ColorPainter(card, dim, Theme.of(context).textTheme.bodyMedium?.fontFamily)),
      ),
    );
  }
}

Path _shape(String color, Rect at) => switch (color) {
      'c' => Path()..addOval(at),
      't' => Path()..addPolygon([at.topCenter, at.bottomRight, at.bottomLeft], true),
      'a' => Path()..addRRect(RRect.fromRectAndRadius(at.deflate(at.width * 0.07), Radius.circular(at.width * 0.12))),
      _ => Path()..addPolygon([at.topCenter, at.centerRight, at.bottomCenter, at.centerLeft], true),
    };

class _ColorPainter extends CustomPainter {
  _ColorPainter(this.card, this.dim, this.font);
  final String card;
  final bool dim;
  final String? font;

  static const _ink = Color(0xff2b2633);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, wild = LastCard.wild(card);
    final shape = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(w * 0.14));
    canvas
      ..drawRRect(shape.shift(Offset(0, w * 0.02)), Paint()..color = const Color(0x40000000))
      ..drawRRect(shape, Paint()..color = Colors.white)
      ..drawRRect(shape.deflate(w * 0.05), Paint()..color = wild ? _ink : _suit(card[0]).color);
    final middle = Rect.fromCenter(center: size.center(Offset(0, w * 0.1)), width: w * 0.66, height: w * 0.66);
    if (wild) {
      for (final (i, c) in LastCard.colors.indexed) {
        final at = Rect.fromLTWH(middle.left + (i.isOdd ? middle.width / 2 : 0), middle.top + (i > 1 ? middle.height / 2 : 0), middle.width / 2, middle.height / 2).deflate(w * 0.03);
        canvas.drawPath(_shape(c, at), Paint()..color = Color.lerp(_suit(c).color, Colors.white, 0.25)!);
      }
    } else {
      canvas.drawPath(_shape(card[0], middle), Paint()..color = Colors.white.withValues(alpha: 0.24));
      _sign(canvas, middle.center, w * 0.5);
    }
    // In the corner, where it shows when others lie on it.
    if (card[1] != 'W') _sign(canvas, Offset(w * 0.23, w * 0.25), w * 0.32);
    if (!wild) canvas.drawPath(_shape(card[0], Rect.fromCenter(center: Offset(w * 0.23, w * 0.53), width: w * 0.17, height: w * 0.17)), Paint()..color = Colors.white);
    if (dim) canvas.drawRRect(shape, Paint()..color = const Color(0x66808080));
  }

  void _sign(Canvas canvas, Offset at, double size) {
    final icon = switch (card[1]) { 'S' => Icons.block, 'R' => Icons.sync, _ => null };
    final text = TextPainter(
      text: TextSpan(
        text: icon != null ? String.fromCharCode(icon.codePoint) : switch (card[1]) { 'D' => '+2', 'F' => '+4', final n => n },
        style: TextStyle(fontFamily: icon?.fontFamily ?? font, fontSize: card[1] == 'D' || card[1] == 'F' ? size * 0.85 : size, height: 1, color: Colors.white, fontWeight: FontWeight.w800),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text
      ..paint(canvas, at - Offset(text.width / 2, text.height / 2))
      ..dispose();
  }

  @override
  bool shouldRepaint(_ColorPainter old) => (old.card, old.dim, old.font) != (card, dim, font);
}

/// Last card, for who sits at [seat]. Without it one looks on.
class LastCardView extends StatefulWidget {
  const LastCardView(this.round, {super.key, required this.seat, required this.names, this.onPlay, this.onAny});
  final LastCard round;
  final int? seat;
  final List<String> names;

  /// Null when it isn't the user's turn. [onAny]: what can be done at any time.
  final void Function(String move)? onPlay, onAny;

  @override
  State<LastCardView> createState() => _LastCardViewState();
}

class _LastCardViewState extends State<LastCardView> {
  /// By its place in the hand: there are two of most cards.
  int? _chosen;
  bool _says = false;
  String? _seen;
  static String _key(LastCard r) => '${r.scores} ${r.last?.left}';

  List<String> get _hand => widget.seat == null
      ? const []
      : ([...widget.round.hands[widget.seat!]]..sort((a, b) => a[0] == b[0] ? a[1].compareTo(b[1]) : 'ctavw'.indexOf(a[0]).compareTo('ctavw'.indexOf(b[0]))));

  @override
  void didUpdateWidget(LastCardView old) {
    super.didUpdateWidget(old);
    if (widget.onPlay == null || widget.round.hands[widget.round.turn].length != old.round.hands[widget.round.turn].length) {
      _chosen = null;
      _says = false;
    }
    // The one that was drawn is the only one that can go.
    if (widget.round.drawn case final drawn? when widget.onPlay != null) _chosen = _hand.indexOf(drawn);
  }

  Future<void> _put(String card) async {
    String? color;
    if (LastCard.wild(card)) {
      color = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(tr('Which colour is next?')),
          children: [
            for (final c in LastCard.colors)
              SimpleDialogOption(
                onPressed: () => Navigator.of(context).pop(c),
                child: Row(spacing: 16, children: [_Shape(c, 32), Text(_suit(c).name)]),
              ),
          ],
        ),
      );
      if (color == null || !mounted) return;
    }
    widget.onPlay?.call(LastCard.put(card, color: color, call: _says));
  }

  String _did(LastCard round) {
    final did = round.did;
    if (did == null) return '';
    String name(int seat) => widget.names[seat];
    if (did.caught case final who?) return who == widget.seat ? tr('You didn\'t say it was your last card: 2 more') : tr('{0} didn\'t say it was the last card: 2 more', [name(who)]);
    if (did.called) return tr('{0}: “Last card!”', [name(did.seat)]);
    if (did.card == null) return did.seat == widget.seat ? tr('You drew {0}', [did.drew]) : tr('{0} drew {1}', [name(did.seat), did.drew]);
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final round = widget.round, seat = widget.seat, play = widget.onPlay, theme = Theme.of(context), scheme = theme.colorScheme;
    if (round.last case final last? when round.end != null || _seen != _key(round) && round.handMoves < 4) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          Text(
            last.winner == seat ? tr('You won this hand: {0} points', [last.points]) : tr('{0} won this hand: {1} points', [widget.names[last.winner], last.points]),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          for (final (i, left) in last.left.indexed)
            if (left.isNotEmpty) ...[
              Text(widget.names[i], style: theme.textTheme.bodySmall),
              cardFan([for (final c in left) ColorCard(c)], 40),
            ],
          if (round.end == null) FilledButton(onPressed: () => setState(() => _seen = _key(round)), child: Text(tr('Next hand'))),
        ],
      );
    }
    final hand = _hand;
    final chosen = _chosen != null && _chosen! < hand.length ? hand[_chosen!] : null;
    final did = _did(round);
    final said = play == null
        ? ''
        : round.due > 0
            ? hand.any(round.fits)
                ? tr('Pass it on with the same sign, or draw {0}', [round.due])
                : tr('You have to draw {0}', [round.due])
            : round.drawn != null
                ? tr('It fits: put it down, or keep it')
                : hand.any(round.fits)
                    ? tr('Choose a card')
                    : tr('Nothing fits: draw a card');
    final draws = play != null && round.due == 0 && round.drawn == null;
    const across = 8;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 14,
          runSpacing: 6,
          children: [
            Tooltip(message: tr('Which way it goes'), child: Icon(round.back ? Icons.arrow_back : Icons.arrow_forward, size: 20)),
            for (final (i, cards) in round.hands.indexed)
              if (i != seat && !round.out.contains(i))
                Semantics(
                  label: tr('{0} has {1} cards', [widget.names[i], cards.length]),
                  excludeSemantics: true,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 5,
                    children: [
                      const SizedBox(width: 20, child: PlayingCard(null)),
                      Text('${widget.names[i]} ${cards.length}', style: TextStyle(fontWeight: i == round.turn ? FontWeight.w700 : null, color: i == round.turn ? scheme.primary : null)),
                    ],
                  ),
                ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 20,
          children: [
            CardPile(what: tr('Draw a card'), onTap: draws ? () => play(LastCard.draw) : null, child: const ColorCard(null)),
            CardPile(what: '', child: ColorCard(round.pile.last)),
            Semantics(
              label: tr('The colour is {0}', [_suit(round.color).name]),
              child: _Shape(round.color, 40),
            ),
          ],
        ),
        if (did.isNotEmpty) Text(did, textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
        if (said.isNotEmpty) Semantics(liveRegion: true, child: Text(said, textAlign: TextAlign.center)),
        if (round.silent case final who? when seat != null && who != seat && widget.onAny != null)
          FilledButton.tonalIcon(
            onPressed: () => widget.onAny!(LastCard.catchOut(who)),
            icon: const Icon(Icons.campaign_outlined),
            label: Text(tr('{0} didn\'t say “Last card!”', [widget.names[who]])),
          ),
        if (seat != null && !round.out.contains(seat)) ...[
          const SizedBox(height: 4),
          for (var from = 0; from < hand.length; from += across)
            cardFan([
              for (var i = from; i < min(from + across, hand.length); i++)
                Semantics(
                  button: play != null,
                  selected: _chosen == i,
                  child: GestureDetector(
                    onTap: play == null || !round.fits(hand[i]) ? null : () => _chosen == i ? unawaited(_put(hand[i])) : setState(() => _chosen = i),
                    child: AnimatedSlide(
                      offset: Offset(0, _chosen == i ? -0.14 : 0),
                      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 120),
                      child: ColorCard(hand[i], dim: play != null && !round.fits(hand[i])),
                    ),
                  ),
                ),
            ], 60),
          if (play != null)
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                // It is up to them to think of it.
                if (hand.length == 2 && round.asksToCall && hand.any(round.fits))
                  FilterChip(label: Text(tr('“Last card!”')), selected: _says, onSelected: (on) => setState(() => _says = on)),
                if (round.due > 0) OutlinedButton(onPressed: () => play(LastCard.take), child: Text(tr('Draw {0}', [round.due]))),
                if (round.drawn != null) OutlinedButton(onPressed: () => play(LastCard.keep), child: Text(tr('Keep it'))),
                FilledButton(onPressed: chosen == null || !round.fits(chosen) ? null : () => unawaited(_put(chosen)), child: Text(tr('Put down'))),
              ],
            ),
        ],
      ],
    );
  }
}

class _Shape extends StatelessWidget {
  const _Shape(this.color, this.size);
  final String color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _ShapePainter(color));
}

class _ShapePainter extends CustomPainter {
  _ShapePainter(this.color);
  final String color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(_shape(color, Offset.zero & size), Paint()..color = _suit(color).color);

  @override
  bool shouldRepaint(_ShapePainter old) => old.color != color;
}
