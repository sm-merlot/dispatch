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
    // Who is further down is in front.
    final order = [for (var i = 0; i < game.cooks.length; i++) if (!game.cooks[i].gone && game.cooks[i].away == 0) i]..sort((a, b) => game.cooks[a].y.compareTo(game.cooks[b].y));
    for (final i in order) {
      _cook(canvas, i);
    }
    if (game.prey case final at?) _bird(canvas, at);
    if (game.rushes) _rush(canvas, all);
    sparks.paint(canvas);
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
      case 't' || 'o' || 'm' || 'l':
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: top, width: 54, height: 48), const Radius.circular(6)), Paint()..color = const Color(0xff6f4a30));
        emoji(canvas, switch (kind) { 't' => Food.tomato, 'o' => Food.onion, 'm' => Food.mushroom, _ => Food.lettuce }.sign, top, 34);
      case 'C':
        canvas
          ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: top, width: 52, height: 40), const Radius.circular(7)), Paint()..color = const Color(0xfff2ddb8))
          ..drawLine(top + const Offset(20, -14), top + const Offset(20, 14), Paint()..color = const Color(0xff9aa4ab)..strokeWidth = 5..strokeCap = StrokeCap.round);
      case 'D':
        for (var i = 0; i < 3; i++) {
          _plate(canvas, top + Offset(0, 5.0 - i * 5), 21);
        }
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
      case 'P':
        _pot(canvas, top, game.pots[index]!);
    }
    if (game.things[index] case final thing?) _thing(canvas, top, thing);
    if (game.cut[index] case final n?) _ring(canvas, top, n / Kitchen.chopping, const Color(0xff4caf50));
  }

  void _pot(Canvas canvas, Offset at, Pot pot) {
    canvas
      ..drawCircle(at, 26, Paint()..color = const Color(0xff3b3f45))
      ..drawCircle(at, 26, Paint()..color = pot.full && !pot.burnt ? const Color(0xffff8a3c) : const Color(0xff5b6168)..style = PaintingStyle.stroke..strokeWidth = 3)
      ..drawRect(Rect.fromCenter(center: at, width: 58, height: 9), Paint()..color = const Color(0xff8d969e))
      ..drawCircle(at, 21, Paint()..color = const Color(0xffaab3ba))
      ..drawCircle(at, 17, Paint()..color = const Color(0xff6b747b));
    if (pot.food case final food?) {
      canvas.drawCircle(at, 7 + pot.count * 3.3, Paint()..color = pot.burnt ? const Color(0xff1d1a18) : soupColors[food]!);
      if (!pot.burnt) emoji(canvas, food.sign, at, 17);
      if (!pot.full) {
        for (var i = 0; i < Kitchen.inPot; i++) {
          canvas.drawCircle(at + Offset(-12.0 + i * 12, 27), 4, Paint()..color = i < pot.count ? Colors.white : Colors.black38);
        }
      } else if (pot.time < Kitchen.cooking) {
        _ring(canvas, at, pot.time / Kitchen.cooking, const Color(0xff4caf50));
      } else if (!pot.burnt) {
        final left = 1 - (pot.time - Kitchen.cooking) / Kitchen.burning;
        // Hurry up.
        if (left > 0.4 || (game.time ~/ 8).isEven) _ring(canvas, at, left, Color.lerp(const Color(0xffe53935), const Color(0xffffc107), left)!);
      }
    }
    if (pot.full && pot.time > Kitchen.cooking) {
      for (var i = 0; i < 3; i++) {
        final t = (game.time * 0.02 + i / 3) % 1;
        canvas.drawCircle(at + Offset(sin(game.time * 0.08 + i * 2) * 6, -14 - t * 34), 5 + t * 7, Paint()..color = (pot.burnt ? Colors.black : Colors.white).withValues(alpha: 0.5 * (1 - t)));
      }
    }
  }

  void _ring(Canvas canvas, Offset at, double part, Color color) {
    final box = Rect.fromCircle(center: at, radius: 27);
    canvas
      ..drawArc(box, 0, 2 * pi, false, Paint()..color = Colors.black26..style = PaintingStyle.stroke..strokeWidth = 7)
      ..drawArc(box, -pi / 2, 2 * pi * part.clamp(0, 1), false, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 7..strokeCap = StrokeCap.round);
  }

  void _plate(Canvas canvas, Offset at, double r) => canvas
    ..drawOval(Rect.fromCenter(center: at + const Offset(0, 2), width: r * 2, height: r * 1.7), Paint()..color = Colors.black26)
    ..drawOval(Rect.fromCenter(center: at, width: r * 2, height: r * 1.7), Paint()..color = Colors.white)
    ..drawOval(Rect.fromCenter(center: at, width: r * 1.35, height: r * 1.1), Paint()..color = const Color(0xffe3e8ec));

  void _chopped(Canvas canvas, Food food, Offset at, double size) {
    for (final d in const [Offset(-0.5, 0.25), Offset(0.5, 0.25), Offset(0, -0.4)]) {
      emoji(canvas, food.sign, at + d * size, size * 0.8);
    }
  }

  void _thing(Canvas canvas, Offset at, int thing) {
    if (Thing.rawFood(thing) case final food?) return emoji(canvas, food.sign, at, 32);
    if (Thing.choppedFood(thing) case final food?) return _chopped(canvas, food, at, 20);
    _plate(canvas, at, 22);
    if (Thing.dish(thing) case final dish?) {
      if (dish.soup case final food?) {
        canvas.drawOval(Rect.fromCenter(center: at, width: 31, height: 25), Paint()..color = soupColors[food]!);
        emoji(canvas, food.sign, at, 15);
      } else {
        emoji(canvas, '🥗', at, 28);
      }
    } else if (thing == Thing.lettuceOnly) {
      _chopped(canvas, Food.lettuce, at, 14);
    } else if (thing == Thing.tomatoOnly) {
      _chopped(canvas, Food.tomato, at, 14);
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
    if (i != me && i < names.length && names[i].isNotEmpty) nameTag(canvas, names[i], at + Offset(0, -0.72 * c.fighter.foot - 48), 15, color);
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
