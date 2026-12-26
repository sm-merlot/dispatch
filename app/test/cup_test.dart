import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/games/cup.dart';
import 'package:client/games/fast.dart';
import 'package:client/games/football.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    cups.value = (won: const {}, run: null);
  });

  CupRun played(CupRun run, List<Score> scores) => scores.fold(run, (r, s) => r.after(s));

  test('every captain has a team and a rival', () {
    expect(clubs.keys.toSet(), Fighter.values.toSet());
    expect({for (final (name, _) in clubs.values) name}, hasLength(Fighter.values.length));
    for (final MapEntry(:key, value: (_, rival)) in clubs.entries) {
      expect(rival, isNot(key));
    }
  });

  test('all against all, the rival last, and again in the final', () {
    for (final captain in Fighter.values) {
      for (var seed = 1; seed < 40; seed++) {
        var run = CupRun(Cup.wood, captain, const [Mate.sock, Mate.cone], seed);
        expect(run.teams.toSet(), hasLength(6));
        final met = <Fighter>{};
        for (var round = 0; round < CupRun.rounds; round++) {
          expect(run.stage, Stage.league);
          expect({for (final (a, b) in CupRun.pairs(round)) ...[a, b]}, hasLength(6));
          met.add(run.foe);
          run = run.after((2, 0));
        }
        expect(met, run.teams.skip(1).toSet());
        expect((run.stage, run.foe), (Stage.last, run.rival), reason: '$captain $seed');
        // Each played five.
        expect(run.table.fold(0, (n, r) => n + r.scored), run.table.fold(0, (n, r) => n + r.against));
        expect(run.after((1, 1)).stage, Stage.last);
        expect((run.after((1, 0)).stage, run.after((0, 1)).stage), (Stage.won, Stage.lost));
        // Who loses all of them is out.
        expect(played(CupRun(Cup.wood, captain, const [], seed), List.filled(5, (0, 1))).stage, Stage.lost);
      }
    }
  });

  test('kept on this device, and one cup opens the next', () async {
    final run = played(CupRun(Cup.wood, Fighter.baton, const [Mate.duck, Mate.duck], 7), const [(1, 0), (2, 2)]);
    await cups.play(run);
    cups.value = (won: const {}, run: null);
    await cups.load();
    final again = cups.value.run!;
    expect(again.toJson(), run.toJson());
    expect((again.foe, again.rival), (run.foe, Fighter.zwerg));
    expect([for (final c in Cup.values) cups.open(c)], [true, false, false, false, false, false]);
    await cups.play(played(again, const [(3, 0), (3, 0), (3, 0), (1, 0)]));
    expect(cups.value.run!.stage, Stage.won);
    await cups.play(null);
    cups.value = (won: const {}, run: null);
    await cups.load();
    expect(cups.value.won, {Cup.wood: Fighter.baton});
    expect(cups.value.run, null);
    expect([for (final c in Cup.values) cups.open(c)], [true, true, false, false, false, false]);
    SharedPreferences.setMockInitialValues({'cups': '{"won": 3, "run": {"cup": "tin"}}'});
    await cups.load();
    expect(cups.value.won, isEmpty);
    expect(cups.value.run, null);
  });

  test('each cup is harder than the one before', () {
    // The same awake computer in the place of a person, against each of them.
    final shares = <int>[], goals = <String>[];
    for (final cup in Cup.values) {
      var own = 0, theirs = 0;
      for (var seed = 1; seed <= 24; seed++) {
        final f = Football([(fighter: Fighter.dot, team: 0)], mates: const [[Mate.sock, Mate.bucket], []], foe: Fighter.zwerg, skill: cup.skill, own: 1, pace: cup.pace, seed: seed * 7919);
        while (!f.over && f.time < Football.lasts * 2) {
          f.step([Fast.gone]);
        }
        own += f.goals[0];
        theirs += f.goals[1];
      }
      goals.add('$own:$theirs');
      shares.add(theirs * 100 ~/ (own + theirs));
    }
    printOnFailure('rror: $goals');
    expect(shares, [...shares]..sort());
    expect((shares.first < 15, shares.last > 80), (true, true), reason: '$shares');
  });
}
