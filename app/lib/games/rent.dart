import 'dart:math';

import 'table.dart';

enum SquareKind { start, street, station, chance, tax, jail, park, police }

/// One square of the board. [rents] is with no house up to four, or by how many
/// stations one has.
class Square {
  const Square(this.kind, this.english, this.emoji, {this.group = -1, this.price = 0, this.house = 0, this.rents = const []});
  final SquareKind kind;
  final String english, emoji;

  /// The street belongs to others of the same colour.
  final int group;
  final int price, house;
  final List<int> rents;

  bool get forSale => price > 0;
  int get pledge => price ~/ 2;

  /// What it costs to have it back.
  int get redeem => price * 11 ~/ 20;
}

/// What is written on the cards.
enum Chance { inheritance, contest, sofa, dentist, speeding, birthday, treats, toStart, toStation, back, jail, repairs }

enum Stage { roll, buy, auction, offer, debt }

/// What happened, to be told. For a card the amount is which one.
enum Did { salary, bought, noBids, wonAuction, rent, tax, card, pot, toJail, stays, free, built, sold, pledged, redeemed, traded, refused, broke }

typedef News = ({Did did, int seat, int? square, int amount, int? other});

/// What each side gives: streets, and money.
typedef Offer = ({int from, int to, List<int> gives, int pays, List<int> wants, int asks});

/// Rent day: buy streets, build on them, and have the others pay. For up to six.
/// Once made it doesn't change: every move is done on a copy.
class RentDay extends Round {
  RentDay._(this.setup, this.cash, this.walked, this.jailed, this.owners, this.houses, this.pledged, this.deck, this.on, this._first, this._chance);

  factory RentDay.deal(Setup setup, int players) {
    final dice = Dice(setup.seed);
    final deck = [...Chance.values];
    dice.shuffle(deck);
    final first = dice.next(players);
    return RentDay._(setup, List.filled(players, setup.choices[money] ?? 1000), List.filled(players, 0), List.filled(players, 0),
        List.filled(squares.length, null), List.filled(squares.length, 0), {}, deck, first, first, dice.state);
  }

  /// The choices: how many rounds, 0 until only one is left; the money at the
  /// start; whether a street that isn't bought goes to who bids the most;
  /// whether fines and taxes wait in the park; and whether landing on Start
  /// itself brings double.
  static const rounds = 'rounds', money = 'money', auction = 'auction', pot = 'pot', landing = 'landing';

  static const roll = 'roll', bail = 'bail', buy = 'buy', pass = 'pass', yes = 'yes', no = 'no';
  static String build(int square) => 'build-$square';
  static String sell(int square) => 'sell-$square';
  static String pledge(int square) => 'pledge-$square';
  static String redeem(int square) => 'redeem-$square';
  String bid(int amount) => 'bid-$auctions-$amount';
  static String offerTo(int seat, {List<int> gives = const [], int pays = 0, List<int> wants = const [], int asks = 0}) =>
      'offer-$seat-${gives.isEmpty ? 'x' : gives.join('.')}-$pays-${wants.isEmpty ? 'x' : wants.join('.')}-$asks';

  static const salary = 100, bailCost = 50, taxCost = 100, jailAt = 7, mostHouses = 4, mostRefused = 2, _told = 4;

  static const _station = [25, 50, 100, 200];
  static const squares = [
    Square(SquareKind.start, 'Start line', '🏁'),
    Square(SquareKind.street, 'Puddle Lane', '💧', group: 0, price: 60, house: 50, rents: [4, 20, 60, 160, 300]),
    Square(SquareKind.chance, 'Chance', '🎲'),
    Square(SquareKind.street, 'Sock Lane', '🧦', group: 0, price: 80, house: 50, rents: [6, 30, 90, 220, 380]),
    Square(SquareKind.station, 'North Station', '🚂', price: 150, rents: _station),
    Square(SquareKind.street, 'Biscuit Street', '🍪', group: 1, price: 100, house: 50, rents: [8, 40, 110, 300, 500]),
    Square(SquareKind.street, 'Cocoa Street', '☕', group: 1, price: 120, house: 50, rents: [10, 50, 140, 360, 560]),
    Square(SquareKind.jail, 'Jail', '🚓'),
    Square(SquareKind.street, 'Noodle Road', '🍜', group: 2, price: 140, house: 100, rents: [12, 60, 170, 450, 700]),
    Square(SquareKind.street, 'Pickle Road', '🥒', group: 2, price: 140, house: 100, rents: [12, 60, 170, 450, 700]),
    Square(SquareKind.station, 'East Station', '🚂', price: 150, rents: _station),
    Square(SquareKind.street, 'Pancake Road', '🥞', group: 2, price: 160, house: 100, rents: [14, 70, 200, 500, 780]),
    Square(SquareKind.street, 'Cactus Avenue', '🌵', group: 3, price: 180, house: 100, rents: [16, 80, 220, 580, 850]),
    Square(SquareKind.street, 'Penguin Avenue', '🐧', group: 3, price: 180, house: 100, rents: [16, 80, 220, 580, 850]),
    Square(SquareKind.park, 'Park', '🌳'),
    Square(SquareKind.street, 'Flamingo Avenue', '🦩', group: 3, price: 200, house: 100, rents: [18, 90, 250, 640, 930]),
    Square(SquareKind.street, 'Moon Street', '🌙', group: 4, price: 220, house: 150, rents: [20, 100, 300, 720, 1000]),
    Square(SquareKind.chance, 'Chance', '🎲'),
    Square(SquareKind.street, 'Comet Street', '☄️', group: 4, price: 220, house: 150, rents: [20, 100, 300, 720, 1000]),
    Square(SquareKind.station, 'South Station', '🚂', price: 150, rents: _station),
    Square(SquareKind.street, 'Rocket Street', '🚀', group: 4, price: 240, house: 150, rents: [22, 110, 330, 780, 1080]),
    Square(SquareKind.police, 'Go to jail', '👮'),
    Square(SquareKind.street, 'Dragon Hill', '🐉', group: 5, price: 300, house: 200, rents: [28, 140, 420, 980, 1300]),
    Square(SquareKind.street, 'Unicorn Hill', '🦄', group: 5, price: 300, house: 200, rents: [28, 140, 420, 980, 1300]),
    Square(SquareKind.chance, 'Chance', '🎲'),
    Square(SquareKind.station, 'West Station', '🚂', price: 150, rents: _station),
    Square(SquareKind.tax, 'Tax office', '💸'),
    Square(SquareKind.street, 'Castle Hill', '🏰', group: 5, price: 350, house: 200, rents: [40, 180, 520, 1200, 1600]),
  ];

  final Setup setup;
  List<int> cash;

  /// How far each has gone in all, so that a token knows which way to go.
  List<int> walked;

  /// 0 for who is free, else the number of their turn in there.
  List<int> jailed;
  List<int?> owners;
  List<int> houses;
  Set<int> pledged;

  /// The next card is the first one.
  List<Chance> deck;

  /// Whose turn it is, also while somebody else has to answer.
  int on;
  final int _first;
  int _chance;

  Stage stage = Stage.roll;

  /// How often the same was thrown twice in this turn.
  int doubles = 0;
  bool _again = false;
  (int, int)? dice;

  /// What waits in the park.
  int waiting = 0;
  Offer? offer;
  int refused = 0;

  /// The number of the auction, and what each bids. 0: nothing.
  int auctions = 0;
  List<int?> bids = const [];

  /// To another seat, or null to the bank.
  ({int amount, int? to})? owes;

  /// The number of this round.
  int count = 1;

  /// What happened last, the newest at the end.
  List<News> news = const [];

  @override
  Set<int> out = {};
  @override
  ({int? winner})? end;

  RentDay _copy() => RentDay._(setup, [...cash], [...walked], [...jailed], [...owners], [...houses], {...pledged}, [...deck], on, _first, _chance)
    ..stage = stage
    ..doubles = doubles
    .._again = _again
    ..dice = dice
    ..waiting = waiting
    ..offer = offer
    ..refused = refused
    ..auctions = auctions
    ..bids = [...bids]
    ..owes = owes
    ..count = count
    ..out = {...out}
    ..end = end
    ..news = [...news];

  int at(int seat) => walked[seat] % squares.length;
  int get lastRound => setup.choices[rounds] ?? 15;

  @override
  bool get together => stage == Stage.auction;
  @override
  bool canAct(int seat) => end == null && (stage == Stage.auction ? !out.contains(seat) && bids[seat] == null : seat == turn);
  @override
  int get turn => switch (stage) {
        Stage.offer => offer!.to,
        Stage.auction => [for (var i = 0; i < cash.length; i++) if (!out.contains(i) && bids[i] == null) i].firstOrNull ?? on,
        _ => on,
      };

  List<int> ownedBy(int seat) => [for (var i = 0; i < squares.length; i++) if (owners[i] == seat) i];

  static List<int> groupOf(int square) => squares[square].group < 0 ? [square] : [for (var i = 0; i < squares.length; i++) if (squares[i].group == squares[square].group) i];

  bool hasGroup(int seat, int square) => squares[square].group >= 0 && groupOf(square).every((s) => owners[s] == seat);

  /// What each has in all: money, streets and houses.
  @override
  List<int> get scores => [
        for (var seat = 0; seat < cash.length; seat++)
          ownedBy(seat).fold(cash[seat], (n, s) => n + (pledged.contains(s) ? squares[s].pledge : squares[s].price) + houses[s] * squares[s].house),
      ];

  /// What one can come by without the others.
  int _within(int seat) => ownedBy(seat).fold(cash[seat], (n, s) => n + (pledged.contains(s) ? 0 : squares[s].pledge) + houses[s] * squares[s].house ~/ 2);

  /// What it costs to land there now.
  int rentOf(int square) {
    final owner = owners[square], s = squares[square];
    if (owner == null || pledged.contains(square)) return 0;
    if (s.kind == SquareKind.station) return s.rents[ownedBy(owner).where((o) => squares[o].kind == SquareKind.station).length - 1];
    return houses[square] == 0 && hasGroup(owner, square) ? s.rents[0] * 2 : s.rents[houses[square]];
  }

  bool _mine(int square) => square >= 0 && square < squares.length && owners[square] == on;
  bool get _canRaise => end == null && (stage == Stage.roll || stage == Stage.buy || stage == Stage.debt);

  /// Evenly in a group, and only when none of it is pledged.
  bool canBuild(int square) =>
      end == null && stage == Stage.roll && _mine(square) && hasGroup(on, square) && houses[square] < mostHouses && cash[on] >= squares[square].house &&
      groupOf(square).every((s) => houses[s] >= houses[square] && !pledged.contains(s));
  bool canSell(int square) => _canRaise && _mine(square) && houses[square] > 0 && groupOf(square).every((s) => houses[s] <= houses[square]);
  bool canPledge(int square) => _canRaise && _mine(square) && !pledged.contains(square) && groupOf(square).every((s) => houses[s] == 0);
  bool canRedeem(int square) => end == null && stage == Stage.roll && _mine(square) && pledged.contains(square) && cash[on] >= squares[square].redeem;

  /// What can change hands: nothing from a group with houses.
  bool canTrade(int square) => square >= 0 && square < squares.length && owners[square] != null && groupOf(square).every((s) => houses[s] == 0);
  bool get canOffer => end == null && stage == Stage.roll && refused < mostRefused;

  @override
  RentDay? play(int seat, String move) => canAct(seat) ? _copy()._play(seat, move) : null;

  @override
  RentDay leave(int seat) => _copy().._leave(seat);

  void _tell(Did did, int seat, {int? square, int amount = 0, int? other}) {
    news.add((did: did, seat: seat, square: square, amount: amount, other: other));
    if (news.length > _told) news.removeAt(0);
  }

  RentDay? _play(int seat, String move) {
    final parts = move.split('-');
    final numbers = [for (final p in parts.skip(1)) RegExp(r'^\d{1,6}$').hasMatch(p) ? int.parse(p) : -1];
    if (stage == Stage.auction) {
      if (parts.first != 'bid' || numbers.length != 2 || numbers[0] != auctions || numbers[1] < 0 || numbers[1] > cash[seat]) return null;
      bids[seat] = numbers[1];
      _hammer();
      return this;
    }
    if (stage == Stage.offer) {
      if (move != yes && move != no) return null;
      _answer(move == yes);
      return this;
    }
    if (parts.length == 2 && numbers[0] >= 0) return _manage(parts.first, numbers[0]);
    switch ((stage, move)) {
      case (Stage.roll, roll):
        _roll();
      case (Stage.roll, bail) when jailed[on] > 0 && cash[on] >= bailCost:
        _give(on, null, bailCost);
        jailed[on] = 0;
        _tell(Did.free, on, amount: bailCost);
      case (Stage.buy, buy) when cash[on] >= squares[at(on)].price:
        _sellTo(on, at(on), squares[at(on)].price);
        _tell(Did.bought, on, square: at(on), amount: squares[at(on)].price);
        _done();
      case (Stage.buy, pass):
        if (setup.on(auction, or: true)) {
          stage = Stage.auction;
          auctions++;
          bids = List.filled(cash.length, null);
        } else {
          _done();
        }
      default:
        return parts.first == 'offer' && parts.length == 6 ? _propose(parts, numbers) : null;
    }
    return this;
  }

  RentDay? _manage(String what, int square) {
    final s = square < squares.length ? squares[square] : null;
    if (s == null) return null;
    switch (what) {
      case 'build' when canBuild(square):
        cash[on] -= s.house;
        houses[square]++;
        _tell(Did.built, on, square: square, amount: s.house);
      case 'sell' when canSell(square):
        cash[on] += s.house ~/ 2;
        houses[square]--;
        _tell(Did.sold, on, square: square, amount: s.house ~/ 2);
      case 'pledge' when canPledge(square):
        cash[on] += s.pledge;
        pledged.add(square);
        _tell(Did.pledged, on, square: square, amount: s.pledge);
      case 'redeem' when canRedeem(square):
        cash[on] -= s.redeem;
        pledged.remove(square);
        _tell(Did.redeemed, on, square: square, amount: s.redeem);
      default:
        return null;
    }
    if (owes case final debt? when cash[on] >= debt.amount) {
      owes = null;
      _give(on, debt.to, debt.amount);
      _done();
    }
    return this;
  }

  RentDay? _propose(List<String> parts, List<int> numbers) {
    List<int>? read(String text) {
      if (text == 'x') return const [];
      final all = [for (final p in text.split('.')) int.tryParse(p) ?? -1];
      return all.toSet().length == all.length && all.every(canTrade) ? all : null;
    }

    final to = numbers[0], gives = read(parts[2]), pays = numbers[2], wants = read(parts[4]), asks = numbers[4];
    if (!canOffer || to < 0 || to >= cash.length || to == on || out.contains(to) || gives == null || wants == null) return null;
    if (gives.isEmpty && wants.isEmpty || pays < 0 || asks < 0 || pays > cash[on] || asks > cash[to]) return null;
    if (gives.any((s) => owners[s] != on) || wants.any((s) => owners[s] != to)) return null;
    offer = (from: on, to: to, gives: gives, pays: pays, wants: wants, asks: asks);
    stage = Stage.offer;
    return this;
  }

  void _answer(bool takes) {
    final o = offer!;
    offer = null;
    stage = Stage.roll;
    if (takes) {
      _give(o.from, o.to, o.pays);
      _give(o.to, o.from, o.asks);
      for (final s in o.gives) {
        owners[s] = o.to;
      }
      for (final s in o.wants) {
        owners[s] = o.from;
      }
      _tell(Did.traded, o.from, other: o.to);
    } else {
      refused++;
      _tell(Did.refused, o.to, other: o.from);
    }
  }

  void _roll() {
    final chance = Dice(_chance);
    final (a, b) = (chance.next(6) + 1, chance.next(6) + 1);
    _chance = chance.state;
    dice = (a, b);
    _again = a == b;
    if (jailed[on] > 0) {
      // Out with a double, or the third time in any case. Then not once more.
      if (!_again && jailed[on] < 3) {
        jailed[on]++;
        _tell(Did.stays, on);
        return _next();
      }
      jailed[on] = 0;
      _again = false;
      _tell(Did.free, on);
    } else if (_again && ++doubles == 3) {
      _arrest();
      return _done();
    }
    _walk(a + b);
  }

  void _walk(int steps) {
    final from = at(on);
    walked[on] += steps;
    if (from + steps >= squares.length) {
      final brings = at(on) == 0 && setup.on(landing) ? salary * 2 : salary;
      cash[on] += brings;
      _tell(Did.salary, on, amount: brings);
    }
    _land();
  }

  void _arrest() {
    walked[on] += jailAt - at(on);
    jailed[on] = 1;
    _again = false;
    _tell(Did.toJail, on);
  }

  void _land() {
    final here = at(on), square = squares[here];
    switch (square.kind) {
      case SquareKind.street || SquareKind.station:
        final owner = owners[here];
        if (owner == null) {
          stage = Stage.buy;
          return;
        }
        final rent = owner == on ? 0 : rentOf(here);
        if (rent == 0) return _done();
        _tell(Did.rent, on, square: here, amount: rent, other: owner);
        _pay(rent, owner);
      case SquareKind.tax:
        _tell(Did.tax, on, amount: taxCost);
        _pay(taxCost, null);
      case SquareKind.chance:
        _draw();
      case SquareKind.park:
        if (waiting > 0) {
          cash[on] += waiting;
          _tell(Did.pot, on, amount: waiting);
          waiting = 0;
        }
        _done();
      case SquareKind.police:
        _arrest();
        _done();
      case SquareKind.start || SquareKind.jail:
        _done();
    }
  }

  void _draw() {
    final drawn = deck.removeAt(0);
    deck.add(drawn);
    _tell(Did.card, on, amount: drawn.index);
    final others = [for (var i = 0; i < cash.length; i++) if (i != on && !out.contains(i)) i];
    switch (drawn) {
      case Chance.inheritance:
        cash[on] += 100;
        _done();
      case Chance.contest:
        cash[on] += 50;
        _done();
      case Chance.sofa:
        cash[on] += 20;
        _done();
      case Chance.dentist:
        _pay(80, null);
      case Chance.speeding:
        _pay(50, null);
      case Chance.birthday:
        // Who has less gives what there is.
        for (final o in others) {
          _give(o, on, min(20, cash[o]));
        }
        _done();
      case Chance.treats:
        if (cash[on] < 20 * others.length) return _pay(20 * others.length, null);
        for (final o in others) {
          _give(on, o, 20);
        }
        _done();
      case Chance.toStart:
        _walk(squares.length - at(on));
      case Chance.toStation:
        var steps = 1;
        while (squares[(at(on) + steps) % squares.length].kind != SquareKind.station) {
          steps++;
        }
        _walk(steps);
      case Chance.back:
        // From the first chance it is behind Start.
        walked[on] -= 3;
        _land();
      case Chance.jail:
        _arrest();
        _done();
      case Chance.repairs:
        _pay(ownedBy(on).fold(0, (n, s) => n + houses[s]) * 25, null);
    }
  }

  void _give(int from, int? to, int amount) {
    cash[from] -= amount;
    if (to != null) {
      cash[to] += amount;
    } else if (setup.on(pot)) {
      waiting += amount;
    }
  }

  void _pay(int amount, int? to) {
    if (cash[on] >= amount) {
      _give(on, to, amount);
      _done();
    } else if (_within(on) >= amount) {
      owes = (amount: amount, to: to);
      stage = Stage.debt;
    } else {
      _broke(to);
    }
  }

  /// All goes to who should have been paid. The houses go back at half price.
  void _broke(int? to) {
    final who = on;
    for (final s in ownedBy(who)) {
      cash[who] += houses[s] * squares[s].house ~/ 2;
      houses[s] = 0;
      owners[s] = to;
      if (to == null) pledged.remove(s);
    }
    if (to != null) cash[to] += cash[who];
    cash[who] = 0;
    _tell(Did.broke, who, other: to);
    _gone(who);
  }

  void _gone(int seat) {
    out.add(seat);
    final left = [for (var i = 0; i < cash.length; i++) if (!out.contains(i)) i];
    if (left.length == 1) {
      end = (winner: left.single);
    } else if (seat == on) {
      _next();
    }
  }

  void _leave(int seat) {
    for (final s in ownedBy(seat)) {
      owners[s] = null;
      houses[s] = 0;
      pledged.remove(s);
    }
    cash[seat] = 0;
    if (offer case final o? when o.to == seat) {
      offer = null;
      stage = Stage.roll;
    }
    if (owes case final debt? when debt.to == seat) owes = (amount: debt.amount, to: null);
    final bidding = stage == Stage.auction;
    if (bidding) {
      // The others go on bidding, also when it was this one's turn.
      out.add(seat);
      bids[seat] = null;
      _hammer();
    } else {
      _gone(seat);
    }
  }

  void _sellTo(int seat, int square, int price) {
    cash[seat] -= price;
    owners[square] = seat;
  }

  /// Once all have bid. For the same amount it goes to who is on first.
  void _hammer() {
    final all = [for (var i = 0; i < cash.length; i++) if (!out.contains((on + i) % cash.length)) (on + i) % cash.length];
    if (all.any((i) => bids[i] == null)) return;
    final best = all.reduce((a, b) => bids[b]! > bids[a]! ? b : a), price = bids[best]!, square = at(on);
    if (price > 0) {
      _sellTo(best, square, price);
      _tell(Did.wonAuction, best, square: square, amount: price);
    } else {
      _tell(Did.noBids, on, square: square);
    }
    _done();
  }

  void _done() => _again && !out.contains(on) ? stage = Stage.roll : _next();

  void _next() {
    stage = Stage.roll;
    owes = null;
    offer = null;
    doubles = 0;
    refused = 0;
    _again = false;
    int place(int seat) => (seat - _first) % cash.length;
    final before = place(on);
    do {
      on = (on + 1) % cash.length;
    } while (out.contains(on));
    if (place(on) > before) return;
    if (lastRound > 0 && count == lastRound) {
      end = (winner: leader(scores, out));
    } else {
      count++;
    }
  }
}
