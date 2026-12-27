import 'table.dart';

/// Get rid of all cards: the colour or the sign has to match. For up to six.
///
/// A card is written as its colour and its sign: "c7", "tS" to skip, "aR" to
/// turn around, "vD" to draw two. "wW" may be any colour, and "wF" makes the
/// next one draw four as well.
class LastCard extends Round {
  LastCard._(this.setup, this.hands, this.stock, this.pile, this.color, this.scores, this.turn, this.out, this.back, this.due, this.drawn, this.silent, this.handMoves, this.last, this.did, this._chance, this.end, {this.said = false});

  factory LastCard.deal(Setup setup, int players) {
    final dice = Dice(setup.seed);
    return _deal(setup, dice, dice.next(players), List.filled(players, 0), const {}, null);
  }

  /// The choices: whether who has to draw may pass that on with the same sign,
  /// whether one has to say that it is the last card, whether one draws until
  /// something fits, and the points to play for, 0 for a single hand.
  static const stacking = 'stacking', calling = 'calling', until = 'until', target = 'target';

  static const colors = ['c', 't', 'a', 'v'], size = 7, forgot = 2;
  static const say = 'last', draw = 'draw', keep = 'keep', take = 'take', _put = 'put-', _catch = 'catch-';

  /// [call]: says that only one is left.
  static String put(String card, {String? color, bool call = false}) => '$_put$card${color ?? ''}${call ? '!' : ''}';
  static String catchOut(int seat) => '$_catch$seat';

  static List<String> get _all => [
        for (final c in colors) ...[
          '${c}0',
          for (final sign in ['1', '2', '3', '4', '5', '6', '7', '8', '9', 'S', 'R', 'D']) ...['$c$sign', '$c$sign'],
        ],
        for (var i = 0; i < 4; i++) ...['wW', 'wF'],
      ];

  static bool wild(String card) => card[0] == 'w';
  static int worth(String card) => wild(card) ? 50 : int.tryParse(card[1]) ?? 20;

  final Setup setup;
  final List<List<String>> hands;

  /// Drawn from the end; what lies on top is the last one.
  final List<String> stock, pile;

  /// The one that counts now.
  final String color;
  @override
  final List<int> scores;
  @override
  final int turn;
  @override
  final Set<int> out;

  /// The other way around.
  final bool back;

  /// Cards that who is on has to draw, or pass on.
  final int due;

  /// The one just drawn: it may be put down at once, or kept.
  final String? drawn;

  /// Who has one card and didn't say so, until the next one moves.
  final int? silent;

  /// Whether they have said it since. Who had not heard that yet could still
  /// catch them, and then it counts: so it is the same for all, whatever comes
  /// first.
  final bool said;
  final int handMoves;

  /// How the hand before ended, with what the others still had.
  final ({int winner, int points, List<List<String>> left})? last;

  /// What was done last: by whom, which card if any, and how many were drawn.
  final ({int seat, String? card, int drew, int? caught, bool called})? did;
  final int _chance;
  @override
  final ({int? winner})? end;

  static LastCard _deal(Setup setup, Dice dice, int first, List<int> scores, Set<int> out, ({int winner, int points, List<List<String>> left})? last) {
    final cards = _all;
    dice.shuffle(cards);
    final hands = [
      for (var i = 0; i < scores.length; i++) [if (!out.contains(i)) for (var n = 0; n < size; n++) cards.removeLast()],
    ];
    // One that does nothing is on top at first.
    final up = cards.removeAt(cards.lastIndexWhere((c) => int.tryParse(c[1]) != null));
    return LastCard._(setup, hands, cards, [up], up[0], scores, first, out, false, 0, null, null, 0, last, null, dice.state, null);
  }

  int _after(int seat, [int steps = 1, bool? back, Set<int>? out]) {
    final gone = out ?? this.out;
    var at = seat;
    for (var n = 0; n < steps;) {
      at = (at + ((back ?? this.back) ? -1 : 1)) % scores.length;
      if (!gone.contains(at)) n++;
    }
    return at;
  }

  /// Not while they are on again themselves, after skipping the only other one:
  /// between two, what both do at the same time arrives in a different order.
  int? get catchable => silent == turn ? null : silent;

  @override
  bool aside(String move) => move == say;

  bool get asksToCall => setup.on(calling, or: true);

  int get players => scores.length - out.length;

  /// Whether who is on can put this one down.
  bool fits(String card) {
    if (drawn != null && card != drawn) return false;
    if (due > 0) return card[1] == pile.last[1];
    return wild(card) || card[0] == color || !wild(pile.last) && card[1] == pile.last[1];
  }

  /// Takes [n] from the stock, which is filled up again from the pile.
  (List<String>, List<String>, List<String>, int) _some(int n) {
    final stock = [...this.stock], got = <String>[];
    var pile = this.pile, chance = _chance;
    while (got.length < n) {
      if (stock.isEmpty) {
        if (pile.length < 2) break;
        final dice = Dice(chance);
        stock.addAll(pile.take(pile.length - 1));
        dice.shuffle(stock);
        chance = dice.state;
        pile = [pile.last];
      }
      got.add(stock.removeLast());
    }
    return (got, stock, pile, chance);
  }

  @override
  LastCard? play(int seat, String move) {
    if (end != null || seat < 0 || out.contains(seat)) return null;
    if (move == say) {
      return seat != silent || said ? null : LastCard._(setup, hands, stock, pile, this.color, scores, turn, out, back, due, drawn, silent, handMoves, last, this.did, _chance, null, said: true);
    }
    if (move.startsWith(_catch)) {
      final who = int.tryParse(move.substring(_catch.length));
      if (who == null || who != catchable || who == seat) return null;
      final (got, stock, pile, chance) = _some(forgot);
      return _with(hands: [...hands]..[who] = [...hands[who], ...got], stock: stock, pile: pile, chance: chance, silent: () => null, did: (seat: seat, card: null, drew: got.length, caught: who, called: false), drawn: () => drawn);
    }
    if (seat != turn) return null;
    switch (move) {
      case take when due > 0:
        final (got, stock, pile, chance) = _some(due);
        return _with(hands: [...hands]..[seat] = [...hands[seat], ...got], stock: stock, pile: pile, chance: chance, due: 0, turn: _after(seat), did: (seat: seat, card: null, drew: got.length, caught: null, called: false));
      case keep when drawn != null:
        return _with(turn: _after(seat), did: (seat: seat, card: null, drew: 1, caught: null, called: false));
      case draw when drawn == null && due == 0:
        var (got, stock, pile, chance) = _some(1);
        var now = _with(stock: stock, pile: pile, chance: chance);
        final all = [...got];
        while (setup.on(until) && got.isNotEmpty && !now.fits(got.last)) {
          (got, stock, pile, chance) = now._some(1);
          all.addAll(got);
          now = now._with(stock: stock, pile: pile, chance: chance);
        }
        final able = all.isNotEmpty && fits(all.last);
        return _with(
          hands: [...hands]..[seat] = [...hands[seat], ...all],
          stock: now.stock, pile: now.pile, chance: now._chance,
          drawn: () => able ? all.last : null,
          turn: able ? seat : _after(seat),
          did: (seat: seat, card: null, drew: all.length, caught: null, called: false),
        );
    }
    final m = RegExp(r'^put-([ctavw][0-9SRDWF])([ctav]?)(!?)$').firstMatch(move);
    if (m == null) return null;
    final card = m[1]!, called = m[3]!.isNotEmpty;
    if (wild(card) == m[2]!.isEmpty || !hands[seat].contains(card) || !fits(card)) return null;
    final hand = [...hands[seat]]..remove(card);
    final now = [...hands]..[seat] = hand;
    final color = wild(card) ? m[2]! : card[0];
    final did = (seat: seat, card: card, drew: 0, caught: null, called: called && hand.length == 1);
    if (hand.isEmpty) return _finish(seat, now, card, color, did);
    final turned = card[1] == 'R' ? !back : back;
    // Between two, turning around is the same as skipping.
    final skips = card[1] == 'S' || card[1] == 'R' && players == 2;
    final adds = switch (card[1]) { 'D' => 2, 'F' => 4, _ => 0 };
    final next = _with(
      hands: now, pile: [...pile, card], color: color, back: turned, turn: _after(seat, skips ? 2 : 1, turned),
      due: due + adds, silent: () => asksToCall && hand.length == 1 && !called ? seat : null, did: did,
    );
    // Nothing to be done about it: they draw at once, and are skipped.
    if (adds > 0 && !setup.on(stacking, or: true)) {
      final (got, stock, pile, chance) = next._some(adds);
      return next._with(hands: [...now]..[next.turn] = [...now[next.turn], ...got], stock: stock, pile: pile, chance: chance, due: 0, turn: next._after(next.turn), silent: () => next.silent, did: did);
    }
    return next;
  }

  LastCard _finish(int seat, List<List<String>> hands, String card, String color, ({int seat, String? card, int drew, int? caught, bool called}) did) {
    final points = hands.expand((h) => h).fold(0, (n, c) => n + worth(c));
    final sums = [...scores]..[seat] += points;
    final over = (winner: seat, points: points, left: hands);
    if (sums[seat] >= (setup.choices[target] ?? 0)) {
      return LastCard._(setup, hands, stock, [...pile, card], color, sums, turn, out, back, 0, null, null, handMoves + 1, over, did, _chance, (winner: seat));
    }
    return _deal(setup, Dice(_chance), _after(seat), sums, out, over);
  }

  @override
  LastCard leave(int seat) {
    final gone = {...out, seat};
    // Their cards go under the others.
    return LastCard._(setup, [...hands]..[seat] = const [], [...hands[seat], ...stock], pile, color, scores, turn == seat ? _after(seat, 1, back, gone) : turn, gone, back, due,
        turn == seat ? null : drawn, silent == seat ? null : silent, handMoves + 1, last, null, _chance, null, said: said && silent != seat);
  }

  LastCard _with({
    List<List<String>>? hands, List<String>? stock, List<String>? pile, String? color, int? turn, bool? back, int? due,
    String? Function()? drawn, int? Function()? silent, int? chance, ({int seat, String? card, int drew, int? caught, bool called})? did,
  }) =>
      LastCard._(setup, hands ?? this.hands, stock ?? this.stock, pile ?? this.pile, color ?? this.color, scores, turn ?? this.turn, out, back ?? this.back, due ?? this.due,
          drawn?.call(), silent?.call(), handMoves + 1, last, did ?? this.did, chance ?? _chance, null);
}
