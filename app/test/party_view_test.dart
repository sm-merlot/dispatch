import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/games/fast.dart';
import 'package:client/games/invite.dart';
import 'package:client/games/party.dart';
import 'package:client/ui/fast/nicknames.dart';
import 'package:client/ui/fast/start_screen.dart';
import 'package:client/ui/party/painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_link.dart';
import 'room_test.dart' show frames, meet;
import 'ui_test.dart' as ui;

void main() {
  setUp(() => favourite.value = Fighter.dot);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Party game(WidgetTester t) => t.widgetList<CustomPaint>(find.byType(CustomPaint)).map((p) => p.painter).whereType<PartyPainter>().first.game;

  testWidgets('all six, against the computer', (t) async {
    final link = FakeLink();
    await ui.open(t, store: ui.MemoryStore(), account: ui.MemoryAccount(ui.signedIn), link: link, size: const Size(844, 390));
    link.online();
    await t.pumpAndSettle();
    final client = ui.clientOf(t);
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(debugShowCheckedModeBanner: false, home: StartScreen(FastKind.party, client: client, chat: client.account, seed: 3))));
    await t.pump();
    // Who one is isn't asked, but can be changed.
    await t.tap(find.byTooltip('Change character'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Twinkle'));
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    await ui.look(t, 'party-options');
    await t.ensureVisible(find.text('6'));
    await t.tap(find.text('6'));
    await t.pump();
    await t.tap(find.text('Go!'));
    await frames(t, 140);
    final g = game(t);
    expect(find.text('Game 1 of 6'), findsOneWidget);
    await ui.picture(t, 'party-intro');
    for (var round = 0; round < 6; round++) {
      // The computer plays for the user too, up to the end of the time.
      g.guys[0].person = false;
      while (g.phase == Phase.intro) {
        g.step([0]);
      }
      final until = switch (g.game) { Mini.ice => 260, Mini.light => 500, Mini.shove => 160, _ => 420 };
      while (g.phase == Phase.play && g.time < until) {
        g.step([0]);
      }
      await frames(t, 2);
      await ui.picture(t, 'party-${g.game.name}');
      while (g.phase == Phase.play) {
        g.step([0]);
      }
      await frames(t, 2);
      if (round == 0) await ui.picture(t, 'party-result');
      while (g.phase == Phase.result && !g.over) {
        g.step([0]);
      }
    }
    await frames(t, 3);
    expect(find.textContaining('🏆'), findsOneWidget);
    await ui.picture(t, 'party-end');
    await t.tap(find.text('Stop'));
    await t.pumpAndSettle();
    expect(find.text('Go!'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('with three others in a room', (t) async {
    final s = await meet(t, FastKind.party, ana: {'as': 'brick'}, others: 3);
    s.says({'you': 0, 'players': [for (var i = 0; i < 4; i++) {'who': i == 0 ? 'me@example.org' : 'p$i@example.net', 'rules': FastKind.party.rules, 'as': 'blob'}]});
    await t.pump();
    await t.pump();
    expect(find.text('How good the computer is'), findsNothing);
    await t.tap(find.text('Go!'));
    s.says({'start': s.said.last['start'], 'seed': 12, 'seats': 4});
    await t.pump();
    await t.pump();
    for (var at = 0; at < 400; at += 2) {
      s.ticks(at, List.filled(2, [0, 2, 8, Fast.gone]));
      await frames(t, 2);
    }
    expect(game(t).phase, Phase.play);
    expect(game(t).guys, hasLength(4));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
