import 'package:client/games/brawl.dart';
import 'package:client/ui/brawl/brawl_screen.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' as ui;

void main() {
  Future<void> open(WidgetTester t, {Brightness light = Brightness.light}) async {
    t.view
      ..physicalSize = const Size(844, 390) * 2
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(theme: appTheme(const Style(), light), debugShowCheckedModeBanner: false, home: const BrawlScreen(seed: 4)),
    ));
    await t.pumpAndSettle();
  }

  Brawl game(WidgetTester t) => t.state<BrawlFightState>(find.byType(BrawlFight)).game;
  Future<void> frames(WidgetTester t, int n) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(microseconds: 16667));
    }
  }

  testWidgets('choose, fight with thumbs, pause and stop', (t) async {
    await open(t);
    await ui.look(t, 'brawl-choose');
    await t.tap(find.text('Brick'));
    await t.pump();
    await t.ensureVisible(find.text('Fight!'));
    await t.tap(find.text('Fight!'));
    await frames(t, 100);
    final g = game(t), me = g.bodies.first;
    expect(me.fighter, Fighter.brick);
    final from = me.x;
    final thumb = await t.startGesture(const Offset(120, 280));
    await thumb.moveBy(const Offset(40, 0));
    await frames(t, 12);
    expect(me.x, greaterThan(from));
    // Both thumbs at the same time.
    final other = await t.startGesture(t.getCenter(find.bySemanticsLabel('Jump')));
    await frames(t, 4);
    expect(me.ground, false);
    await other.up();
    await thumb.up();
    await frames(t, 60);

    await t.tap(find.byTooltip('Pause'));
    await frames(t, 2);
    final time = g.time;
    await frames(t, 20);
    expect(g.time, time);
    await t.tap(find.text('Go on'));
    await frames(t, 20);
    expect(g.time, greaterThan(time));
    await t.tap(find.byTooltip('Pause'));
    await frames(t, 2);
    await t.tap(find.text('Stop'));
    await t.pumpAndSettle();
    expect(find.text('Fight!'), findsOneWidget);
  });

  testWidgets('with a keyboard, to the end, and once more', (t) async {
    await open(t);
    await t.ensureVisible(find.text('Fight!'));
    await t.tap(find.text('Fight!'));
    await frames(t, 100);
    final g = game(t), me = g.bodies.first, from = me.x;
    await t.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await frames(t, 15);
    await t.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    expect(me.x, greaterThan(from));
    g.bodies.last
      ..lives = 1
      ..x = 1000 * Brawl.one;
    await frames(t, 5);
    expect(find.text('You won'), findsOneWidget);
    await t.tap(find.text('Once more'));
    await frames(t, 5);
    expect(game(t).over, false);
    expect(identical(game(t), g), false);
  });

  for (final (name, others, light) in [('two', '1', Brightness.light), ('four', '3', Brightness.dark), ('eight', '7', Brightness.light)]) {
    testWidgets('pictures: $name', (t) async {
      await open(t, light: light);
      await t.tap(find.text(others));
      await t.pump();
      await t.ensureVisible(find.text('Fight!'));
      await t.tap(find.text('Fight!'));
      await frames(t, 100);
      // Until somebody is hit, and a little hurt.
      for (var i = 0; i < 1500; i++) {
        await frames(t, 1);
        if (game(t).bodies.any((b) => b.stun > 20 && b.harm > 40) && !game(t).over) break;
      }
      await frames(t, 4);
      await ui.picture(t, 'brawl-$name');
      expect(t.takeException(), null);
    });
  }
}
