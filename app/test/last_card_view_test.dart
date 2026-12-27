import 'package:client/games/game.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/last_card.dart';
import 'package:client/ui/games/last_card_view.dart';
import 'package:client/ui/games/table_view.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'last_card_test.dart' show some;
import 'ui_test.dart' as ui;

void main() {
  late List<({String who, DateTime at, String body})> said;
  late StateSetter set;
  late String me;
  Game now() => Game.all(said).values.single;
  LastCard round() => now().table!.round! as LastCard;
  void say(String who, String play) => said.add((who: who, at: DateTime(2026), body: GameMessage(kind: GameKind.lastCard, id: 'a1', move: now().moves + 1, play: play).text()));

  Future<void> show(WidgetTester t, String setup, {Size size = const Size(390, 844)}) async {
    t.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    said = [(who: 'ana', at: DateTime(2026), body: GameMessage(kind: GameKind.lastCard, id: 'a1', word: hideWord(setup)).text())];
    for (final who in ['bob', 'cat']) {
      say(who, 'join');
    }
    me = 'ana';
    await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(
        theme: appTheme(const Style(), Brightness.light),
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SafeArea(
            child: StatefulBuilder(builder: (_, s) {
              set = s;
              void play(String move) => set(() => say(me, move));
              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: TableView(now(), key: ValueKey(me), me: me, nameOf: (a) => a, onPlay: now().turnOf(me) ? play : null, onAny: now().over ? null : play),
              );
            }),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  /// Does [move] on the screen of who is on.
  Future<void> act(WidgetTester t, String move) async {
    set(() => me = now().table!.next!);
    await t.pumpAndSettle();
    final before = now().moves;
    if (move == LastCard.draw) {
      await tap(t, find.byWidgetPredicate((w) => w is ColorCard && w.card == null));
    } else if (move == LastCard.take) {
      await tap(t, find.text('Draw ${round().due}'));
    } else if (move == LastCard.keep) {
      await tap(t, find.text('Keep it'));
    } else {
      final card = move.substring(4, 6);
      final f = find.byWidgetPredicate((w) => w is ColorCard && w.card == card && !w.dim).last;
      await t.ensureVisible(f);
      await t.tapAt(t.getRect(f).centerLeft + const Offset(6, 0));
      await t.pumpAndSettle();
      if (LastCard.wild(card)) {
        await ui.look(t, 'last-colour');
        await tap(t, find.text('teal'));
      }
      if (move.endsWith('!') && round().end == null && round().silent != null) {
        await tap(t, find.text('“Last card!”'));
        expect((round().said, find.textContaining(': “Last card!”').evaluate().length), (true, 1));
      }
    }
    expect(now().moves, before + 1, reason: move);
  }

  testWidgets('a hand is played to its end', (t) async {
    await show(t, 'seats=3;seed=4;target=200', size: const Size(320, 568));
    for (var n = 0; round().last == null; n++) {
      expect(n, lessThan(200));
      await act(t, some(round()));
    }
    expect(find.text('Next hand'), findsOneWidget);
    await tap(t, find.text('Next hand'));
    expect(find.text('Next hand'), findsNothing);
  });

  testWidgets('who forgets to say it is caught out', (t) async {
    await show(t, 'seats=3;seed=8');
    await ui.look(t, 'last-start');
    while (round().silent == null) {
      expect(round().end, null);
      await act(t, some(round(), call: false));
    }
    final who = round().silent!, other = (who + 1) % 3;
    await ui.look(t, 'last-say');
    set(() => me = now().table!.seated[other]);
    await t.pumpAndSettle();
    await ui.look(t, 'last-silent');
    await tap(t, find.textContaining('didn\'t say “Last card!”'));
    expect((round().hands[who].length, round().silent, find.textContaining('+2 cards').evaluate().length), (3, null, 1));
    await ui.look(t, 'last-caught');
    for (var n = 0; round().end == null; n++) {
      expect(n, lessThan(300));
      await act(t, some(round()));
    }
    expect((now().over, find.text('Next hand').evaluate().length), (true, 0));
    await ui.look(t, 'last-over');
  });
}
