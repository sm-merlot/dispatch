import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'brawl.dart' show Fighter;
import 'football.dart' show Mate;
import 'table.dart' show Dice;

/// Each is harder than the one before, and opens when that one is won.
enum Cup {
  wood(skill: 0, pace: 96),
  bronze(skill: 1, pace: 78),
  silver(skill: 1, pace: 98),
  gold(skill: 1, pace: 113),
  diamond(skill: 2, pace: 95),

  /// Meant to be lost a few times.
  dispatch(skill: 3, pace: 90);

  const Cup({required this.skill, required this.pace});

  /// How good the computer is, and how fast its players are in percent.
  final int skill, pace;
}

/// The team of a captain: what it is called, and who its captain can't stand.
const clubs = <Fighter, (String, Fighter)>{
  Fighter.dot: ('Advantage United', Fighter.whirl),
  Fighter.spike: ('AC Quattro Stagioni', Fighter.hoop),
  Fighter.brick: ('Brickwall Albion', Fighter.plank),
  Fighter.plank: ('Timber Town FC', Fighter.brick),
  Fighter.whirl: ('Dynamo Dizzy', Fighter.twinkle),
  Fighter.hoop: ('Ring City Circus', Fighter.spike),
  Fighter.twinkle: ('Galaxy All Stars', Fighter.whirl),
  Fighter.blob: ('Wobbly Wanderers', Fighter.dot),
  Fighter.roo: ('Hopping Mad FC', Fighter.kiwi),
  Fighter.kip: ('Eucalyptus Sleepers', Fighter.kiwi),
  Fighter.gruyere: ('Olympique du Trou', Fighter.zwerg),
  Fighter.baton: ('Paris Sans Gluten', Fighter.zwerg),
  Fighter.digger: ('Burrow Rangers', Fighter.kiwi),
  Fighter.shiraz: ('Grand Cru FC', Fighter.pretzel),
  Fighter.pretzel: ('Eintracht Laugen', Fighter.fiets),
  Fighter.zwerg: ('Vorwärts Vorgarten', Fighter.klomp),
  Fighter.cigo: ('Racing Club Cigogne', Fighter.zwerg),
  Fighter.graoully: ('Dragons de Metz', Fighter.pretzel),
  Fighter.faience: ('Casse-Vaisselle FC', Fighter.zwerg),
  Fighter.tripel: ('Royal Standard Schuim', Fighter.baton),
  Fighter.klomp: ('FC Natte Voeten', Fighter.zwerg),
  Fighter.fiets: ('Fietspad Vooruit', Fighter.pretzel),
  Fighter.bath: ('Aquae United', Fighter.moka),
  Fighter.pie: ('Gravy Albion', Fighter.baton),
  Fighter.melusine: ('Union Alzette', Fighter.tripel),
  Fighter.freya: ('Valhalla IF', Fighter.medusa),
  Fighter.moka: ('Inter Espresso', Fighter.baton),
  Fighter.toro: ('Real Siesta', Fighter.nata),
  Fighter.nata: ('Sporting Canela', Fighter.toro),
  Fighter.nessie: ('Loch Mist Thistle', Fighter.pie),
  Fighter.medusa: ('Stoneface Athens', Fighter.freya),
  Fighter.yaga: ('Dynamo Hut', Fighter.graoully),
  Fighter.daruma: ('Kyoto Get-Ups', Fighter.dokkaebi),
  Fighter.pinata: ('Deportivo Dulce', Fighter.poutine),
  Fighter.poutine: ('Canadien de la Sauce', Fighter.tripel),
  Fighter.kiwi: ('All Backs', Fighter.roo),
  Fighter.shizi: ('Beijing Four Feet', Fighter.bagh),
  Fighter.dokkaebi: ('Seoul Invisible', Fighter.daruma),
  Fighter.bagh: ('Bengal Sixers', Fighter.shizi),
  Fighter.tuktuk: ('Bangkok Traffic', Fighter.pho),
  Fighter.pho: ('Hanoi Hot Soup', Fighter.tuktuk),
  Fighter.durian: ('Do Not Enter FC', Fighter.gruyere),
};

typedef Score = (int, int);

/// Where one is in a cup.
enum Stage { league, last, won, lost }

/// A team in the table.
class Standing {
  Standing(this.team);
  final int team;
  int points = 0, scored = 0, against = 0;
}

/// Six teams, everybody against everybody, and the best two play for it.
class CupRun {
  CupRun(this.cup, this.captain, this.mates, this.seed, {this.played = const [], this.end});
  final Cup cup;
  final Fighter captain;
  final List<Mate> mates;
  final int seed;

  /// The user's matches in the league, and the final.
  final List<Score> played;
  final Score? end;
  static const rounds = 5;
  Fighter get rival => clubs[captain]!.$2;

  /// The user is the first, and meets the rival in the last round.
  late final List<Fighter> teams = () {
    final others = [for (final f in Fighter.values) if (f != captain && f != rival) f];
    Dice(seed).shuffle(others);
    return [captain, ...others.take(3), rival, others[3]];
  }();

  /// Who plays whom in a round, the user's match first.
  static List<(int, int)> pairs(int round) {
    int o(int k) => 1 + (k + round) % 5;
    return [(0, o(4)), (o(0), o(3)), (o(1), o(2))];
  }

  /// All matches of a round that was played.
  List<(int, int, Score)> results(int round) {
    final dice = Dice(seed * 31 + round * 7919 + 1), r = teams.indexOf(rival);
    return [
      for (final (a, b) in pairs(round))
        (a, b, a == 0 ? played[round] : a == r ? (2 + dice.next(3), dice.next(2)) : b == r ? (dice.next(2), 2 + dice.next(3)) : (dice.next(4), dice.next(4))),
    ];
  }

  List<Standing> get table {
    final rows = [for (var i = 0; i < teams.length; i++) Standing(i)];
    for (var round = 0; round < played.length; round++) {
      for (final (a, b, (x, y)) in results(round)) {
        for (final (row, own, other) in [(rows[a], x, y), (rows[b], y, x)]) {
          row
            ..points += own > other ? 3 : own == other ? 1 : 0
            ..scored += own
            ..against += other;
        }
      }
    }
    return rows..sort((a, b) => [b.points - a.points, (b.scored - b.against) - (a.scored - a.against), b.scored - a.scored, a.team - b.team].firstWhere((n) => n != 0, orElse: () => 0));
  }

  Stage get stage {
    if (end case (final own, final other)?) return own > other ? Stage.won : Stage.lost;
    if (played.length < rounds) return Stage.league;
    return table.take(2).any((r) => r.team == 0) ? Stage.last : Stage.lost;
  }

  /// Against whom it goes on.
  Fighter get foe => teams[stage == Stage.league ? pairs(played.length).first.$2 : table.firstWhere((r) => r.team != 0).team];

  /// After a match. A final needs a winner.
  CupRun after(Score score) => switch (stage) {
        Stage.league => CupRun(cup, captain, mates, seed, played: [...played, score]),
        Stage.last when score.$1 != score.$2 => CupRun(cup, captain, mates, seed, played: played, end: score),
        _ => this,
      };

  Map<String, Object?> toJson() => {
        'cup': cup.name,
        'as': captain.name,
        'mates': [for (final m in mates) m.name],
        'seed': seed,
        'played': [for (final (a, b) in played) [a, b]],
        'end': ?switch (end) { (final a, final b) => [a, b], null => null },
      };

  static CupRun? of(Object? json) {
    if (json is! Map<String, Object?>) return null;
    Score? score(Object? s) => s is List<Object?> && s.length == 2 && s[0] is int && s[1] is int ? (s[0]! as int, s[1]! as int) : null;
    final cup = Cup.values.asNameMap()[json['cup']], captain = Fighter.values.asNameMap()[json['as']], seed = json['seed'], mates = json['mates'], played = json['played'];
    if (cup == null || captain == null || seed is! int || mates is! List<Object?> || played is! List<Object?>) return null;
    return CupRun(cup, captain, [for (final m in mates) ?Mate.values.asNameMap()[m]], seed, played: [for (final s in played) ?score(s)], end: score(json['end']));
  }
}

/// Which cups were won and with whom, and the one that is being played. On this
/// device only.
class Cups extends ValueNotifier<({Map<Cup, Fighter> won, CupRun? run})> {
  Cups() : super((won: const {}, run: null));
  static const _key = 'cups';

  Future<void> load() async {
    try {
      final kept = jsonDecode((await SharedPreferences.getInstance()).getString(_key) ?? '{}') as Map<String, Object?>, won = kept['won'];
      value = (
        won: {
          if (won is Map<String, Object?>)
            for (final cup in Cup.values)
              cup: ?Fighter.values.asNameMap()[won[cup.name]],
        },
        run: CupRun.of(kept['run']),
      );
    } on FormatException {
      // Then it begins with the first one.
    }
  }

  bool open(Cup cup) => cup.index == 0 || value.won.containsKey(cup) || value.won.containsKey(Cup.values[cup.index - 1]);

  /// The one that is played now, or none.
  Future<void> play(CupRun? run) async {
    value = (won: {...value.won, if (run != null && run.stage == Stage.won) run.cup: run.captain}, run: run);
    await (await SharedPreferences.getInstance()).setString(_key, jsonEncode({'won': {for (final MapEntry(:key, :value) in value.won.entries) key.name: value.name}, 'run': ?run?.toJson()}));
  }
}

final cups = Cups();
