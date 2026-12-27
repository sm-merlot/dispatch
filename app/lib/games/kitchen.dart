import 'dart:math';

import 'brawl.dart' show Fighter;
import 'fast.dart';
import 'table.dart' show Dice;

/// What there is to cook with, and the letter of its crate.
enum Food {
  tomato('🍅', 't'),
  onion('🧅', 'o'),
  mushroom('🍄', 'm'),
  lettuce('🥬', 'l'),
  meat('🥩', 'b'),
  bun('🍞', 'u', plain: true),
  wrap('🌮', 'r', plain: true),
  rice('🍚', 'i', whole: true),
  fish('🐟', 'f'),
  nori('🌿', 'n', plain: true),
  batter('🥣', 'k', whole: true),
  berry('🍓', 'e'),
  dough('🌾', 'd'),
  cheese('🧀', 'c');

  const Food(this.sign, this.crate, {this.plain = false, this.whole = false});
  final String sign, crate;

  /// Goes on a plate as it is, or into a pot or pan.
  final bool plain, whole;
  bool get chops => !plain && !whole;
  static final _crates = {for (final f in values) f.crate: f};
  static Food? of(String kind) => _crates[kind];
}

/// How a food gets ready: as it is, cut, in a pot, or in a pan. The oven is for
/// all that is on the dough.
enum Way { plain, cut, pot, pan, oven }

/// What can be on a plate, and what it is made of.
enum Part {
  tomatoSoup(Food.tomato, Way.pot),
  onionSoup(Food.onion, Way.pot),
  mushroomSoup(Food.mushroom, Way.pot),
  lettuce(Food.lettuce, Way.cut),
  tomato(Food.tomato, Way.cut),
  bun(Food.bun, Way.plain),
  wrap(Food.wrap, Way.plain),
  meat(Food.meat, Way.pan),
  onions(Food.onion, Way.pan),
  rice(Food.rice, Way.pot),
  fish(Food.fish, Way.cut),
  nori(Food.nori, Way.plain),
  pancake(Food.batter, Way.pan),
  berries(Food.berry, Way.cut),
  pizza(Food.dough, Way.oven);

  const Part(this.food, this.way);
  final Food food;
  final Way way;
  int get bit => 1 << index;
  bool get soup => index < 3;
  static Part? of(Food f, Way w) => values.where((p) => p.food == f && p.way == w).firstOrNull;
}

/// What the guests ask for. A kitchen offers all that its crates and stoves can
/// make: for a new one, a line here is enough.
enum Dish {
  tomatoSoup('🍲', [Part.tomatoSoup], 20),
  onionSoup('🍲', [Part.onionSoup], 20),
  mushroomSoup('🍲', [Part.mushroomSoup], 20),
  salad('🥗', [Part.lettuce, Part.tomato], 20),
  burger('🍔', [Part.bun, Part.meat, Part.lettuce], 30),
  burrito('🌯', [Part.wrap, Part.meat, Part.onions, Part.tomato], 38),
  sushi('🍣', [Part.nori, Part.rice, Part.fish], 30),
  pancakes('🥞', [Part.pancake, Part.berries], 24),
  pizza('🍕', [Part.pizza], 34);

  const Dish(this.sign, this.parts, this.price);
  final String sign;
  final List<Part> parts;
  final int price;
  bool get soup => parts.first.soup;
  int get mask => parts.fold(0, (n, p) => n | p.bit);

  /// All that has to be fetched for it.
  Set<Food> get foods => {for (final p in parts) p.food, if (this == pizza) ...Thing.toppings};
}

/// What a cook holds, or what lies somewhere: a number, to be copied quickly.
/// 0 is nothing, then the foods, then those chopped, dirty plates, pots and
/// pans, pizzas, and plates with what is on them.
abstract final class Thing {
  static const none = 0, _cut = 32, _dirty = 64, _pot = 96, base = 128, baked = 132, burnt = 133, plate = 1 << 16;
  static const toppings = [Food.tomato, Food.cheese];
  static int raw(Food f) => 1 + f.index;
  static int chopped(Food f) => f == Food.dough ? base : _cut + f.index;
  static bool isPlate(int t) => t >= plate;
  static Food? rawFood(int t) => t >= 1 && t < _cut ? Food.values[t - 1] : null;
  static Food? choppedFood(int t) => t >= _cut && t < _dirty ? Food.values[t - _cut] : null;

  /// So many in a pile.
  static int dirty(int n) => _dirty + n;
  static int dirtyOnes(int t) => t > _dirty && t < _pot ? t - _dirty : 0;

  /// The number of a pot or pan.
  static int pot(int id) => _pot + id;
  static int? potOf(int t) => t >= _pot && t < base ? t - _pot : null;

  /// Which toppings are on a dough, or null when it is none, or baked.
  static int? onDough(int t) => t >= base && t < baked ? t - base : null;
  static const ready = base + 3;

  /// Food only: what a bird can carry.
  static bool light(int t) => t > 0 && t < _dirty || t >= base && t < plate;

  static int served(Dish d) => plate | d.mask;
  static int partsOn(int t) => t - plate;
  static Dish? dish(int t) => isPlate(t) ? Dish.values.where((d) => d.mask == partsOn(t)).firstOrNull : null;

  /// What goes on a plate as it is now.
  static Part? part(int t) {
    if (t == baked) return Part.pizza;
    if (rawFood(t) case final f?) return Part.of(f, Way.plain);
    if (choppedFood(t) case final f?) return Part.of(f, Way.cut);
    return null;
  }

  /// A plate with something more on it, or none when that makes no dish.
  static int add(int plated, Part? part) {
    if (part == null || !isPlate(plated) || partsOn(plated) & part.bit != 0) return none;
    final all = partsOn(plated) | part.bit;
    return Dish.values.any((d) => d.mask & all == all) ? plate | all : none;
  }

  /// A dough with something more on it, or none.
  static int top(int dough, int t) {
    final on = onDough(dough), i = toppings.indexWhere((f) => chopped(f) == t);
    return on == null || i < 0 || on & 1 << i != 0 ? none : base + (on | 1 << i);
  }
}

class Cook {
  Cook(this.fighter, this.x, this.y);
  Cook._of(Cook o) : fighter = o.fighter, x = o.x, y = o.y, fx = o.fx, fy = o.fy, vx = o.vx, vy = o.vy, holds = o.holds, dash = o.dash, before = o.before, chops = o.chops, gone = o.gone, away = o.away;
  final Fighter fighter;

  /// In 1/256 steps, a tile is 64 steps.
  int x, y, vx = 0, vy = 0;

  /// Where it looks: -1, 0 or 1 each.
  int fx = 0, fy = 1;
  int holds = Thing.none, dash = 0, before = 0;

  /// Frames until it is back, after a bath in the lava or in the sea.
  int away = 0;
  bool chops = false, gone = false;
}

/// A pot, or a pan. What is in it cooks from the first bit on, wherever there is
/// fire below.
class Pot {
  Pot(this.home, {this.pan = false});
  Pot._of(Pot o) : home = o.home, pan = o.pan, food = o.food, count = o.count, time = o.time, quick = o.quick, calm = o.calm;

  /// The stove where it belongs.
  final int home;
  final bool pan;

  /// All in it is the same.
  Food? food;
  int count = 0, time = 0;

  /// Who filled it: it cooks twice as fast, and never burns.
  bool quick = false, calm = false;

  /// What it will be.
  Part? get part => food == null ? null : Part.of(food!, pan ? Way.pan : Way.pot);
  int get room => part?.soup ?? false ? Kitchen.inPot : 1;
  bool get full => count > 0 && count >= room;

  /// Each bit takes its time.
  int get needs => count * (part?.soup ?? false ? Kitchen.cooking ~/ Kitchen.inPot : Kitchen.frying);
  int get lasts => needs + (pan ? Kitchen.searing : Kitchen.burning);
  bool get done => count > 0 && time >= needs && !burnt;

  /// Can go on a plate.
  bool get ready => full && done;
  bool get burnt => !calm && count > 0 && time >= lasts;

  bool takes(int thing) {
    if (full || burnt) return false;
    final f = Thing.choppedFood(thing) ?? switch (Thing.rawFood(thing)) { final f? when f.whole => f, _ => null };
    return f != null && (food ?? f) == f && Part.of(f, pan ? Way.pan : Way.pot) != null;
  }

  void add(int thing, Fighter by) {
    food = Thing.choppedFood(thing) ?? Thing.rawFood(thing);
    // What stood there for long waits for the new bit.
    if (time > needs) time = needs;
    // Cheese makes it thick.
    count += by == Fighter.gruyere && count == 1 && room > 1 ? 2 : 1;
    quick = quick || by == Fighter.whirl || by == Fighter.yaga;
    calm = calm || by == Fighter.hoop || by == Fighter.medusa;
    // Some fire from above.
    if (full && by == Fighter.graoully && time < needs ~/ 2) time = needs ~/ 2;
  }

  void cook() {
    if (count == 0 || burnt || calm && time >= needs) return;
    time += quick && time < needs ? 2 : 1;
  }

  void empty() {
    food = null;
    count = time = 0;
    quick = calm = false;
  }
}

/// Food that was thrown: in the air, and then on the floor for a while.
class Toss {
  Toss(this.thing, this.by, this.x, this.y, this.vx, this.vy);
  Toss._of(Toss o) : thing = o.thing, by = o.by, x = o.x, y = o.y, vx = o.vx, vy = o.vy, time = o.time, lies = o.lies;
  final int thing, by;
  int x, y, vx, vy, time = 0;
  bool lies = false;
}

class Order {
  Order(this.dish, this.left);
  final Dish dish;
  int left;
}

/// A kitchen for one to eight cooks: chop, cook, serve, before the guests go.
class Kitchen implements Fast {
  Kitchen(this.level, List<Fighter> who, {required int seed}) : people = who.length, _dice = Dice(seed), _map = _levels[level] {
    final starts = <(int, int)>[];
    for (final (y, row) in _map.indexed) {
      for (var x = 0; x < row.length; x++) {
        if (row[x] == 's') starts.add((x, y));
        if ('PF'.contains(row[x])) {
          things[y * wide + x] = Thing.pot(pots.length);
          pots.add(Pot(y * wide + x, pan: row[x] == 'F'));
        }
        if (row[x] == 'O') ovens[y * wide + x] = 0;
      }
    }
    for (var i = 0; i < people; i++) {
      final (x, y) = starts[i % starts.length];
      cooks.add(Cook(who[i], (x * 2 + 1) * _half, (y * 2 + 1) * _half));
    }
    _starts.addAll(starts);
    clean = washes ? (level == diner ? 2 : 3) + people ~/ 2 : 0;
    _ask();
  }
  Kitchen._(this.level, this.people, this._map, this._dice);

  static const one = 256, tile = 64, _half = tile * one ~/ 2;
  static const wide = 13, high = 7, levels = 10;
  static const inPot = 3, cooking = 8 * Fast.perSecond, burning = 14 * Fast.perSecond, chopping = 80;
  static const frying = 5 * Fast.perSecond, searing = 13 * Fast.perSecond, baking = 9 * Fast.perSecond, washing = 90, back = 4 * Fast.perSecond;
  static const lasts = 180 * Fast.perSecond, _radius = 21 * one;

  /// # is a counter, C a board, P and F a stove with a pot or a pan, O an oven, D
  /// plates, H the hatch, R where they come back dirty, W the sink, B the bin, a
  /// letter of a [Food] its crate, s and . the floor. | is shut, and - open, half of
  /// the time: they take turns. < > ^ v are belts, ~ is ice, w is water and *
  /// spits lava now and then.
  static const _levels = [
    [
      '##t#o##l#m###',
      '#...........#',
      'C.s...s...s.H',
      'C....####...H',
      'P.s...s...s.D',
      '#...........#',
      '##P##P#B#C###',
    ],
    [
      '#t#o#C###C#C#',
      '#.....|.....#',
      'l.s..###..s.H',
      '#.....-.....H',
      'm.s..###..s.D',
      '#.....|.....#',
      '#D#C#C#B#P#P#',
    ],
    [
      '##t#l###F#F##',
      '#....|......#',
      'b.s..#...s..H',
      '#.s..#...s..R',
      'u....#......H',
      '#....-..s...#',
      '##C#C#W#D#B##',
    ],
    // The ship.
    [
      '#i#f##WC#C###',
      '#...........#',
      'n..s..#..s..H',
      '#.....#.....R',
      'o..s..#..s..H',
      '#...........#',
      '#C#C##P#P#BD#',
    ],
    // The ice rink.
    [
      '##k#e##C#C###',
      '#~~~~~~~~~~~#',
      'm~s~~~#~~~s~H',
      '#~~~~##~~~~~R',
      't~s~~~#~~~s~H',
      '#~~~~~~~~~~~#',
      '#W#P#P#F#D#B#',
    ],
    // The diner, around its sink.
    [
      '#l#t#b#u#k#e#',
      '#...........#',
      'C.s.......s.H',
      'C....#W#....R',
      '#.s.......s.H',
      '#...........#',
      '#F#F#D#C#F#B#',
    ],
    // The volcano.
    [
      '##t#c#C#C####',
      '#...*...*...#',
      'd.s...#...s.H',
      '#.*..###..*.R',
      'o.s...#...s.H',
      '#...*...*...#',
      '#W#O#O#P#D#B#',
    ],
    // The madhouse.
    [
      '#t#o#C##C#C##',
      '#~~~~.|.....#',
      'b~s~w.#.wvs.H',
      '#~~~*.-.*v..R',
      'r~s~w.#.wvs.H',
      '#~~~~.|.....#',
      '#W#P#F#F#D#B#',
    ],
    // The barbecue.
    [
      '##t#o##l#b###',
      '#...........#',
      'C.s.......s.H',
      'u....#F#....R',
      'C.s..#F#..s.H',
      'r...........#',
      '##C##F#B#W#D#',
    ],
    // The boulangerie.
    [
      '#d#t#c#k#e#C#',
      '#...........#',
      'C.s.>>>>>.s.H',
      '#...#O#O#...R',
      'C.s.<<<<<.s.H',
      '#...........#',
      '#W#F#F#D#B#C#',
    ],
  ];
  static const turns = 7 * Fast.perSecond, ship = 3, diner = 5, madhouse = 7, barbecue = 8, bakery = 9;

  /// How often the crates of the madhouse trade places, and a volcano spits:
  /// from the first to the last of so many frames.
  static const market = 20 * Fast.perSecond, spits = 5 * Fast.perSecond, hot = 80;

  /// A bird is after what lies around at the barbecue: how often it comes, and
  /// how long it circles before it takes it. Somebody near it scares it away.
  static const visits = 11 * Fast.perSecond, circles = 3 * Fast.perSecond;

  /// The tile it is after.
  int? prey;

  /// How far it has come down, up to [circles].
  int get swoop => time % visits;

  void _steal() {
    if (level != barbecue) return;
    if (swoop == 0) {
      final lying = [for (final at in things.keys) if (Thing.light(things[at]!) && !ovens.containsKey(at)) at]..sort();
      prey = lying.isEmpty ? null : lying[_dice.next(lying.length)];
    }
    final at = prey;
    if (at == null) return;
    final x = (at % wide * 2 + 1) * _half, y = (at ~/ wide * 2 + 1) * _half;
    if (cooks.any((c) => !c.gone && c.away == 0 && (c.x - x).abs() < tile * one * 3 ~/ 2 && (c.y - y).abs() < tile * one * 3 ~/ 2)) {
      if (swoop > circles ~/ 3) prey = null;
    } else if (swoop >= circles) {
      if (things.containsKey(at)) {
        _put(at, Thing.none);
        _bang(x ~/ one, y ~/ one, 3500, 0);
      }
      prey = null;
    }
  }

  /// Everybody comes for bread at the same time, twice.
  static const rush = 30 * Fast.perSecond;
  bool get rushes => level == bakery && (time ~/ rush == 2 || time ~/ rush == 4);

  final int level, people;
  final List<String> _map;
  final Dice _dice;
  final cooks = <Cook>[];
  final _starts = <(int, int)>[];

  /// What lies on a tile, and how far it is chopped.
  final things = <int, int>{}, cut = <int, int>{};
  final pots = <Pot>[];

  final tosses = <Toss>[];

  /// Frames in the air, and on the floor.
  static const flight = 30, lost = 20 * Fast.perSecond;

  /// How long the pizza in each oven is in there.
  final ovens = <int, int>{};

  /// Plates: on the shelf, dirty at the hatch, in the sink, and beside it. When
  /// those come back that guests eat from.
  int clean = 0, returned = 0, sink = 0, rinsed = 0;
  final _eating = <int>[];
  int get eating => _eating.length;

  /// How far the plate in the sink is.
  int rinse = 0;
  late final bool washes = _map.any((row) => row.contains('W'));
  late final _crates = [for (final row in _map) for (final k in row.split('')) if (Food.of(k) != null) k];

  /// All that can be made here.
  late final menu = _menuOf(_map);
  static List<Dish> _menuOf(List<String> map) {
    bool has(String k) => map.any((row) => row.contains(k));
    return [for (final d in Dish.values) if (d.foods.every((f) => has(f.crate)) && d.parts.every((p) => switch (p.way) { Way.pot => has('P'), Way.pan => has('F'), Way.oven => has('O'), _ => true })) d];
  }

  static List<Dish> menuAt(int level) => _menuOf(_levels[level]);

  final orders = <Order>[];
  int time = 0, points = 0, served = 0, missed = 0, _next = 0;

  @override
  final bangs = <Bang>[];
  @override
  bool get over => time >= lasts;

  @override
  Kitchen copy() {
    final k = Kitchen._(level, people, _map, Dice(_dice.state))
      .._starts.addAll(_starts)
      ..cooks.addAll([for (final c in cooks) Cook._of(c)])
      ..things.addAll(things)
      ..cut.addAll(cut)
      ..orders.addAll([for (final o in orders) Order(o.dish, o.left)])
      ..pots.addAll([for (final p in pots) Pot._of(p)])
      ..ovens.addAll(ovens)
      ..tosses.addAll([for (final t in tosses) Toss._of(t)])
      .._eating.addAll(_eating)
      ..clean = clean
      ..returned = returned
      ..sink = sink
      ..rinsed = rinsed
      ..rinse = rinse
      ..time = time
      ..points = points
      ..served = served
      ..missed = missed
      ..prey = prey
      .._next = _next;
    return k;
  }

  @override
  int get check {
    var n = time;
    void add(int v) => n = (n * 31 + v) & 0x3fffffff;
    for (final c in cooks) {
      [c.x, c.y, c.holds, c.dash, c.away].forEach(add);
    }
    for (final p in pots) {
      [p.count, p.time, p.food?.index ?? -1].forEach(add);
    }
    ovens.values.forEach(add);
    for (final t in tosses) {
      [t.thing, t.x, t.y, t.time].forEach(add);
    }
    for (var at = 0; at < wide * high; at++) {
      add(things[at] ?? 0);
      add(cut[at] ?? 0);
    }
    [points, orders.length, prey ?? -1, clean, returned, sink, rinsed, rinse, _eating.length, _dice.state].forEach(add);
    return n;
  }

  static const mostStars = 3;

  /// One to three when it went well, for as many as they are.
  int get stars => [for (final n in _forStars) if (points >= n) n].length;
  List<int> get _forStars => [for (final n in const [60, 130, 220]) n * (6 + people * 4) ~/ 10];

  /// To the next star. Null when there is none.
  int? get nextStar => _forStars.where((n) => n > points).firstOrNull;

  String kindAt(int x, int y) {
    if (x < 0 || y < 0 || x >= wide || y >= high) return '#';
    final kind = _map[y][x];
    if (level != madhouse) return kind;
    final crate = _crates.indexOf(kind);
    return crate >= 0 ? _crates[(crate + time ~/ market) % _crates.length] : kind;
  }

  /// Where one can walk.
  static bool isFloor(String kind) => '.s<>^v~w*'.contains(kind);

  /// Each volcano at another time. First it only smokes.
  bool erupts(int x, int y) => kindAt(x, y) == '*' && _lava(x, y) < hot;
  bool smokes(int x, int y) => kindAt(x, y) == '*' && _lava(x, y) >= spits - 70;
  int _lava(int x, int y) => (time + 150 + (x * 7 + y * 3) * 37) % spits;

  /// How much the ship leans, and which way: about its own length in 9 seconds.
  static const _roll = 9 * Fast.perSecond;
  int get lean {
    final t = time % _roll, half = _roll ~/ 2;
    // Up and down again, first to one side and then to the other.
    final n = t % half, h = n < half ~/ 2 ? n : half - n;
    return (t < half ? h : -h) * 4;
  }

  /// Whether a door is shut now.
  bool shut(String kind) => (time ~/ turns).isEven ? kind == '|' : kind == '-';
  bool _walls(int x, int y) => switch (kindAt(x, y)) { '|' || '-' => shut(kindAt(x, y)), final k => !isFloor(k) };

  @override
  bool away(int seat) => cooks[seat].gone;

  @override
  void step(List<int> presses) {
    bangs.clear();
    if (over) return;
    time++;
    for (final (i, c) in cooks.indexed) {
      // Nobody cooks for them, but they can come back.
      c.gone = presses[i] == Fast.gone;
      if (c.gone && !Thing.light(c.holds)) _lose(c);
      if (!c.gone) _act(i, c, presses[i]);
    }
    _shove();
    _fly();
    _steal();
    if (rushes && time % rush == 0) {
      _next = 0;
      _bang(wide * tile ~/ 2, 40, 5000, 0, out: true);
    }
    for (final MapEntry(key: at, value: thing) in things.entries) {
      if (Thing.potOf(thing) case final id? when _stove(at)) pots[id].cook();
    }
    for (final at in ovens.keys) {
      if (things.containsKey(at)) ovens[at] = ovens[at]! + 1;
    }
    if (_eating.isNotEmpty && _eating.first <= time) {
      _eating.removeAt(0);
      returned++;
    }
    for (final o in orders) {
      o.left--;
    }
    if (orders.isNotEmpty && orders.first.left <= 0) {
      orders.removeAt(0);
      missed++;
      // One of them knows how to talk to guests.
      if (!cooks.any((c) => c.fighter == Fighter.baton)) points = max(0, points - 10);
      _bang(wide * tile ~/ 2, 40, 4000, 0);
    }
    if (--_next <= 0 && orders.length < 5) _ask();
  }

  bool _stove(int at) => 'PF'.contains(_map[at ~/ wide][at % wide]);
  bool isBaked(int at) => ovens[at]! >= baking && !isBurnt(at);
  bool isBurnt(int at) => ovens[at]! >= baking + burning;

  void _ask() {
    orders
      ..add(Order(menu[_dice.next(menu.length)], (level > 1 ? 15 : 0) * Fast.perSecond + (cooks.any((c) => c.fighter == Fighter.kip) ? 95 : 75) * Fast.perSecond))
      ..sort((a, b) => a.left.compareTo(b.left));
    // More cooks, more guests.
    _next = (Fast.perSecond * (26 * 10 ~/ (6 + people * 4)) + _dice.next(180)) * (rushes ? 1 : 2) ~/ 2;
  }

  void _bang(int x, int y, int power, int seat, {bool out = false}) => bangs.add((x: x, y: y, power: power, out: out, seat: seat));

  void _act(int seat, Cook c, int press) {
    if (c.away > 0) {
      if (--c.away == 0) {
        final (x, y) = _starts[seat % _starts.length];
        c
          ..x = (x * 2 + 1) * _half
          ..y = (y * 2 + 1) * _half
          ..vx = 0
          ..vy = 0;
      }
      return;
    }
    final fresh = press & ~c.before;
    c.before = press;
    final wx = (press & 2 != 0 ? 1 : 0) - (press & 1 != 0 ? 1 : 0), wy = (press & 8 != 0 ? 1 : 0) - (press & 4 != 0 ? 1 : 0);
    if (wx != 0 || wy != 0) {
      c
        ..fx = wx
        ..fy = wy;
    }
    if (c.dash > 0) c.dash--;
    if (fresh & 16 != 0 && c.dash == 0) c.dash = c.fighter == Fighter.dot ? 36 : 46;
    final at = facing(c);
    // Chopping needs both hands, and feet on the ground.
    final hands = press & 64 != 0 && c.holds == 0 && at != null, kind = at == null ? '' : kindAt(at % wide, at ~/ wide);
    final washing = hands && kind == 'W' && sink > 0;
    c.chops = washing || hands && kind == 'C' && Thing.rawFood(things[at] ?? 0) != null;
    if (washing) {
      rinse += c.fighter == Fighter.bath ? 2 : 1;
      if (rinse % 24 < 2 && rinse.isEven) _bang((at % wide * 2 + 1) * tile ~/ 2, (at ~/ wide * 2 + 1) * tile ~/ 2, 310, seat);
      if (rinse >= Kitchen.washing) {
        rinse = 0;
        sink--;
        rinsed++;
      }
    } else if (c.chops) {
      final n = cut[at!] = (cut[at] ?? 0) + (c.fighter == Fighter.spike || (c.fighter == Fighter.zwerg || c.fighter == Fighter.poutine || c.fighter == Fighter.bagh) && time.isEven ? 2 : 1);
      if (n % 14 < 2 && n % 2 == 0) _bang((at % wide * 2 + 1) * tile ~/ 2, (at ~/ wide * 2 + 1) * tile ~/ 2, 300, seat);
      if (n >= chopping) {
        things[at] = Thing.chopped(Thing.rawFood(things[at]!)!);
        cut.remove(at);
      }
    }
    if (fresh & 64 != 0 && throws(c)) {
      final v = c.fx * c.fy != 0 ? _throw * 181 ~/ 256 : _throw;
      tosses.add(Toss(c.holds, seat, c.x, c.y, c.fx * v, c.fy * v));
      c.holds = Thing.none;
      _bang(c.x ~/ one, c.y ~/ one, 320, seat);
    }
    if (fresh & 32 != 0 && !_pick(seat, c, at) && at != null) _use(seat, c, at);

    final tx = c.x ~/ (tile * one), ty = c.y ~/ (tile * one), sticks = c.fighter == Fighter.blob, on = sticks ? '.' : kindAt(tx, ty);
    // A third less each when it goes to both sides.
    var v = c.chops ? 0 : switch (c.fighter) { Fighter.roo => 980, Fighter.fiets || Fighter.tuktuk when c.holds != Thing.none => 1040, _ => 830 };
    // Espresso, for all of them.
    if (v > 0 && cooks.any((c) => c.fighter == Fighter.moka)) v += 50;
    if (wx != 0 && wy != 0) v = v * 181 ~/ 256;
    if (c.dash > 34) {
      v = 2300;
      c
        ..vx = c.fx * (c.fy != 0 ? v * 181 ~/ 256 : v)
        ..vy = c.fy * (c.fx != 0 ? v * 181 ~/ 256 : v);
    } else {
      // On ice it takes long to get going, and to stop.
      final k = on == '~' ? 15 : 1;
      c
        ..vx = (c.vx * k + wx * v) ~/ (k + 1)
        ..vy = (c.vy * k + wy * v) ~/ (k + 1);
    }
    final strong = c.fighter == Fighter.brick || c.fighter == Fighter.dokkaebi;
    if (_walls(tx, ty) && !strong) return _out(c, tx);
    final (bx, by) = switch (on) { '>' => (430, 0), '<' => (-430, 0), '^' => (0, -430), 'v' => (0, 430), _ => (level == ship && !sticks ? lean : 0, 0) };
    _go(c, c.vx + bx, 0);
    _go(c, 0, c.vy + by);
    // Who can fly doesn't mind.
    if (c.fighter != Fighter.cigo && (kindAt(tx, ty) == 'w' && c.dash <= 34 && !sticks && c.fighter != Fighter.klomp && c.fighter != Fighter.nessie || erupts(tx, ty))) {
      _bang(c.x ~/ one, c.y ~/ one, 5000, seat, out: true);
      _lose(c);
      c
        ..chops = false
        ..dash = 0
        ..away = c.fighter == Fighter.digger || c.fighter == Fighter.daruma ? 25 : 100;
    }
  }

  /// A little more than four tiles.
  static const _throw = 9 * tile * one ~/ (2 * flight);

  /// Whether it holds something to throw: food, but nothing on or in anything.
  bool throws(Cook c) => c.holds > 0 && c.holds < Thing.dirty(0);

  void _fly() {
    tosses.removeWhere((t) {
      t.time++;
      if (t.lies) return t.time > lost;
      final x = t.x + t.vx, y = t.y + t.vy, tx = x ~/ (tile * one), ty = y ~/ (tile * one);
      for (final (i, c) in cooks.indexed) {
        // Not whoever threw it, unless they run after it.
        if (c.gone || c.away > 0 || c.holds != 0 || c.chops || i == t.by && t.time < flight ~/ 2) continue;
        if ((c.x - x).abs() > _reach || (c.y - y).abs() > _reach) continue;
        c.holds = t.thing;
        _bang(c.x ~/ one, c.y ~/ one, 200, i);
        return true;
      }
      final edge = tx <= 0 || ty <= 0 || tx >= wide - 1 || ty >= high - 1, at = ty * wide + tx;
      if (tx >= 0 && ty >= 0 && tx < wide && ty < high && !isFloor(kindAt(tx, ty)) && !'|-'.contains(kindAt(tx, ty))) {
        // Into a pot on the way, or onto what is where it comes down.
        final pot = Thing.potOf(things[at] ?? 0) != null;
        if ((pot || edge || t.time >= flight) && _land(t, at)) return true;
      }
      if (edge) {
        t.vx = t.vy = 0;
        return _drop(t);
      }
      t
        ..x = x
        ..y = y;
      return t.time >= flight && _drop(t);
    });
  }

  static const _reach = 34 * one;

  /// Whether it found a place on a counter.
  bool _land(Toss t, int at) {
    final there = things[at] ?? Thing.none, kind = kindAt(at % wide, at ~/ wide);
    if (there == 0 && (kind == '#' || kind == 'C' && _onBoard(t.thing))) {
      _put(at, t.thing);
    } else if (there != 0 && !ovens.containsKey(at)) {
      final both = _join(cooks[t.by], t.thing, there);
      if (both == null) return false;
      _put(at, both.$2);
    } else if (kind != 'B') {
      return false;
    }
    _bang((at % wide * 2 + 1) * tile ~/ 2, (at ~/ wide * 2 + 1) * tile ~/ 2, 330, t.by);
    return true;
  }

  /// On the floor, beside a counter when it would be on it. True when it is gone
  /// for good.
  bool _drop(Toss t) {
    var (tx, ty) = (t.x ~/ (tile * one), t.y ~/ (tile * one));
    if (!isFloor(kindAt(tx, ty)) || kindAt(tx, ty) == 'w') {
      final near = [
        for (var y = 1; y < high - 1; y++)
          for (var x = 1; x < wide - 1; x++)
            if (isFloor(kindAt(x, y)) && !'w*'.contains(kindAt(x, y))) (x, y),
      ];
      int far((int, int) at) => ((at.$1 * 2 + 1) * _half - t.x).abs() + ((at.$2 * 2 + 1) * _half - t.y).abs();
      if (kindAt(tx, ty) != 'w') {
        (tx, ty) = near.reduce((a, b) => far(b) < far(a) ? b : a);
        t
          ..x = (tx * 2 + 1) * _half
          ..y = (ty * 2 + 1) * _half;
      }
    }
    _bang(t.x ~/ one, t.y ~/ one, 330, t.by);
    if (kindAt(tx, ty) == 'w' || erupts(tx, ty)) return true;
    t
      ..lies = true
      ..time = 0
      ..vx = 0
      ..vy = 0;
    return false;
  }

  /// What lies on the floor and would be picked up, before what is at [at], the
  /// tile in front.
  Toss? within(Cook c, int? at) {
    if (c.holds != 0 || at != null && (things[at] != null || !'#HBC'.contains(kindAt(at % wide, at ~/ wide)))) return null;
    int far(Toss t) => (t.x - c.x).abs() + (t.y - c.y).abs();
    return tosses.where((t) => t.lies && far(t) < 70 * one).fold<Toss?>(null, (a, b) => a == null || far(b) < far(a) ? b : a);
  }

  /// Takes what lies on the floor, when there is nothing to take in front.
  bool _pick(int seat, Cook c, int? at) {
    final near = within(c, at);
    if (near == null) return false;
    tosses.remove(near);
    c.holds = near.thing;
    _bang(c.x ~/ one, c.y ~/ one, 200, seat);
    return true;
  }

  static bool _onBoard(int thing) => (Thing.rawFood(thing)?.chops ?? false) || Thing.choppedFood(thing) != null || Thing.onDough(thing) != null;

  /// What a cook had in its hands: food is gone, but all the rest comes back.
  void _lose(Cook c) {
    final thing = c.holds;
    c.holds = Thing.none;
    if (washes) returned += Thing.isPlate(thing) ? 1 : Thing.dirtyOnes(thing);
    if (Thing.potOf(thing) case final id?) {
      final pot = pots[id]..empty();
      var at = pot.home;
      while (things.containsKey(at) || at != pot.home && _map[at ~/ wide][at % wide] != '#') {
        at = (at + 1) % (wide * high);
      }
      things[at] = thing;
    }
  }

  /// A door shut on somebody: out of it, to the side where they came from.
  void _out(Cook c, int x) {
    final beside = c.x - (x * 2 + 1) * _half;
    c.x += beside == 0 ? 1500 : beside.sign * 1500;
  }

  /// The strong one walks through a shut door.
  bool _free(int x, int y, {bool strong = false}) {
    for (final (dx, dy) in const [(-1, -1), (1, -1), (-1, 1), (1, 1)]) {
      final tx = (x + dx * _radius) ~/ (tile * one), ty = (y + dy * _radius) ~/ (tile * one);
      if (_walls(tx, ty) && !(strong && '|-'.contains(kindAt(tx, ty)))) return false;
    }
    return true;
  }

  void _go(Cook c, int dx, int dy) {
    final x = c.x + dx, y = c.y + dy, strong = c.fighter == Fighter.brick || c.fighter == Fighter.dokkaebi;
    // Who stands in a door that shuts can still leave.
    if (_free(x, y, strong: strong) || !_free(c.x, c.y, strong: strong) && !_walls(x ~/ (tile * one), y ~/ (tile * one))) {
      c
        ..x = x
        ..y = y;
    } else if (dx != 0) {
      c.vx = 0;
      _slide(c, 0, 1);
    } else {
      c.vy = 0;
      _slide(c, 1, 0);
    }
  }

  /// Around a corner that is only just in the way.
  void _slide(Cook c, int sx, int sy) {
    if (c.vx != 0 && sx != 0 || c.vy != 0 && sy != 0) return;
    final way = sx != 0 ? c.fy : c.fx, far = (tile * one) ~/ 3;
    if (way == 0 || sx != 0 && c.fx != 0 || sy != 0 && c.fy != 0) return;
    for (final s in const [1, -1]) {
      final x = c.x + s * sx * far, y = c.y + s * sy * far;
      if (_free(x, y) && _free(x + (sx == 0 ? way * 900 : 0), y + (sy == 0 ? way * 900 : 0))) {
        c
          ..x += s * sx * 500
          ..y += s * sy * 500;
        return;
      }
    }
  }

  /// Two can't stand in the same place, and who dashes shoves.
  void _shove() {
    bool strong(Cook c) => c.fighter == Fighter.brick || c.fighter == Fighter.toro;
    for (var i = 0; i < cooks.length; i++) {
      for (var j = i + 1; j < cooks.length; j++) {
        final a = cooks[i], b = cooks[j];
        if (a.gone || b.gone || a.away > 0 || b.away > 0) continue;
        final dx = b.x - a.x, dy = b.y - a.y, near = 2 * _radius;
        if (dx.abs() >= near || dy.abs() >= near) continue;
        final by = a.dash > 34 || b.dash > 34 ? 1500 : 380;
        void push(Cook c, int s) {
          final x = c.x + (dx.abs() >= dy.abs() ? s * (dx < 0 ? -by : by) : 0), y = c.y + (dx.abs() < dy.abs() ? s * (dy < 0 ? -by : by) : 0);
          if (_free(x, y)) {
            c
              ..x = x
              ..y = y;
          }
        }

        // Nobody moves the strong one.
        if (!strong(a) || strong(b)) push(a, -1);
        if (!strong(b) || strong(a)) push(b, 1);
      }
    }
  }

  /// The tile in front of a cook that something can be done with.
  int? facing(Cook c) {
    int? at(int fx, int fy, [int far = 44]) {
      final x = (c.x + fx * far * one) ~/ (tile * one), y = (c.y + fy * far * one) ~/ (tile * one);
      if (x < 0 || y < 0 || x >= wide || y >= high || isFloor(kindAt(x, y)) || '|-'.contains(kindAt(x, y))) return null;
      return y * wide + x;
    }

    // The long one reaches further when there is nothing in front of it.
    if (c.fighter == Fighter.plank && c.fx * c.fy == 0 && at(c.fx, c.fy) == null) return at(c.fx, c.fy, 100);

    // Looking into a corner: what is beside it.
    return at(c.fx, c.fy) ?? (c.fx != 0 && c.fy != 0 ? at(c.fx, 0) ?? at(0, c.fy) : null);
  }

  void _use(int seat, Cook c, int at) {
    final kind = kindAt(at % wide, at ~/ wide), there = things[at] ?? Thing.none, was = (c.holds, there, points, clean + sink * 99, _filled);
    switch (kind) {
      case 'D':
        if (c.holds == 0 && (!washes || clean > 0)) {
          c.holds = Thing.plate;
          clean--;
        } else if (c.holds == Thing.plate) {
          c.holds = Thing.none;
          clean++;
        }
      case 'W':
        if (Thing.dirtyOnes(c.holds) case final n when n > 0) {
          sink += n;
          c.holds = Thing.none;
        } else if (c.holds == 0 && rinsed > 0) {
          rinsed--;
          c.holds = Thing.plate;
        }
      case 'R':
        if (c.holds == 0 && returned > 0) {
          c.holds = Thing.dirty(returned);
          returned = 0;
        } else if (Thing.dirtyOnes(c.holds) case final n when n > 0) {
          returned += n;
          c.holds = Thing.none;
        }
      case 'B':
        // Only the food goes.
        if (Thing.potOf(c.holds) case final id?) {
          pots[id].empty();
        } else if (Thing.isPlate(c.holds)) {
          c.holds = Thing.plate;
        } else if (Thing.light(c.holds)) {
          c.holds = Thing.none;
        }
      case 'O':
        if (there == 0 && c.holds == Thing.ready) {
          _put(at, c.holds);
          c.holds = Thing.none;
          ovens[at] = 0;
        } else if (there != 0 && ovens[at]! >= baking) {
          final out = isBurnt(at) ? Thing.burnt : Thing.baked, plated = Thing.add(c.holds, Thing.part(out));
          if (c.holds != 0 && plated == 0) break;
          c.holds = c.holds == 0 ? out : plated;
          _put(at, Thing.none);
        }
      case 'H':
        final dish = Thing.dish(c.holds), i = orders.indexWhere((o) => o.dish == dish);
        if (dish == null || i < 0) break;
        // The sooner the more.
        final left = min(orders[i].left, 75 * Fast.perSecond);
        points += dish.price + (c.fighter == Fighter.faience ? 10 : c.fighter == Fighter.bath ? min<int>(10, left * 20 ~/ (75 * Fast.perSecond)) : left * 10 ~/ (75 * Fast.perSecond)) + (c.fighter == Fighter.pie || c.fighter == Fighter.pinata || c.fighter == Fighter.kiwi || c.fighter == Fighter.durian ? 5 : 0) + (c.fighter == Fighter.nata && served % 3 == 2 ? 15 : 0) + (dish.soup && (c.fighter == Fighter.melusine || c.fighter == Fighter.pho) ? 7 : 0) + (c.fighter == Fighter.freya && left < 25 * Fast.perSecond ? 10 : 0) + (c.fighter == Fighter.twinkle || c.fighter == Fighter.shizi ? 6 : 0) + (rushes ? 8 : 0) + (dish.soup && cooks.any((c) => c.fighter == Fighter.shiraz) ? 4 : 0) + (!dish.soup && c.fighter == Fighter.pretzel ? 8 : 0);
        served++;
        orders.removeAt(i);
        // One on the house: the others wait a little longer.
        if (c.fighter == Fighter.tripel) {
          for (final o in orders) {
            o.left += 6 * Fast.perSecond;
          }
        }
        c.holds = Thing.none;
        if (washes) _eating.add(time + back);
        _bang((at % wide * 2 + 1) * tile ~/ 2, (at ~/ wide * 2 + 1) * tile ~/ 2, 5000, seat, out: true);
        if (orders.isEmpty) _ask();
      case '#' || 'C' || 'P' || 'F':
        if (c.holds == 0) {
          c.holds = there;
          _put(at, Thing.none);
        } else if (there == 0) {
          // On a board only what can be chopped, and a chopped one can be put
          // back. On a stove only pots and pans.
          final goes = switch (kind) { 'C' => _onBoard(c.holds), '#' => true, _ => Thing.potOf(c.holds) != null };
          if (!goes) break;
          _put(at, c.holds);
          c.holds = Thing.none;
        } else if (_join(c, c.holds, there) case final both?) {
          c.holds = both.$1;
          _put(at, both.$2);
        } else if (_join(c, there, c.holds) case final both?) {
          _put(at, both.$1);
          c.holds = both.$2;
        }
      default:
        final food = Food.of(kind);
        if (food == null) break;
        if (c.holds == 0) {
          c.holds = Thing.raw(food);
        } else if (c.holds == Thing.raw(food)) {
          c.holds = Thing.none;
        } else if (Thing.add(c.holds, Thing.part(Thing.raw(food))) case final more when more != 0) {
          c.holds = more;
        }
    }
    if (was != (c.holds, things[at] ?? Thing.none, points, clean + sink * 99, _filled)) _bang(c.x ~/ one, c.y ~/ one, 200, seat);
  }

  int get _filled => pots.fold(0, (n, p) => n + p.count);

  /// What becomes of both when [a] goes into or onto [b]. Null when that doesn't
  /// go.
  (int, int)? _join(Cook c, int a, int b) {
    if (Thing.add(b, Thing.part(a)) case final more when more != 0) return (Thing.none, more);
    if (Thing.top(b, a) case final more when more != 0) return (Thing.none, more);
    if (Thing.dirtyOnes(a) * Thing.dirtyOnes(b) > 0) return (Thing.none, Thing.dirty(Thing.dirtyOnes(a) + Thing.dirtyOnes(b)));
    if (Thing.potOf(b) case final id? when pots[id].takes(a)) {
      pots[id].add(a, c.fighter);
      return (Thing.none, b);
    }
    if (Thing.potOf(a) case final id? when pots[id].ready) {
      final more = Thing.add(b, pots[id].part);
      if (more == 0) return null;
      pots[id].empty();
      return (a, more);
    }
    return null;
  }

  void _put(int at, int thing) {
    thing == Thing.none ? things.remove(at) : things[at] = thing;
    // Begun again when it was taken away.
    cut.remove(at);
  }
}
