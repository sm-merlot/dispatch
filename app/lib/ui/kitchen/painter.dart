import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/kitchen.dart';
import '../../words/tr.dart';
import '../brawl/painter.dart';
import '../fast/sparks.dart';

const _steps = Kitchen.tile * 1.0;

const soupColors = {Food.tomato: Color(0xffe5533a), Food.onion: Color(0xffe9c46a), Food.mushroom: Color(0xffa9866b)};

class KitchenPainter extends CustomPainter {
  KitchenPainter(this.game, this.sparks, {required this.names, required this.me, super.repaint});
  final Kitchen game;
  final Sparks sparks;

  final List<String> names;
  final int me;

  @override
  void paint(Canvas canvas, Size size) {
    const all = Size(Kitchen.wide * _steps, Kitchen.high * _steps);
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xff33444f));
    // The orders are above it.
    final scale = min(size.width / all.width, (size.height - 58) / all.height);
    canvas
      // Not below the buttons, where there is room.
      ..translate(min((size.width - all.width * scale) / 2, max(8, size.width - all.width * scale - 208)), 56)
      ..scale(scale);
    if (game.level == Kitchen.ship) {
      // It leans, with the sea around it.
      canvas
        ..translate(all.width / 2, all.height / 2)
        ..rotate(game.lean / 9000)
        ..scale(0.93)
        ..translate(-all.width / 2, -all.height / 2);
    }
    for (var y = 0; y < Kitchen.high; y++) {
      for (var x = 0; x < Kitchen.wide; x++) {
        _floor(canvas, x, y);
      }
    }
    for (var y = 0; y < Kitchen.high; y++) {
      for (var x = 0; x < Kitchen.wide; x++) {
        _tile(canvas, x, y);
      }
    }
    for (final t in game.tosses.where((t) => t.lies)) {
      _toss(canvas, t);
    }
    // Who is further down is in front.
    final order = [for (var i = 0; i < game.cooks.length; i++) if (!game.cooks[i].gone && game.cooks[i].away == 0) i]..sort((a, b) => game.cooks[a].y.compareTo(game.cooks[b].y));
    for (final i in order) {
      _cook(canvas, i);
    }
    if (me < game.cooks.length) _chosen(canvas, game.cooks[me]);
    for (final t in game.tosses.where((t) => !t.lies)) {
      _toss(canvas, t);
    }
    if (game.prey case final at?) _bird(canvas, at);
    if (game.rushes) _rush(canvas, all);
    sparks.paint(canvas);
  }

  /// Around what the user's own cook would pick up, use or chop now.
  void _chosen(Canvas canvas, Cook c) {
    if (c.gone || c.away > 0) return;
    final at = game.facing(c), lies = game.within(c, at);
    if (at == null && lies == null) return;
    final box = lies != null
        ? Rect.fromCenter(center: Offset(lies.x / Kitchen.one, lies.y / Kitchen.one), width: 46, height: 46)
        : Rect.fromLTWH(at! % Kitchen.wide * _steps, at ~/ Kitchen.wide * _steps, _steps, _steps);
    final edge = RRect.fromRectAndRadius(box.inflate(1 + sin(game.time * 0.12) * 1.5), Radius.circular(lies != null ? 26 : 9));
    canvas
      ..drawRRect(edge, Paint()..color = Colors.white.withValues(alpha: 0.22))
      ..drawRRect(edge, Paint()..color = const Color(0xff2a2430)..style = PaintingStyle.stroke..strokeWidth = 8)
      ..drawRRect(edge, Paint()..color = const Color(0xffffe04a)..style = PaintingStyle.stroke..strokeWidth = 4.5);
  }

  void _toss(Canvas canvas, Toss t) {
    // Nobody wanted it.
    if (t.lies && t.time > Kitchen.lost - 180 && (t.time ~/ 10).isOdd) return;
    final at = Offset(t.x / Kitchen.one, t.y / Kitchen.one), up = t.lies ? 0.0 : sin(min(1, t.time / Kitchen.flight) * pi) * 46 + 14;
    canvas
      ..drawOval(Rect.fromCenter(center: at + const Offset(0, 12), width: 30 - up * 0.2, height: 11), Paint()..color = Colors.black26)
      ..save()
      ..translate(at.dx, at.dy - up)
      ..rotate(t.lies ? 0 : t.time * 0.22);
    _thing(canvas, Offset.zero, t.thing);
    canvas.restore();
  }

  /// The one that eats out of every bin over there.
  void _bird(Canvas canvas, int prey) {
    final t = game.time * 1.0, down = min(1.0, game.swoop / Kitchen.circles), goal = Offset((prey % Kitchen.wide + 0.5) * _steps, (prey ~/ Kitchen.wide + 0.5) * _steps);
    final at = goal + Offset(cos(t * 0.06) * 90 * (1 - down), sin(t * 0.06) * 34 * (1 - down) - 26 - (1 - down) * 70);
    final ink = Paint()..color = const Color(0xff2a2430)..style = PaintingStyle.stroke..strokeWidth = 3..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    canvas
      ..drawOval(Rect.fromCenter(center: goal, width: 24 + down * 26, height: 12 + down * 12), Paint()..color = Colors.black.withValues(alpha: 0.12 + down * 0.2))
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(sin(t * 0.06) > 0 ? -1 : 1, 1);
    for (final side in const [-1.0, 1.0]) {
      final flap = sin(t * 0.45) * 20;
      final wing = Path()
        ..moveTo(-6, -4)
        ..quadraticBezierTo(-8 + side * 14, -30 - flap, -14 + side * 30, -22 - flap)
        ..quadraticBezierTo(-6 + side * 16, -8, 8, 0)
        ..close();
      canvas
        ..drawPath(wing, Paint()..color = side < 0 ? const Color(0xffdcdfe4) : Colors.white)
        ..drawPath(wing, ink);
    }
    final body = Rect.fromCenter(center: Offset.zero, width: 46, height: 26);
    canvas
      ..drawOval(body, Paint()..color = Colors.white)
      ..drawOval(body, ink)
      ..drawLine(const Offset(18, -6), const Offset(28, -20), Paint()..color = const Color(0xff2a2430)..strokeWidth = 9..strokeCap = StrokeCap.round)
      ..drawCircle(const Offset(30, -22), 8, Paint()..color = const Color(0xff2a2430))
      ..drawPath(Path()..moveTo(35, -24)..quadraticBezierTo(54, -20, 55, -1), ink..strokeWidth = 5)
      ..drawCircle(const Offset(32, -24), 2.4, Paint()..color = Colors.white)
      ..restore();
  }

  /// Bells ring, and the whole street stands in line.
  void _rush(Canvas canvas, Size all) {
    final swing = sin(game.time * 0.3) * 4;
    emoji(canvas, '🔔', Offset(all.width - _steps / 2 + swing, 2 * _steps - 8), 30);
    // Only at first, or one doesn't see what is below it.
    if (game.time % Kitchen.rush > 240) return;
    final words = TextPainter(
      text: TextSpan(text: tr('Rush hour! Bigger tips'), style: const TextStyle(color: Color(0xff2a2430), fontSize: 24, fontWeight: FontWeight.w800, fontFamily: 'Roboto')),
      textDirection: TextDirection.ltr,
    )..layout();
    final at = Rect.fromCenter(center: Offset(all.width / 2, 26 + swing * 0.4), width: words.width + 100, height: 40);
    canvas
      ..drawRRect(RRect.fromRectAndRadius(at, const Radius.circular(20)), Paint()..color = const Color(0xffffd166))
      ..drawRRect(RRect.fromRectAndRadius(at, const Radius.circular(20)), Paint()..color = const Color(0xff2a2430)..style = PaintingStyle.stroke..strokeWidth = 3);
    words.paint(canvas, at.topLeft + const Offset(50, 6));
    emoji(canvas, '🥖', at.centerLeft + const Offset(26, 0), 24);
    emoji(canvas, '🥐', at.centerRight - const Offset(26, 0), 24);
  }

  void _floor(Canvas canvas, int x, int y) {
    final at = Rect.fromLTWH(x * _steps, y * _steps, _steps, _steps);
    final kind = game.kindAt(x, y), even = (x + y).isEven, t = game.time;
    final (light, dark) = switch (kind) {
      '~' => (const Color(0xffe3f5ff), const Color(0xffd0ecfb)),
      'w' => (const Color(0xff3f9bd1), const Color(0xff3a92c6)),
      '<' || '>' || '^' || 'v' => (const Color(0xff5a6169), const Color(0xff535a62)),
      _ when game.level == Kitchen.barbecue => (const Color(0xffe39a5c), const Color(0xffdc9051)),
      _ when game.level == Kitchen.bakery => (const Color(0xfffbf3e4), const Color(0xffb7cbe0)),
      _ when game.level == Kitchen.ship => (const Color(0xffd9a86c), const Color(0xffcf9c5f)),
      _ => (const Color(0xfff3e6d0), const Color(0xffe8d5b5)),
    };
    canvas.drawRect(at.inflate(0.5), Paint()..color = even ? light : dark);
    switch (kind) {
      case '~':
        canvas.drawLine(at.topLeft + Offset(12.0 + x * 5 % 20, 40), at.topLeft + Offset(28.0 + x * 5 % 20, 24), Paint()..color = Colors.white..strokeWidth = 3..strokeCap = StrokeCap.round);
      case 'w':
        for (var i = 0; i < 2; i++) {
          final wave = Offset(8 + sin(t * 0.05 + i * 2 + x) * 5, 22.0 + i * 20);
          canvas.drawArc(Rect.fromLTWH(at.left + wave.dx, at.top + wave.dy, 40, 12), 0, pi, false, Paint()..color = Colors.white60..style = PaintingStyle.stroke..strokeWidth = 3);
        }
      case '<' || '>' || '^' || 'v':
        canvas
          ..save()
          ..clipRect(at)
          ..translate(at.center.dx, at.center.dy)
          ..rotate(switch (kind) { '>' => 0, 'v' => pi / 2, '<' => pi, _ => -pi / 2 });
        for (var i = -1; i < 2; i++) {
          final dx = i * 32.0 + t * 430 / 256 % 32;
          canvas.drawPath(Path()..moveTo(dx - 7, -13)..lineTo(dx + 6, 0)..lineTo(dx - 7, 13), Paint()..color = const Color(0xffffd166)..style = PaintingStyle.stroke..strokeWidth = 5);
        }
        canvas.restore();
      case '*':
        final hot = game.erupts(x, y), soon = game.smokes(x, y);
        canvas
          ..drawCircle(at.center, 26, Paint()..color = const Color(0xff5d4037))
          ..drawCircle(at.center, 19 + (hot ? sin(t * 0.6) * 3 : 0), Paint()..color = hot ? const Color(0xffff7a1a) : soon && (t ~/ 8).isEven ? const Color(0xffd84315) : const Color(0xff3e2723));
        for (var i = 0; i < (hot ? 7 : soon ? 3 : 0); i++) {
          final up = (t * 0.03 + i / 7) % 1;
          canvas.drawCircle(at.center + Offset(sin(i * 2.4) * up * 34, -up * (hot ? 70 : 40)), 9 * (1 - up) + 3, Paint()..color = (hot ? Color.lerp(const Color(0xffffe066), const Color(0xffe53935), up)! : Colors.grey).withValues(alpha: 1 - up));
        }
      default:
    }
  }

  void _tile(Canvas canvas, int x, int y) {
    final kind = game.kindAt(x, y);
    if (Kitchen.isFloor(kind)) return;
    final at = Rect.fromLTWH(x * _steps, y * _steps, _steps, _steps), middle = at.center;
    if (kind == '|' || kind == '-') {
      final shut = game.shut(kind), left = Kitchen.turns - game.time % Kitchen.turns;
      final color = shut ? const Color(0xffc9483a) : const Color(0xff69b36b);
      // It blinks before it turns.
      final faint = left < 90 && (left ~/ 10).isOdd ? 0.35 : 1.0;
      canvas.drawRRect(RRect.fromRectAndRadius(shut ? at.deflate(8) : Rect.fromLTWH(at.left + 4, at.top + 4, 10, _steps - 8), const Radius.circular(8)), Paint()..color = color.withValues(alpha: faint));
      return;
    }
    final (front, board) = switch (game.level) {
      Kitchen.barbecue => (const Color(0xff6d6a5c), const Color(0xffa8a48c)),
      Kitchen.bakery => (const Color(0xff3d5a80), const Color(0xfff0e6da)),
      _ => (const Color(0xff8a5a3b), const Color(0xffc58a5c)),
    };
    canvas
      ..drawRect(at, Paint()..color = front)
      ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(at.left + 1, at.top + 1, at.right - 1, at.bottom - 9), const Radius.circular(6)), Paint()..color = board);
    final top = middle - const Offset(0, 4), index = y * Kitchen.wide + x;
    switch (kind) {
      case _ when Food.of(kind) != null:
        final food = Food.of(kind)!;
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: top, width: 54, height: 48), const Radius.circular(6)), Paint()..color = const Color(0xff6f4a30));
        _food(canvas, food, top, 34);
      case 'C':
        canvas
          ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: top, width: 52, height: 40), const Radius.circular(7)), Paint()..color = const Color(0xfff2ddb8))
          ..drawLine(top + const Offset(20, -14), top + const Offset(20, 14), Paint()..color = const Color(0xff9aa4ab)..strokeWidth = 5..strokeCap = StrokeCap.round);
      case 'D':
        if (game.washes) canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: top, width: 54, height: 48), const Radius.circular(8)), Paint()..color = const Color(0xff9c6b45));
        _pile(canvas, top, game.washes ? min(5, game.clean) : 3);
      case 'R':
        final box = RRect.fromRectAndRadius(Rect.fromCenter(center: top, width: 54, height: 48), const Radius.circular(8));
        canvas
          ..drawRRect(box, Paint()..color = const Color(0xffb0a08c))
          ..drawRRect(box, Paint()..color = const Color(0xff7b6a57)..style = PaintingStyle.stroke..strokeWidth = 3);
        _pile(canvas, top, min(5, game.returned), dirty: true);
      case 'W':
        _sink(canvas, top);
      case 'O':
        _oven(canvas, top, index);
        return;
      case 'H':
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: top, width: 58, height: 50), const Radius.circular(8)), Paint()..color = const Color(0xff4f8f6a));
        final arrow = Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 5..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
        for (final d in const [-8.0, 6.0]) {
          canvas.drawPath(Path()..moveTo(top.dx + d - 4, top.dy - 11)..lineTo(top.dx + d + 7, top.dy)..lineTo(top.dx + d - 4, top.dy + 11), arrow);
        }
      case 'B':
        canvas
          ..drawCircle(top, 22, Paint()..color = const Color(0xff596670))
          ..drawCircle(top, 15, Paint()..color = const Color(0xff2f383f));
      case 'P' || 'F':
        final hot = switch (Thing.potOf(game.things[index] ?? 0)) { final id? => game.pots[id].count > 0 && !game.pots[id].burnt, _ => false };
        canvas
          ..drawCircle(top, 27, Paint()..color = const Color(0xff3b3f45))
          ..drawCircle(top, 27, Paint()..color = hot ? const Color(0xffff8a3c) : const Color(0xff5b6168)..style = PaintingStyle.stroke..strokeWidth = 3);
        for (final r in const [9.0, 17.0]) {
          canvas.drawCircle(top, r, Paint()..color = hot ? const Color(0xffff8a3c) : const Color(0xff5b6168)..style = PaintingStyle.stroke..strokeWidth = 3);
        }
    }
    if (game.things[index] case final thing?) _thing(canvas, top, thing);
    if (game.cut[index] case final n?) _ring(canvas, top, n / Kitchen.chopping, const Color(0xff4caf50));
  }

  void _pile(Canvas canvas, Offset at, int n, {bool dirty = false}) {
    for (var i = 0; i < n; i++) {
      _plate(canvas, at + Offset(0, 6.0 - i * 5), 20, dirty: dirty);
    }
  }

  void _sink(Canvas canvas, Offset at) {
    final t = game.time;
    canvas
      ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: 60, height: 52), const Radius.circular(8)), Paint()..color = const Color(0xffb8c4cc))
      ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(at.dx - 27, at.dy - 20, 34, 42), const Radius.circular(7)), Paint()..color = const Color(0xff5fb7dd));
    if (game.sink > 0) {
      _pile(canvas, at + const Offset(-10, 2), min(3, game.sink), dirty: true);
      for (var i = 0; i < 5; i++) {
        canvas.drawCircle(at + Offset(-22.0 + i * 6, 12 + sin(t * 0.08 + i * 2) * 4), 4.5 - i % 2, Paint()..color = Colors.white.withValues(alpha: 0.85));
      }
    }
    // The tap, and beside it what is clean.
    canvas.drawPath(Path()..moveTo(at.dx - 10, at.dy - 24)..lineTo(at.dx - 10, at.dy - 12), Paint()..color = const Color(0xff66757f)..style = PaintingStyle.stroke..strokeWidth = 6..strokeCap = StrokeCap.round);
    for (var i = 0; i < min(4, game.rinsed); i++) {
      _plate(canvas, at + Offset(18, 10.0 - i * 6), 10);
    }
    if (game.rinse > 0) _ring(canvas, at, game.rinse / Kitchen.washing, const Color(0xff4caf50));
  }

  void _oven(Canvas canvas, Offset at, int index) {
    final inside = game.things.containsKey(index), time = game.ovens[index]!;
    final box = RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: 58, height: 52), const Radius.circular(8));
    canvas
      ..drawRRect(box, Paint()..color = const Color(0xff8b3f2b))
      ..drawRRect(box, Paint()..color = const Color(0xff5a2618)..style = PaintingStyle.stroke..strokeWidth = 3)
      ..drawPath(Path()..addArc(Rect.fromCenter(center: at + const Offset(0, 14), width: 44, height: 60), pi, pi)..close(), Paint()..color = inside ? Color.lerp(const Color(0xffff8a3c), const Color(0xffffc107), (sin(game.time * 0.2) + 1) / 2)! : const Color(0xff2b1712));
    if (!inside) return;
    final burnt = game.isBurnt(index);
    _pizza(canvas, at + const Offset(0, 4), burnt ? Thing.burnt : game.isBaked(index) ? Thing.baked : Thing.ready, 15);
    if (!burnt) _cooking(canvas, at, time, Kitchen.baking, Kitchen.baking + Kitchen.burning);
    if (time >= Kitchen.baking) _steam(canvas, at, black: burnt);
  }

  /// First until it is ready, and then until it is too late.
  void _cooking(Canvas canvas, Offset at, int time, int needs, int lasts) {
    if (time < needs) return _ring(canvas, at, time / needs, const Color(0xff4caf50));
    final left = 1 - (time - needs) / (lasts - needs);
    // Hurry up.
    if (left > 0.4 || (game.time ~/ 8).isEven) _ring(canvas, at, left, Color.lerp(const Color(0xffe53935), const Color(0xffffc107), left)!);
  }

  void _steam(Canvas canvas, Offset at, {required bool black}) {
    for (var i = 0; i < 3; i++) {
      final t = (game.time * 0.02 + i / 3) % 1;
      canvas.drawCircle(at + Offset(sin(game.time * 0.08 + i * 2) * 6, -14 - t * 34), 5 + t * 7, Paint()..color = (black ? Colors.black : Colors.white).withValues(alpha: 0.5 * (1 - t)));
    }
  }

  void _pot(Canvas canvas, Offset at, Pot pot) {
    final black = pot.burnt;
    if (pot.pan) {
      canvas
        ..drawLine(at + const Offset(14, 12), at + const Offset(27, 24), Paint()..color = const Color(0xff4a3226)..strokeWidth = 8..strokeCap = StrokeCap.round)
        ..drawCircle(at, 21, Paint()..color = const Color(0xff2d3136))
        ..drawCircle(at, 17, Paint()..color = const Color(0xff464c53));
    } else {
      canvas
        ..drawRect(Rect.fromCenter(center: at, width: 56, height: 9), Paint()..color = const Color(0xff8d969e))
        ..drawCircle(at, 21, Paint()..color = const Color(0xffaab3ba))
        ..drawCircle(at, 17, Paint()..color = const Color(0xff6b747b));
    }
    final food = pot.food, part = pot.part;
    if (food == null || part == null) return;
    if (black) {
      canvas.drawCircle(at, 15, Paint()..color = const Color(0xff1d1a18));
    } else if (part.soup) {
      canvas.drawCircle(at, 7 + min(pot.count, Kitchen.inPot) * 3.3, Paint()..color = soupColors[food]!);
      emoji(canvas, food.sign, at, 17);
    } else {
      _part(canvas, part, at, raw: !pot.done);
    }
    if (!black && !(pot.calm && pot.done)) _cooking(canvas, at, pot.time, pot.needs, pot.lasts);
    // How much is still missing.
    for (var i = 0; !pot.full && i < pot.room; i++) {
      final dot = at + Offset(-13.0 + i * 13, 27);
      canvas
        ..drawCircle(dot, 6, Paint()..color = const Color(0xff2b1712))
        ..drawCircle(dot, 4, Paint()..color = i < pot.count ? Colors.white : const Color(0xff7b6a57));
    }
    if (black || pot.done) _steam(canvas, at, black: black);
  }

  void _ring(Canvas canvas, Offset at, double part, Color color) {
    final box = Rect.fromCircle(center: at, radius: 27);
    canvas
      ..drawArc(box, 0, 2 * pi, false, Paint()..color = Colors.black26..style = PaintingStyle.stroke..strokeWidth = 7)
      ..drawArc(box, -pi / 2, 2 * pi * part.clamp(0, 1), false, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 7..strokeCap = StrokeCap.round);
  }

  void _plate(Canvas canvas, Offset at, double r, {bool dirty = false}) {
    canvas
      ..drawOval(Rect.fromCenter(center: at + const Offset(0, 2), width: r * 2, height: r * 1.7), Paint()..color = Colors.black26)
      ..drawOval(Rect.fromCenter(center: at, width: r * 2, height: r * 1.7), Paint()..color = Colors.white)
      ..drawOval(Rect.fromCenter(center: at, width: r * 1.35, height: r * 1.1), Paint()..color = const Color(0xffe3e8ec));
    if (!dirty) return;
    for (final (dx, dy, size) in const [(-0.25, 0.1, 0.5), (0.3, -0.15, 0.36), (0.15, 0.3, 0.26)]) {
      canvas.drawOval(Rect.fromCenter(center: at + Offset(dx * r, dy * r), width: r * size * 1.5, height: r * size), Paint()..color = const Color(0xff8a6a3a));
    }
  }

  /// As it comes out of its crate. Some have no sign of their own.
  void _food(Canvas canvas, Food food, Offset at, double size) {
    switch (food) {
      case Food.wrap:
        canvas
          ..drawCircle(at, size * 0.46, Paint()..color = const Color(0xffe8c98f))
          ..drawCircle(at, size * 0.46, Paint()..color = const Color(0xffc79c58)..style = PaintingStyle.stroke..strokeWidth = 2);
        for (final (dx, dy) in const [(-0.2, -0.1), (0.15, -0.2), (0.05, 0.2), (0.25, 0.1)]) {
          canvas.drawCircle(at + Offset(dx, dy) * size, size * 0.06, Paint()..color = const Color(0xffc79c58));
        }
      case Food.nori:
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: size * 0.85, height: size * 0.7), const Radius.circular(3)), Paint()..color = const Color(0xff1f4031));
        for (final dy in const [-0.16, 0.0, 0.16]) {
          canvas.drawLine(at + Offset(-0.32, dy) * size, at + Offset(0.32, dy) * size, Paint()..color = const Color(0xff34604b)..strokeWidth = 2);
        }
      case Food.dough:
        canvas
          ..drawOval(Rect.fromCenter(center: at + Offset(0, size * 0.08), width: size * 0.95, height: size * 0.75), Paint()..color = const Color(0xffd3b98a))
          ..drawOval(Rect.fromCenter(center: at, width: size * 0.9, height: size * 0.7), Paint()..color = const Color(0xfff2dfb6));
      default:
        emoji(canvas, food.sign, at, size);
    }
  }

  void _pizza(Canvas canvas, Offset at, int thing, double r) {
    final on = Thing.onDough(thing) ?? 3, burnt = thing == Thing.burnt, baked = thing == Thing.baked;
    canvas
      ..drawCircle(at, r, Paint()..color = burnt ? const Color(0xff2a211c) : baked ? const Color(0xffc98a3f) : const Color(0xfff2dfb6))
      ..drawCircle(at, r * 0.8, Paint()..color = burnt ? const Color(0xff1a1412) : on & 1 != 0 ? const Color(0xffd9432f) : const Color(0xffead2a0));
    if (burnt || on & 2 == 0) return;
    for (final (dx, dy) in const [(-0.4, -0.25), (0.3, -0.4), (0.45, 0.2), (-0.1, 0.1), (-0.35, 0.4), (0.15, 0.5)]) {
      canvas.drawCircle(at + Offset(dx, dy) * r, r * (baked ? 0.27 : 0.2), Paint()..color = const Color(0xffffd95c));
    }
  }

  /// Ready to eat, or in the pan.
  void _part(Canvas canvas, Part part, Offset at, {bool raw = false}) {
    Paint fill(int color) => Paint()..color = Color(color);
    switch (part) {
      case Part.meat:
        canvas
          ..drawOval(Rect.fromCenter(center: at + const Offset(0, 2), width: 27, height: 22), fill(raw ? 0xffa8433f : 0xff4a2a1a))
          ..drawOval(Rect.fromCenter(center: at, width: 27, height: 21), fill(raw ? 0xffd9605a : 0xff74452b));
      case Part.onions:
        for (var i = 0; i < 6; i++) {
          canvas.drawArc(Rect.fromCenter(center: at + Offset(cos(i * 1.05) * 7, sin(i * 1.05) * 6), width: 11, height: 9), i * 1.0, 4, false, Paint()..color = Color(raw ? 0xfff3e4c8 : 0xffc58a35)..style = PaintingStyle.stroke..strokeWidth = 3);
        }
      case Part.pancake:
        canvas
          ..drawCircle(at + const Offset(0, 1), 15, fill(raw ? 0xffe9cf95 : 0xffa9692a))
          ..drawCircle(at, 13, fill(raw ? 0xfff7e6b8 : 0xffd99a48));
      case Part.rice:
        canvas.drawOval(Rect.fromCenter(center: at, width: 28, height: 22), fill(raw ? 0xffc9dbe4 : 0xffffffff));
        for (var i = 0; i < 9; i++) {
          canvas.drawCircle(at + Offset(cos(i * 2.4) * (3 + i), sin(i * 2.4) * (2 + i * 0.8)), 2, fill(0xffd5dade));
        }
      case Part.pizza:
        _pizza(canvas, at, Thing.baked, 18);
      case Part(soup: true):
        canvas.drawOval(Rect.fromCenter(center: at, width: 31, height: 25), Paint()..color = soupColors[part.food]!);
        emoji(canvas, part.food.sign, at, 15);
      case Part(way: Way.cut):
        _chopped(canvas, part.food, at, 14);
      default:
        _food(canvas, part.food, at, 26);
    }
  }

  void _chopped(Canvas canvas, Food food, Offset at, double size) {
    for (final d in const [Offset(-0.5, 0.25), Offset(0.5, 0.25), Offset(0, -0.4)]) {
      emoji(canvas, food.sign, at + d * size, size * 0.8);
    }
  }

  void _thing(Canvas canvas, Offset at, int thing) {
    if (Thing.rawFood(thing) case final food?) return _food(canvas, food, at, 32);
    if (Thing.choppedFood(thing) case final food?) return _chopped(canvas, food, at, 20);
    if (Thing.potOf(thing) case final id?) return _pot(canvas, at, game.pots[id]);
    if (Thing.dirtyOnes(thing) case final n when n > 0) return _pile(canvas, at, min(5, n), dirty: true);
    if (!Thing.isPlate(thing)) return _pizza(canvas, at, thing, 21);
    _plate(canvas, at, 22);
    if (Thing.dish(thing) case final dish? when !dish.soup && dish != Dish.pizza) return emoji(canvas, dish.sign, at, 30);
    final parts = [for (final p in Part.values) if (Thing.partsOn(thing) & p.bit != 0) p];
    for (final (i, p) in parts.indexed) {
      canvas
        ..save()
        ..translate(at.dx + (parts.length == 1 ? 0 : cos(i * 2 * pi / parts.length) * 10), at.dy + (parts.length == 1 ? 0 : sin(i * 2 * pi / parts.length) * 8))
        ..scale(parts.length == 1 ? 1 : 0.7);
      _part(canvas, p, Offset.zero);
      canvas.restore();
    }
  }

  void _cook(Canvas canvas, int i) {
    final c = game.cooks[i], at = Offset(c.x / Kitchen.one, c.y / Kitchen.one), color = brawlColors[i % brawlColors.length];
    final walks = c.vx.abs() + c.vy.abs() > 150;
    canvas
      ..drawOval(Rect.fromCenter(center: at + const Offset(0, 22), width: 44, height: 16), Paint()..color = Colors.black26)
      ..save()
      ..translate(at.dx, at.dy + (walks ? -(sin(game.time * 0.5 + i).abs()) * 5 : 0) + (c.chops ? sin(game.time * 0.45) * 2 : 0));
    if (i == me) canvas.drawCircle(const Offset(0, 14), 27, Paint()..color = Colors.white.withValues(alpha: 0.75)..style = PaintingStyle.stroke..strokeWidth = 3.5);
    if (c.fy < 0 && c.holds != 0) _thing(canvas, Offset(c.fx * 16, -18), c.holds);
    canvas
      ..save()
      ..scale(0.72);
    final t = game.time.toDouble(), legs = walks ? Pose.run(t) : Pose.stand(t + i * 20);
    final pose = c.holds != 0
        ? Pose.carry(legs)
        : c.chops
            ? Pose(lead: Offset(0.1, -0.5 + sin(t * 0.45) * 0.35), other: const Offset(0.6, 0))
            : legs;
    paintFighter(canvas, c.fighter, i, facing: c.fx < 0 ? -1 : 1, pose: pose, time: t, hat: false);
    canvas.restore();
    _hat(canvas, Offset(0, -0.72 * c.fighter.foot - 5));
    if (c.fy >= 0 && c.holds != 0) _thing(canvas, Offset(c.fx * 24, 12), c.holds);
    if (c.chops) {
      canvas
        ..save()
        ..translate(c.fx * 26, c.fy * 22)
        ..rotate(sin(game.time * 0.45) * 0.7)
        ..drawRect(const Rect.fromLTWH(-3, -22, 9, 20), Paint()..color = const Color(0xffcfd8dc))
        ..drawRect(const Rect.fromLTWH(-3, -3, 6, 12), Paint()..color = const Color(0xff5d4037))
        ..restore();
    }
    canvas.restore();
    if (i < names.length && names[i].isNotEmpty) nameTag(canvas, names[i], at + Offset(0, -0.72 * c.fighter.foot - 48), 15, color: color);
  }

  void _hat(Canvas canvas, Offset at) {
    final white = Paint()..color = Colors.white, line = Paint()..color = const Color(0xffb0bec5)..style = PaintingStyle.stroke..strokeWidth = 2;
    final puff = Path()
      ..addOval(Rect.fromCircle(center: at + const Offset(-9, -11), radius: 8))
      ..addOval(Rect.fromCircle(center: at + const Offset(9, -11), radius: 8))
      ..addOval(Rect.fromCircle(center: at + const Offset(0, -15), radius: 9))
      ..addRect(Rect.fromCenter(center: at - const Offset(0, 4), width: 24, height: 12));
    canvas
      ..drawPath(puff, line)
      ..drawPath(puff, white);
  }

  @override
  bool shouldRepaint(KitchenPainter old) => true;
}
