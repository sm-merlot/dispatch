import 'package:client/games/game.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/rent.dart';
import 'package:client/ui/games/rent_view.dart';
import 'package:client/ui/games/table_view.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' as ui;

void main() {
  late List<({String who, DateTime at, String body})> said;
  late StateSetter set;
  late String me;
  Game now() => Game.all(said).values.single;
  RentDay round() => now().table!.round! as RentDay;
  void say(String who, String play) => said.add((who: who, at: DateTime(2026), body: GameMessage(kind: GameKind.rent, id: 'a1', move: now().moves + 1, play: play).text()));
  String who(int seat) => now().playerOf(seat)!;

  Future<void> show(WidgetTester t, String setup, {Brightness light = Brightness.light, List<String> others = const ['Ben', 'Cleo'], double width = 390}) async {
    t.view
      ..physicalSize = Size(width, 844) * 2
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    me = 'Ana';
    said = [(who: 'Ana', at: DateTime(2026), body: GameMessage(kind: GameKind.rent, id: 'a1', word: hideWord(setup)).text())];
    for (final o in others) {
      say(o, 'join');
    }
    await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(
        theme: switch (appTheme(const Style(), light)) { final t => t.copyWith(textTheme: t.textTheme.apply(fontFamilyFallback: const ['Noto Color Emoji'])) },
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SafeArea(
            child: StatefulBuilder(builder: (_, s) {
              set = s;
              return SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: TableView(now(), key: ValueKey(me), me: me, nameOf: (a) => a, onPlay: now().turnOf(me) ? (move) => set(() => say(me, move)) : null),
              );
            }),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  /// Plays on without looking until it is as wanted.
  Future<void> until(WidgetTester t, bool Function(RentDay g) wanted, {bool Function(RentDay g)? trades}) async {
    for (var i = 0; !wanted(round()); i++) {
      expect(i, lessThan(900));
      final g = round(), seat = g.turn;
      if (now().over) fail('over');
      final before = said.length;
      for (final move in [
        if (g.stage == Stage.auction) g.bid(g.cash[seat] > 200 ? 40 + 10 * seat : 0),
        if (g.stage == Stage.buy) ...[RentDay.buy, RentDay.pass],
        if (g.stage == Stage.debt) for (final s in g.ownedBy(seat)) ...[RentDay.sell(s), RentDay.pledge(s)],
        if (g.stage == Stage.offer) RentDay.no,
        if (g.cash[seat] > 350) for (final s in g.ownedBy(seat)) RentDay.build(s),
        RentDay.roll,
      ]) {
        if (g.play(seat, move) == null) continue;
        say(who(seat), move);
        break;
      }
      expect(said.length, before + 1);
    }
    set(() => me = who(round().turn));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Finder square(int i) => find.bySemanticsLabel(RegExp('^${RentDay.squares[i].english}'));

  testWidgets('a turn: roll, buy, and the next one is on', (t) async {
    await show(t, 'seats=3;seed=11');
    await until(t, (g) => g.stage == Stage.roll);
    await ui.look(t, 'rent-start');
    final first = me, seat = round().on;
    await tap(t, find.text('Roll the dice'));
    await until(t, (g) => g.stage == Stage.buy);
    final here = round().at(round().on), buyer = round().on;
    await ui.look(t, 'rent-buy');
    await tap(t, find.textContaining('Buy for'));
    expect(round().owners[here], buyer);
    expect(first, who(seat));
    // Who isn't on only looks.
    set(() => me = who((round().turn + 1) % 3));
    await t.pumpAndSettle();
    expect(find.text('Roll the dice'), findsNothing);
    expect(find.text('Waiting for ${who(round().turn)}'), findsOneWidget);
    set(() => me = who(0));
    await until(t, (g) => g.count > 4 && g.turn == 1 && g.stage == Stage.roll);
    set(() => me = who(0));
    await t.pumpAndSettle();
    await ui.look(t, 'rent-waits');
  });

  testWidgets('auction, trade and houses', (t) async {
    await show(t, 'seats=3;seed=5');
    await until(t, (g) => g.stage == Stage.buy);
    final here = round().at(round().on);
    await tap(t, find.text('Auction it'));
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await ui.look(t, 'rent-auction');
    for (var i = 0; i < 3; i++) {
      set(() => me = who(round().turn));
      await t.pumpAndSettle();
      await tap(t, i == 1 ? find.text('Bid') : find.text('Not for me'));
    }
    expect(round().owners[here], isNotNull);

    await until(t, (g) => g.stage == Stage.roll && g.ownedBy(g.on).length > 2 && g.ownedBy((g.on + 1) % 3).length > 2);
    final from = round().on;
    await tap(t, find.text('Trade'));
    await t.tap(find.byType(FilterChip).first);
    await t.pumpAndSettle();
    await t.tap(find.byType(FilterChip).last);
    await t.pumpAndSettle();
    await ui.look(t, 'rent-trade');
    await tap(t, find.text('Offer it'));
    expect((round().stage, round().offer!.from), (Stage.offer, from));
    final offer = round().offer!;
    set(() => me = who(offer.to));
    await t.pumpAndSettle();
    await ui.look(t, 'rent-offer');
    await tap(t, find.text('Deal!'));
    expect(round().owners[offer.gives.single], offer.to);
    expect(t.takeException(), null);
  });

  testWidgets('building, and how it ends', (t) async {
    bool builds(RentDay g) => g.stage == Stage.roll && g.dice != null && [for (final s in g.ownedBy(g.on)) s].any((s) => g.houses[s] > 0 && g.groupCan);
    for (var seed = 1;; seed++) {
      expect(seed, lessThan(80));
      await show(t, 'seats=3;seed=$seed;money=1500;rounds=25');
      try {
        await until(t, builds);
        break;
      } on TestFailure {
        continue;
      }
    }
    await ui.look(t, 'rent-houses');
    final street = round().ownedBy(round().on).firstWhere(round().canBuild), had = round().houses[street];
    await tap(t, square(street));
    await ui.look(t, 'rent-deed');
    await tap(t, find.textContaining('Build a house'));
    expect(round().houses[street], had + 1);
    await until(t, (g) => g.end != null);
    await ui.look(t, 'rent-over');
    expect(find.text('🏆'), findsOneWidget);
    expect(t.takeException(), null);
  });

  testWidgets('fits a small phone in the dark, and six players', (t) async {
    await show(t, 'seats=6;seed=3;pot=1', light: Brightness.dark, others: const ['Ben', 'Cleo', 'Dora', 'Emil', 'Fay'], width: 340);
    await until(t, (g) => g.stage == Stage.buy && g.count > 3);
    await ui.look(t, 'rent-six');
    expect(find.byType(RentToken), findsNWidgets(12 - 2 * round().out.length + round().out.length));
    expect(t.takeException(), null);
  });
}

extension on RentDay {
  bool get groupCan => ownedBy(on).any(canBuild);
}
