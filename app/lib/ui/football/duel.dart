import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/brawl.dart' show Fighter;
import '../../games/football.dart';
import '../../words/tr.dart';
import '../brawl/painter.dart';
import 'painter.dart' show teamSeats;

const _night = Color(0xff141a33), _gold = Color(0xffffd23f), _ink = Color(0xff30363b);

/// The super goal over the whole screen: first who winds up, then out of the
/// goal at the balls that come.
void paintDuel(Canvas canvas, Size size, Football game, Duel duel, int me) => duel.shots.isEmpty ? _windUp(canvas, size, game, duel, me) : _saving(canvas, size, game, duel, me);

void _words(Canvas canvas, String text, Offset at, double size, [Color color = Colors.white]) {
  final p = TextPainter(
    text: TextSpan(text: text, style: TextStyle(color: color, fontFamily: 'Roboto', fontSize: size, fontWeight: FontWeight.w900, shadows: const [Shadow(blurRadius: 7), Shadow(blurRadius: 2)])),
    textDirection: TextDirection.ltr,
  )..layout();
  p.paint(canvas, at - Offset(p.width / 2, p.height / 2));
}

void _windUp(Canvas canvas, Size size, Football game, Duel d, int me) {
  final team = game.players[d.by].team, seat = teamSeats[team], color = brawlColors[seat], h = size.height, locked = d.mark != null;
  final since = d.age - d.locked, grow = Curves.easeOutBack.transform(min(1, d.age / 24)), middle = Offset(size.width * 0.45, h * 0.42);
  canvas
    ..drawRect(Offset.zero & size, Paint()..color = _night)
    ..save()
    ..clipRect(Offset.zero & size);
  // Beams that turn, faster and faster.
  final turn = d.age * 0.01 + d.age * d.age * 0.00008, beam = Paint()..color = Color.lerp(color, locked ? _gold : _night, locked ? 0.5 : 0.45)!;
  for (var i = 0; i < 12; i++) {
    final a = turn + i * pi / 6;
    canvas.drawPath(Path()..addPolygon([middle, middle + Offset.fromDirection(a, size.longestSide), middle + Offset.fromDirection(a + pi / 14, size.longestSide)], true), beam);
  }
  // Sparks are drawn into the ball while it winds up.
  if (!locked) {
    for (var i = 0; i < 22; i++) {
      final t = 1 - (d.age * 0.022 + i * 0.37) % 1;
      canvas.drawCircle(middle + Offset.fromDirection(i * 2.4, 40 + t * h * 0.6), 2 + t * 4, Paint()..color = _gold.withValues(alpha: 1 - t));
    }
  }
  final shake = locked ? 0.0 : min(1, d.age / Duel.patience) * 5;
  final kick = locked ? Curves.easeInOut.transform((since / 14).clamp(0, 1)) : 0.0;
  canvas
    ..save()
    ..translate(middle.dx - h * 0.12 + sin(d.age * 2.3) * shake, middle.dy + sin(d.age * 0.08) * 6)
    ..rotate(-0.12 + kick * 0.2)
    ..scale(h / 215 * grow);
  paintFighter(canvas, d.fighter, seat, time: d.age.toDouble(), pose: Pose.shoot(locked ? (since < 10 ? since / 5 - 1 : 1.0) : -min(1.0, d.age / 24)));
  canvas.restore();
  // The ball: glowing, and gone when it is kicked.
  final ball = middle + Offset(h * 0.2, h * 0.06) + Offset(size.width, -h * 0.5) * (locked ? Curves.easeIn.transform(((since - 10) / 26).clamp(0, 1)) : 0);
  final glow = 24 + min(d.age, 60) * 0.4 + sin(d.age * 0.4) * 4;
  canvas
    ..drawCircle(ball, glow * 1.6, Paint()..color = _gold.withValues(alpha: 0.25))
    ..drawCircle(ball, glow, Paint()..color = _gold.withValues(alpha: 0.5));
  _ball(canvas, ball, h * 0.055, d.age * 0.3);
  _meter(canvas, Rect.fromCenter(center: Offset(size.width * 0.45, h * 0.86), width: size.width * 0.46, height: 26), d);
  if (locked) {
    final pop = Curves.elasticOut.transform((since / 40).clamp(0, 1));
    _words(canvas, d.count == 6 ? tr('PERFECT!') : tr('{0} balls', ['${d.balls}']), Offset(size.width * 0.45, h * 0.2), 46 * max(0.1, pop), d.count == 6 ? _gold : Colors.white);
  } else {
    _words(canvas, game.at[me] == d.by ? tr('Let go in the middle!') : tr('They wind up…'), Offset(size.width * 0.45, h * 0.75), 19);
  }
  canvas.restore();
}

void _meter(Canvas canvas, Rect bar, Duel d) {
  double x(num at) => bar.left + bar.width * at / 200;
  canvas
    ..save()
    ..clipRRect(RRect.fromRectAndRadius(bar, const Radius.circular(13)))
    ..drawRect(bar, Paint()..color = const Color(0xff7a2f3b));
  for (final (i, tint) in const [Color(0xffe5533a), Color(0xffff9f1c), Color(0xffb7e04a), Colors.white].indexed) {
    final far = d.reach[3 - i];
    canvas.drawRect(Rect.fromLTRB(x(d.sweet - far), bar.top, x(d.sweet + far), bar.bottom), Paint()..color = tint);
  }
  canvas
    ..restore()
    ..drawRRect(RRect.fromRectAndRadius(bar, const Radius.circular(13)), Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 3);
  final at = x(d.needle);
  canvas
    ..drawLine(Offset(at, bar.top - 9), Offset(at, bar.bottom + 9), Paint()..color = _ink..strokeWidth = 9..strokeCap = StrokeCap.round)
    ..drawLine(Offset(at, bar.top - 9), Offset(at, bar.bottom + 9), Paint()..color = _gold..strokeWidth = 5..strokeCap = StrokeCap.round);
}

void _ball(Canvas canvas, Offset at, double r, double turn) {
  canvas
    ..drawCircle(at, r, Paint()..color = Colors.white)
    ..drawCircle(at, r, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = r * 0.14)
    ..drawCircle(at, r * 0.26, Paint()..color = _ink);
  for (var i = 0; i < 5; i++) {
    canvas.drawCircle(at + Offset.fromDirection(turn + i * pi * 2 / 5, r * 0.68), r * 0.2, Paint()..color = _ink);
  }
}

void _saving(Canvas canvas, Size size, Football game, Duel d, int me) {
  final w = size.width, h = size.height, shooter = game.players[d.by], color = brawlColors[teamSeats[shooter.team]], own = brawlColors[teamSeats[1 - shooter.team]];
  final sky = h * 0.4, far = Offset(w * 0.45, sky + h * 0.02), hit = d.shots.where((s) => s.inside).fold(0, (a, s) => max(a, 10 - (d.age - s.went)));
  // The buttons are at the right: nothing comes there.
  Offset spot(Shot s) => Offset(w * (0.45 + s.right / 80 * 0.235), h * (0.76 - s.high / 100 * 0.46));
  canvas
    ..save()
    ..clipRect(Offset.zero & size)
    ..translate(sin(d.age * 2.1) * hit, cos(d.age * 2.7) * hit)
    ..drawRect(Rect.fromLTWH(-20, -20, w + 40, sky + 20), Paint()..color = _night);
  for (var row = 0; row < 4; row++) {
    for (var x = 0.0; x < w + 20; x += 24) {
      final n = (x ~/ 24) * 7 + row * 3, hop = sin(d.age * 0.25 + n).abs() * 5;
      canvas.drawCircle(Offset(x + row % 2 * 12, sky - 12 - (3 - row) * 19 - hop), 9, Paint()..color = Color.lerp(n % 3 == 0 ? color : n % 3 == 1 ? own : _gold, _night, 0.55)!);
    }
  }
  for (var i = 0; i < 7; i++) {
    final a = i / 7, b = (i + 1) / 7;
    canvas.drawRect(Rect.fromLTRB(-20, sky + (h - sky) * a * a, w + 20, sky + (h - sky) * b * b + 20), Paint()..color = i.isEven ? const Color(0xff4f994c) : const Color(0xff5aa856));
  }
  // Lines that rush by.
  for (var i = 0; i < 16; i++) {
    final t = (d.age * 0.03 + i * 0.29) % 1, way = Offset.fromDirection(i * 2.4, w * 0.75);
    canvas.drawLine(far + way * t * t, far + way * min(1, t * t + 0.08), Paint()..color = Colors.white.withValues(alpha: 0.35 * t)..strokeWidth = 1 + t * 4);
  }
  canvas
    ..drawOval(Rect.fromCenter(center: far + Offset(0, h * 0.09), width: h * 0.15, height: h * 0.03), Paint()..color = Colors.black26)
    ..save()
    ..translate(far.dx, far.dy)
    ..scale(h / 560);
  final next = d.shots.where((s) => s.from > d.age).firstOrNull, soon = next == null ? 99 : next.from - d.age;
  paintFighter(canvas, d.fighter, teamSeats[shooter.team], time: d.age.toDouble(), pose: Pose.shoot(soon < 10 ? -1 + soon / 14 : soon < 99 ? 0.8 : 0.2));
  canvas.restore();
  // The goal, from inside.
  final frame = Rect.fromLTRB(w * 0.13, h * 0.17, w * 0.77, h * 1.1), net = Paint()..color = Colors.white24..strokeWidth = 1.2;
  for (var i = 0; i < 9; i++) {
    canvas
      ..drawLine(Offset(frame.left, frame.top + i * h * 0.11), Offset(-20, frame.top - h * 0.1 + i * h * 0.13), net)
      ..drawLine(Offset(frame.right, frame.top + i * h * 0.11), Offset(w + 20, frame.top - h * 0.1 + i * h * 0.13), net);
  }
  canvas.drawPath(
    Path()..addPolygon([frame.bottomLeft, frame.topLeft, frame.topRight, frame.bottomRight], false),
    Paint()..color = own..style = PaintingStyle.stroke..strokeWidth = 12..strokeJoin = StrokeJoin.round,
  );
  final flying = d.shots.where((s) => s.flies && d.age >= s.from).toList();
  for (final s in flying.reversed) {
    final t = ((d.age - s.from) / (s.at - s.from)).clamp(0.0, 1.0), to = spot(s), near = s.at - d.age <= d.window;
    final seen = d.fighter == Fighter.twinkle ? (1 - (t - 0.35) * 5).clamp(0.0, 1.0) : d.fighter == Fighter.gruyere ? 0.3 : 1.0;
    final sway = d.fighter == Fighter.whirl ? Offset(sin(t * 13), cos(t * 9) * 0.5) * (h * 0.17 * (1 - t)) : d.fighter == Fighter.roo || d.fighter == Fighter.yaga || d.fighter == Fighter.kiwi ? Offset(0, -sin(t * pi * 3).abs() * h * 0.24 * (1 - t)) : d.fighter == Fighter.digger ? Offset(((t * 7).floor().isEven ? 1 : -1) * h * 0.07 * (1 - t), 0) : d.fighter == Fighter.nessie ? Offset(0, sin(t * pi * 3) * h * 0.2 * (1 - t)) : d.fighter == Fighter.daruma ? Offset(sin(t * pi * 5) * h * 0.24 * (1 - t), 0) : d.fighter == Fighter.melusine ? Offset(sin(t * 6) * h * 0.1, -sin(t * pi) * h * 0.16) : d.fighter == Fighter.freya ? Offset(0, sin(t * 14) * h * 0.13 * (1 - t)) : d.fighter == Fighter.fiets ? Offset((((t * 5) % 2 - 1).abs() - 0.5) * h * 0.6 * (1 - t), 0) : d.fighter == Fighter.bath ? Offset(sin(t * 9) * h * 0.08 * (1 - t), sin(t * pi * 2) * h * 0.12 * (1 - t)) : d.fighter == Fighter.pretzel ? Offset(sin(t * pi * 4), sin(t * pi * 8) * 0.6) * (h * 0.2 * (1 - t)) : d.fighter == Fighter.cigo ? Offset(0, -sin(t * pi) * h * 0.4) : Offset.zero;
    // Some doze off on the way.
    Offset on(double t) => Offset.lerp(far, to, d.fighter == Fighter.kip ? t * t * t * t * t : t * t)! + sway;
    for (var i = 5; i > 0; i--) {
      final b = max(0.0, t - i * 0.035);
      canvas.drawCircle(on(b), 4 + b * b * h * 0.075, Paint()..color = (i.isEven ? color : _gold).withValues(alpha: 0.3 * seen));
    }
    // Closes on the place where it will be.
    canvas
      ..drawCircle(to, h * (0.095 + 0.24 * (1 - t)), Paint()..color = (near ? const Color(0xff7dff7a) : Colors.white).withValues(alpha: (0.2 + t * 0.8) * seen)..style = PaintingStyle.stroke..strokeWidth = near ? 7 : 4)
      ..drawCircle(to, h * 0.095, Paint()..color = Colors.white.withValues(alpha: 0.3 * seen)..style = PaintingStyle.stroke..strokeWidth = 2);
    if (seen > 0) {
      canvas.saveLayer(null, Paint()..color = Colors.white.withValues(alpha: seen));
      final r = (4 + t * t * h * 0.075) * (d.fighter == Fighter.zwerg ? 0.5 : 1);
      if (d.fighter == Fighter.graoully) {
        for (var i = 0; i < 9; i++) {
          canvas.drawCircle(on(t) + Offset(sin(d.age * 0.5 + i * 2.3) * r * 0.8, -((d.age * 0.09 + i / 9) % 1) * r * 2.4), r * (0.8 - i % 3 * 0.18), Paint()..color = (i.isEven ? const Color(0xffff7a1a) : const Color(0xffffd23c)).withValues(alpha: 0.75));
        }
      }
      if (d.fighter == Fighter.shiraz) {
        // Seen double.
        final other = on(t) + Offset(sin(d.age * 0.16) * h * 0.16, cos(d.age * 0.13) * h * 0.05);
        _ball(canvas, other, r, d.age * 0.4);
      }
      switch (d.fighter) {
        case Fighter.digger:
          paintCube(canvas, on(t), r * 1.15, d.age * 0.4);
        case Fighter.faience:
          paintPlate(canvas, on(t), r * 1.1, d.age * 0.4);
        case Fighter.melusine:
          _ball(canvas, on(t), r, d.age * 0.4);
          canvas
            ..drawCircle(on(t), r * 1.5, Paint()..color = const Color(0x5599ddff))
            ..drawCircle(on(t), r * 1.5, Paint()..color = const Color(0xffbfe6fa)..style = PaintingStyle.stroke..strokeWidth = 4);
        case Fighter.freya:
          final flap = sin(d.age * 0.6) * r * 0.7;
          for (final side in const [-1.0, 1.0]) {
            final wing = Path()..moveTo(on(t).dx + side * r * 0.6, on(t).dy)..quadraticBezierTo(on(t).dx + side * r * 1.8, on(t).dy - r * 1.3 - flap, on(t).dx + side * r * 2.6, on(t).dy - r * 0.4 - flap)..quadraticBezierTo(on(t).dx + side * r * 1.6, on(t).dy + r * 0.2, on(t).dx + side * r * 0.6, on(t).dy + r * 0.5)..close();
            canvas
              ..drawPath(wing, Paint()..color = Colors.white)
              ..drawPath(wing, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3);
          }
          _ball(canvas, on(t), r, d.age * 0.4);
        case Fighter.moka || Fighter.nata:
          _ball(canvas, on(t), r, d.age * 0.4);
          for (var i = 0; i < 9; i++) {
            canvas.drawCircle(on(t) + Offset(sin(i * 2.4 + d.age * 0.08) * r * 1.2, -((d.age * 0.03 + i / 9) % 1) * r * 2.2 + r * 0.6), r * (0.6 - i % 3 * 0.12), Paint()..color = (d.fighter == Fighter.moka ? Colors.white : const Color(0xffc98a52)).withValues(alpha: 0.8));
          }
        case Fighter.bath:
          paintDuck(canvas, on(t), r);
        case Fighter.klomp:
          paintClog(canvas, on(t), r * 0.95, d.age * 0.4, color);
        case Fighter.tripel:
          // Somewhere in all that foam.
          _ball(canvas, on(t), r, d.age * 0.4);
          for (var i = 0; i < 9; i++) {
            canvas.drawCircle(on(t) + Offset.fromDirection(i * 0.7 + d.age * 0.05, r * (0.5 + i % 3 * 0.45)), r * (0.62 - i % 3 * 0.12), Paint()..color = Colors.white.withValues(alpha: 0.88));
          }
        case Fighter.medusa:
          // It was a ball, until she looked at it.
          canvas
            ..drawCircle(on(t), r, Paint()..color = const Color(0xff9aa0a6))
            ..drawCircle(on(t), r, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = max(2, r * 0.1));
          for (final (x, y, k) in const [(-0.3, -0.3, 0.2), (0.35, 0.1, 0.15), (-0.1, 0.45, 0.12)]) {
            canvas.drawCircle(on(t) + Offset(x, y) * r, r * k, Paint()..color = const Color(0xff7c8288));
          }
        case Fighter.pinata:
          _ball(canvas, on(t), r, d.age * 0.4);
          for (var i = 0; i < 10; i++) {
            canvas.drawCircle(on(t) + Offset.fromDirection(i * 0.63 + d.age * 0.04, r * (1.2 + i % 3 * 0.5)), r * 0.24, Paint()..color = const [Color(0xffff6fae), Color(0xffffcf33), Color(0xff35b8ae), Color(0xff8b5cf6)][i % 4]);
          }
        case Fighter.shizi || Fighter.dokkaebi || Fighter.tuktuk:
          final (a, b, back) = switch (d.fighter) { Fighter.shizi => (const Color(0xffffcf33), const Color(0xffe0352f), 0.0), Fighter.dokkaebi => (const Color(0xff9cc6ff), const Color(0xff3f7bff), 1.0), _ => (const Color(0xff6d6d7a), const Color(0xff33333f), 1.6) };
          for (var i = 0; i < 10; i++) {
            final way = (d.age * 0.06 + i / 10) % 1;
            canvas.drawCircle(on(t) + Offset(cos(i * 2.4) * r * (0.6 + way), sin(i * 2.4) * r * (0.6 + way) * (back == 0 ? 1 : 0.5) - way * back * r), r * (0.5 - way * 0.3), Paint()..color = (i.isEven ? a : b).withValues(alpha: 1 - way));
          }
          _ball(canvas, on(t), r, d.age * 0.4);
        case Fighter.bagh:
          canvas
            ..drawCircle(on(t), r, Paint()..color = const Color(0xffb8262a))
            ..drawArc(Rect.fromCircle(center: on(t) + Offset(sin(d.age * 0.5) * r * 0.3, 0), radius: r * 0.7), -1.2, 2.4, false, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = max(2, r * 0.12))
            ..drawCircle(on(t), r, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = max(2, r * 0.1));
        case Fighter.pho:
          _ball(canvas, on(t), r, d.age * 0.4);
          for (var i = 0; i < 5; i++) {
            final from = on(t) + Offset((i - 2) * r * 0.36, r * 0.5);
            canvas.drawPath(Path()..moveTo(from.dx, from.dy)..relativeQuadraticBezierTo(sin(d.age * 0.3 + i) * r * 0.6, r * 0.7, 0, r * 1.3), Paint()..color = const Color(0xfff6e2a6)..style = PaintingStyle.stroke..strokeWidth = r * 0.17..strokeCap = StrokeCap.round);
          }
        case Fighter.durian:
          final spiky = Path()..addPolygon([for (var i = 0; i < 28; i++) on(t) + Offset.fromDirection(i * pi / 14 + d.age * 0.2, r * (i.isEven ? 1.3 : 0.95))], true);
          canvas
            ..drawPath(spiky, Paint()..color = const Color(0xffb5b043))
            ..drawPath(spiky, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = max(2, r * 0.1)..strokeJoin = StrokeJoin.round);
        case Fighter.kiwi:
          final c = on(t);
          canvas
            ..save()
            ..translate(c.dx, c.dy)
            ..rotate(d.age * 0.3);
          final oval = Path()..moveTo(-r * 1.45, 0)..quadraticBezierTo(0, -r * 1.7, r * 1.45, 0)..quadraticBezierTo(0, r * 1.7, -r * 1.45, 0)..close();
          canvas
            ..drawPath(oval, Paint()..color = Colors.white)
            ..drawPath(oval, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = max(2, r * 0.12));
          for (final x in const [-0.7, 0.7]) {
            canvas.drawLine(Offset(r * x, -r * 0.5), Offset(r * x, r * 0.5), Paint()..color = _ink..strokeWidth = r * 0.2);
          }
          canvas.restore();
        case Fighter.poutine:
          _ball(canvas, on(t), r, d.age * 0.4);
          for (var i = 0; i < 6; i++) {
            final down = (d.age * 0.03 + i / 6) % 1;
            canvas.drawCircle(on(t) + Offset((i - 2.5) * r * 0.36, r * (0.5 + down * 1.6)), r * (0.32 - down * 0.18), Paint()..color = const Color(0xff7a4520));
          }
        case Fighter.pie:
          _ball(canvas, on(t), r, d.age * 0.4);
          // Mushy, and on the glasses, too.
          for (var i = 0; i < 7; i++) {
            canvas.drawCircle(on(t) + Offset.fromDirection(i * 0.9, r * (0.8 + (d.age * 0.03 + i * 0.3) % 1 * 1.4)), r * 0.3, Paint()..color = const Color(0xff8fc447));
          }
        default:
          _ball(canvas, on(t), r, d.age * 0.4);
      }
      canvas.restore();
    }
  }
  // The gloves wait for the next one, and jump at it.
  final last = d.shots.where((s) => !s.flies && !s.inside).fold<Shot?>(null, (a, s) => a == null || s.went > a.went ? s : a);
  final rest = Offset(w * 0.45, h * 0.86);
  var hands = flying.isEmpty ? rest : Offset.lerp(rest, spot(flying.first), 0.45)!;
  if (last != null && d.age - last.went < 14) hands = spot(last);
  if (d.stuck > 0) hands += Offset(sin(d.age * 1.7) * 9, 0);
  final grab = d.age - d.tapped < 8 ? 1.25 : 1.0;
  for (final side in const [-1, 1]) {
    final at = hands + Offset(side * h * 0.075, h * 0.02), r = h * 0.05 * grab, glove = Paint()..color = d.stuck > 0 ? const Color(0xffb0a670) : const Color(0xffffe066), edge = Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 3;
    for (final (dx, dy, k) in const [(-0.55, -0.85, 0.36), (0.0, -1.1, 0.38), (0.55, -0.85, 0.36), (-1.0, 0.0, 0.36)]) {
      final finger = at + Offset(dx * -side, dy) * r;
      canvas
        ..drawCircle(finger, r * k, glove)
        ..drawCircle(finger, r * k, edge);
    }
    canvas
      ..drawCircle(at, r, glove)
      ..drawCircle(at, r, edge);
  }
  for (final s in d.shots) {
    final since = d.age - s.went;
    if (s.flies || since > 34) continue;
    final at = spot(s), t = since / 34;
    for (var i = 0; i < 12; i++) {
      canvas.drawCircle(at + Offset.fromDirection(i * pi / 6 + s.right, h * (0.06 + 0.3 * t)), 8 * (1 - t), Paint()..color = (s.inside ? color : _gold).withValues(alpha: 1 - t));
    }
    if (!s.inside) _ball(canvas, at + Offset(s.right.sign * h * t, h * (t * t * 1.4 - t * 0.9)), h * 0.06, since * 0.5);
    _words(canvas, s.inside ? tr('GOAL!') : tr('Saved!'), at - Offset(0, h * (0.05 + 0.13 * t)), 30, s.inside ? const Color(0xffff8a73) : const Color(0xff9dff9a));
  }
  // What became of each.
  for (final (i, s) in d.shots.indexed) {
    final at = Offset(w * 0.45 + (i - (d.shots.length - 1) / 2) * 30, h * 0.94);
    canvas
      ..drawCircle(at, 11, Paint()..color = s.flies ? Colors.black45 : s.inside ? color : const Color(0xff3fae49))
      ..drawCircle(at, 11, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 2.5);
  }
  if (game.saver(1 - shooter.team) == me && d.age < d.shots.first.at) _words(canvas, tr('Tap when the ring closes!'), Offset(w * 0.45, h * 0.24), 21);
  canvas.restore();
}
