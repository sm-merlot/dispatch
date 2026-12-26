import 'dart:math';

import 'cards.dart';
import 'table.dart';

/// A hand sorted out: what goes together, and what is left over.
typedef Sorted = ({List<List<int>> melds, List<int> rest});

/// How a hand ended. [melds] and [rest] by seat; [added] is what the other one
/// could put with the knocker's. No [winner]: the cards ran out.
typedef HandEnd = ({int? winner, int points, int? knocker, bool gin, bool undercut, List<List<List<int>>> melds, List<List<int>> rest, List<int> added});

/// Gin rummy, for two. Hands are played until someone has enough points.
class GinRummy extends Round {
  GinRummy._(this.setup, this.hands, this.stock, this.pile, this.scores, this.turn, this.drew, this.offered, this.limit, this.handMoves, this.last, this._chance, this.end);

  factory GinRummy.deal(Setup setup, int players) {
    final dice = Dice(setup.seed);
    return _deal(setup, dice, dice.next(2), const [0, 0], null);
  }

  /// The choices: points to play for, 0 for a single hand; whether the first
  /// card says with how much one may knock; what gin brings on top.
  static const target = 'target', oklahoma = 'oklahoma', bonus = 'bonus';
  static const size = 10, undercut = 25;
  static const take = 'take', draw = 'stock', pass = 'pass', _drop = 'drop-', _knock = 'knock-';
  static String drop(int card) => '$_drop${Cards.nameOf(card)}';
  static String knock(int card) => '$_knock${Cards.nameOf(card)}';

  final Setup setup;
  final List<List<int>> hands;

  /// Drawn from their ends.
  final List<int> stock, pile;
  @override
  final List<int> scores;
  @override
  final int turn;

  /// Whether who is on has a card more and has to put one down, and the one
  /// taken from the pile, which can't go right back.
  final ({int? taken})? drew;

  /// How many could still take the first card, before anyone draws.
  final int offered;

  /// Knocking takes no more than this in left over cards.
  final int limit;

  /// Since the cards were dealt.
  final int handMoves;
  final HandEnd? last;
  final int _chance;
  @override
  final ({int? winner})? end;

  /// Between two there is nobody to go on.
  @override
  Set<int> get out => const {};
  @override
  Round leave(int seat) => this;

  static GinRummy _deal(Setup setup, Dice dice, int first, List<int> scores, HandEnd? last) {
    final cards = [for (var i = 0; i < Cards.count; i++) i];
    dice.shuffle(cards);
    List<int> some(int n) => [for (var i = 0; i < n; i++) cards.removeLast()];
    final hands = [some(size), some(size)];
    final up = cards.removeLast();
    final limit = setup.on(oklahoma) ? worth(up) : 10;
    return GinRummy._(setup, hands, cards, [up], scores, first, null, 2, Cards.rank(up) == 0 && setup.on(oklahoma) ? 0 : limit, 0, last, dice.state, null);
  }

  static int worth(int card) => min(Cards.rank(card) + 1, 10);
  static int sum(Iterable<int> cards) => cards.fold(0, (n, c) => n + worth(c));

  /// All that goes together in [hand]: three or four of a kind, three or more
  /// in a row of one suit.
  static List<List<int>> _meldsIn(List<int> hand) {
    final has = hand.toSet(), found = <List<int>>[];
    for (var r = 0; r < 13; r++) {
      final same = [for (var s = 0; s < 4; s++) if (has.contains(s * 13 + r)) s * 13 + r];
      if (same.length >= 3) found.add(same);
      if (same.length == 4) found.addAll([for (final without in same) [for (final c in same) if (c != without) c]]);
    }
    for (var s = 0; s < 4; s++) {
      for (var from = 0; from < 11; from++) {
        final row = <int>[];
        for (var r = from; r < 13 && has.contains(s * 13 + r); r++) {
          row.add(s * 13 + r);
          if (row.length >= 3) found.add([...row]);
        }
      }
    }
    return found;
  }

  /// The way to sort [hand] that [cost] likes best; of those as good, always the
  /// same one.
  static Sorted _best(List<int> hand, int Function(List<int> rest) cost) {
    final all = _meldsIn(hand);
    Sorted? best;
    var least = 1 << 30;
    void go(int from, List<List<int>> melds, Set<int> used) {
      final rest = [for (final c in hand) if (!used.contains(c)) c]..sort();
      final n = cost(rest);
      if (n < least) {
        least = n;
        best = (melds: melds, rest: rest);
      }
      for (var i = from; i < all.length; i++) {
        if (!all[i].any(used.contains)) go(i + 1, [...melds, all[i]], {...used, ...all[i]});
      }
    }

    go(0, const [], const {});
    return best!;
  }

  static Sorted sorted(List<int> hand) => _best(hand, sum);

  /// Which of [rest] can go with [melds].
  static List<int> _fitting(List<int> rest, List<List<int>> melds) {
    final now = [for (final m in melds) [...m]], added = <int>[];
    for (var more = true; more;) {
      more = false;
      for (final c in rest) {
        if (added.contains(c)) continue;
        for (final m in now) {
          final kind = Cards.rank(m[0]) == Cards.rank(m[1]);
          final fits = kind
              ? Cards.rank(c) == Cards.rank(m[0])
              : Cards.suit(c) == Cards.suit(m[0]) && (Cards.rank(c) == m.map(Cards.rank).reduce(min) - 1 || Cards.rank(c) == m.map(Cards.rank).reduce(max) + 1);
          if (!fits) continue;
          m.add(c);
          added.add(c);
          more = true;
          break;
        }
      }
    }
    return added;
  }

  /// What can be done with [card] put down: whether who is on may knock.
  bool canKnock(int card) => drew != null && card != drew!.taken && sum(sorted([for (final c in hands[turn]) if (c != card) c]).rest) <= limit;

  @override
  GinRummy? play(int seat, String move) {
    if (end != null || seat != turn) return null;
    if (drew == null) {
      final first = offered > 0;
      if (move == pass && first) return _with(turn: 1 - seat, offered: offered - 1);
      if (move == take) {
        final card = pile.last;
        return _with(hands: [...hands]..[seat] = [...hands[seat], card], pile: pile.sublist(0, pile.length - 1), drew: (taken: card), offered: 0);
      }
      if (move != draw || first) return null;
      return _with(hands: [...hands]..[seat] = [...hands[seat], stock.last], stock: stock.sublist(0, stock.length - 1), drew: (taken: null), offered: 0);
    }
    final knocks = move.startsWith(_knock);
    final card = knocks || move.startsWith(_drop) ? Cards.read(move.substring(move.indexOf('-') + 1)) : null;
    if (card == null || !hands[seat].contains(card) || card == drew!.taken || knocks && !canKnock(card)) return null;
    final now = [...hands]..[seat] = [for (final c in hands[seat]) if (c != card) c];
    if (knocks) return _finish(seat, now);
    // With two cards left nobody won.
    if (stock.length <= 2) {
      final both = [for (final h in now) sorted(h)];
      return _deal(setup, Dice(_chance), 1 - seat, scores, (winner: null, points: 0, knocker: null, gin: false, undercut: false, melds: [for (final b in both) b.melds], rest: [for (final b in both) b.rest], added: const []));
    }
    return _with(hands: now, pile: [...pile, card], turn: 1 - seat, dropped: true);
  }

  GinRummy _finish(int seat, List<List<int>> hands) {
    final own = sorted(hands[seat]), gin = own.rest.isEmpty;
    final theirs = gin ? sorted(hands[1 - seat]) : _best(hands[1 - seat], (rest) => sum(rest) - sum(_fitting(rest, own.melds)));
    final added = gin ? const <int>[] : _fitting(theirs.rest, own.melds);
    final left = [for (final c in theirs.rest) if (!added.contains(c)) c];
    final more = sum(left) - sum(own.rest);
    final under = !gin && more <= 0;
    final winner = under ? 1 - seat : seat;
    final points = more.abs() + (gin ? setup.choices[bonus] ?? undercut : under ? undercut : 0);
    final HandEnd over = (
      winner: winner, points: points, knocker: seat, gin: gin, undercut: under, //
      melds: seat == 0 ? [own.melds, theirs.melds] : [theirs.melds, own.melds],
      rest: seat == 0 ? [own.rest, left] : [left, own.rest],
      added: added,
    );
    final sums = [...scores]..[winner] += points;
    if (sums[winner] >= (setup.choices[target] ?? 100)) {
      return GinRummy._(setup, hands, stock, pile, sums, 1 - seat, null, 0, limit, handMoves + 1, over, _chance, (winner: winner));
    }
    // Who lost begins.
    return _deal(setup, Dice(_chance), 1 - winner, sums, over);
  }

  GinRummy _with({List<List<int>>? hands, List<int>? stock, List<int>? pile, int? turn, ({int? taken})? drew, int? offered, bool dropped = false}) =>
      GinRummy._(setup, hands ?? this.hands, stock ?? this.stock, pile ?? this.pile, scores, turn ?? this.turn, dropped ? null : drew, offered ?? this.offered, limit, handMoves + 1, last, _chance, null);
}
