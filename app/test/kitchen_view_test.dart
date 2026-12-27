import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/games/fast.dart';
import 'package:client/games/invite.dart';
import 'package:client/games/kitchen.dart';
import 'package:client/ui/fast/nicknames.dart';
import 'package:client/ui/fast/start_screen.dart';
import 'package:client/ui/fast/sparks.dart';
import 'package:client/ui/kitchen/painter.dart';
import 'package:client/ui/kitchen/together.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_link.dart';
import 'kitchen_test.dart' show Robot;
import 'room_test.dart' show frames, meet;
import 'ui_test.dart' as ui;

void main() {
  setUp(() => favourite.value = Fighter.dot);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a kitchen for one, from the first cut to the stars', (t) async {
    final link = FakeLink();
    await ui.open(t, store: ui.MemoryStore(), account: ui.MemoryAccount(ui.signedIn), link: link, size: const Size(844, 390));
    link.online();
    await t.pumpAndSettle();
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: StartScreen(FastKind.kitchen, seed: 1))));
    await t.pump();
    // Alone with oneself nobody can come.
    expect(find.text('Together'), findsNothing);
    await t.tap(find.byTooltip('Change character'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Twinkle'));
    await t.pumpAndSettle();
    await ui.look(t, 'kitchen-who');
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    await ui.look(t, 'kitchen-choose');
    await t.ensureVisible(find.textContaining('The corner café'));
    await t.tap(find.textContaining('The corner café'));
    await t.pump();
    await t.tap(find.text('Go!'));
    await frames(t, 95);
    Kitchen game() => t.widgetList<CustomPaint>(find.byType(CustomPaint)).map((p) => p.painter).whereType<KitchenPainter>().first.game;
    final g = game(), robot = Robot(0), keys = {1: LogicalKeyboardKey.arrowLeft, 2: LogicalKeyboardKey.arrowRight, 4: LogicalKeyboardKey.arrowUp, 8: LogicalKeyboardKey.arrowDown, 32: LogicalKeyboardKey.keyX, 64: LogicalKeyboardKey.keyC};
    var held = 0;
    for (var i = 0; g.served < 1 && i < 4000; i++) {
      final now = robot.press(g);
      for (final MapEntry(:key, :value) in keys.entries) {
        if (now & key != 0 && held & key == 0) await t.sendKeyDownEvent(value);
        if (now & key == 0 && held & key != 0) await t.sendKeyUpEvent(value);
      }
      held = now;
      await frames(t, 1);
    }
    expect(g.served, 1);
    for (final MapEntry(:key, :value) in keys.entries) {
      if (held & key != 0) await t.sendKeyUpEvent(value);
    }
    g.time = Kitchen.lasts - 3;
    await frames(t, 8);
    expect(find.textContaining('1 served'), findsOneWidget);
    await ui.picture(t, 'kitchen-end');
    await t.tap(find.text('Play again'));
    await frames(t, 3);
    expect(game().served, 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('how the crazy ones look', (t) async {
    t.view
      ..physicalSize = const Size(1688, 780)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    for (var level = 0; level < Kitchen.levels; level++) {
      final k = Kitchen(level, Fighter.values.skip(6).take(8).toList(), seed: 5), robots = [for (var i = 0; i < 8; i++) Robot(i)];
      while (k.time < (level == 3 ? 135 : level == Kitchen.bakery ? Kitchen.rush * 2 + 90 : 900) || level == Kitchen.barbecue && !k.over && (k.prey == null || k.swoop < 90)) {
        k.step([for (final r in robots) r.press(k)]);
      }
      await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: CustomPaint(size: Size.infinite, painter: KitchenPainter(k, Sparks(), names: const [], me: 0)))));
      await ui.picture(t, 'kitchen-$level');
    }
  });

  testWidgets('a frame is around what the own cook would take', (t) async {
    t.view
      ..physicalSize = const Size(1688, 780)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    const half = Kitchen.tile * Kitchen.one ~/ 2;
    final k = Kitchen(0, [Fighter.spike, Fighter.dot], seed: 5), me = k.cooks.first;
    me
      ..x = 5 * half
      ..y = 3 * half
      ..fy = -1;
    expect((k.facing(me), k.within(me, k.facing(me))), (2, null));
    Widget kitchen() => RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: CustomPaint(size: Size.infinite, painter: KitchenPainter(k, Sparks(), names: const [], me: 0))));
    final painted = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is KitchenPainter);
    PaintPattern frame() => paints..something((method, args) => method == #drawRRect && (args[1] as Paint).color.toARGB32() == 0xffffe04a);
    await t.pumpWidget(kitchen());
    expect(painted, frame());
    await ui.picture(t, 'kitchen-frame');
    // Food on the floor, with nothing in front.
    me
      ..y = 7 * half
      ..fy = 1;
    k.tosses.add(Toss(Thing.raw(Food.onion), 1, 6 * half, 7 * half, 0, 0)..lies = true);
    expect((k.facing(me), k.within(me, null)), (null, k.tosses.single));
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(kitchen());
    expect(painted, frame());
    await ui.picture(t, 'kitchen-frame-floor');
    k.tosses.clear();
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(kitchen());
    expect(painted, isNot(frame()));
  });

  testWidgets('the best with these people, where the kitchen is chosen', (t) async {
    t.view
      ..physicalSize = const Size(1688, 1100)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final meeting = KitchenMeeting()..stars = const {0: 2, 3: 0};
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: Scaffold(body: Builder(builder: (context) => meeting.rulesView(context, 0, () {}))))));
    await ui.picture(t, 'kitchen-lobby');
    expect((find.textContaining('⭐⭐☆').evaluate().length, find.textContaining('☆').evaluate().length), (1, 2));
  });

  testWidgets('four in a kitchen, with their names', (t) async {
    final s = await meet(t, FastKind.kitchen, ana: {'as': 'brick'}, others: 3);
    await t.ensureVisible(find.textContaining('Two rooms'));
    await t.tap(find.textContaining('Two rooms'));
    await t.pump();
    await t.tap(find.text('Go!'));
    expect((s.said.last['start']! as Map)['level'], 1);
    s.says({'start': s.said.last['start'], 'seed': 12, 'seats': 4});
    await t.pump();
    await t.pump();
    s.ticks(0, List.filled(120, [0, 0, 0, 0]));
    // Robots at the other end.
    final there = Kitchen(1, [Fighter.dot, Fighter.brick, Fighter.brick, Fighter.brick], seed: 12), robots = [for (var i = 0; i < 4; i++) Robot(i)];
    var at = 120;
    for (var i = 0; i < 900; i++) {
      final p = [for (final r in robots) r.press(there)];
      there.step(p);
      s.ticks(at++, [p]);
      if (i.isOdd) await frames(t, 2);
    }
    await frames(t, 5);
    await ui.picture(t, 'kitchen-four');
    expect(find.textContaining('🍲'), findsWidgets);
    s.ticks(at, [List.filled(4, Fast.gone)]);
    await frames(t, 2);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
