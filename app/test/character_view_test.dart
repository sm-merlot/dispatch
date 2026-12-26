import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/ui/brawl/character.dart';
import 'package:client/ui/brawl/painter.dart' show brawlColors;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' as ui;

void main() {
  testWidgets('the eight: standing, running, drawing back and hitting', (t) async {
    t.view
      ..physicalSize = const Size(1480, 1000)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await ui.fonts(t);
    const who = {
      Fighter.dot: 'tennis ball and cocky boxer',
      Fighter.spike: 'slice of pizza and vain fencer',
      Fighter.brick: 'brick and grumpy builder',
      Fighter.plank: 'plank and sleepy lumberjack',
      Fighter.whirl: "spinning top who can't stop dancing",
      Fighter.hoop: 'donut and ringmaster',
      Fighter.twinkle: 'tree-top star and pop star',
      Fighter.blob: 'jelly that came alive in a lab',
    };
    TextStyle style(double size, FontWeight weight) => TextStyle(fontFamily: 'Roboto', fontSize: size, fontWeight: weight, color: const Color(0xff2a2430));
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: Scaffold(
      backgroundColor: const Color(0xfff3ecdc),
      body: Column(children: [
        for (final row in [Fighter.values.take(4), Fighter.values.skip(4)])
          Expanded(child: Row(children: [
            for (final f in row)
              Expanded(child: Column(children: [
                Expanded(flex: 5, child: CustomPaint(size: Size.infinite, painter: _One(f, Pose.stand(5), f == Fighter.plank ? 1.7 : 2.1))),
                Text(f.title, style: style(24, FontWeight.w900)),
                Text(who[f]!, style: style(17, FontWeight.w500)),
                Expanded(flex: 3, child: Row(children: [
                  for (final pose in [Pose.smash(-1), Pose.smash(1)]) Expanded(child: CustomPaint(size: Size.infinite, painter: _One(f, pose, 0.95))),
                ])),
              ])),
          ])),
      ]),
    ))));
    await ui.picture(t, 'characters');
    expect(t.takeException(), null);
  });
}

class _One extends CustomPainter {
  _One(this.fighter, this.pose, this.big);
  final double big;
  final Fighter fighter;
  final Pose pose;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(size.width * 0.44, size.height * 0.94 - fighter.foot * big)
      ..scale(big)
      ..drawOval(Rect.fromCenter(center: Offset(0, fighter.foot + 0.0), width: 74, height: 11), Paint()..color = Colors.black12);
    paintCharacter(canvas, fighter, brawlColors[fighter.index], pose, time: 5);
  }

  @override
  bool shouldRepaint(_One old) => true;
}
