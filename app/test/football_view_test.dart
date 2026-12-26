import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/games/fast.dart';
import 'package:client/games/football.dart';
import 'package:client/games/invite.dart';
import 'package:client/ui/fast/start_screen.dart';
import 'package:client/ui/football/painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_link.dart';
import 'room_test.dart' show frames, meet;
import 'ui_test.dart' as ui;

void main() {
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
    await t.tap(find.text('Hoop'));
    await t.pump();
    expect(find.textContaining('is saved comes back'), findsOneWidget);
    await t.tap(find.text('Alone'));
    await frames(t, 95);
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
    final shot = await t.startGesture(t.getCenter(find.bySemanticsLabel('Shoot or tackle')));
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
    await t.tap(find.bySemanticsLabel('Shoot or tackle'));
    await frames(t, 5);
    await ui.picture(t, 'football-save');
    expect(theirs.shots.first.inside, false);
    g.duel = null;
    g.goals[0] = 3;
    g.time = Football.lasts - 2;
    g.cheer = 0;
    await frames(t, 5);
    expect(find.text('The reds won'), findsOneWidget);
    await t.tap(find.text('Stop'));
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
