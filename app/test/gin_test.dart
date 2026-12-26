import 'package:client/games/cards.dart';
import 'package:client/games/gin.dart';
import 'package:client/games/table.dart';
import 'package:flutter_test/flutter_test.dart';

List<int> cards(String names) => [for (final n in names.split(' ')) Cards.read(n)!];

/// The least that can be left over, found another way: card by card, each into
/// a group or left.
int least(List<int> hand) {
  bool fits(List<int> g) {
    if (g.length < 3) return false;
    if (g.every((c) => Cards.rank(c) == Cards.rank(g[0]))) return true;
    final s = [...g]..sort();
    return s.every((c) => Cards.suit(c) == Cards.suit(s[0])) && s.last - s.first == s.length - 1;
  }

  final n = hand.length;
  final memo = <int, int>{0: 0};
  int go(int left) => memo[left] ??= () {
        final low = left & -left, i = low.bitLength - 1;
        var best = GinRummy.worth(hand[i]) + go(left ^ low);
        for (var sub = left; sub > 0; sub = (sub - 1) & left) {
          if (sub & low == 0) continue;
          final group = [for (var k = 0; k < n; k++) if (sub & (1 << k) != 0) hand[k]];
          if (group.length <= 10 && fits(group)) {
            final other = go(left ^ sub);
            if (other < best) best = other;
          }
        }
        return best;
      }();
  return go((1 << n) - 1);
}

void main() {
  test('cards have names', () {
    expect([for (var c = 0; c < 52; c++) Cards.read(Cards.nameOf(c))], [for (var c = 0; c < 52; c++) c]);
    expect([for (final bad in ['', 'A', '1s', 'Ax', 'Ass']) Cards.read(bad)], everyElement(null));
  });

  test('hands are sorted as well as can be', () {
    final s = GinRummy.sorted(cards('5s 6s 7s 7h 7d Kc Ks 2h 3h 9c'));
    expect(GinRummy.sum(s.rest), 5 + 6 + 10 + 10 + 2 + 3 + 9);
    // No ace after the king.
    expect(GinRummy.sorted(cards('Qs Ks As')).melds, isEmpty);
    final dice = Dice(4711);
    for (var i = 0; i < 40; i++) {
      final all = [for (var c = 0; c < 52; c++) c];
      dice.shuffle(all);
      // Few ranks, so that much goes together.
      final hand = [for (final c in all) if (Cards.rank(c) < 5) c].take(10).toList();
      final found = GinRummy.sorted(hand);
      expect(GinRummy.sum(found.rest), least(hand), reason: hand.map(Cards.nameOf).join(' '));
      expect([...found.melds.expand((m) => m), ...found.rest]..sort(), [...hand]..sort());
    }
  });

  test('taking, drawing and putting down', () {
    var g = GinRummy.deal(const Setup(seats: 2, seed: 5), 2);
    final first = g.turn, up = g.pile.last;
    expect(g.play(first, GinRummy.draw), null);
    expect(g.play(1 - first, GinRummy.pass), null);
    // Both may refuse the first card; then one has to draw.
    g = g.play(first, GinRummy.pass)!.play(1 - first, GinRummy.pass)!;
    expect((g.turn, g.play(first, GinRummy.pass)), (first, null));
    final drawn = g.play(first, GinRummy.draw)!;
    expect((drawn.turn, drawn.hands[first].length, drawn.stock.length), (first, 11, 30));
    expect(drawn.play(first, GinRummy.draw), null);
    expect(drawn.play(first, GinRummy.drop(drawn.hands[1 - first][0])), null);
    // Also the drawn one can go.
    final next = drawn.play(first, GinRummy.drop(drawn.hands[first].last))!;
    expect((next.turn, next.pile.length, next.hands[first].length), (1 - first, 2, 10));
    // One taken from the pile can't go back at once.
    final taken = g.play(first, GinRummy.take)!;
    expect((taken.hands[first].last, taken.play(first, GinRummy.drop(up))), (up, null));
    for (final bad in ['', 'drop-', 'drop-Xx', 'knock-', 'x']) {
      expect(taken.play(first, bad), null, reason: bad);
    }
  });

  /// Plays by drawing only, and knocks as soon as it can.
  GinRummy whole(Setup setup, {void Function(GinRummy was, GinRummy now)? each}) {
    var g = GinRummy.deal(setup, 2);
    for (var n = 0; g.end == null; n++) {
      expect(n, lessThan(20000));
      final was = g, hand = g.hands[g.turn];
      if (g.drew == null) {
        g = g.play(g.turn, g.offered > 0 ? GinRummy.pass : GinRummy.draw)!;
      } else {
        int left(int c) => GinRummy.sum(GinRummy.sorted([for (final o in hand) if (o != c) o]).rest);
        final drop = hand.reduce((a, b) => left(a) <= left(b) ? a : b);
        g = g.play(g.turn, g.canKnock(drop) ? GinRummy.knock(drop) : GinRummy.drop(drop))!;
      }
      final all = [...g.hands[0], ...g.hands[1], ...g.stock, ...g.pile];
      expect(all.toSet().length, all.length);
      if (g.end == null) expect(all.length, 52);
      each?.call(was, g);
    }
    return g;
  }

  test('knocking counts what is left, and the other one adds to it', () {
    var hands = 0, undercuts = 0, gins = 0, adds = 0;
    for (var seed = 1; seed < 30; seed++) {
      whole(Setup(seats: 2, seed: seed), each: (was, now) {
        if (identical(was.last, now.last)) return;
        final e = now.last!;
        hands++;
        if (e.knocker == null) return expect(now.scores, was.scores);
        final left = [for (final r in e.rest) GinRummy.sum(r)];
        final (mine, theirs) = (left[e.knocker!], left[1 - e.knocker!]);
        expect(mine, lessThanOrEqualTo(10));
        expect((e.gin, e.undercut), (mine == 0, mine > 0 && theirs <= mine));
        expect(e.points, (theirs - mine).abs() + (e.gin || e.undercut ? 25 : 0));
        expect(now.scores[e.winner!] - was.scores[e.winner!], e.points);
        if (e.gin) expect(e.added, isEmpty);
        // Nothing got lost: ten cards each.
        expect(e.melds[1 - e.knocker!].expand((m) => m).length + e.rest[1 - e.knocker!].length + e.added.length, 10);
        if (e.undercut) undercuts++;
        if (e.gin) gins++;
        if (e.added.isNotEmpty) adds++;
      });
    }
    expect((hands > 60, undercuts > 0, gins > 0, adds > 0), (true, true, true, true));
  });

  test('the chosen rules', () {
    expect(whole(const Setup(seats: 2, seed: 3, choices: {'target': 0})).handMoves, greaterThan(2));
    final long = whole(const Setup(seats: 2, seed: 3, choices: {'target': 250}));
    expect(long.scores[long.end!.winner!], greaterThanOrEqualTo(250));
    for (var seed = 1; seed < 40; seed++) {
      final g = GinRummy.deal(Setup(seats: 2, seed: seed, choices: const {'oklahoma': 1}), 2);
      final up = g.pile.single;
      expect(g.limit, Cards.rank(up) == 0 ? 0 : GinRummy.worth(up));
    }
    // The same for everyone.
    final (a, b) = (whole(const Setup(seats: 2, seed: 8)), whole(const Setup(seats: 2, seed: 8)));
    expect((a.scores.join(' '), a.pile.join(' ')), (b.scores.join(' '), b.pile.join(' ')));
  });
}
