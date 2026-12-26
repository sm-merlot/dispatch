import 'package:client/games/game.dart';
import 'package:client/games/gin.dart';
import 'package:client/games/guessing.dart';
import 'package:client/ui/games/gin_view.dart';
import 'package:client/ui/games/playing_card.dart';
import 'package:client/ui/games/table_view.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:client/words/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' as ui;

void main() {
  tearDown(() => language = null);

  testWidgets('a hand is played, and its end is shown to both', (t) async {
    t.view
      ..physicalSize = const Size(780, 1688)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final said = [(who: 'ana', at: DateTime(2026), body: GameMessage(kind: GameKind.gin, id: 'a1', word: hideWord('seats=2;seed=6')).text())];
    Game now() => Game.all(said, other: (_) => 'bob').values.single;
    GinRummy round() => now().table!.round! as GinRummy;
    late StateSetter set;
    var me = 'ana';
    await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(
        theme: appTheme(const Style(), Brightness.light),
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SafeArea(
            child: StatefulBuilder(builder: (_, s) {
              set = s;
              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: TableView(now(), key: ValueKey(me), me: me, nameOf: (a) => a, onPlay: now().turnOf(me)
                    ? (move) => set(() => said.add((who: me, at: DateTime(2026), body: GameMessage(kind: GameKind.gin, id: 'a1', move: now().moves + 1, play: move).text())))
                    : null),
              );
            }),
          ),
        ),
      ),
    ));
    Future<void> tap(Finder f) async {
      await t.tap(f);
      await t.pumpAndSettle();
    }

    Finder card(int c) => find.byWidgetPredicate((w) => w is PlayingCard && w.card == c);
    /// The left edge shows, however many lie on it.
    Future<void> choose(int c) async {
      await t.tapAt(t.getRect(card(c)).centerLeft + const Offset(6, 0));
      await t.pumpAndSettle();
    }

    var knocked = false;
    for (var n = 0; round().last == null; n++) {
      expect(n, lessThan(80));
      set(() => me = now().table!.next!);
      await t.pumpAndSettle();
      final g = round();
      if (g.offered > 0) {
        if (n == 0) await ui.look(t, 'gin-first');
        await tap(find.text('Pass'));
        continue;
      }
      await tap(find.byWidgetPredicate((w) => w is PlayingCard && w.card == null).last);
      expect(round().hands[round().turn], hasLength(11));
      final hand = round().hands[round().turn];
      int left(int c) => GinRummy.sum(GinRummy.sorted([for (final o in hand) if (o != c) o]).rest);
      final drop = hand.reduce((a, b) => left(a) <= left(b) ? a : b);
      expect(t.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Put down')).onPressed, null);
      await choose(drop);
      if (round().canKnock(drop)) {
        await ui.look(t, 'gin-knock');
        await tap(find.byType(FilledButton));
        knocked = true;
      } else {
        await tap(find.text('Put down'));
      }
    }
    expect(knocked, isTrue);
    for (final who in ['ana', 'bob']) {
      set(() => me = who);
      await t.pumpAndSettle();
      expect((find.textContaining('who knocked').evaluate().length, find.text('Next hand').evaluate().length), (1, 1));
    }
    await ui.look(t, 'gin-over');
    language = Language.french;
    set(() => me = 'ana');
    await t.pumpAndSettle();
    await tap(find.text('Manche suivante'));
    expect((find.byType(GinView).evaluate().length, find.text('Manche suivante').evaluate().length), (1, 0));
    await ui.look(t, 'gin-next');
  });
}
