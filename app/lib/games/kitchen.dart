import 'dart:math';

import 'brawl.dart' show Fighter;
import 'fast.dart';
import 'table.dart' show Dice;

/// What there is to cook with.
enum Food {
  tomato('🍅'),
  onion('🧅'),
  mushroom('🍄'),
  lettuce('🥬');

  const Food(this.sign);
  final String sign;
  bool get soup => this != lettuce;
}

/// What the guests ask for.
enum Dish {
  tomatoSoup(Food.tomato),
  onionSoup(Food.onion),
  mushroomSoup(Food.mushroom),
  salad(null);

  const Dish(this.soup);
  final Food? soup;
}

/// What a cook holds, or what lies somewhere: a number, to be copied quickly.
/// 0 is nothing, then the foods, then those chopped, then plates.
abstract final class Thing {
  static const none = 0, plate = 16;
  static int raw(Food f) => 1 + f.index;
  static int chopped(Food f) => 5 + f.index;
  static bool isPlate(int t) => t >= plate;

  /// On a plate: nothing, a dish, or a half of the salad.
  static const lettuceOnly = plate + 5, tomatoOnly = plate + 6;
  static int served(Dish d) => plate + 1 + d.index;
  static Food? rawFood(int t) => t >= 1 && t <= 4 ? Food.values[t - 1] : null;
  static Food? choppedFood(int t) => t >= 5 && t <= 8 ? Food.values[t - 5] : null;
  static Dish? dish(int t) => t > plate && t <= plate + 4 ? Dish.values[t - plate - 1] : null;

  /// A plate with something more on it, or none when that doesn't go.
  static int add(int plated, Food f) => switch ((plated, f)) {
        (plate, Food.lettuce) => lettuceOnly,
        (plate, Food.tomato) => tomatoOnly,
        (lettuceOnly, Food.tomato) || (tomatoOnly, Food.lettuce) => served(Dish.salad),
        _ => none,
      };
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

class Pot {
  Pot();
  Pot._of(Pot o) : food = o.food, count = o.count, time = o.time, quick = o.quick, calm = o.calm;

  /// All in it is the same.
  Food? food;
  int count = 0, time = 0;

  /// Who filled it: it cooks twice as fast, and never burns.
  bool quick = false, calm = false;
  bool get full => count == Kitchen.inPot;
  bool get done => full && time >= Kitchen.cooking && !burnt;
  bool get burnt => !calm && time >= Kitchen.cooking + Kitchen.burning;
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
        if (row[x] == 'P') pots[y * wide + x] = Pot();
      }
    }
    for (var i = 0; i < people; i++) {
      final (x, y) = starts[i % starts.length];
      cooks.add(Cook(who[i], (x * 2 + 1) * _half, (y * 2 + 1) * _half));
    }
    _starts.addAll(starts);
    _ask();
  }
  Kitchen._(this.level, this.people, this._map, this._dice);

  static const one = 256, tile = 64, _half = tile * one ~/ 2;
  static const wide = 13, high = 7, levels = 10;
  static const inPot = 3, cooking = 8 * Fast.perSecond, burning = 14 * Fast.perSecond, chopping = 80;
  static const lasts = 180 * Fast.perSecond, _radius = 21 * one;

  /// # is a counter, C a board, P a pot, D plates, H the hatch, B the bin, a
  /// letter t o m l a crate, s and . the floor. | is shut, and - open, half of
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
      '#D#C##C#P#P#B',
    ],
    [
      '##t#l###P#P##',
      '#....|......#',
      'C.s..#...s..H',
      '#.s..#...s..#',
      'C....#......H',
      '#....-..s...#',
      '##o#m###D#B##',
    ],
    // The ship.
    [
      '#t#o###C#C###',
      '#...........#',
      'l..s..#..s..H',
      '#.....#.....H',
      'm..s..#..s..D',
      '#...........#',
      '#C#C##P#P#B##',
    ],
    // The ice rink.
    [
      '##t#o##C#C###',
      '#~~~~~~~~~~~#',
      'l~s~~~#~~~s~H',
      '#~~~~##~~~~~H',
      'm~s~~~#~~~s~D',
      '#~~~~~~~~~~~#',
      '##C#C##P#P#B#',
    ],
    // The conveyor belts.
    [
      '#t#o##C#C#C##',
      '#>>>>>>>>>>v#',
      'l^.s.###.s.vH',
      '#^...#D#...vH',
      'm^.s.###.s.v#',
      '#^<<<<<<<<<<#',
      '#C#C#P#P#B#D#',
    ],
    // The volcano.
    [
      '##t#o#C#C####',
      '#...*...*...#',
      'l.s...#...s.H',
      '#.*..###..*.H',
      'm.s...#...s.D',
      '#...*...*...#',
      '##C#P#P#C#B##',
    ],
    // The madhouse.
    [
      '#t#o#C##C#C##',
      '#~~~~.|>>>>v#',
      'l~s~w.#.w.svH',
      '#~~~*.-.*..vH',
      'm~s~w.#.w.svD',
      '#~~~~.|<<<<<#',
      '#C#P#P##P#B##',
    ],
    // The barbecue.
    [
      '##t#o##l#m###',
      '#...........#',
      'C.s...#...s.H',
      '#....#P#....H',
      'C.s..#P#..s.D',
      '#...........#',
      '##C##P#B##C##',
    ],
    // The boulangerie.
    [
      '#t#o#l#m#C#C#',
      '#...........#',
      'C.s.>>>>>.s.H',
      '#...##P##...H',
      'C.s.<<<<<.s.D',
      '#...........#',
      '##P#P##B##C##',
    ],
  ];
  static const turns = 7 * Fast.perSecond, ship = 3, madhouse = 7, barbecue = 8, bakery = 9;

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
      final lying = [for (final at in things.keys) if (!Thing.isPlate(things[at]!)) at]..sort();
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
  final pots = <int, Pot>{};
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
      ..time = time
      ..points = points
      ..served = served
      ..missed = missed
      ..prey = prey
      .._next = _next;
    pots.forEach((at, p) => k.pots[at] = Pot._of(p));
    return k;
  }

  @override
  int get check {
    var n = time;
    void add(int v) => n = (n * 31 + v) & 0x3fffffff;
    for (final c in cooks) {
      [c.x, c.y, c.holds, c.dash, c.away].forEach(add);
    }
    for (final p in pots.values) {
      [p.count, p.time].forEach(add);
    }
    for (var at = 0; at < wide * high; at++) {
      add(things[at] ?? 0);
      add(cut[at] ?? 0);
    }
    [points, orders.length, prey ?? -1, _dice.state].forEach(add);
    return n;
  }

  /// One to three when it went well, for as many as they are.
  int get stars => [for (final n in _forStars) if (points >= n) n].length;
  List<int> get _forStars => [for (final n in const [60, 130, 220]) n * (6 + people * 4) ~/ 10];

  /// To the next star. Null when there is none.
  int? get nextStar => _forStars.where((n) => n > points).firstOrNull;

  String kindAt(int x, int y) {
    if (x < 0 || y < 0 || x >= wide || y >= high) return '#';
    final kind = _map[y][x], crate = 'tolm'.indexOf(kind);
    return level == madhouse && crate >= 0 ? 'tolm'[(crate + time ~/ market) % 4] : kind;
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
      if (!c.gone) _act(i, c, presses[i]);
    }
    _shove();
    _steal();
    if (rushes && time % rush == 0) {
      _next = 0;
      _bang(wide * tile ~/ 2, 40, 5000, 0, out: true);
    }
    for (final p in pots.values) {
      if (p.full && !p.burnt && !(p.calm && p.time >= cooking)) p.time += p.quick && p.time < cooking ? 2 : 1;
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

  void _ask() {
    orders
      ..add(Order(Dish.values[_dice.next(Dish.values.length)], (cooks.any((c) => c.fighter == Fighter.kip) ? 95 : 75) * Fast.perSecond))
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
    c.chops = press & 64 != 0 && c.holds == 0 && at != null && kindAt(at % wide, at ~/ wide) == 'C' && Thing.rawFood(things[at] ?? 0) != null;
    if (c.chops) {
      final n = cut[at!] = (cut[at] ?? 0) + (c.fighter == Fighter.spike || (c.fighter == Fighter.zwerg || c.fighter == Fighter.poutine || c.fighter == Fighter.bagh) && time.isEven ? 2 : 1);
      if (n % 14 < 2 && n % 2 == 0) _bang((at % wide * 2 + 1) * tile ~/ 2, (at ~/ wide * 2 + 1) * tile ~/ 2, 300, seat);
      if (n >= chopping) {
        things[at] = Thing.chopped(Thing.rawFood(things[at]!)!);
        cut.remove(at);
      }
    }
    if (fresh & 32 != 0 && at != null) _use(seat, c, at);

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
      c
        ..holds = Thing.none
        ..chops = false
        ..dash = 0
        ..away = c.fighter == Fighter.digger || c.fighter == Fighter.daruma ? 25 : 100;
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
    final kind = kindAt(at % wide, at ~/ wide), there = things[at] ?? Thing.none, was = (c.holds, there, points, pots[at]?.count);
    final food = Thing.choppedFood(c.holds);
    switch (kind) {
      case 't' || 'o' || 'm' || 'l' when c.holds == 0:
        c.holds = Thing.raw(switch (kind) { 't' => Food.tomato, 'o' => Food.onion, 'm' => Food.mushroom, _ => Food.lettuce });
      case 'D' when c.holds == 0:
        c.holds = Thing.plate;
      case 'B':
        // The plate stays.
        c.holds = Thing.isPlate(c.holds) ? Thing.plate : Thing.none;
      case 'P':
        final pot = pots[at]!;
        if (food != null && food.soup && !pot.full && (pot.food ?? food) == food) {
          pot
            ..food = food
            ..quick = pot.quick || c.fighter == Fighter.whirl || c.fighter == Fighter.yaga
            ..calm = pot.calm || c.fighter == Fighter.hoop || c.fighter == Fighter.medusa
            // Cheese makes it thick.
            ..count += c.fighter == Fighter.gruyere && pot.count == 1 ? 2 : 1;
          // Some fire from above.
          if (pot.full && c.fighter == Fighter.graoully) pot.time = cooking ~/ 2;
          c.holds = Thing.none;
        } else if (c.holds == Thing.plate && pot.done) {
          c.holds = Thing.served(Dish.values.firstWhere((d) => d.soup == pot.food));
          pots[at] = Pot();
        } else if (c.holds == 0 && pot.burnt) {
          pots[at] = Pot();
        }
      case 'H':
        final dish = Thing.dish(c.holds), i = orders.indexWhere((o) => o.dish == dish);
        if (dish == null || i < 0) break;
        // The sooner the more.
        points += 20 + (c.fighter == Fighter.faience ? 10 : c.fighter == Fighter.bath ? min<int>(10, orders[i].left * 20 ~/ (75 * Fast.perSecond)) : orders[i].left * 10 ~/ (75 * Fast.perSecond)) + (c.fighter == Fighter.pie || c.fighter == Fighter.pinata || c.fighter == Fighter.kiwi || c.fighter == Fighter.durian ? 5 : 0) + (c.fighter == Fighter.nata && served % 3 == 2 ? 15 : 0) + (dish.soup != null && (c.fighter == Fighter.melusine || c.fighter == Fighter.pho) ? 7 : 0) + (c.fighter == Fighter.freya && orders[i].left < 25 * Fast.perSecond ? 10 : 0) + (c.fighter == Fighter.twinkle || c.fighter == Fighter.shizi ? 6 : 0) + (rushes ? 8 : 0) + (dish.soup != null && cooks.any((c) => c.fighter == Fighter.shiraz) ? 4 : 0) + (dish.soup == null && c.fighter == Fighter.pretzel ? 8 : 0);
        served++;
        orders.removeAt(i);
        // One on the house: the others wait a little longer.
        if (c.fighter == Fighter.tripel) {
          for (final o in orders) {
            o.left += 6 * Fast.perSecond;
          }
        }
        c.holds = Thing.none;
        _bang((at % wide * 2 + 1) * tile ~/ 2, (at ~/ wide * 2 + 1) * tile ~/ 2, 5000, seat, out: true);
        if (orders.isEmpty) _ask();
      case '#' || 'C':
        final below = Thing.choppedFood(there);
        if (c.holds == 0 || there == 0) {
          // On a board only what can be chopped, and a chopped one can be put
          // back.
          if (kind == 'C' && Thing.isPlate(c.holds)) break;
          _put(at, c.holds);
          c.holds = there;
        } else if (food != null && Thing.isPlate(there) && Thing.add(there, food) != 0) {
          _put(at, Thing.add(there, food));
          c.holds = Thing.none;
        } else if (below != null && Thing.isPlate(c.holds) && Thing.add(c.holds, below) != 0) {
          c.holds = Thing.add(c.holds, below);
          _put(at, Thing.none);
        }
    }
    if (was != (c.holds, things[at] ?? Thing.none, points, pots[at]?.count)) _bang(c.x ~/ one, c.y ~/ one, 200, seat);
  }

  void _put(int at, int thing) {
    thing == Thing.none ? things.remove(at) : things[at] = thing;
    // Begun again when it was taken away.
    cut.remove(at);
  }
}
