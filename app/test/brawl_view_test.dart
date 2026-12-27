import 'dart:math';

import 'package:client/games/brawl.dart';
import 'package:client/games/score.dart';
import 'package:client/ui/brawl/brawl_screen.dart';
import 'package:client/ui/brawl/painter.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:client/ui/fast/controller.dart';
import 'package:client/ui/fast/controls.dart';
import 'package:client/ui/fast/nicknames.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxxmpp/moxxmpp.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_link.dart';
import 'ui_test.dart' as ui;

void main() {
  setUp(() => favourite.value = Fighter.dot);
  testWidgets('bubble, roll, grab and dizzy', (t) async {
    await ui.fonts(t);
    t.view
      ..physicalSize = const Size(1200, 720)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Brawl g(List<(int, int)> presses, {int shield = Brawl.bubble}) {
      final g = Brawl([Fighter.kiwi, Fighter.bagh], seed: 5);
      g.bodies[0].x = -30 * Brawl.one;
      g.bodies[1]
        ..x = 45 * Brawl.one
        ..shield = shield;
      for (var i = 0; i < 40; i++) {
        g.step([0, 0]);
      }
      for (final (a, b) in presses) {
        g.step([a, b]);
      }
      return g;
    }

    final games = [
      g([for (var i = 0; i < 60; i++) (0, Press.block), (Press.hit, Press.block), for (var i = 0; i < 5; i++) (0, Press.block)]),
      g([(0, Press.block | Press.right), for (var i = 0; i < 9; i++) (0, 0)]),
      g([(Press.block, 0), (Press.block | Press.hit, 0), for (var i = 0; i < 9; i++) (0, 0)]),
      g([for (var i = 0; i < 60; i++) (0, Press.block)], shield: 20),
    ];
    await t.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
      child: Column(children: [
        for (var y = 0; y < 2; y++)
          Row(children: [
            for (var x = 0; x < 2; x++) ClipRect(child: CustomPaint(size: const Size(600, 360), painter: BrawlPainter(games[y * 2 + x], Show()..camera = const Rect.fromLTWH(-260, -230, 520, 312), dark: false, me: -1))),
          ]),
      ]),
      ),
    ));
    await ui.picture(t, 'brawl-block');
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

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

  /// Past who one is, and how to play.
  Future<void> toOptions(WidgetTester t, String how) async {
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    if (how == 'Fight') await ui.look(t, 'brawl-how');
    await t.ensureVisible(find.text(how));
    await t.tap(find.text(how));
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
    await t.tap(find.bySemanticsLabel('Brick'));
    await t.pump();
    await ui.look(t, 'brawl-brick');
    await toOptions(t, 'Fight');
    await ui.look(t, 'brawl-options');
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
    await t.tap(find.text('Continue'));
    await frames(t, 20);
    expect(g.time, greaterThan(time));
    await t.tap(find.byTooltip('Pause'));
    await frames(t, 2);
    await t.tap(find.text('Stop'));
    await t.pumpAndSettle();
    expect(find.text('Fight!'), findsOneWidget);
  });

  testWidgets('with a controller: play, pause, and once more', (t) async {
    Future<void> pad(String key, double value) async {
      final call = const StandardMethodCodec().encodeMethodCall(MethodCall('onGamepadEvent', {'gamepadId': '1', 'time': 0, 'type': key.startsWith('AXIS') ? 'analog' : 'button', 'key': key, 'value': value}));
      await t.binding.defaultBinaryMessenger.handlePlatformMessage('xyz.luan/gamepads', call, null);
      await frames(t, 2);
    }

    Future<void> press(String button) async {
      await pad('KEYCODE_$button', 1);
      await pad('KEYCODE_$button', 0);
    }

    double glass() => t.widget<Opacity>(find.ancestor(of: find.byType(Stick), matching: find.byType(Opacity)).first).opacity;

    await open(t);
    await toOptions(t, 'Fight');
    await t.tap(find.text('Fight!'));
    await frames(t, 10);
    // A stick that doesn't rest quite in the middle changes nothing.
    await pad('AXIS_X', 0.08);
    expect(glass(), 1);
    await pad('AXIS_X', 0.9);
    expect((glass(), find.byType(PadLegend).evaluate().length), (0, 1));
    await ui.picture(t, 'controller');
    await frames(t, 100);
    final g = game(t), me = g.bodies.first;
    expect(find.byType(PadLegend), findsNothing);
    final from = me.x;
    await frames(t, 5);
    expect(me.x, greaterThan(from));
    await pad('AXIS_X', 0);

    await press('BUTTON_START');
    expect(find.text('Continue'), findsOneWidget);
    final time = g.time;
    await frames(t, 20);
    expect(Focus.of(t.element(find.text('Continue'))).hasPrimaryFocus, isTrue);
    await ui.picture(t, 'controller-pause');
    await pad('KEYCODE_DPAD_RIGHT', 1);
    expect(Focus.of(t.element(find.text('Stop'))).hasPrimaryFocus, isTrue);
    await pad('KEYCODE_DPAD_RIGHT', 0);
    expect(g.time, time);
    await press('BUTTON_B');
    await frames(t, 5);
    expect(g.time, greaterThan(time));
    await press('BUTTON_START');
    await press('BUTTON_A'); // Continue
    expect(find.text('Continue'), findsNothing);

    // A touch brings back what is on the glass.
    await t.tapAt(t.getCenter(find.byType(Stick)));
    await frames(t, 2);
    expect(glass(), 1);

    g.bodies.last
      ..lives = 1
      ..x = 1000 * Brawl.one;
    await frames(t, 5);
    expect(find.text('You won'), findsOneWidget);
    await press('BUTTON_A'); // still hitting
    expect(find.text('You won'), findsOneWidget);
    await frames(t, 40);
    await press('BUTTON_A');
    await frames(t, 5);
    expect((find.text('You won').evaluate().length, identical(game(t), g)), (0, false));
  });

  testWidgets('with a keyboard, to the end, and once more', (t) async {
    await open(t);
    await toOptions(t, 'Fight');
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
    await t.tap(find.text('Play again'));
    await frames(t, 5);
    expect(game(t).over, false);
    expect(identical(game(t), g), false);
  });

  for (final (name, others, light) in [('two', '1', Brightness.light), ('four', '3', Brightness.dark), ('eight', '7', Brightness.light)]) {
    testWidgets('pictures: $name', (t) async {
      await open(t, light: light);
      await toOptions(t, 'Fight');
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

  testWidgets('all fighters, and what their specials look like', (t) async {
    t.view
      ..physicalSize = Size(1200, 180.0 * ((Fighter.values.length + 1) ~/ 2))
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // Each in the middle of their two specials.
    final games = [
      for (final f in Fighter.values)
        for (final (press, frames) in [(Press.special, f.special.before + (f == Fighter.blob ? -8 : 3)), (Press.special | Press.down, f.below.before + switch (f) { Fighter.whirl => -6, Fighter.kip => 30, Fighter.digger => -4, Fighter.dot || Fighter.roo => 18, Fighter.twinkle => 18, Fighter.gruyere || Fighter.shiraz || Fighter.baton => 14, Fighter.zwerg => 32, Fighter.cigo => 28, Fighter.graoully => 26, Fighter.blob => 12, Fighter.tripel => 22, Fighter.klomp => 20, Fighter.fiets => 16, Fighter.bath => 24, Fighter.melusine => 20, Fighter.freya => 14, Fighter.moka => 4, Fighter.toro => 26, Fighter.nata => 34, Fighter.nessie => 3, Fighter.medusa => 16, Fighter.yaga => 28, Fighter.daruma => 8, Fighter.pinata => 52, Fighter.poutine => 22, Fighter.kiwi => 30, Fighter.shizi => 30, Fighter.dokkaebi => 2, Fighter.bagh => 8, Fighter.tuktuk => 30, Fighter.pho => 10, Fighter.durian => 12, _ => 3 })])
          () {
            final g = Brawl([f, Fighter.dot], seed: 3);
            g.bodies[0].x = -60 * Brawl.one;
            g.bodies[1].x = 330 * Brawl.one;
            g.step([press, 0]);
            for (var i = 0; i < frames; i++) {
              g.step([0, 0]);
            }
            return g;
          }(),
    ];
    await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: GridView.count(
          crossAxisCount: 4,
          childAspectRatio: 300 / 180,
          children: [for (final g in games) CustomPaint(painter: BrawlPainter(g, Show()..camera = const Rect.fromLTWH(-260, -230, 520, 312), dark: false, me: -1))],
        ),
      ),
    ));
    await ui.picture(t, 'brawl-specials');
    expect(t.takeException(), null);
  });

  testWidgets('what the specials to the side and up look like', (t) async {
    t.view
      ..physicalSize = Size(1200, 180.0 * ((Fighter.values.length + 1) ~/ 2))
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    // Each in the middle of it.
    final games = [
      for (final f in Fighter.values)
        for (final (press, frames) in [(Press.special | Press.right, f.aside.before + min(6, f.aside.on)), (Press.special | Press.up, f.rise.before + min(5, f.rise.on - 1))])
          () {
            final g = Brawl([f, Fighter.dot], seed: 3);
            g.bodies[0].x = -110 * Brawl.one;
            g.bodies[1].x = 330 * Brawl.one;
            g.step([press, 0]);
            for (var i = 0; i < frames; i++) {
              g.step([0, 0]);
            }
            return g;
          }(),
    ];
    await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: GridView.count(
          crossAxisCount: 4,
          childAspectRatio: 300 / 180,
          children: [for (final g in games) CustomPaint(painter: BrawlPainter(g, Show()..camera = const Rect.fromLTWH(-260, -230, 520, 312), dark: false, me: -1))],
        ),
      ),
    ));
    await ui.picture(t, 'brawl-ways');
    expect(t.takeException(), null);
  });

  testWidgets('a cast, from the first frame to the last', (t) async {
    t.view
      ..physicalSize = const Size(1500, 1080)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final games = [
      for (var n = 9; n < 41; n += 2)
        () {
          final g = Brawl([Fighter.zwerg, Fighter.dot], seed: 3);
          g.bodies[0].x = -110 * Brawl.one;
          g.bodies[1].x = 330 * Brawl.one;
          g.step([Press.special, 0]);
          for (var i = 0; i < n; i++) {
            g.step([0, 0]);
          }
          return g;
        }(),
    ];
    await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: GridView.count(
          crossAxisCount: 4,
          childAspectRatio: 375 / 225,
          children: [for (final g in games) CustomPaint(painter: BrawlPainter(g, Show()..camera = const Rect.fromLTWH(-260, -230, 520, 312), dark: false, me: -1))],
        ),
      ),
    ));
    await ui.picture(t, 'brawl-cast');
    expect(t.takeException(), null);
  });

  testWidgets('the places, by day and by night', (t) async {
    t.view
      ..physicalSize = const Size(1688, 1560)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final games = [
      for (final (place, frames) in const [(Place.outback, 860), (Place.roofs, 330)])
        for (final dark in const [false, true])
          (
            () {
              final g = Brawl(const [Fighter.gruyere, Fighter.baton, Fighter.roo, Fighter.kip], seed: 3, place: place);
              for (var i = 0; i < frames; i++) {
                g.step(const [0, 0, 0, 0]);
              }
              g.bodies[0]
                ..x = 150 * Brawl.one
                ..y = -Fighter.gruyere.foot * Brawl.one;
              g.bodies[1]
                ..x = 235 * Brawl.one
                ..harm = 70
                ..y = -Fighter.baton.foot * Brawl.one;
              if (place == Place.roofs) {
                g.bodies[2]
                  ..x = g.balloon.$1 * Brawl.one
                  ..y = (g.balloon.$2 - Fighter.roo.foot) * Brawl.one;
              }
              for (var i = 0; i < 14; i++) {
                g.step([0, i > 1 && i < 4 ? Press.left | Press.hit : 0, 0, 0]);
              }
              return g;
            }(),
            dark
          ),
    ];
    await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: GridView.count(
          crossAxisCount: 2,
          childAspectRatio: 844 / 780,
          children: [for (final (g, dark) in games) CustomPaint(painter: BrawlPainter(g, Show()..camera = const Rect.fromLTWH(-620, -640, 1240, 1146), dark: dark, me: -1))],
        ),
      ),
    ));
    await ui.picture(t, 'brawl-places');
    expect(t.takeException(), null);
  });

  testWidgets('hits, ways back, charging and the edge', (t) async {
    t.view
      ..physicalSize = const Size(1200, 900)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Brawl after(Fighter f, int press, int frames, {int then = 0, int x = -60}) {
      final g = Brawl([f, Fighter.dot], seed: 3);
      g.bodies[0]
        ..x = x * Brawl.one
        ..facing = 1;
      g.bodies[1].x = 330 * Brawl.one;
      g.step([press, 0]);
      for (var i = 0; i < frames; i++) {
        g.step([then, 0]);
      }
      return g;
    }

    Brawl hangs(Fighter f) {
      final g = Brawl([f, Fighter.dot], seed: 3);
      g.bodies[0]
        ..x = 550 * Brawl.one
        ..y = -60 * Brawl.one
        ..ground = false;
      while (g.bodies[0].hang == 0 && g.time < 90) {
        g.step([0, 0]);
      }
      expect(g.bodies[0].hang, greaterThan(0));
      return g;
    }

    final games = [
      for (final f in Fighter.values) ...[
        after(f, Press.hit | Press.right, f.smashSide.before + 2),
        after(f, Press.special | Press.up, f.rise.before + 6),
      ],
      after(Fighter.spike, Press.special, 20, then: Press.special),
      after(Fighter.brick, Press.special, 80, then: Press.special),
      hangs(Fighter.dot),
      hangs(Fighter.plank),
    ];
    await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: GridView.count(
          crossAxisCount: 4,
          childAspectRatio: 300 / 180,
          children: [for (final g in games) CustomPaint(painter: BrawlPainter(g, Show()..camera = Rect.fromLTWH(g.bodies[0].hang > 0 ? 290 : -260, -230, 520, 312), dark: false, me: -1))],
        ),
      ),
    ));
    await ui.picture(t, 'brawl-hits');
    expect(t.takeException(), null);
  });

  testWidgets('alone: a record is kept, and shared once', (t) async {
    await open(t);
    await toOptions(t, 'Targets');
    await ui.look(t, 'brawl-alone');
    await t.ensureVisible(find.text('Go!'));
    await t.tap(find.text('Go!'));
    await frames(t, 140);
    expect(game(t).targets, hasLength(10));
    await ui.picture(t, 'brawl-targets');
    final first = game(t), me = first.bodies[0];
    first.targets = [(me.x ~/ Brawl.one + 45, me.y ~/ Brawl.one)];
    await t.sendKeyEvent(LogicalKeyboardKey.keyX);
    await t.sendKeyDownEvent(LogicalKeyboardKey.keyX);
    await frames(t, 12);
    await t.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    await frames(t, 3);
    expect(find.textContaining('🎉'), findsOneWidget);
    // Opened from no chat.
    expect(find.text('Share in the chat'), findsNothing);
    await t.tap(find.text('Stop'));
    await t.pumpAndSettle();
    expect(find.textContaining('Your best with Dot'), findsOneWidget);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    await t.tap(find.text('Long shot'));
    await t.pumpAndSettle();
    expect(find.textContaining('Your best with Dot'), findsNothing);
    await t.ensureVisible(find.text('Go!'));
    await t.tap(find.text('Go!'));
    await frames(t, 100);
    final g = game(t);
    g.bodies[1].harm = 150;
    await t.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    while (g.time < Brawl.beating || g.from == null) {
      if (g.time > Brawl.beating + Brawl.last - 5) fail('no hit');
      // Beside it, and a hit.
      g.bodies[0].x = g.bodies[1].x - 70 * Brawl.one;
      if (g.time == 300) await ui.picture(t, 'brawl-bag');
      if (g.time >= Brawl.beating) await t.sendKeyDownEvent(LogicalKeyboardKey.keyX);
      await frames(t, 1);
      if (g.time >= Brawl.beating) await t.sendKeyUpEvent(LogicalKeyboardKey.keyX);
    }
    await frames(t, 45);
    await ui.picture(t, 'brawl-flies');
    for (var i = 0; !g.over && i < 900; i++) {
      await frames(t, 1);
    }
    await frames(t, 20);
    await ui.picture(t, 'brawl-record');
    expect(g.over, true);
    await t.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
  });

  testWidgets('results in a chat: a table, and beating it', (t) async {
    final link = FakeLink();
    await ui.open(t, store: ui.MemoryStore(), account: ui.MemoryAccount(ui.signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    const ana = 'ana@example.net';
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': ana, 'name': 'Ana', 'subscription': 'both'}));
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    void from(String id, Score score) => link.receive("<message from='$ana/x' to='me@example.org' type='chat' id='$id'><body>${score.text()}</body></message>");
    from('s1', const Score(Contest.longShot, Fighter.plank, 960));
    from('s2', const Score(Contest.longShot, Fighter.hoop, 720));
    await t.pumpAndSettle();
    final client = ui.clientOf(t);
    client.sendAside(ana, const Score(Contest.longShot, Fighter.blob, 1200).text());
    await t.pumpAndSettle();
    expect([for (final s in client.scores(ana, Contest.longShot)) (s.who, s.score.fighter)], [('me@example.org', Fighter.blob), (ana, Fighter.plank)]);
    expect(client.scores(ana, Contest.targets), isEmpty);
    expect(find.text('🏆 Long shot with Blob: 100.0 m'), findsWidgets);
    expect(find.textContaining('dust-up:'), findsNothing);
    await ui.look(t, 'score-card');
    await t.tap(find.text('Beat this score').last);
    await frames(t, 40);
    expect(find.textContaining('sandbag'), findsOneWidget);
    expect(find.text('80.0 m'), findsOneWidget);
    await ui.picture(t, 'score-table');
    await t.pageBack();
    await t.pumpAndSettle();
    await ui.close(t);
  });
}
