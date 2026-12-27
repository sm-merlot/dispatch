import 'dart:math';

import 'brawl.dart' show Fighter;
import 'fast.dart';
import 'table.dart' show Dice;

/// What comes out of a crate.
enum Gift {
  /// Left behind: who steps on it slips.
  banana('🍌'),

  /// Flies ahead and freezes the first one it meets.
  ice('🧊'),

  /// Twice as fast for a while.
  bolt('⚡'),

  /// Lands ahead, and all around fall over.
  bomb('💣'),

  /// The ball comes by itself.
  magnet('🧲'),

  /// Never in a crate: what the blob leaves behind.
  slime(''),

  /// Never in a crate either: what a wombat leaves behind.
  cube('🟫');

  const Gift(this.sign);
  final String sign;
}

/// What one is better at than the others, all the time.
enum Knack {
  /// Without the ball.
  fast({Fighter.fiets, Fighter.tuktuk, Fighter.bagh, Fighter.cigo, Fighter.roo}),
  hard({Fighter.klomp, Fighter.toro, Fighter.yaga, Fighter.faience, Fighter.brick}),

  /// Often keeps the ball when tackled.
  sticky({Fighter.blob, Fighter.poutine, Fighter.gruyere, Fighter.durian, Fighter.pretzel}),

  /// Tackles from further away.
  long({Fighter.kiwi, Fighter.spike, Fighter.plank, Fighter.baton, Fighter.graoully}),

  /// Shots and long passes with a curve.
  curve({Fighter.whirl, Fighter.hoop, Fighter.melusine, Fighter.shizi}),

  /// Lies on the ground only half as long.
  tough({Fighter.daruma, Fighter.nata, Fighter.digger, Fighter.pie, Fighter.dot}),

  /// The skill comes back sooner.
  clever({Fighter.moka, Fighter.twinkle, Fighter.medusa, Fighter.dokkaebi, Fighter.freya}),

  /// The star fills up faster.
  star({Fighter.tripel, Fighter.shiraz, Fighter.pho, Fighter.zwerg, Fighter.pinata}),

  /// Nothing slows it down, and it doesn't slip.
  steady({Fighter.nessie, Fighter.bath, Fighter.kip});

  const Knack(this.who);
  final Set<Fighter> who;
  static Knack of(Fighter f) => values.firstWhere((k) => k.who.contains(f));
}

/// The rest of a team, next to its captain: what lay about on the training
/// ground. Without a skill or a super goal, but each with something odd.
enum Mate {
  /// Fast, and lies there for long.
  sock('Sock', run: 2150, weight: 62, might: 92, radius: 24, foot: 46),

  /// Slow, and its tackles hurt.
  bucket('Bucket', run: 1250, weight: 140, might: 112, radius: 33, foot: 42),

  /// Can't be pushed, and stops hard shots.
  cone('Cone', run: 1350, weight: 125, might: 100, radius: 34, foot: 46),

  /// When it's tackled the ball flies anywhere.
  duck('Duck', run: 1650, weight: 95, might: 98, radius: 32, foot: 40),

  /// Who tackles it falls too.
  cactus('Cactus', run: 1500, weight: 100, might: 100, radius: 28, foot: 48),

  /// Passes high over everybody.
  spring('Spring', run: 1650, weight: 90, might: 102, radius: 27, foot: 48);

  const Mate(this.title, {required this.run, required this.weight, required this.might, required this.radius, required this.foot});
  final String title;
  final int run, weight, might, radius, foot;
}

class Player {
  Player(this.fighter, this.team, this.role, this.x, this.y, {this.mate, this.bot = false});
  Player._of(Player o)
      : fighter = o.fighter, mate = o.mate, bot = o.bot, team = o.team, role = o.role, led = o.led, x = o.x, y = o.y, vx = o.vx, vy = o.vy, fx = o.fx, fy = o.fy,
        down = o.down, ice = o.ice, lunge = o.lunge, rest = o.rest, quick = o.quick, magnet = o.magnet, charge = o.charge, power = o.power,
        gift = o.gift, trick = o.trick, cool = o.cool, ring = o.ring, slow = o.slow, gold = o.gold, push = o.push, breath = o.breath, before = o.before, wait = o.wait, wish = o.wish;

  /// Of a captain, who alone has a skill and a super goal. Otherwise it's a
  /// [mate], and the keeper is neither.
  final Fighter? fighter;
  final Mate? mate;

  /// Somebody the computer plays, whom no person can take over.
  final bool bot;
  int get run => fighter?.run ?? mate!.run;
  int get weight => fighter?.weight ?? mate?.weight ?? 130;
  int get might => fighter?.might ?? mate?.might ?? 100;
  final int team;

  /// 0 is the keeper, then who is at the back, in the middle, and in front.
  final int role;

  /// By a person, now. Otherwise the computer plays.
  bool led = false;
  int x, y, vx = 0, vy = 0, fx = 1, fy = 0;

  /// Frames: on the ground, frozen, in a tackle, until the next one, fast, and
  /// drawing the ball.
  int down = 0, ice = 0, lunge = 0, rest = 0, quick = 0, magnet = 0;

  /// How long the shot is held already.
  int charge = 0;

  /// How long the button of a pass is held already.
  int push = 0;

  /// Frames for which it can still sprint. Below zero it has to get its breath
  /// back first.
  int breath = Football.lungs;

  /// For the super goal, full at [Football.full].
  int power = 0;
  Gift? gift;

  /// Frames: its own skill goes on, until it can be used again, in a hoop's
  /// ring, and in slime.
  int trick = 0, cool = 0, ring = 0, slow = 0;
  int before = 0;

  /// Frames for which its skill is a super one.
  int gold = 0;
  late final Knack? knack = fighter == null ? null : Knack.of(fighter!);

  /// Of the computer: what it does until it thinks again.
  int wait = 0, wish = 0;
  bool get stands => down == 0 && ice == 0 && ring == 0;

  /// Can't be tackled, and nothing on the pitch bothers it.
  bool get safe => trick > 0 && (fighter == Fighter.dot || fighter == Fighter.twinkle || fighter == Fighter.roo || fighter == Fighter.shiraz || fighter == Fighter.cigo || fighter == Fighter.toro || fighter == Fighter.nata || fighter == Fighter.daruma);
}

class Ball {
  Ball();
  Ball._of(Ball o) : x = o.x, y = o.y, vx = o.vx, vy = o.vy, by = o.by, last = o.last, free = o.free, age = o.age, high = o.high, arc = o.arc, to = o.to, curl = o.curl;
  int x = 0, y = 0, vx = 0, vy = 0;

  /// Who has it, or -1, and who had it last, who can't have it back at once.
  int by = -1, last = -1, free = 0;

  int age = 0;

  /// Frames above their heads, still and in all.
  int high = 0, arc = 0;

  /// Who a pass is for, or -1.
  int to = -1;

  /// How much it turns to the side in each frame.
  int curl = 0;
}

/// One ball of a super goal, on its way at the keeper.
class Shot {
  Shot(this.from, this.at, this.right, this.high);
  Shot._of(Shot o) : from = o.from, at = o.at, right = o.right, high = o.high, went = o.went, inside = o.inside;

  /// When it is shot and when it is there, as [Duel.age].
  final int from, at;

  /// Where in the goal: -80 to 80, and 0 to 100 up.
  final int right, high;

  /// When it was saved or went in, and which of them.
  int went = 0;
  bool inside = false;
  bool get flies => went == 0;
}

/// A super goal: one winds up, lets go when the needle is right, and the other
/// side has to save all the balls that come of it.
class Duel {
  Duel(this.by, this.fighter, this.sweet);
  Duel._of(Duel o)
      : by = o.by, fighter = o.fighter, sweet = o.sweet, age = o.age, mark = o.mark, locked = o.locked, held = o.held, stuck = o.stuck, tapped = o.tapped, back = o.back,
        shots = [for (final s in o.shots) Shot._of(s)];

  /// Frames until it is shot by itself.
  static const patience = 240;

  /// Which player shoots.
  final int by;
  final Fighter fighter;

  /// The best place for the needle, from 0 to 200.
  final int sweet;
  int age = 0;

  /// Where the needle was stopped, and when.
  int? mark;
  int locked = 0;

  /// What the one who saves holds down, until when they can't, and when they
  /// last tried.
  int held = 255, stuck = 0, tapped = -99;

  /// Whether one came back already.
  bool back = false;
  List<Shot> shots = [];

  /// There and back again.
  int get needle => mark ?? 200 - (age * 4 % 400 - 200).abs();

  /// How far beside is still how many balls, from six down.
  List<int> get reach => [fighter == Fighter.dot ? 17 : 10, 26, 48, 80, 200];
  /// The proud one always has one more.
  int get balls => count + (fighter == Fighter.baton ? 1 : 0);
  int get count => 6 - reach.indexWhere((far) => (needle - sweet).abs() <= far);

  /// Frames before a ball is there in which it can be saved.
  int get window => const {Fighter.brick, Fighter.toro, Fighter.medusa, Fighter.bagh}.contains(fighter) ? 7 : 10;
}

/// Lying on the pitch or flying over it.
class Trap {
  Trap(this.gift, this.x, this.y, this.vx, this.vy, this.left, this.by, {this.size = 85});
  Trap._of(Trap o) : gift = o.gift, x = o.x, y = o.y, vx = o.vx, vy = o.vy, left = o.left, by = o.by, size = o.size;
  final Gift gift;
  int x, y, vx, vy, left;

  /// How far the slime reaches.
  final int by, size;
}

/// Four against four, with a wall around the pitch and without a referee. Who is
/// alone in a team plays all of it, one after the other; two or three are one
/// player each. The computer is the others, and always the keepers, but for
/// where they play the ball.
class Football implements Fast {
  /// [people] by their place: two in a team are at different ones, each a
  /// captain. The places that are left are for the [mates] of each team. The
  /// captain of a team without people is the [foe], or anybody. The [bots] are
  /// captains as well, right behind the people in [players]. [together], the
  /// computer helps out for who does nothing for long.
  Football(List<({Fighter fighter, int team})> people, {List<({Fighter fighter, int team})> bots = const [], List<List<Mate>> mates = const [[], []], Fighter? foe, int? pace, int? own, required this.skill, required int seed, bool together = false}) : _away = Standins(people.length, idle: together), own = own ?? skill, pace = pace ?? const [74, 83, 93, 100][skill], _dice = Dice(seed), seats = people.length {
    final mine = <Player>[];
    final taken = [<int>{}, <int>{}];
    for (final (i, p) in [...people, ...bots].indexed) {
      final team = taken[p.team].length < 3 ? p.team : 1 - p.team;
      final role = [3, 2, 1].firstWhere((r) => !taken[team].contains(r));
      taken[team].add(role);
      mine.add(Player(p.fighter, team, role, 0, 0, bot: i >= people.length));
    }
    players.addAll(mine);
    for (var team = 0; team < 2; team++) {
      players.add(Player(null, team, 0, 0, 0));
      // Nobody there: then the computer is the captain, too.
      if (taken[team].isEmpty) {
        taken[team].add(3);
        players.add(Player(foe ?? Fighter.values[(seed + team * 4 + 9) % Fighter.values.length], team, 3, 0, 0));
      }
      final left = [...mates[team]];
      for (final role in const [1, 2]) {
        if (taken[team].contains(role)) continue;
        players.add(Player(null, team, role, 0, 0, mate: left.isEmpty ? Mate.values[(seed + team * 3 + role) % Mate.values.length] : left.removeAt(0)));
      }
    }
    _kickOff(_dice.next(2));
  }
  Football._(this.skill, this.own, this.pace, this.seats, this._dice, this._away);
  final Standins _away;

  @override
  bool away(int seat) => _away.away(seat);

  /// Which player each person is now, or -1 while they are away.
  late final at = [for (var i = 0; i < seats; i++) i];

  /// Whom to look at for this person, also while they are away.
  int self(int seat) => at[seat] < 0 ? seat : at[seat];

  static const one = 256, wide = 920, deep = 480, mouth = 118, full = 28 * Fast.perSecond;

  /// Only the keeper may be in it.
  static const boxLong = 190, boxHalf = 215;

  /// How long a skill needs to come back, and a shot to be as hard as it gets.
  static const rest = 7 * Fast.perSecond, charged = 45, pushed = 24, lungs = 3 * Fast.perSecond;

  /// What is pressed besides the eight that all games have. Above them is where
  /// the stick points, more exactly than its four bits: 1 to 32, from the right
  /// over down.
  static const lob = 256, sprint = 512, angle = 1024;
  static const lasts = 180 * Fast.perSecond, extra = 60 * Fast.perSecond, _body = 24;

  /// Six people, so that the computer keeps the goals.
  static const most = 6;
  final int skill, seats;

  /// The same for the mates of a person.
  final int own;
  int _skill(int team) => _alone[team] ? skill : own;

  /// How fast a team without people is, in percent.
  final int pace;
  late final _alone = [for (final team in const [0, 1]) !players.take(seats).any((p) => p.team == team)];
  final Dice _dice;
  final players = <Player>[];
  Ball ball = Ball();

  /// While there is one, everything else stands still.
  Duel? duel;
  final traps = <Trap>[];
  final crates = <(int, int)>[];

  /// The golden crate, which is there once in each half.
  (int, int)? gold;
  static const golden = 10 * Fast.perSecond;
  final goals = [0, 0];

  /// Frames of cheering after a goal, and who gets the ball then.
  int time = 0, cheer = 0, _next = 0, scorer = -1;

  /// Whose ball it was last.
  int _whose = -1;

  @override
  final bangs = <Bang>[];
  @override
  bool get over => duel == null && cheer == 0 && time >= lasts && (goals[0] != goals[1] || time >= lasts + extra);
  int? get winner => goals[0] == goals[1] ? null : goals[0] > goals[1] ? 0 : 1;

  @override
  Football copy() {
    final f = Football._(skill, own, pace, seats, Dice(_dice.state), _away.copy())
      ..players.addAll([for (final p in players) Player._of(p)])
      ..ball = Ball._of(ball)
      ..traps.addAll([for (final t in traps) Trap._of(t)])
      ..crates.addAll(crates)
      ..gold = gold
      ..duel = duel == null ? null : Duel._of(duel!)
      ..time = time
      ..cheer = cheer
      .._next = _next
      .._whose = _whose
      ..scorer = scorer;
    f.goals.setAll(0, goals);
    f.at.setAll(0, at);
    return f;
  }

  @override
  int get check {
    var n = time;
    void add(int v) => n = (n * 31 + v) & 0x3fffffff;
    for (final p in players) {
      [p.x, p.y, p.vx, p.vy, p.down, p.ice, p.power, p.cool, p.gold, p.push, p.breath].forEach(add);
    }
    at.forEach(add);
    add(_away.check);
    if (duel case final d?) {
      [d.age, d.needle, d.stuck, d.held].forEach(add);
      for (final s in d.shots) {
        [s.at, s.right, s.went].forEach(add);
      }
    }
    [ball.x, ball.y, ball.by, ball.curl, gold?.$1 ?? 9999, gold?.$2 ?? 9999, goals[0], goals[1], traps.length, crates.length, _dice.state].forEach(add);
    return n;
  }

  static const _quarter = [256, 251, 237, 213, 181, 142, 98, 50, 0];
  static int _cos(int n) {
    final k = n % 32;
    return k <= 8 ? _quarter[k] : k <= 16 ? -_quarter[16 - k] : k <= 24 ? -_quarter[k - 16] : _quarter[32 - k];
  }

  /// Where the stick points, as long as [one]. Zero without it.
  static (int, int) stick(int press) {
    if (press ~/ angle case final a when a >= 1 && a <= 32) return (_cos(a - 1), _cos(a - 9 + 32));
    final x = (press & 2 != 0 ? 1 : 0) - (press & 1 != 0 ? 1 : 0), y = (press & 8 != 0 ? 1 : 0) - (press & 4 != 0 ? 1 : 0), d = x != 0 && y != 0 ? 181 : one;
    return (x * d, y * d);
  }

  /// Which way a team plays.
  static int way(int team) => team == 0 ? 1 : -1;

  static int _root(int n) {
    if (n <= 0) return 0;
    var x = n, y = (x + 1) ~/ 2;
    while (y < x) {
      x = y;
      y = (x + n ~/ x) ~/ 2;
    }
    return x;
  }

  /// In steps.
  static int _far(int ax, int ay, int bx, int by) {
    final dx = (ax - bx) ~/ one, dy = (ay - by) ~/ one;
    return _root(dx * dx + dy * dy);
  }

  void _kickOff(int team) {
    ball = Ball();
    traps.clear();
    for (final p in players) {
      final back = -way(p.team);
      p
        ..x = back * const [880, 560, 300, 110][p.role] * one
        ..y = const [0, -160, 200, 0][p.role] * one
        ..vx = 0
        ..vy = 0
        ..fx = -back
        ..fy = 0
        ..down = 0
        ..ice = 0
        ..ring = 0
        ..trick = 0
        ..lunge = 0
        ..charge = 0
        ..push = 0
        ..breath = lungs;
    }
    ball.by = players.indexWhere((p) => p.team == team && p.role == 3);
  }

  void _bang(int x, int y, int power, int seat, {bool out = false}) => bangs.add((x: x ~/ one, y: y ~/ one, power: power, out: out, seat: seat));

  @override
  void step(List<int> presses) {
    bangs.clear();
    if (over) return;
    if (cheer > 0) {
      if (--cheer == 0 && !over) _kickOff(1 - players[scorer].team);
      return;
    }
    if (duel case final d?) return _duel(d, presses);
    time++;
    if (--_next <= 0) {
      _next = 6 * Fast.perSecond + _dice.next(240);
      if (crates.length < 3) crates.add(((_dice.next(9) - 4) * 160, (_dice.next(5) - 2) * 170));
    }
    if (time == 40 * Fast.perSecond || time == 120 * Fast.perSecond) gold = ((_dice.next(3) - 1) * 240, (_dice.next(2) * 2 - 1) * 330);
    _lead(presses);
    for (final (i, p) in players.indexed) {
      final by = at.indexOf(i);
      _act(i, p, by >= 0 ? presses[by] : p.role == 0 ? _keep(i, p) : _think(i, p));
    }
    _apart();
    _traps();
    _roll();
  }

  int _speed(Player p) => _usual(p) * (_alone[p.team] ? pace : 100) ~/ 100;

  int _usual(Player p) => p.role == 0 ? 980 : (600 + p.run ~/ 5) * (p.knack == Knack.fast && players.indexOf(p) != ball.by ? 23 : 20) ~/ 20 * (p.quick > 0 ? 17 : p.trick > 0 && p.fighter == Fighter.roo ? 20 : p.trick > 0 && p.fighter == Fighter.twinkle ? 14 : p.trick > 0 && (p.fighter == Fighter.shiraz || p.fighter == Fighter.cigo) ? 15 : p.slow > 0 && p.knack != Knack.steady ? 4 : 10) ~/ 10;

  Player captain(int team) => players.firstWhere((p) => p.team == team && p.fighter != null);

  /// For the star of the captain, whoever did it.
  void _shine(Player p, int more) {
    final c = p.fighter != null ? p : captain(p.team);
    c.power = min(full, c.power + more);
  }

  /// Whether one person has this team to themselves.
  bool alone(int team) => [for (var s = 0; s < seats; s++) if (at[s] >= 0 && players[s].team == team) s].length == 1;

  /// Who is whom in this frame.
  void _lead(List<int> presses) {
    final has = ball.by < 0 ? -1 : players[ball.by].team, turned = has >= 0 && has != _whose;
    if (has >= 0) _whose = has;
    _away.see(presses);
    for (var s = 0; s < seats; s++) {
      if (away(s)) {
        at[s] = -1;
      } else if (at[s] < 0) {
        _become(s, s, presses[s]);
      }
    }
    for (var s = 0; s < seats; s++) {
      if (at[s] < 0) continue;
      final team = players[s].team, me = players[at[s]], one = alone(team);
      var to = one ? at[s] : s;
      if (has == team) {
        final holder = players[ball.by];
        // The keeper's ball is played by the one furthest back.
        final first = [for (var o = 0; o < seats; o++) if (at[o] >= 0 && players[o].team == team) o].reduce((a, b) => players[a].role < players[b].role ? a : b);
        if (holder.role == 0 ? s == first && ball.age < 480 : one && !holder.bot) to = ball.by;
      } else if (one) {
        int near({int but = -1}) {
          var best = -1;
          for (final (i, p) in players.indexed) {
            if (p.team != team || p.role == 0 || p.bot || i == but || !p.stands && best >= 0) continue;
            if (best < 0 || !players[best].stands || _far(p.x, p.y, ball.x, ball.y) < _far(players[best].x, players[best].y, ball.x, ball.y)) best = i;
          }
          return best;
        }

        final wants = presses[s] & 16 != 0 && me.before & 16 == 0, close = players[near()];
        // A pass has the time to arrive at who it was for.
        final lost = has < 0 && ball.age > 45 && me.lunge == 0 && _far(me.x, me.y, ball.x, ball.y) > 150 + _far(close.x, close.y, ball.x, ball.y);
        if (wants) {
          // With two bots there is nobody else.
          final other = near(but: at[s]);
          if (other >= 0) to = other;
        } else if (turned || lost || me.role == 0) {
          to = near();
        }
      }
      if (to != at[s]) _become(s, to, presses[s]);
    }
    for (final (i, p) in players.indexed) {
      p.led = at.contains(i);
    }
  }

  /// What is held down already was meant for the one before.
  void _become(int seat, int to, int press) {
    players[self(seat)]
      ..charge = 0
      ..push = 0
      ..before = 0
      ..wait = 0;
    players[to]
      ..charge = 0
      ..push = 0
      ..before = press;
    at[seat] = to;
  }

  void _act(int i, Player p, int press) {
    final fresh = press & ~p.before, let = p.before & ~press, has = ball.by == i;
    p.before = press;
    if (p.fighter != null && p.power < full) p.power += p.knack == Knack.star && time % 3 == 0 ? 2 : 1;
    if (p.gold > 0) p.gold--;
    if (p.rest > 0) p.rest--;
    if (p.quick > 0) p.quick--;
    if (p.magnet > 0) p.magnet--;
    if (p.cool > 0) p.cool--;
    if (p.slow > 0) p.slow--;
    if (!p.stands) {
      if (p.down > 0) p.down--;
      if (p.ice > 0) p.ice--;
      if (p.ring > 0) p.ring--;
      p
        ..charge = 0
        ..push = 0
        ..trick = 0
        ..vx = p.vx * 230 ~/ 256
        ..vy = p.vy * 230 ~/ 256;
      _run(p);
      return;
    }
    final wx = (press & 2 != 0 ? 1 : 0) - (press & 1 != 0 ? 1 : 0), wy = (press & 8 != 0 ? 1 : 0) - (press & 4 != 0 ? 1 : 0);
    if (p.trick > 0) p.trick--;
    if (p.trick > 0 && (p.fighter == Fighter.dot || p.fighter == Fighter.toro)) {
      final d = p.fx != 0 && p.fy != 0 ? 181 : 256;
      p
        ..vx = p.fx * 1750 * d ~/ 256
        ..vy = p.fy * 1750 * d ~/ 256;
      _tackle(i, p);
    } else if (p.lunge > 0) {
      p.lunge--;
      _tackle(i, p);
    } else {
      if (wx != 0 || wy != 0) {
        p
          ..fx = wx
          ..fy = wy;
      }
      final (sx, sy) = stick(press);
      final runs = press & sprint != 0 && p.led && p.breath > 0 && p.charge == 0 && (sx != 0 || sy != 0);
      p.breath = !runs ? min(lungs, p.breath + time % 2) : p.breath == 1 ? -45 : p.breath - 1;
      // With the ball a little slower, and slower still when aiming.
      final v = _speed(p) * (p.charge > 0 ? 6 : runs ? (has ? 12 : 14) : has ? 9 : 10) ~/ 10;
      if (_fetch(i, p) case (final x, final y)?) {
        p
          ..vx = (p.vx + x * v ~/ one) ~/ 2
          ..vy = (p.vy + y * v ~/ one) ~/ 2;
      } else {
        // Who is steered turns at once.
        final old = p.led ? 3 : 5;
        p
          ..vx = (p.vx * old + sx * v ~/ one * (8 - old)) ~/ 8
          ..vy = (p.vy * old + sy * v ~/ one * (8 - old)) ~/ 8;
      }
    }
    _run(p);
    if (has) {
      if (press & 32 != 0 && (p.charge > 0 || fresh & 32 != 0)) p.charge = min(p.charge + 1, charged);
      if (p.fighter != null && p.charge == charged && p.power >= full) return _windUp(i, p);
      if (let & 32 != 0 && p.charge > 0) return _shoot(i, p, wy);
      if (fresh & lob != 0) return _pass(i, p, over: true);
      // The computer doesn't hold it.
      if (fresh & 16 != 0 && !p.led) return _pass(i, p);
      if (press & 16 != 0 && (p.push > 0 || fresh & 16 != 0)) p.push++;
      if (p.push > 0 && (press & 16 == 0 || p.push >= pushed)) return _pass(i, p);
    } else {
      p
        ..charge = 0
        ..push = 0;
      if (fresh & 32 != 0 && p.rest == 0) {
        final d = p.fx != 0 && p.fy != 0 ? 181 : 256;
        final (x, y) = p.led ? _aim(p) : (p.fx * d, p.fy * d);
        p
          ..lunge = p.knack == Knack.long ? 20 : 15
          // The computer thinks twice before the next one.
          ..rest = p.led ? 50 : const [180, 130, 85, 50][_skill(p.team)]
          ..vx = x * 1900 ~/ one
          ..vy = y * 1900 ~/ one;
      }
      if (fresh & 16 != 0 && p.rest == 0) {
        p
          ..rest = 70
          ..quick = max(p.quick, 16);
      }
    }
    if (fresh & 128 != 0 && p.gift != null) _give(i, p);
    if (fresh & 64 != 0 && p.cool == 0 && p.fighter != null) _trick(i, p);
    // A mate knows who is the star.
    if (fresh & 64 != 0 && has && p.mate != null) _pass(i, p, to: players.indexOf(captain(p.team)));
    if (p.trick > 0 && p.fighter == Fighter.whirl) _suck(i, p);
  }

  /// Where the one who gets a pass has to run, so that it isn't on the user to
  /// guess that. Null when the stick decides.
  (int, int)? _fetch(int i, Player p) {
    final b = ball;
    if (b.by >= 0 || b.to != i || !p.led || b.age > 75) return null;
    // Where it comes down, or the place on its way that is next to them.
    final t = b.high > 6 ? b.high - 5 : ((p.x - b.x) ~/ one * (b.vx ~/ 16) + (p.y - b.y) ~/ one * (b.vy ~/ 16)) * 16 ~/ max(1, (b.vx ~/ 16) * (b.vx ~/ 16) + (b.vy ~/ 16) * (b.vy ~/ 16));
    final x = b.x + b.vx * t.clamp(0, 90), y = b.y + b.vy * t.clamp(0, 90), far = _far(x, y, p.x, p.y);
    return far < 10 ? null : ((x - p.x) ~/ far, (y - p.y) ~/ far);
  }

  /// A tackle goes at the ball when that is near and roughly ahead, and
  /// otherwise where the player looks.
  (int, int) _aim(Player p) {
    final d = p.fx != 0 && p.fy != 0 ? 181 : one;
    final (sx, sy) = stick(p.before);
    final (x, y) = sx != 0 || sy != 0 ? (sx, sy) : (p.fx * d, p.fy * d);
    final (tx, ty) = ball.by >= 0 && players[ball.by].team != p.team ? (players[ball.by].x, players[ball.by].y) : (ball.x, ball.y);
    final far = _far(tx, ty, p.x, p.y);
    if (far < 8 || far > 170) return (x, y);
    final ax = (tx - p.x) ~/ far, ay = (ty - p.y) ~/ far;
    return ax * x + ay * y > one * one * 3 ~/ 10 ? (ax, ay) : (x, y);
  }

  Iterable<(int, Player)> _foes(Player p) => players.indexed.where((o) => o.$2.team != p.team && o.$2.role != 0 && o.$2.stands && !o.$2.safe);

  /// What only this one can do, and with gold farther, longer, and to all of
  /// them.
  void _trick(int i, Player p) {
    final d = p.fx != 0 && p.fy != 0 ? 181 : 256;
    final gold = p.gold > 0;
    int more(int n) => gold ? n * 3 ~/ 2 : n;
    // One after the other while it shines.
    p.cool = gold ? 2 * Fast.perSecond : p.knack == Knack.clever ? rest * 2 ~/ 3 : rest;
    if (!p.led) p.cool = p.cool * const [4, 3, 2, 2][_skill(p.team)] ~/ 2;
    _bang(p.x, p.y, 2500, i);
    switch (p.fighter!) {
      case Fighter.dot || Fighter.toro:
        p.trick = more(24);
      case Fighter.nata || Fighter.daruma:
        p.trick = more(80);
      case Fighter.moka:
        // One for each of them.
        for (final o in players) {
          if (o.team == p.team) o.quick = more(60);
        }
      case Fighter.spike || Fighter.dokkaebi:
        // Through everybody, in no time.
        p
          ..x += p.fx * more(190) * d
          ..y += p.fy * more(190) * d;
        _run(p);
        _bang(p.x, p.y, 2500, i);
      case Fighter.brick || Fighter.shizi:
        for (final (j, o) in [..._foes(p)]) {
          if (_far(p.x, p.y, o.x, o.y) < more(160)) _fell(j, o, 65, (o.x - p.x) ~/ 60, (o.y - p.y) ~/ 60);
        }
        _bang(p.x, p.y, 6000, i);
      case Fighter.plank:
        for (final (j, o) in [..._foes(p)]) {
          final dx = (o.x - p.x) ~/ one, dy = (o.y - p.y) ~/ one, along = (dx * p.fx + dy * p.fy) * d ~/ 256, beside = (dx * p.fy - dy * p.fx) * d ~/ 256;
          if (along > 0 && along < more(230) && beside.abs() < more(60)) _fell(j, o, 60, p.fx * 500, p.fy * 500);
        }
        p.trick = 20;
      case Fighter.whirl:
        p.trick = more(55);
      case Fighter.hoop || Fighter.melusine || Fighter.medusa || Fighter.pho:
        for (final (j, o) in _near(p, 330)) {
          _fell(j, o, 0, 0, 0);
          o.ring = 95;
        }
      case Fighter.twinkle:
        p.trick = more(65);
      case Fighter.roo:
        p.trick = more(26);
      case Fighter.shiraz:
        p.trick = more(45);
      case Fighter.cigo:
        p.trick = more(55);
      case Fighter.pretzel || Fighter.pinata:
        for (final (_, o) in _foes(p)) {
          if (_far(p.x, p.y, o.x, o.y) < more(260)) o.slow = 100;
        }
      case Fighter.graoully:
        for (final (j, o) in [..._foes(p)]) {
          final dx = (o.x - p.x) ~/ one, dy = (o.y - p.y) ~/ one;
          // Only what is ahead gets burnt.
          if (_far(p.x, p.y, o.x, o.y) > more(240) || dx * p.fx + dy * p.fy <= 0) continue;
          _fell(j, o, 55, p.fx * 1500, p.fy * 1500);
        }
        _bang(p.x + p.fx * 110 * one, p.y + p.fy * 110 * one, 6000, i, out: true);
      case Fighter.faience:
        // All around it fall, and it does too, but for when it's of gold.
        for (final (j, o) in [..._foes(p)]) {
          final far = _far(p.x, p.y, o.x, o.y);
          if (far > more(290)) continue;
          _fell(j, o, 95, (o.x - p.x) ~/ max(1, far) * 3, (o.y - p.y) ~/ max(1, far) * 3);
        }
        _bang(p.x, p.y, 8000, i, out: true);
        if (!gold) _fell(i, p, 25, 0, 0);
      case Fighter.tripel || Fighter.bath:
        // Away with all of them: foam to all sides, or water ahead.
        for (final (j, o) in [..._foes(p)]) {
          final far = _far(p.x, p.y, o.x, o.y), dx = (o.x - p.x) ~/ one, dy = (o.y - p.y) ~/ one;
          if (far > more(p.fighter == Fighter.bath ? 340 : 200) || p.fighter == Fighter.bath && dx * p.fx + dy * p.fy <= 0) continue;
          _fell(j, o, 40, dx * 2400 ~/ max(20, far), dy * 2400 ~/ max(20, far));
        }
        _bang(p.x, p.y, 5000, i);
      case Fighter.klomp || Fighter.yaga || Fighter.kiwi || Fighter.bagh:
        for (final (j, o) in _near(p, 170)) {
          _fell(j, o, 90, p.fx * 14 * d, p.fy * 14 * d);
        }
      case Fighter.fiets || Fighter.tuktuk:
        p.quick = gold ? p.gold : 90;
      case Fighter.freya:
        // Whoever has the ball falls in love, and gives it away.
        final by = ball.by;
        if (by < 0 || !_foes(p).any((o) => o.$1 == by) || _far(p.x, p.y, players[by].x, players[by].y) > more(420)) return;
        players[by].slow = 90;
        _fell(by, players[by], 0, 0, 0);
        _take(i);
      case Fighter.pie:
        for (final (_, o) in _foes(p)) {
          final dx = (o.x - p.x) ~/ one, dy = (o.y - p.y) ~/ one;
          if (_far(p.x, p.y, o.x, o.y) < more(360) && dx * p.fx + dy * p.fy > 0) o.slow = 120;
        }
      case Fighter.nessie:
        // Down here, and up where the ball is.
        final by = ball.by;
        if (_far(p.x, p.y, ball.x, ball.y) > more(460) || by >= 0 && !_foes(p).any((o) => o.$1 == by)) return;
        p
          ..x = ball.x
          ..y = ball.y;
        if (by >= 0) _fell(by, players[by], 40, 0, 0);
        _take(i);
        _bang(p.x, p.y, 4000, i);
      case Fighter.zwerg:
        final by = ball.by;
        if (_far(p.x, p.y, ball.x, ball.y) > more(430) || by >= 0 && !_foes(p).any((o) => o.$1 == by)) return;
        if (by >= 0) _fell(by, players[by], 0, 0, 0);
        _take(i);
      case Fighter.digger:
        for (final side in gold ? const [-60, 0, 60] : const [0]) {
          traps.add(Trap(Gift.cube, p.x - (p.fx * 50 + p.fy * side) * one, p.y - (p.fy * 50 - p.fx * side) * one, 0, 0, 20 * Fast.perSecond, i));
        }
      case Fighter.kip:
        for (final (_, o) in _near(p, 270)) {
          o.slow = 130;
        }
      case Fighter.baton:
        // Only who has the ball is worth fencing with.
        final by = ball.by;
        if (by < 0 || !_foes(p).any((o) => o.$1 == by) || _far(p.x, p.y, players[by].x, players[by].y) >= more(270)) return;
        _fell(by, players[by], 0, 0, 0);
        _take(i);
      case Fighter.gruyere || Fighter.durian:
        for (final (j, o) in [..._foes(p)]) {
          final far = _far(p.x, p.y, o.x, o.y);
          if (far > more(190)) continue;
          _fell(j, o, 0, (o.x - p.x) * 6 ~/ max(20, far), (o.y - p.y) * 6 ~/ max(20, far));
          o.slow = 45;
        }
        _bang(p.x, p.y, 4000, i);
      case Fighter.blob || Fighter.poutine:
        traps.add(Trap(Gift.slime, p.x, p.y, 0, 0, 8 * Fast.perSecond, i, size: gold ? 260 : 85));
    }
  }

  /// The nearest one in reach, or with gold everybody.
  List<(int, Player)> _near(Player p, int reach) {
    int far((int, Player) o) => _far(p.x, p.y, o.$2.x, o.$2.y);
    final all = [for (final o in _foes(p)) if (far(o) < (p.gold > 0 ? reach * 3 ~/ 2 : reach)) o];
    if (p.gold > 0 || all.length < 2) return all;
    return [all.reduce((a, b) => far(b) < far(a) ? b : a)];
  }

  /// All loose balls come, and those of who is too near.
  void _suck(int i, Player p) {
    if (ball.by == i) return;
    final far = max(1, _far(p.x, p.y, ball.x, ball.y));
    if (ball.by >= 0) {
      final o = players[ball.by];
      if (o.team == p.team || o.role == 0 || o.safe || far > 130) return;
      _loose(ball.by);
    }
    if (far > 300) return;
    ball
      ..high = 0
      ..vx = (p.x - ball.x) ~/ far * 6
      ..vy = (p.y - ball.y) ~/ far * 6;
  }

  void _run(Player p) {
    p
      ..x = (p.x + p.vx).clamp(-(wide - _body) * one, (wide - _body) * one)
      ..y = (p.y + p.vy).clamp(-(deep - _body) * one, (deep - _body) * one);
    // The keepers have their box to themselves, and stay in it.
    final dx = p.x.abs() - (wide - boxLong) * one, dy = boxHalf * one - p.y.abs();
    if (p.role == 0) {
      p
        ..x = -way(p.team) * max(p.x * -way(p.team), (wide - boxLong + _body) * one)
        ..y = p.y.clamp(-(boxHalf - _body) * one, (boxHalf - _body) * one);
    } else if (dx > 0 && dy > 0) {
      dx < dy ? p.x = p.x.sign * (wide - boxLong) * one : p.y = p.y.sign * boxHalf * one;
    }
  }

  void _fell(int i, Player p, int frames, int vx, int vy) {
    p
      ..down = frames * 100 ~/ p.weight ~/ (p.knack == Knack.tough ? 2 : 1)
      ..lunge = 0
      ..vx = vx
      ..vy = vy;
    _bang(p.x, p.y, 1200, i);
    if (ball.by == i) {
      _loose(i);
      final far = p.mate == Mate.duck ? 800 : 200;
      ball
        ..vx = vx ~/ 2 + (_dice.next(5) - 2) * far
        ..vy = vy ~/ 2 + (_dice.next(5) - 2) * far;
    }
  }

  void _loose(int i, {int free = 22}) => ball
    ..by = -1
    ..last = i
    ..free = free
    ..high = 0
    ..to = -1
    ..curl = 0
    ..age = 0;

  void _tackle(int i, Player p) {
    for (final (j, o) in players.indexed) {
      // Who just got the ball has a moment to look around.
      if (ball.by == j && ball.age < 30) continue;
      if (o.team == p.team || !o.stands || o.safe || o.role == 0 || _far(p.x, p.y, o.x, o.y) > _body * 2 + (p.knack == Knack.long ? 14 : 4)) continue;
      if (o.knack == Knack.sticky && ball.by == j && p.trick == 0 && _dice.next(2) == 0) {
        // It sticks to the foot.
        p.lunge = 0;
        _bang(o.x, o.y, 700, j);
        return;
      }
      _fell(j, o, p.mate == Mate.bucket ? 80 : 45, p.vx ~/ 2, p.vy ~/ 2);
      _shine(p, 120);
      p.lunge = min(p.lunge, 3);
      if (o.mate == Mate.cactus) _fell(i, p, 40, 0, 0);
    }
  }

  /// Towards a place, in steps. High balls can't be stopped on their way.
  void _kick(int i, int x, int y, int speed, {int high = 0}) {
    final p = players[i], far = max(1, _far(x * one, y * one, p.x, p.y));
    _loose(i);
    ball
      ..x = p.x
      ..y = p.y
      ..high = high
      ..arc = high
      ..vx = (x - p.x ~/ one) * speed ~/ far
      ..vy = (y - p.y ~/ one) * speed ~/ far;
    if (p.knack == Knack.curve && far > 200) {
      // Away from there first, and then back to it.
      final frames = far * one ~/ speed + 1;
      ball.curl = (y > p.y ~/ one ? 1 : -1) * speed * 7 ~/ (10 * frames);
      ball.vy -= ball.curl * frames ~/ 2;
    }
    p
      ..charge = 0
      ..push = 0;
    _bang(p.x, p.y, speed ~/ 6, i);
  }

  /// At the goal, up, down or in the middle of it as the stick says.
  void _shoot(int i, Player p, int wy) {
    // The longer it was held the harder, and the less exact.
    final wild = p.charge ~/ 4;
    _kick(i, way(p.team) * (wide + 20), wy * 78 + _dice.next(wild * 2 + 1) - wild, (1400 + p.charge * 28 * p.might ~/ 100) * (p.knack == Knack.hard ? 23 : 20) ~/ 20);
  }

  void _windUp(int i, Player p) {
    p
      ..charge = 0
      ..push = 0;
    // The stars of the whole team go into it.
    for (final o in players) {
      if (o.team == p.team) o.power = 0;
    }
    duel = Duel(i, p.fighter!, 90 + _dice.next(80));
    _bang(p.x, p.y, 6000, i);
  }

  /// The person who saves for this team: who is furthest back. Or -1.
  int saver(int team) => [for (var s = 0; s < seats; s++) if (at[s] >= 0 && players[s].team == team) s].fold(-1, (a, b) => a < 0 || players[b].role < players[a].role ? b : a);

  void _duel(Duel d, List<int> presses) {
    for (var s = 0; s < seats; s++) {
      if (presses[s] == Fast.gone) at[s] = -1;
    }
    // Who only watches has nothing to press. Nobody comes back in the middle.
    _away.see(presses, busy: (_) => false);
    d.age++;
    if (d.shots.isEmpty) return _wind(d, presses);
    final seat = saver(1 - players[d.by].team), press = seat < 0 ? 0 : presses[seat] & ~15, tap = press & ~d.held != 0;
    d.held = press;
    if (d.stuck > 0) d.stuck--;
    if (tap) {
      d.tapped = d.age;
      final shot = d.stuck > 0 ? null : d.shots.where((s) => s.flies && s.at - d.age <= d.window && d.age <= s.at).firstOrNull;
      if (shot == null) {
        // Too early: the hands are in the wrong place for a moment, and longer
        // for who only hammers.
        d.stuck = d.fighter == Fighter.blob ? 22 : 14;
      } else {
        _saved(d, shot, seat);
      }
    }
    for (final s in [...d.shots]) {
      if (!s.flies || d.age < s.at) continue;
      if (seat < 0 && _dice.next(100) < const [58, 70, 80, 90][_skill(1 - players[d.by].team)] + (6 - d.count) * 3) {
        _saved(d, s, seat);
      } else if (d.age > s.at) {
        s
          ..went = d.age
          ..inside = true;
        goals[players[d.by].team]++;
        bangs.add((x: 0, y: 0, power: 9000, out: true, seat: seat));
      }
    }
    if (d.shots.any((s) => s.flies || d.age < s.went + 50)) return;
    _wound(d);
  }

  void _wind(Duel d, List<int> presses) {
    final seat = at.indexOf(d.by);
    if (d.mark == null) {
      if (d.age < 20) return;
      if (seat >= 0) {
        if (presses[seat] & 32 != 0 && d.age < Duel.patience) return;
        d.mark = d.needle;
      } else {
        // The computer takes its time too, and is more or less exact.
        if (d.age < 70) return;
        d.mark = (d.sweet + (_dice.next(2) * 2 - 1) * _dice.next(const [100, 75, 45, 20][_skill(players[d.by].team)])).clamp(0, 200);
      }
      d.locked = d.age;
      bangs.add((x: 0, y: 0, power: 6000, out: d.count == 6, seat: seat));
      return;
    }
    if (d.age < d.locked + 60) return;
    final n = d.count, gap = 56 - n * 6, flight = (74 - n * 7) * (d.fighter == Fighter.spike ? 4 : 5) ~/ 5;
    var start = d.age + 10;
    for (var i = 0; i < d.balls; i++) {
      d.shots.add(Shot(start, start + flight, _dice.next(161) - 80, _dice.next(101)));
      // Not in a rhythm that one could tap along to.
      start += d.fighter == Fighter.plank && i.isEven ? 9 : gap + _dice.next(13) - 6;
    }
  }

  void _saved(Duel d, Shot s, int seat) {
    s.went = d.age;
    d.stuck = 0;
    bangs.add((x: 0, y: 0, power: 3000, out: false, seat: seat));
    if (d.fighter == Fighter.hoop && !d.back) {
      d.back = true;
      final last = d.shots.fold(0, (a, b) => max(a, b.at)), flight = s.at - s.from;
      d.shots.add(Shot(max(last + 24 - flight, d.age + 1), max(last + 24, d.age + 1 + flight), -s.right, 100 - s.high));
    }
  }

  void _wound(Duel d) {
    duel = null;
    final team = players[d.by].team, keeper = players.indexWhere((p) => p.team != team && p.role == 0);
    // What is held down was meant for the duel.
    for (final i in at) {
      if (i >= 0) players[i].before = 255;
    }
    _take(keeper);
    players[keeper].wait = 50;
    if (d.shots.every((s) => !s.inside)) return;
    cheer = 110;
    scorer = d.by;
  }

  /// Who would get a pass by this one: where the stick points, and without it
  /// whoever is free and further up.
  int? target(int i) {
    final p = players[i];
    final (sx, sy) = stick(p.before);
    int? best;
    var most = -1 << 30;
    for (final (j, o) in players.indexed) {
      if (j == i || o.team != p.team || o.role == 0) continue;
      final dx = (o.x - p.x) ~/ one, dy = (o.y - p.y) ~/ one, far = max(1, _root(dx * dx + dy * dy));
      final int good;
      if (sx != 0 || sy != 0) {
        good = (dx * sx + dy * sy) ~/ far - far ~/ 16;
      } else {
        final free = players.where((f) => f.team != p.team && f.stands).fold(220, (n, f) => min(n, _far(f.x, f.y, o.x, o.y)));
        good = free + dx * way(p.team) ~/ 4 - far ~/ 4 - (o.stands ? 0 : 200);
      }
      if (good > most) (best, most) = (j, good);
    }
    return best;
  }

  /// The longer the button was held the harder, and the further ahead of who
  /// gets it. Or [over] everybody.
  void _pass(int i, Player p, {int? to, bool over = false}) {
    final best = to ?? target(i);
    if (best == null) return;
    final o = players[best], far = _far(p.x, p.y, o.x, o.y), by = at.indexOf(i), led = p.led, push = max(0, p.push - 6);
    if (by >= 0 && alone(p.team) && !players[best].bot) _become(by, best, p.before);
    final long = far > (p.role == 0 ? 130 : p.mate == Mate.spring ? 90 : led ? 9999 : 330);
    if (over || long && led) {
      // It comes down right where they will be.
      final frames = (far ~/ 7).clamp(26, 80), x = (o.x + o.vx * frames ~/ 2) ~/ one, y = (o.y + o.vy * frames ~/ 2) ~/ one;
      _kick(i, x, y, max(1, _far(x * one, y * one, p.x, p.y)) * one ~/ frames, high: frames);
    } else {
      final speed = led ? 1900 + far + push * 45 : 1350 + far, frames = far * one ~/ speed;
      _kick(i, (o.x + o.vx * frames) ~/ one + way(p.team) * push * 5, (o.y + o.vy * frames) ~/ one, speed, high: long ? far ~/ (p.mate == Mate.spring ? 9 : 11) : 0);
    }
    ball.to = best;
    _shine(p, 50);
  }

  void _give(int i, Player p) {
    final gift = p.gift!, d = p.fx != 0 && p.fy != 0 ? 181 : 256;
    p.gift = null;
    switch (gift) {
      case Gift.banana:
        traps.add(Trap(gift, p.x - p.fx * 50 * one, p.y - p.fy * 50 * one, 0, 0, 20 * Fast.perSecond, i));
      case Gift.ice:
        traps.add(Trap(gift, p.x + p.fx * 40 * one, p.y + p.fy * 40 * one, p.fx * 2000 * d ~/ 256, p.fy * 2000 * d ~/ 256, 70, i));
      case Gift.bomb:
        traps.add(Trap(gift, p.x + p.fx * 40 * one, p.y + p.fy * 40 * one, p.fx * 1700 * d ~/ 256, p.fy * 1700 * d ~/ 256, 40, i));
      case Gift.bolt:
        p.quick = 5 * Fast.perSecond;
      case Gift.magnet:
        p.magnet = 3 * Fast.perSecond;
      case Gift.slime || Gift.cube:
    }
    _bang(p.x, p.y, 600, i);
  }

  void _traps() {
    crates.removeWhere((c) {
      for (final (i, p) in players.indexed) {
        if (p.role == 0 || !p.stands || p.gift != null || _far(p.x, p.y, c.$1 * one, c.$2 * one) > 46) continue;
        p.gift = Gift.values[_dice.next(Gift.slime.index)];
        _bang(p.x, p.y, 500, i);
        return true;
      }
      return false;
    });
    if (gold case (final x, final y)?) {
      for (final (i, p) in players.indexed) {
        if (gold == null || p.role == 0 || !p.stands || _far(p.x, p.y, x * one, y * one) > 50) continue;
        gold = null;
        (p.fighter != null ? p : captain(p.team))
          ..gold = golden
          ..cool = 0;
        _bang(p.x, p.y, 5000, i, out: true);
      }
    }
    traps.removeWhere((t) {
      t
        ..x += t.vx
        ..y += t.vy;
      if (t.x.abs() > (wide - 10) * one) t.vx = -t.vx;
      if (t.y.abs() > (deep - 10) * one) t.vy = -t.vy;
      t.left--;
      if (t.gift == Gift.bomb) {
        if (t.left > 0) return false;
        _bang(t.x, t.y, 7000, t.by, out: true);
        for (final (i, p) in players.indexed) {
          final far = _far(p.x, p.y, t.x, t.y);
          if (far > 135 || !p.stands || p.safe || p.role == 0) continue;
          _fell(i, p, 70, (p.x - t.x) * 9 ~/ max(20, far), (p.y - t.y) * 9 ~/ max(20, far));
        }
        return true;
      }
      if (t.gift == Gift.slime) {
        for (final p in players) {
          if (p.team != players[t.by].team && p.role != 0 && !p.safe && _far(p.x, p.y, t.x, t.y) < t.size) p.slow = 12;
        }
        return t.left <= 0;
      }
      for (final (i, p) in players.indexed) {
        // Also one's own banana, but not at once.
        if (!p.stands || p.safe || i == t.by && (t.gift == Gift.ice || t.left > 19 * Fast.perSecond) || p.knack == Knack.steady && t.gift != Gift.ice || _far(p.x, p.y, t.x, t.y) > 38) continue;
        if (t.gift == Gift.ice && p.team == players[t.by].team) continue;
        if (t.gift == Gift.ice) {
          _fell(i, p, 0, 0, 0);
          p.ice = 110;
        } else {
          _fell(i, p, 65, p.vx, p.vy);
        }
        return true;
      }
      return t.left <= 0;
    });
  }

  void _apart() {
    for (var i = 0; i < players.length; i++) {
      for (var j = i + 1; j < players.length; j++) {
        final a = players[i], b = players[j], dx = b.x - a.x, dy = b.y - a.y, near = _body * 2 * one;
        if (dx.abs() >= near || dy.abs() >= near || a.down > 0 || b.down > 0) continue;
        final far = _far(a.x, a.y, b.x, b.y);
        if (far >= _body * 2) continue;
        final px = far == 0 ? 200 : dx ~/ far * 2, py = far == 0 ? 0 : dy ~/ far * 2;
        // A cone stays where it is, and the other one goes around it.
        final (ka, kb) = (b.mate == Mate.cone ? 2 : 1, a.mate == Mate.cone ? 2 : 1);
        if (a.role != 0 && a.mate != Mate.cone) {
          a
            ..x -= px * ka
            ..y -= py * ka;
        }
        if (b.role != 0 && b.mate != Mate.cone) {
          b
            ..x += px * kb
            ..y += py * kb;
        }
      }
    }
  }

  void _roll() {
    final b = ball;
    if (b.free > 0) b.free--;
    b.age++;
    if (b.by >= 0) {
      final p = players[b.by];
      b
        ..x = p.x + p.fx * (p.fy != 0 ? 24 : 32) * one
        ..y = p.y + p.fy * (p.fx != 0 ? 24 : 32) * one + 8 * one;
      // It stays in the pitch, also when its player looks at the wall.
      b
        ..x = b.x.clamp(-(wide - 12) * one, (wide - 12) * one)
        ..y = b.y.clamp(-(deep - 12) * one, (deep - 12) * one);
      return;
    }
    if (b.high > 0) b.high--;
    for (final p in players) {
      if (p.magnet == 0 || !p.stands) continue;
      final far = max(1, _far(p.x, p.y, b.x, b.y));
      b
        ..vx = (b.vx * 9 + (p.x - b.x) ~/ far * 5) ~/ 10
        ..vy = (b.vy * 9 + (p.y - b.y) ~/ far * 5) ~/ 10;
    }
    b
      ..vy += b.curl
      ..x += b.vx
      ..y += b.vy;
    if (b.high == 0) {
      b
        ..vx = b.vx * 252 ~/ 256
        ..vy = b.vy * 252 ~/ 256;
    }
    if (b.y.abs() > (deep - 12) * one) {
      b
        ..y = b.y.sign * (deep - 12) * one
        ..curl = 0
        ..vy = -b.vy * 200 ~/ 256;
    }
    if (_caught()) return;
    if (b.x.abs() > wide * one) {
      if (b.y.abs() < mouth * one) return _goal(b.x > 0 ? 0 : 1);
      b
        ..x = b.x.sign * wide * one
        ..curl = 0
        ..vx = -b.vx * 200 ~/ 256;
    }
  }

  bool _caught() {
    final b = ball, speed = _root(b.vx * b.vx + b.vy * b.vy);
    for (final (i, p) in players.indexed) {
      if (!p.stands || i == b.last && b.free > 0) continue;
      final far = _far(p.x, p.y, b.x, b.y);
      if (p.role == 0) {
        if (far > _body + 15) continue;
        // The harder the shot the likelier it slips through.
        final holds = 134 - max(0, speed - 1000) * 6 ~/ 100;
        if (b.last >= 0 && players[b.last].team != p.team && _dice.next(100) >= holds) {
          // This one is through, whatever comes.
          b
            ..last = i
            ..free = 30;
          continue;
        }
        _bang(p.x, p.y, 900, i);
        _take(i);
        p.wait = 50;
        return true;
      }
      if (b.high > 6 || far > _body + (p.led ? 21 : 15)) continue;
      // A hard one only bounces off.
      if (speed > 2100 && p.mate != Mate.cone && b.last >= 0 && players[b.last].team != p.team && _dice.next(3) > 0) {
        b
          ..curl = 0
          ..vx = -b.vx ~/ 3
          ..vy = b.vy ~/ 2 + (_dice.next(5) - 2) * 150
          ..last = i
          ..free = 12;
        _bang(p.x, p.y, 900, i);
        continue;
      }
      _take(i);
      return true;
    }
    return false;
  }

  void _take(int i) => ball
    ..age = 0
    ..by = i
    ..last = i
    ..to = -1
    ..free = 0
    ..high = 0
    ..curl = 0
    ..vx = 0
    ..vy = 0;

  void _goal(int team) {
    goals[team]++;
    cheer = 150;
    scorer = players.indexWhere((p) => p.team == team);
    // Who shot it, when it was one of them.
    if (ball.last >= 0 && players[ball.last].team == team) scorer = ball.last;
    _bang(ball.x, ball.y, 9000, scorer, out: true);
  }

  int _to(Player p, int x, int y, {int near = 14}) {
    final dx = x - p.x ~/ one, dy = y - p.y ~/ one;
    return (dx > near && dx.abs() * 5 > dy.abs() * 2 ? 2 : 0) | (dx < -near && dx.abs() * 5 > dy.abs() * 2 ? 1 : 0) | (dy > near && dy.abs() * 5 > dx.abs() * 2 ? 8 : 0) | (dy < -near && dy.abs() * 5 > dx.abs() * 2 ? 4 : 0);
  }

  int _keep(int i, Player p) {
    if (ball.by == i) {
      // Out to somebody, a moment after it was caught.
      if (--p.wait > 0) return 0;
      p
        ..fx = way(p.team)
        ..fy = _dice.next(3) - 1;
      p.before = 0;
      return 16;
    }
    // Out for one that lies about in the box: nobody else can get it.
    if (ball.by < 0 && ball.x * -way(p.team) > (wide - boxLong - 10) * one && ball.y.abs() < boxHalf * one && ball.vx.abs() + ball.vy.abs() < 900) {
      return _to(p, ball.x ~/ one, ball.y ~/ one, near: 4);
    }
    final y = (ball.y ~/ one).clamp(-mouth + 12, mouth - 12), line = -way(p.team) * (wide - 28);
    return _to(p, line, y, near: 7);
  }

  int _think(int i, Player p) {
    if (--p.wait > 0) return p.wish & ~16 & (ball.by == i ? ~0 : ~32);
    p.wait = const [20, 13, 7, 2][_skill(p.team)] + _dice.next(5);
    return p.wish = _wish(i, p);
  }

  int _wish(int i, Player p) {
    final skill = _skill(p.team);
    final w = way(p.team), x = p.x ~/ one, y = p.y ~/ one, bx = ball.x ~/ one, by = ball.y ~/ one;
    final foes = [for (final o in players) if (o.team != p.team && o.role != 0 && o.stands) o];
    final near = foes.isEmpty ? 999 : foes.map((o) => _far(o.x, o.y, p.x, p.y)).reduce(min);
    if (ball.by == i) {
      final left = wide - x * w;
      // Lets the shot go when it is held, or begins one.
      if (p.charge > 0) return p.charge > (p.power >= full ? charged : 12 + _dice.next(20)) ? const [0, 4, 8][_dice.next(3)] : 32 | const [0, 4, 8][_dice.next(3)];
      if (left < (p.power >= full ? 600 : 420) && _dice.next(5) <= skill) return 32;
      if (near < 130 && p.cool == 0 && p.fighter != null && p.fighter != Fighter.whirl && p.fighter != Fighter.baton && _dice.next(5) <= skill) return 64 | (w > 0 ? 2 : 1);
      if (near < 95 && _dice.next(5) <= skill + 1) return 16 | (w > 0 ? 2 : 1);
      if (p.gift != null && near < 200 && _dice.next(3) == 0) return 128 | (w > 0 ? 2 : 1);
      // Forward, around who stands there.
      final ahead = foes.where((o) => (o.x ~/ one - x) * w > 0 && (o.x ~/ one - x) * w < 150 && (o.y ~/ one - y).abs() < 60).firstOrNull;
      final to = ahead == null ? y * 3 ~/ 4 : (ahead.y ~/ one > y ? y - 120 : y + 120);
      return _to(p, x + w * 150, to.clamp(-deep + 60, deep - 60));
    }
    if (p.gift case final g? when g != Gift.banana && _dice.next(12) == 0 || p.gift == Gift.banana && near < 130 && _dice.next(6) == 0) {
      return 128 | (g == Gift.ice || g == Gift.bomb ? _to(p, bx, by) : 0);
    }
    final ours = ball.by >= 0 && players[ball.by].team == p.team;
    // The other keeper has it: back, so that they can play it out.
    if (!ours && ball.by >= 0 && players[ball.by].role == 0) {
      final (back, side) = const [(0, 0), (-400, -150), (-160, 200), (50, -50)][p.role];
      return _to(p, w * back, side, near: 24);
    }
    final far = _far(p.x, p.y, ball.x, ball.y);
    if (!ours && far < 170 && p.cool == 0 && p.fighter != null && p.fighter != Fighter.spike && _dice.next(9) <= skill) return 64 | _to(p, bx, by);
    // The nearest of the computer goes for the ball. Where somebody plays the
    // whole team that is their business, unless it comes by.
    var first = far < 130 || !players.any((o) => o.team == p.team && o.led) || !alone(p.team);
    for (final (j, o) in players.indexed) {
      if (j != i && o.team == p.team && o.role != 0 && !o.led && o.stands && _far(o.x, o.y, ball.x, ball.y) < _far(p.x, p.y, ball.x, ball.y)) first = false;
    }
    if (!ours && first) {
      final to = _to(p, bx + ball.vx * 8 ~/ one, by + ball.vy * 8 ~/ one, near: 6);
      return ball.by >= 0 && players[ball.by].role != 0 && _far(p.x, p.y, ball.x, ball.y) < 95 && _dice.next(4) <= skill ? to | 32 : to;
    }
    if (gold case (final x, final y)? when _far(p.x, p.y, x * one, y * one) < 260) return _to(p, x, y);
    for (final c in crates) {
      if (p.gift == null && _far(p.x, p.y, c.$1 * one, c.$2 * one) < 170) return _to(p, c.$1, c.$2);
    }
    // To where they are needed: ahead of the ball with it, behind it without.
    final (ahead, side) = switch (p.role) { 1 => (ours ? -200 : -330, -170), 2 => (ours ? 90 : -170, 220), _ => (ours ? 270 : -50, -100) };
    return _to(p, (bx + w * ahead).clamp(-wide + 90, wide - 110), (by ~/ 2 + side).clamp(-deep + 50, deep - 50), near: 24);
  }
}
