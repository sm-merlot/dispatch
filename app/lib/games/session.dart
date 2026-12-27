import '../chat/client.dart';
import 'play.dart';
import 'result.dart';

/// Who won how often, the most first.
typedef Wins = List<({String who, int wins})>;

/// A game that was won. [kind]: a GameKind or a FastKind.
typedef Won = ({Object kind, DateTime at, List<String> who, Set<String> won});

extension Sessions on ChatClient {
  /// Longer than this without the end of a game, and it is another session.
  static const pause = Duration(hours: 3);

  /// The games in [chat] that somebody won, in every kind, the oldest first.
  List<Won> wonIn(String chat) => [
        for (final g in games(chat).values)
          if (g.ending?.winner case final winner?) (kind: g.kind, at: g.at, who: g.players, won: {winner}),
        for (final tally in tallies(chat).values)
          for (final r in tally.results)
            if (r.won.isNotEmpty) (kind: r.kind, at: r.at!, who: r.who, won: {for (final seat in r.won) r.who[seat]}),
      ]..sort((a, b) => a.at.compareTo(b.at));

  /// All that was won in [chat] in the session that goes on at [at], up to then:
  /// in every game, also the live ones. [games] is how many that were.
  ({int games, Wins wins}) session(String chat, DateTime at) {
    final counts = <String, int>{};
    var count = 0, before = at;
    for (final g in wonIn(chat).reversed) {
      if (g.at.isAfter(at)) continue;
      if (before.difference(g.at) > pause) break;
      before = g.at;
      count++;
      for (final who in g.who) {
        counts[who] = (counts[who] ?? 0) + (g.won.contains(who) ? 1 : 0);
      }
    }
    return (games: count, wins: [for (final MapEntry(:key, :value) in counts.entries) (who: key, wins: value)]..sort((a, b) => a.wins != b.wins ? b.wins - a.wins : a.who == account ? -1 : b.who == account ? 1 : 0));
  }
}
