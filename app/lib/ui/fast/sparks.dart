import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/fast.dart';
import '../brawl/painter.dart';

/// What flies around when something happens.
class Sparks {
  final all = <Spark>[];
  double shake = 0;
  final _chance = Random();

  /// Once for each frame.
  void follow(List<Bang> bangs) {
    bangs.forEach(burst);
    for (final s in all) {
      s
        ..at += s.speed
        ..speed = s.speed * 0.94 + const Offset(0, 0.25)
        ..life -= 0.028;
    }
    all.removeWhere((s) => s.life <= 0);
    shake *= 0.86;
  }

  void burst(Bang b) {
    final color = brawlColors[b.seat % brawlColors.length];
    shake = max(shake, (b.power / 700).clamp(0, b.out ? 16 : 9).toDouble());
    for (var i = 0; i < (b.out ? 46 : 5 + b.power ~/ 500); i++) {
      final way = Offset.fromDirection(_chance.nextDouble() * 2 * pi, 2 + _chance.nextDouble() * (b.out ? 22 : 9));
      all.add(Spark(Offset(b.x.toDouble(), b.y.toDouble()), way, i.isEven ? color : Colors.white, 4 + _chance.nextDouble() * 7));
    }
  }

  void paint(Canvas canvas) {
    for (final s in all) {
      canvas.drawCircle(s.at, s.size * s.life, Paint()..color = s.color.withValues(alpha: s.life.clamp(0, 1)));
    }
  }
}

final _signs = <(String, double), TextPainter>{};

/// Its middle is at [at].
void emoji(Canvas canvas, String sign, Offset at, double size) {
  final p = _signs[(sign, size)] ??= TextPainter(text: TextSpan(text: sign, style: TextStyle(fontSize: size, height: 1, fontFamilyFallback: const ['Noto Color Emoji'])), textDirection: TextDirection.ltr)..layout();
  p.paint(canvas, at - Offset(p.width / 2, p.height / 2));
}

/// Before the name of whom the computer plays.
const botSign = '🤖 ';

/// Whose it is, above somebody. The sign blinks while the computer only stands in
/// for them: [away] is the frame then.
void nameTag(Canvas canvas, String name, Offset at, double size, {Color color = Colors.white, int? away}) {
  final most = name.startsWith(botSign) ? 14 + botSign.length : 14;
  final words = TextPainter(
    text: TextSpan(text: name.length > most ? '${name.substring(0, most - 1)}…' : name, style: TextStyle(fontFamily: 'Roboto', fontFamilyFallback: const ['Noto Color Emoji'], color: Color.lerp(color, Colors.white, 0.75), fontSize: size, fontWeight: FontWeight.w700, shadows: const [Shadow(blurRadius: 5), Shadow(blurRadius: 2)])),
    textDirection: TextDirection.ltr,
  )..layout();
  words.paint(canvas, at - Offset(words.width / 2, 0));
  if (away != null && away % 60 < 36) emoji(canvas, botSign.trim(), at + Offset(-words.width / 2 - size * 0.8, words.height / 2), size);
}
