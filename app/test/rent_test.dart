import 'dart:math';

import 'package:client/games/rent.dart';
import 'package:client/games/table.dart';
import 'package:flutter_test/flutter_test.dart';

const _all = [1, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 15, 16, 18, 19, 20, 22, 23, 25, 27];

void main() {
  RentDay deal({int players = 2, int seed = 7, Map<String, int> choices = const {}}) => RentDay.deal(Setup(seats: players, seed: seed, choices: choices), players);

  /// One where who is on throws what is asked for, from a square of choice.
  RentDay about(bool Function(int a, int b) wanted, {int from = 0, int players = 2, Map<String, int> choices = const {}, void Function(RentDay g)? set}) {
    for (var seed = 1; seed < 5000; seed++) {
      final g = deal(players: players, seed: seed, choices: choices);
      final (a, b) = g.play(g.on, RentDay.roll)!.dice!;
      if (!wanted(a, b)) continue;
      g.walked[g.on] = from;
      set?.call(g);
      return g;
    }
    throw StateError('never');
  }

  bool Function(int, int) sum(int n) => (a, b) => a + b == n && a != b;
  RentDay rolled(RentDay g) => g.play(g.on, RentDay.roll)!;
  List<Did> did(RentDay g) => [for (final n in g.news) n.did];

  test('the board adds up', () {
    expect([for (final (i, s) in RentDay.squares.indexed) if (s.forSale) i], _all);
    expect(RentDay.squares[RentDay.jailAt].kind, SquareKind.jail);
    for (final s in RentDay.squares.where((s) => s.kind == SquareKind.street)) {
      expect(s.rents, hasLength(RentDay.mostHouses + 1));
    }
  });

  test('buying a street, and paying rent for it', () {
    var g = about(sum(5), from: 1);
    final me = g.on;
    g = rolled(g);
    expect((g.stage, g.at(me), g.turn), (Stage.buy, 6, me));
    expect(g.play(1 - me, RentDay.buy), null);
    expect(g.play(me, RentDay.roll), null);
    g = g.play(me, RentDay.buy)!;
    expect((g.owners[6], g.cash[me], g.on), (me, 880, 1 - me));
    expect(g.scores, [1000, 1000]);
    // The other one lands there.
    g = about(sum(5), from: 1, set: (g) => g.owners[6] = 1 - g.on);
    final payer = g.on;
    g = rolled(g);
    expect((g.cash[payer], g.cash[1 - payer], g.on), (990, 1010, 1 - payer));
    expect(did(g), [Did.rent]);
  });

  test('rent: twice for the whole colour, more with houses and stations, nothing when pledged', () {
    final g = deal();
    g.owners[1] = 0;
    expect(g.rentOf(1), 4);
    g.owners[3] = 0;
    expect((g.rentOf(1), g.rentOf(3)), (8, 12));
    g.houses[3] = 2;
    expect((g.rentOf(1), g.rentOf(3)), (8, 90));
    for (final (i, s) in [4, 10, 19, 25].indexed) {
      g.owners[s] = 1;
      expect(g.rentOf(4), [25, 50, 100, 200][i]);
    }
    g.pledged.add(4);
    expect(g.rentOf(4), 0);
  });

  test('building goes evenly, and only with the whole colour', () {
    var g = deal();
    final me = g.on;
    g.owners[1] = me;
    expect(g.play(me, RentDay.build(1)), null);
    g.owners[3] = me;
    g = g.play(me, RentDay.build(1))!;
    expect((g.houses[1], g.cash[me], g.on), (1, 950, me));
    expect(g.play(me, RentDay.build(1)), null);
    expect(g.play(me, RentDay.pledge(3)), null);
    expect(g.canTrade(3), false);
    g = g.play(me, RentDay.build(3))!.play(me, RentDay.build(1))!;
    expect(g.play(me, RentDay.sell(3)), null);
    g = g.play(me, RentDay.sell(1))!;
    expect((g.houses[1], g.cash[me]), (1, 875));
    expect(g.scores[me], 875 + 140 + 100);
  });

  test('pledging and having it back', () {
    var g = deal();
    final me = g.on;
    g.owners[27] = me;
    g = g.play(me, RentDay.pledge(27))!;
    expect((g.cash[me], g.scores[me]), (1175, 1350));
    expect(g.play(me, RentDay.pledge(27)), null);
    g = g.play(me, RentDay.redeem(27))!;
    expect((g.cash[me], g.pledged.isEmpty), (983, true));
  });

  test('an auction: all bid at the same time, and in any order', () {
    final g = rolled(about(sum(5), from: 1, players: 3)).play(0, RentDay.pass) ?? rolled(about(sum(5), from: 1, players: 3));
    var a = g.stage == Stage.auction ? g : g.play(g.on, RentDay.pass)!;
    expect((a.stage, a.together, [0, 1, 2].every(a.canAct)), (Stage.auction, true, true));
    final me = a.on, second = (me + 1) % 3, third = (me + 2) % 3;
    expect(a.play(me, a.bid(1001)), null);
    expect(a.play(me, 'bid-0-10'), null);
    RentDay order(List<(int, int)> bids) => bids.fold(a, (g, b) => g.play(b.$1, a.bid(b.$2))!);
    for (final end in [order([(me, 10), (second, 70), (third, 70)]), order([(third, 70), (second, 70), (me, 10)])]) {
      expect((end.owners[6], end.cash[second], end.on, end.together), (second, 930, second, false));
    }
    expect(order([(me, 0), (second, 0), (third, 0)]).owners[6], null);
    // One gives up in the middle of it.
    a = order([(second, 30), (me, 20)]).leave(third);
    expect((a.owners[6], a.stage), (second, Stage.roll));
    // Without auctions it stays free.
    final free = rolled(about(sum(5), from: 1, choices: {RentDay.auction: 0}));
    expect((free.play(free.on, RentDay.pass)!.stage, free.play(free.on, RentDay.pass)!.on), (Stage.roll, 1 - free.on));
  });

  test('trading: the other one has to agree', () {
    var g = deal(players: 3);
    final me = g.on, other = (me + 1) % 3, third = (me + 2) % 3;
    g.owners[1] = me;
    g.owners[3] = other;
    g.owners[4] = third;
    for (final bad in [RentDay.offerTo(other), RentDay.offerTo(me, gives: [1]), RentDay.offerTo(other, gives: [3]), RentDay.offerTo(other, wants: [4]), RentDay.offerTo(other, gives: [1, 1]), RentDay.offerTo(other, gives: [1], pays: 1001), RentDay.offerTo(9, gives: [1]), 'offer-$other-99-0-x-0', 'offer-$other--0-x-0']) {
      expect(g.play(me, bad), null, reason: bad);
    }
    final asked = g.play(me, RentDay.offerTo(other, gives: [1], pays: 50, wants: [3], asks: 0))!;
    expect((asked.turn, asked.canAct(me), asked.play(third, RentDay.yes)), (other, false, null));
    final done = asked.play(other, RentDay.yes)!;
    expect((done.owners[1], done.owners[3], done.cash[me], done.cash[other], done.turn), (other, me, 950, 1050, me));
    g = asked.play(other, RentDay.no)!;
    expect((g.owners[1], g.canOffer), (me, true));
    g = g.play(me, RentDay.offerTo(third, wants: [4], pays: 1))!.play(third, RentDay.no)!;
    expect(g.canOffer, false);
    expect(asked.leave(other).turn, me);
  });

  test('jail: a double gets one out, and the third time in any case', () {
    void jailed(RentDay g, int turn) {
      g.walked[g.on] = RentDay.jailAt;
      g.jailed[g.on] = turn;
    }

    var g = about(sum(5), set: (g) => jailed(g, 1));
    final me = g.on;
    var next = rolled(g);
    expect((next.at(me), next.jailed[me], next.on), (7, 2, 1 - me));
    expect(rolled(about(sum(7), set: (g) => jailed(g, 3))).stage, Stage.roll); // in the park
    g = about((a, b) => a == 2 && b == 2, set: (g) => jailed(g, 1));
    next = rolled(g);
    expect((next.at(g.on), next.jailed[g.on], next.stage), (11, 0, Stage.buy));
    // Not once more after this double.
    expect(next.play(g.on, RentDay.buy)!.on, 1 - g.on);
    final paid = g.play(g.on, RentDay.bail)!;
    expect((paid.jailed[g.on], paid.cash[g.on], paid.on), (0, 950, g.on));
    // The third double in a turn leads there.
    g = about((a, b) => a == b, set: (g) => g.doubles = 2);
    next = rolled(g);
    expect((next.at(g.on), next.jailed[g.on], next.on), (7, 1, 1 - g.on));
    // And the policeman.
    g = about(sum(5), from: 16);
    next = rolled(g);
    expect((next.at(g.on), next.jailed[g.on]), (7, 1));
  });

  test('taxes wait in the park when that was chosen, and Start pays double', () {
    var g = rolled(about(sum(5), from: 21, choices: {RentDay.pot: 1}));
    expect((g.waiting, g.cash[1 - g.on]), (100, 900));
    g = rolled(about(sum(5), from: 21));
    expect(g.waiting, 0);
    g = rolled(about(sum(5), from: 9, choices: {RentDay.pot: 1}, set: (g) => g.waiting = 130));
    expect((g.waiting, g.cash[1 - g.on]), (0, 1130));
    expect(rolled(about(sum(5), from: 23)).cash, unorderedEquals([1000, 1100]));
    expect(rolled(about(sum(5), from: 23, choices: {RentDay.landing: 1})).cash, unorderedEquals([1000, 1200]));
  });

  test('who can\'t pay sells first, or is broke', () {
    RentDay poor(void Function(RentDay g) more, {int players = 2}) => rolled(about(sum(5), from: 22, players: players, set: (g) {
          final other = (g.on + 1) % players;
          g.owners[27] = other;
          g.owners[22] = other;
          g.owners[23] = other;
          g.houses[27] = 1;
          g.cash[g.on] = 100;
          more(g);
        }));
    // 180 to pay.
    var g = poor((g) => g.owners[20] = g.on);
    final me = g.on;
    expect((g.stage, g.owes!.amount, g.turn), (Stage.debt, 180, me));
    expect(g.play(me, RentDay.roll), null);
    g = g.play(me, RentDay.pledge(20))!;
    expect((g.cash[me], g.cash[1 - me], g.on, g.owes), (40, 1180, 1 - me, null));
    // Between two that is the end.
    g = poor((g) => g.owners[1] = g.on);
    expect((g.end!.winner, g.owners[1]), (g.owners[27], g.owners[27]));
    expect(g.cash, unorderedEquals([0, 1100]));
    // The others go on.
    g = poor((g) => g.owners[1] = g.on, players: 3);
    expect((g.end, g.out.length, g.on), (null, 1, g.owners[27]));
    expect(did(g).last, Did.broke);
  });

  test('it ends after the last round', () {
    var g = deal(choices: {RentDay.rounds: 1, RentDay.auction: 0});
    for (var i = 0; g.end == null; i++) {
      expect(i, lessThan(30));
      g = g.play(g.on, g.stage == Stage.buy ? RentDay.pass : RentDay.roll)!;
    }
    expect(g.end!.winner, leader(g.scores, g.out));
    expect(g.canAct(g.on), false);
  });

  test('whatever is played, no money comes from nowhere and it ends', () {
    final ends = <bool>[];
    for (var seed = 1; seed <= 150; seed++) {
      final chance = Random(seed), players = 2 + seed % 5;
      var g = deal(players: players, seed: seed * 77, choices: {RentDay.rounds: seed.isEven ? 0 : 15, RentDay.pot: seed % 3 ~/ 2, RentDay.landing: seed % 2});
      var moves = 0, left = false;
      while (g.end == null && moves < 6000) {
        final able = [for (var i = 0; i < players; i++) if (g.canAct(i)) i];
        expect(able, isNotEmpty);
        expect(able, contains(g.turn));
        final seat = able[chance.nextInt(able.length)];
        final tries = [
          if (g.stage == Stage.auction) g.bid(min(g.cash[seat], chance.nextInt(300))),
          if (g.stage == Stage.buy && chance.nextInt(5) > 0) RentDay.buy,
          if (chance.nextInt(3) == 0) for (final s in g.ownedBy(seat)) ...[RentDay.build(s), RentDay.redeem(s)],
          if (chance.nextInt(12) == 0) RentDay.offerTo(chance.nextInt(players), gives: [..._all.where((s) => g.owners[s] == seat).take(1)], asks: chance.nextInt(100)),
          if (g.stage == Stage.offer) chance.nextBool() ? RentDay.yes : RentDay.no,
          if (g.stage == Stage.debt) for (final s in g.ownedBy(seat)) ...[RentDay.sell(s), RentDay.pledge(s)],
          if (g.jailed[seat] > 0 && chance.nextBool()) RentDay.bail,
          RentDay.roll,
          RentDay.pass,
        ];
        final next = tries.map((m) => g.play(seat, m)).nonNulls.firstOrNull;
        expect(next, isNotNull, reason: '${g.stage}');
        g = next!;
        moves++;
        if (moves >= 40 && !left && players - g.out.length > 2) {
          left = true;
          g = g.leave([for (var i = 0; i < players; i++) if (!g.out.contains(i)) i][chance.nextInt(players - g.out.length)]);
        }
        expect(g.cash.every((c) => c >= 0), true);
        // In an auction the others go on.
        expect(g.out.contains(g.on) && g.end == null && g.stage != Stage.auction, false);
        for (final s in _all) {
          if (g.owners[s] case final o?) expect(g.out.contains(o), false);
          if (g.houses[s] > 0) expect(g.owners[s] != null && !g.pledged.contains(s) && g.hasGroup(g.owners[s]!, s), true);
          if (g.pledged.contains(s)) expect(g.owners[s], isNotNull);
        }
      }
      if (g.setup.choices[RentDay.rounds] == 15) expect(g.end, isNotNull);
      ends.add(g.end != null);
    }
    // Without a last round nearly all end by themselves too.
    expect(ends.where((e) => e).length, greaterThan(140));
  });
}
