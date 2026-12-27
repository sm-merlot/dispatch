import 'package:client/games/last_card.dart';
import 'package:client/games/table.dart';
import 'package:flutter_test/flutter_test.dart';

/// What someone would do who thinks little: the first that fits.
String some(LastCard g, {bool call = true}) {
  final hand = g.hands[g.turn];
  final card = hand.where(g.fits).firstOrNull;
  if (card == null) return g.due > 0 ? LastCard.take : g.drawn != null ? LastCard.keep : LastCard.draw;
  return LastCard.put(card, color: LastCard.wild(card) ? 't' : null, call: call && hand.length == 2);
}

void main() {
  LastCard whole(int players, Map<String, int> choices, int seed, {void Function(LastCard was, String move, LastCard now)? each}) {
    var g = LastCard.deal(Setup(seats: players, seed: seed, choices: choices), players);
    for (var n = 0; g.end == null; n++) {
      expect(n, lessThan(20000));
      final was = g, move = some(g);
      final next = g.play(g.turn, move);
      expect(next, isNotNull, reason: '$move on ${g.pile.last} ${g.color}, due ${g.due}');
      g = next!;
      final all = [...g.hands.expand((h) => h), ...g.stock, ...g.pile];
      expect(all.length, 108);
      each?.call(was, move, g);
    }
    return g;
  }

  test('whole games come to an end, with any rules', () {
    for (var players = 2; players <= 6; players++) {
      for (final choices in [<String, int>{}, {'stacking': 0, 'until': 1}, {'target': 200, 'calling': 0}]) {
        for (var seed = 1; seed < 6; seed++) {
          final g = whole(players, choices, seed);
          expect(g.scores[g.end!.winner!], greaterThanOrEqualTo(choices['target'] ?? 0));
          expect(g.last!.points, g.last!.left.expand((h) => h).fold(0, (n, c) => n + LastCard.worth(c)));
          expect(g.last!.left[g.end!.winner!], isEmpty);
        }
      }
    }
  });

  test('each sign does what it should', () {
    final seen = <String>{};
    for (var seed = 1; seed < 40; seed++) {
      whole(4, const {}, seed, each: (was, move, now) {
        final card = now.did?.card;
        if (card == null || !identical(now.last, was.last) || now.end != null) return;
        final step = (now.turn - was.turn) % 4;
        final way = was.back ? 3 : 1;
        seen.add(card[1]);
        expect(step, switch (card[1]) { 'S' => 2, 'R' => (4 - way) % 4, _ => way }, reason: card);
        expect((now.back, now.due), (card[1] == 'R' ? !was.back : was.back, was.due + (card[1] == 'D' ? 2 : card[1] == 'F' ? 4 : 0)));
        // Drawing is passed on with the same sign only.
        if (was.due > 0) expect(card[1], was.pile.last[1]);
      });
      // Between two, turning around skips the other one.
      whole(2, const {}, seed, each: (was, _, now) {
        if (now.did?.card case final card? when now.end == null && 'SR'.contains(card[1])) expect(now.turn, was.turn);
      });
      // Without stacking the next one draws at once, and is skipped.
      whole(4, const {'stacking': 0}, seed, each: (was, _, now) {
        expect(now.due, 0);
        if (now.did?.card case final card? when now.end == null && identical(now.last, was.last) && 'DF'.contains(card[1])) {
          final poor = (was.turn + (was.back ? 3 : 1)) % 4;
          expect(now.hands[poor].length - was.hands[poor].length, card[1] == 'D' ? 2 : 4);
          expect((now.turn - was.turn) % 4, 2);
        }
      });
    }
    expect(seen, containsAll(['0', '5', 'S', 'R', 'D', 'W', 'F']));
  });

  test('drawing until something fits', () {
    for (var seed = 1; seed < 20; seed++) {
      whole(3, const {'until': 1}, seed, each: (was, move, now) {
        if (move != LastCard.draw) return;
        expect((now.turn, now.drawn != null), (was.turn, true));
        expect(was.fits(now.drawn!), isTrue);
      });
    }
  });

  test('who forgets to say it can be caught, until the next one moves', () {
    var caught = 0;
    for (var seed = 1; seed < 30; seed++) {
      var g = LastCard.deal(Setup(seats: 3, seed: seed), 3);
      // Caught each time, nobody would ever win.
      var mercy = 3;
      while (g.end == null) {
        final who = g.turn, had = g.hands[who].length;
        g = g.play(who, some(g, call: false))!;
        if (g.end != null) break;
        if (had == 2 && g.hands[who].length == 1) {
          expect(g.silent, who);
          final other = (who + 1) % 3;
          // Not oneself, and nobody else.
          expect((g.play(who, LastCard.catchOut(who)), g.play(who, LastCard.catchOut(other))), (null, null));
          final after = g.play(other, LastCard.catchOut(who))!;
          expect((after.hands[who].length, after.silent, after.turn), (3, null, g.turn));
          // Said in time, others don't see that they could catch them. Who had not
          // heard it yet did, and then that counts, in whatever order it came.
          final said = g.play(who, LastCard.say)!;
          expect((said.said, said.turn, g.play(other, LastCard.say), said.play(who, LastCard.say)), (true, g.turn, null, null));
          expect(said.play(other, LastCard.catchOut(who))!.hands[who], after.hands[who]);
          expect(after.play(who, LastCard.say), null);
          // Too late once somebody moved.
          expect(said.play(g.turn, some(g, call: false))!.said, false);
          final moved = g.play(g.turn, some(g, call: false))!;
          if (moved.end == null && moved.silent != who) expect(moved.play(other, LastCard.catchOut(who)), null);
          caught++;
          if (mercy-- > 0) g = after;
        } else {
          expect(g.silent, null);
        }
      }
    }
    expect(caught, greaterThan(10));
    // Said in time, or not asked for.
    for (final choices in [<String, int>{}, {'calling': 0}]) {
      whole(3, choices, 5, each: (_, _, now) => expect(now.silent, null));
    }
  });

  test('nonsense is refused, and one can leave', () {
    final g = LastCard.deal(const Setup(seats: 3, seed: 9), 3);
    for (final bad in ['', 'put-', 'put-c', 'put-wW', 'put-zz', 'catch-', 'catch-9', 'catch-0', 'take', 'keep', 'x', 'put-c5t']) {
      expect(g.play(g.turn, bad), null, reason: bad);
    }
    expect(g.play((g.turn + 1) % 3, LastCard.draw), null);
    final gone = g.turn, left = g.leave(gone);
    expect((left.out.single, left.turn != gone, left.hands[gone].length, left.stock.length), (gone, true, 0, g.stock.length + 7));
    var on = left;
    for (var n = 0; n < 500 && on.end == null; n++) {
      expect(on.turn, isNot(gone));
      on = on.play(on.turn, some(on))!;
    }
    expect(on.end, isNotNull);
  });
}
