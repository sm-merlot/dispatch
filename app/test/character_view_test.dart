import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/ui/brawl/character.dart';
import 'package:client/ui/brawl/painter.dart' show brawlColors;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' as ui;

void main() {
  testWidgets('the eight: standing, running, drawing back and hitting', (t) async {
    t.view
      ..physicalSize = Size(1850, 500.0 * (Fighter.values.length / 5).ceil())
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
      Fighter.roo: 'kangaroo with a boomerang',
      Fighter.kip: 'koala who would rather sleep',
      Fighter.gruyere: 'cheese that thinks it is an emperor',
      Fighter.baton: 'very proud baguette',
      Fighter.digger: 'wombat, and what it leaves is square',
      Fighter.shiraz: 'red wine, French and Australian',
      Fighter.pretzel: 'pretzel, German and Alsatian',
      Fighter.zwerg: 'garden gnome who lost its garden',
      Fighter.cigo: 'stork who delivers',
      Fighter.graoully: 'dragon from under the cathedral of Metz',
      Fighter.faience: 'painted by hand, and fragile',
      Fighter.tripel: 'Belgian beer from an abbey',
      Fighter.klomp: 'Dutch clog with a garden in it',
      Fighter.fiets: 'Dutch bicycle, without brakes',
      Fighter.bath: 'Roman bathtub from Bath',
      Fighter.pie: 'meat pie with pea soup',
      Fighter.melusine: 'mermaid of Luxembourg',
      Fighter.freya: 'goddess from the north',
      Fighter.moka: 'Italian coffee pot',
      Fighter.toro: 'Spanish bull',
      Fighter.nata: 'custard tart from Lisbon',
      Fighter.nessie: 'monster of a Scottish lake',
      Fighter.medusa: 'Greek, and not to be looked at',
      Fighter.yaga: 'hut of a witch, on hen legs',
      Fighter.daruma: 'lucky doll from Japan',
      Fighter.pinata: 'full of Mexican sweets',
      Fighter.poutine: 'chips and gravy from Québec',
      Fighter.kiwi: 'rugby bird from New Zealand',
      Fighter.shizi: 'dancing lion, two in it',
      Fighter.dokkaebi: 'Korean goblin',
      Fighter.bagh: 'tiger who loves cricket',
      Fighter.tuktuk: 'three wheels from Bangkok',
      Fighter.pho: 'Vietnamese noodle soup',
      Fighter.durian: 'spiky, smelly, Malaysian',
    };
    TextStyle style(double size, FontWeight weight) => TextStyle(fontFamily: 'Roboto', fontSize: size, fontWeight: weight, color: const Color(0xff2a2430));
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: Scaffold(
      backgroundColor: const Color(0xfff3ecdc),
      body: Column(children: [
        for (final row in [for (var i = 0; i < Fighter.values.length; i += 5) Fighter.values.skip(i).take(5)])
          Expanded(child: Row(children: [
            for (final f in row)
              Expanded(child: Column(children: [
                Expanded(flex: 5, child: CustomPaint(size: Size.infinite, painter: _One(f, Pose.stand(5), f == Fighter.plank || f == Fighter.baton ? 1.7 : 2.1))),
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

  testWidgets('the keeper: waiting, throwing themselves, cheering and down', (t) async {
    t.view
      ..physicalSize = const Size(1200, 340)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(child: Directionality(textDirection: TextDirection.ltr, child: ColoredBox(color: const Color(0xff5aa856), child: Row(children: [
      for (final pose in [
        const Pose(lead: Offset(0.4, -0.9), other: Offset(-0.4, -0.9), front: Offset(0.2, 0), back: Offset(-0.2, 0)),
        Pose.run(3),
        const Pose(lead: Offset(0.1, -1.5), other: Offset(-0.1, -1.7), mood: Mood.wild),
        Pose.hurt(3),
      ])
        Expanded(child: CustomPaint(size: Size.infinite, painter: _One(null, pose, 1.9))),
    ])))));
    await ui.picture(t, 'keeper');
    expect(t.takeException(), null);
  });
}

class _One extends CustomPainter {
  _One(this.fighter, this.pose, this.big);
  final double big;
  final Fighter? fighter;
  int get foot => fighter?.foot ?? keeperFoot;
  final Pose pose;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(size.width * 0.44, size.height * 0.94 - foot * big)
      ..scale(big)
      ..drawOval(Rect.fromCenter(center: Offset(0, foot + 0.0), width: 74, height: 11), Paint()..color = Colors.black12);
    paintCharacter(canvas, fighter, brawlColors[(fighter?.index ?? 4) % brawlColors.length], pose, time: 5);
  }

  @override
  bool shouldRepaint(_One old) => true;
}
