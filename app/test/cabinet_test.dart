import 'dart:async';
import 'dart:math' show Point;

import 'package:client/chat/client.dart';
import 'package:client/games/cabinet.dart';
import 'package:client/games/game.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/invite.dart';
import 'package:client/games/kitchen.dart';
import 'package:client/games/play.dart';
import 'package:client/games/result.dart';
import 'package:client/ui/games/cabinet_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxxmpp/moxxmpp.dart' show XMLNode;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_link.dart';
import 'ui_test.dart' as ui;

const ana = 'ana@example.net', me = 'me@example.org';

/// As if no trophy had been known.
Future<void> prefs(WidgetTester t) => t.runAsync(() async => (await SharedPreferences.getInstance()).remove('trophies $me'));

void main() {
  /// The messages come from Ana, or are the user's own from another device.
  Future<(ChatClient, void Function(String who, String body))> chat(WidgetTester t) async {
    final link = FakeLink();
    await ui.open(t, store: ui.MemoryStore(), account: ui.MemoryAccount(ui.signedIn), link: link);
    final prefs = await SharedPreferences.getInstance();
    for (final (key, best) in const [('snake', 31), ('mines easy', 75), ('2048', 5120)]) {
      await prefs.setInt('solo best $key', best);
    }
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': ana, 'name': 'Ana', 'subscription': 'both'}));
    await t.pumpAndSettle();
    var n = 0;
    return (
      ui.clientOf(t),
      (String who, String body) => link.receive(
            "<message from='$who/x' to='${who == me ? ana : me}' type='chat' id='c${n++}'><body>$body</body>"
            '</message>',
          ),
    );
  }

  testWidgets('trophies, high scores and wins, from the chats and this device', (t) async {
    final (client, says) = await chat(t);
    Future<Set<Trophy>> fresh() async {
      await t.pumpAndSettle();
      return (await t.runAsync(() => Cabinet.open(client)))!.fresh;
    }

    expect(await fresh(), isEmpty);
    // She asks for a game and gives up at once, or the user does.
    void round(String id, {required bool won, GameKind kind = GameKind.ticTacToe, int match = 1, String? after}) {
      says(ana, GameMessage(kind: kind, id: id, match: match, after: after).text());
      if (won) {
        says(ana, GameMessage(kind: kind, id: id, move: 1, play: GameMessage.resign, over: true).text('I give up'));
      } else {
        client.playGame(ana, client.games(ana)[id]!, GameMessage.resign);
      }
    }

    round('a', won: true, match: 3);
    expect(await fresh(), {Trophy.first});
    round('b', won: true, after: 'a');
    expect(await fresh(), {Trophy.sweep});
    round('c', won: true, kind: GameKind.fourInARow);
    expect(await fresh(), {Trophy.streak});
    round('d', won: false, kind: GameKind.chess);
    expect(await fresh(), isEmpty);

    // Her drawing, at the first try.
    const sketch = Sketch([Stroke(0, 1, [Point(1, 1), Point(90, 90)])]);
    says(ana, GameMessage(kind: GameKind.drawing, id: 'e', word: hideWord('seats=2;seed=7;rounds=1;tries=3'), rules: 2).text());
    await t.pumpAndSettle();
    final round0 = client.games(ana)['e']!.table!.round! as Drawings;
    says(ana, GameMessage(kind: GameKind.drawing, id: 'e', move: 1, play: round0.draws(Level.easy, 'House', sketch)).text());
    await t.pumpAndSettle();
    client.playGame(ana, client.games(ana)['e']!, round0.says('house'));
    expect(await fresh(), {Trophy.mindReader});
    client.playGame(ana, client.games(ana)['e']!, (client.games(ana)['e']!.table!.round! as Drawings).draws(Level.hard, 'Gravity', sketch));
    await t.pumpAndSettle();
    says(ana, GameMessage(kind: GameKind.drawing, id: 'e', move: 3, play: (client.games(ana)['e']!.table!.round! as Drawings).says('Gravity')).text());
    expect(await fresh(), contains(Trophy.artist));

    says(ana, Invite(FastKind.kitchen, 'e' * 32).text());
    for (var i = 0; i < Kitchen.levels; i++) {
      says(ana, Result(FastKind.kitchen, 'e' * 32, i + 1, who: const [ana, me], won: const [], points: [90, i, i == 4 ? 3 : 1]).text());
    }
    expect(await fresh(), {Trophy.chef, Trophy.tour});
    // What was earned stays, also without the chat.
    final now = (await t.runAsync(() => Cabinet.open(client)))!;
    expect((now.fresh.length, now.trophies.contains(Trophy.first), now.cabinet.solo['snake']), (0, true, 31));
    expect(now.cabinet.wins[ana]![GameKind.ticTacToe], (won: 2, lost: 0));
    expect(now.cabinet.wins[ana]![GameKind.chess], (won: 0, lost: 1));

    // In the running app: without it the account is closed.
    final navigator = t.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => CabinetScreen(client: client, fresh: const {Trophy.chef}))));
    await t.pumpAndSettle();
    for (var i = 0; i < 200 && find.textContaining('Trophies').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pumpAndSettle();
    }
    expect((find.text('Trophies · ${now.trophies.length}/${Trophy.values.length}').evaluate().length, find.text('New').evaluate().length), (1, 1));
    // The secret ones say nothing.
    await t.scrollUntilVisible(find.text('High scores'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Night owl'), findsNothing);
    await ui.picture(t, 'cabinet-scores');
    await t.scrollUntilVisible(find.text('Ana'), 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Tic-tac-toe'), 200, scrollable: find.byType(Scrollable).first);
    await ui.picture(t, 'cabinet-wins');
    expect(find.text('You 2 · Ana 0'), findsOneWidget);
    await t.drag(find.byType(Scrollable).first, const Offset(0, 5000));
    await t.pumpAndSettle();
    await ui.picture(t, 'cabinet');

    // After a game it is told, once.
    await prefs(t);
    final context = t.element(find.byType(CabinetScreen));
    for (final told in [1, 0]) {
      await t.runAsync(() => tellTrophies(context, client));
      await t.pumpAndSettle();
      expect(find.textContaining('new trophies').evaluate().length, told);
      ScaffoldMessenger.of(context).clearSnackBars();
      await t.pumpAndSettle();
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 40));
  });
}
