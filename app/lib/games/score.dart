import 'package:shared_preferences/shared_preferences.dart';

import '../chat/client.dart';
import '../words/tr.dart';
import 'brawl.dart';

/// What somebody reached alone in Dust-up. Shared, it is a message like others,
/// and the table of a chat is made from those.
class Score {
  const Score(this.contest, this.fighter, this.value);
  final Contest contest;
  final Fighter fighter;

  /// See [Brawl.result].
  final int value;

  static const sign = '🏆 ';

  String get number => numberOf(contest, value);
  static String numberOf(Contest contest, int value) => switch (contest) {
        Contest.longShot => '${(value / Brawl.metre).toStringAsFixed(1)} m',
        Contest.targets => '${(value / Brawl.perSecond).toStringAsFixed(2)} s',
        _ => '$value',
      };

  /// In English, as all that is sent.
  String text() => '$sign${contest.english} with ${fighter.title}: $number\n'
      'dust-up: ${contest.name}, with: ${fighter.name}, result: $value';

  String get line => '$sign${tr('{0} with {1}: {2}', [contest.title, fighter.title, number])}';

  static final _said = RegExp(r'^🏆 .*\ndust-up: (\w+), with: (\w+), result: (\d{1,7})\s*$');

  static Score? parse(String body) {
    if (!body.startsWith(sign)) return null;
    final m = _said.firstMatch(body);
    final contest = Contest.values.asNameMap()[m?[1]], fighter = Fighter.values.asNameMap()[m?[2]];
    if (contest == null || contest == Contest.fight || fighter == null) return null;
    return Score(contest, fighter, int.parse(m![3]!));
  }

  static String _key(Contest contest, Fighter fighter) => 'dust-up ${contest.name} ${fighter.name}';

  /// The best on this device with each fighter.
  static Future<Map<Fighter, int>> bests(Contest contest) async {
    final prefs = await SharedPreferences.getInstance();
    return {for (final f in Fighter.values) f: ?prefs.getInt(_key(contest, f))};
  }

  Future<void> keep() async => (await SharedPreferences.getInstance()).setInt(_key(contest, fighter), value);
}

extension Contests on Contest {
  String get english => switch (this) { Contest.fight => 'Fight', Contest.longShot => 'Long shot', Contest.targets => 'Targets', Contest.horde => 'The horde' };
  String get title => switch (this) { Contest.fight => tr('Fight'), Contest.longShot => tr('Long shot'), Contest.targets => tr('Targets'), Contest.horde => tr('The horde') };
}

extension Scores on ChatClient {
  /// The best that each has shared in [chat], the best of all first.
  List<({String who, Score score})> scores(String chat, Contest contest) {
    final best = <String, Score>{};
    for (final m in store.scores(chat)) {
      final score = Score.parse(m.body), who = m.mine ? account : m.sender ?? chat;
      if (score == null || score.contest != contest) continue;
      if (best[who] case final had? when !contest.better(score.value, had.value)) continue;
      best[who] = score;
    }
    return [for (final MapEntry(:key, :value) in best.entries) (who: key, score: value)]..sort((a, b) => a.score.value == b.score.value ? 0 : contest.better(a.score.value, b.score.value) ? -1 : 1);
  }
}
