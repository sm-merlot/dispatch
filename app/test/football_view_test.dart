import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/games/cup.dart';
import 'package:client/games/fast.dart';
import 'package:client/games/football.dart';
import 'package:client/games/invite.dart';
import 'package:client/ui/fast/nicknames.dart';
import 'package:client/ui/fast/start_screen.dart';
import 'package:client/ui/brawl/painter.dart' show Mood, Pose;
import 'package:client/ui/football/mate.dart';
import 'package:client/ui/football/painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_link.dart';
import 'room_test.dart' show frames, meet;
import 'ui_test.dart' as ui;

void main() {
  setUp(() => favourite.value = Fighter.dot);
  testWidgets('the mates', (t) async {
    await ui.fonts(t);
    t.view
      ..physicalSize = const Size(1800, 1000)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(child: ColoredBox(color: const Color(0xfff3ecdc), child: CustomPaint(size: const Size(1800, 1000), painter: _Sheet()))));
    await ui.picture(t, 'mates');
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Football game(WidgetTester t) => t.widgetList<CustomPaint>(find.byType(CustomPaint)).map((p) => p.painter).whereType<PitchPainter>().first.game;

  testWidgets('a match against the computer', (t) async {
    final link = FakeLink();
    await ui.open(t, store: ui.MemoryStore(), account: ui.MemoryAccount(ui.signedIn), link: link, size: const Size(844, 390));
    link.online();
    await t.pumpAndSettle();
    final client = ui.clientOf(t);
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: StartScreen(FastKind.football, client: client, chat: client.account, seed: 1))));
    await t.pump();
    await t.tap(find.bySemanticsLabel('Hoop'));
    await t.pump();
    await ui.look(t, 'football-who');
    expect(find.textContaining('is saved comes back'), findsOneWidget);
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    await ui.look(t, 'football-how');
    await t.tap(find.text('Alone'));
    await t.pumpAndSettle();
    // The last two that were tapped.
    for (final name in const ['Cone', 'Cactus']) {
      await t.ensureVisible(find.text(name));
      await t.pump();
      await t.tap(find.text(name));
      await t.pump();
    }
    await ui.picture(t, 'football-mates');
    await t.tap(find.text('Go!'));
    await frames(t, 95);
    expect({for (final p in game(t).players) if (p.team == 0) p.mate}, {null, Mate.cone, Mate.cactus});
    await frames(t, 240);
    final g = game(t);
    g.players[1].ice = 100;
    g.players[3].down = 60;
    g.gold = (g.players[0].x ~/ Football.one + 120, g.players[0].y ~/ Football.one + 60);
    g.players[0].gold = 400;
    await frames(t, 3);
    await ui.picture(t, 'football');
    g.gold = null;
    g.ball
      ..by = 0
      ..last = 0;
    g.players[0]
      ..down = 0
      ..ice = 0
      ..x = 330 * Football.one
      ..y = -80 * Football.one
      ..power = Football.full;
    await frames(t, 2);
    final shot = await t.startGesture(t.getCenter(find.bySemanticsLabel('Shoot')));
    await frames(t, 48);
    final d = g.duel!;
    await frames(t, 25);
    await ui.picture(t, 'football-wind');
    // To the middle, and let go.
    while ((d.needle - d.sweet).abs() > 4) {
      await frames(t, 1);
    }
    await shot.up();
    await frames(t, 32);
    await ui.picture(t, 'football-perfect');
    while (d.shots.isEmpty || d.age < d.shots[2].from + 12) {
      await frames(t, 1);
    }
    await ui.picture(t, 'football-super');
    while (g.duel != null) {
      await frames(t, 5);
    }
    // And the other way round: now the user saves.
    g
      ..cheer = 0
      ..duel = (Duel(g.players.indexWhere((p) => p.team == 1 && p.role == 3), Fighter.whirl, 100)..mark = 100);
    final theirs = g.duel!;
    while (theirs.shots.isEmpty || theirs.age < theirs.shots.first.at - 4) {
      await frames(t, 1);
    }
    await t.tap(find.bySemanticsLabel('Save!'));
    await frames(t, 5);
    await ui.picture(t, 'football-save');
    expect(theirs.shots.first.inside, false);
    g.duel = null;
    // The keeper has it: who gets it is shown, and it is the one the stick points at.
    final keeper = g.players.indexWhere((p) => p.team == 0 && p.role == 0);
    g.players[keeper]
      ..ice = 0
      ..down = 0;
    for (final (n, i) in [for (final (i, p) in g.players.indexed) if (p.team == 0 && p.role != 0) i].indexed) {
      g.players[i]
        ..down = 0
        ..ice = 0
        ..x = const [-330, -430, -380][n] * Football.one
        ..y = const [20, -190, 200][n] * Football.one;
    }
    g.ball
      ..by = keeper
      ..last = keeper
      ..age = 0;
    final stick = await t.startGesture(const Offset(110, 300));
    await stick.moveBy(const Offset(45, -45));
    await frames(t, 45);
    expect((g.ball.by, g.at[0], g.target(keeper) != null), (keeper, keeper, true));
    expect(find.bySemanticsLabel('Pass it'), findsOneWidget);
    await ui.picture(t, 'football-aim');
    await stick.up();
    g.goals[0] = 3;
    g.time = Football.lasts - 2;
    g.cheer = 0;
    await frames(t, 5);
    expect(find.text('The reds won'), findsOneWidget);
    await t.tap(find.text('Stop'));
    await t.pumpAndSettle();
    expect(find.text('Go!'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a cup: chosen, a match in it, the table, and the end', (t) async {
    addTearDown(() => cups.value = (won: const {}, run: null));
    cups.value = (won: const {Cup.wood: Fighter.dot, Cup.bronze: Fighter.dot}, run: null);
    final link = FakeLink();
    await ui.open(t, store: ui.MemoryStore(), account: ui.MemoryAccount(ui.signedIn), link: link, size: const Size(844, 390));
    link.online();
    await t.pumpAndSettle();
    final client = ui.clientOf(t);
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: StartScreen(FastKind.football, client: client, chat: client.account, seed: 1))));
    await t.pump();
    await t.tap(find.bySemanticsLabel('Baton'));
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cups'));
    await t.pumpAndSettle();
    // Only the mates, no team.
    expect(find.text('Which team'), findsNothing);
    await t.tap(find.text('Go!'));
    await t.pumpAndSettle();
    await ui.look(t, 'cups');
    // Closed.
    await t.tap(find.text('Diamond cup'));
    await t.pump();
    expect(cups.value.run, null);
    await t.tap(find.text('Silver cup'));
    await t.pumpAndSettle();
    expect(find.text('Match 1 of 5'), findsOneWidget);
    // One is played.
    await t.ensureVisible(find.text('Kick-off!'));
    await t.pumpAndSettle();
    await t.tap(find.text('Kick-off!'));
    await frames(t, 100);
    final g = game(t);
    expect((g.players[0].fighter, g.captain(1).fighter, g.skill), (Fighter.baton, cups.value.run!.foe, Cup.silver.skill));
    g
      ..goals[0] = 2
      ..time = Football.lasts - 2
      ..cheer = 0;
    await frames(t, 5);
    expect(find.text('Once more'), findsNothing);
    await t.tap(find.text('Go on'));
    await t.pumpAndSettle();
    expect(cups.value.run!.played, [(2, 0)]);
    expect(find.text('Match 2 of 5'), findsOneWidget);
    for (final score in const [(1, 1), (4, 0), (3, 1)]) {
      await cups.play(cups.value.run!.after(score));
    }
    await t.pumpAndSettle();
    expect(find.text('Your arch-rival'), findsOneWidget);
    await ui.look(t, 'cup-league');
    await cups.play(cups.value.run!.after((1, 0)));
    await t.pumpAndSettle();
    expect(find.textContaining('The final.'), findsOneWidget);
    final run = cups.value.run!;
    await cups.play(run.after((0, 1)));
    await t.pumpAndSettle();
    expect(find.text('It goes to Vorwärts Vorgarten'), findsOneWidget);
    await ui.look(t, 'cup-lost');
    await cups.play(run.after((1, 0)));
    await t.pumpAndSettle();
    expect(find.text('Golden cup is open now'), findsOneWidget);
    await ui.look(t, 'cup-won');
    await t.tap(find.text('Go on'));
    await t.pumpAndSettle();
    expect((cups.value.run, cups.value.won[Cup.silver]), (null, Fighter.baton));
    // Given up only when it is meant.
    await t.tap(find.text('Golden cup'));
    await t.pumpAndSettle();
    await t.tap(find.text('Give up'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(cups.value.run, isNotNull);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Alone'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  test('up on the stick is towards the other goal, for both', () {
    expect((steer(4, 0), steer(4, 1)), (2, 1));
    // Right of a red one is down on the pitch, and of a blue one up.
    expect((steer(2, 0), steer(2, 1)), (8, 4));
    expect(steer(1 | 8 | 32, 0), 4 | 1 | 32);
  });

  testWidgets('with Ana in the other team, and not more than six', (t) async {
    final s = await meet(t, FastKind.football, ana: {'as': 'brick', 'team': 1});
    s.says({'you': 0, 'players': [for (var i = 0; i < 7; i++) {'who': 'p$i@example.net', 'rules': FastKind.football.rules}]});
    await t.pump();
    await t.pump();
    expect(find.text('Only 6 can play at the same time'), findsOneWidget);
    s.says({'you': 0, 'players': [for (var i = 0; i < 2; i++) {'who': i == 0 ? 'me@example.org' : 'ana@example.net', 'rules': FastKind.football.rules, 'team': i}]});
    await t.pump();
    await t.pump();
    await t.ensureVisible(find.text('Your two mates'));
    await t.tap(find.text('Go!'));
    s.says({'start': s.said.last['start'], 'seed': 12, 'seats': 2});
    await t.pump();
    await t.pump();
    for (var at = 0; at < 260; at += 2) {
      s.ticks(at, [[at < 120 ? 0 : 2, 0], [at < 120 ? 0 : 2, 0]]);
      await frames(t, 2);
    }
    await ui.picture(t, 'football-two');
    expect(game(t).players[1].team, 1);
    s.ticks(260, [[Fast.gone, Fast.gone]]);
    await frames(t, 2);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}

class _Sheet extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    for (final m in Mate.values) {
      final at = Offset(150 + m.index * 300, 260);
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..scale(3);
      paintMate(canvas, m, m.index % 2 == 0 ? 0 : 1);
      canvas.restore();
      for (final (i, pose) in [Pose.run(3), const Pose(front: Offset(1.1, 0), back: Offset(-0.2, -0.1), lead: Offset(-0.3, -0.7), other: Offset(-0.5, -0.5), mood: Mood.wild), Pose.hurt(5)].indexed) {
        canvas
          ..save()
          ..translate(at.dx - 90 + i * 90, 780)
          ..scale(1.05);
        paintMate(canvas, m, m.index % 2 == 0 ? 0 : 1, pose: pose);
        canvas.restore();
      }
      TextPainter(text: TextSpan(text: m.title, style: const TextStyle(fontFamily: 'Roboto', fontSize: 40, fontWeight: FontWeight.w700, color: Color(0xff2a2430))), textDirection: TextDirection.ltr)
        ..layout()
        ..paint(canvas, Offset(at.dx - 50, 470));
    }
  }

  @override
  bool shouldRepaint(_Sheet old) => false;
}
