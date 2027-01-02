import '../chat/client.dart';
import '../chat/store.dart' show ChatMessage;
import 'invite.dart';
import 'kitchen.dart';

/// How a fast game ended for those who played: the seats that won, and points,
/// which each game counts its own way.
typedef Outcome = ({List<int> won, List<int> points});

/// A fast game that was played in a room, for the invitation to it, which counts
/// them. It goes as a message that is not shown, and rings nowhere.
class Result {
  const Result(this.kind, this.room, this.round, {required this.who, required this.won, required this.points, this.at});
  final FastKind kind;
  final String room;

  /// The seed: the same for all who played, and another one each time. 0: nothing
  /// was played, but [who] closed the room. An app before 0.142 counts it as a
  /// game that nobody won.
  final int round;

  Result.closes(this.kind, this.room, String by)
      : round = 0,
        who = [by],
        won = const [],
        points = const [],
        at = null;
  bool get closes => round == 0;

  /// The addresses, by seat, and the seats that won.
  final List<String> who;
  final List<int> won, points;

  /// When it was said, for one that was.
  final DateTime? at;

  /// In a kitchen the points are for all, and then come the kitchen and its
  /// stars, unless it is from an app before 0.116.
  ({int level, int stars})? get kitchen => kind == FastKind.kitchen && points.length == 3 && points[1] < Kitchen.levels && points[2] <= Kitchen.mostStars ? (level: points[1], stars: points[2]) : null;

  static const _sign = '🕹 ';

  /// In English, as all that is sent.
  String text() => '$_sign${kind.english}: the game is over\nplay: ${kind.id}, room: $room, round: $round, who: ${who.join(' ')}, won: ${won.join(' ')}, points: ${points.join(' ')}';

  static final _said = RegExp(r'^🕹 .*\nplay: ([a-z-]+), room: ([0-9a-f]{32}), round: (\d{1,10}), who: ([^,\n]{1,2000}), won: ([\d ]*), points: ?([\d ]*)\s*$');

  /// Whether it is one, for where nothing else is asked.
  static bool isOne(String body) => body.startsWith(_sign) && _said.hasMatch(body);

  static Result? parse(String body, {DateTime? at}) {
    final m = body.startsWith(_sign) ? _said.firstMatch(body) : null;
    final kind = FastKind.values.where((k) => k.id == m?[1]).firstOrNull;
    if (kind == null) return null;
    List<int>? numbers(String text) {
      final all = [for (final n in text.split(' ')) if (n.isNotEmpty) int.tryParse(n)];
      return all.contains(null) || all.length > 16 ? null : all.nonNulls.toList();
    }

    final who = m![4]!.split(' '), won = numbers(m[5]!), points = numbers(m[6]!);
    if (won == null || points == null || who.length > 8 || won.any((s) => s >= who.length)) return null;
    return Result(kind, m[2]!, int.parse(m[3]!), who: who, won: won, points: points, at: at);
  }
}

/// All that was played after one invitation.
class Tally {
  Tally(this.results);

  /// The last one last.
  final List<Result> results;

  /// How often each won, the most first.
  late final List<({String who, int wins})> wins = [
    for (final who in {for (final r in results) ...r.who}) (who: who, wins: results.where((r) => r.won.any((s) => r.who[s] == who)).length),
  ]..sort((a, b) => b.wins.compareTo(a.wins));

  /// Of the games where all play together.
  int get best => results.fold(0, (n, r) => r.points.firstOrNull == null || r.points.first < n ? n : r.points.first);
}

final _kept = Expando<Map<String, ({int version, Map<String, Tally> tallies, Set<(String, String)> closed, ({Invite invite, DateTime at})? last})>>();

extension Results on ChatClient {
  /// In [chat], by the room of the invitation.
  Map<String, Tally> tallies(String chat) => _said(chat).tallies;

  /// Whether who sent the invitation [m] has closed its room.
  bool hasClosed(String chat, Invite invite, ChatMessage m) => _said(chat).closed.contains((invite.room, _by(chat, m)));
  /// The latest invitation in [chat], unless its room was closed.
  ({Invite invite, DateTime at})? lastInvite(String chat) => closed ? null : _said(chat).last;

  String _by(String chat, ChatMessage m) => m.mine ? account : m.sender ?? chat;

  ({int version, Map<String, Tally> tallies, Set<(String, String)> closed, ({Invite invite, DateTime at})? last}) _said(String chat) {
    final kept = _kept[this] ??= {}, version = store.version;
    if (kept[chat] case final known? when known.version == version) return known;
    final all = <String, Map<int, Result>>{}, closed = <(String, String)>{};
    ({Invite invite, String by, DateTime at})? last;
    for (final m in store.aboutGames(chat)) {
      if (Invite.parse(m.body) case final invite?) last = (invite: invite, by: _by(chat, m), at: m.at);
      final r = Result.parse(m.body, at: m.at);
      // Several may have said it, but only who played.
      if (r == null || !r.who.contains(_by(chat, m))) continue;
      r.closes ? closed.add((r.room, r.who.single)) : (all[r.room] ??= {}).putIfAbsent(r.round, () => r);
    }
    final tallies = {for (final MapEntry(:key, :value) in all.entries) key: Tally([...value.values])};
    return kept[chat] = (
      version: version,
      tallies: tallies,
      closed: closed,
      last: last == null || closed.contains((last.invite.room, last.by)) ? null : (invite: last.invite, at: last.at),
    );
  }

  /// The most stars that were got in each kitchen in [chat].
  Map<int, int> kitchenStars(String chat) {
    final best = <int, int>{};
    // Signed out in the middle of it.
    if (closed) return best;
    for (final tally in tallies(chat).values) {
      for (final r in tally.results) {
        if (r.kitchen case (:final level, :final stars)? when stars > (best[level] ?? -1)) best[level] = stars;
      }
    }
    return best;
  }

  /// Unless somebody has said it already.
  void sayResult(String chat, Result r) {
    // Signed out in the middle of it.
    if (closed) return;
    if (tallies(chat)[r.room]?.results.any((o) => o.round == r.round) ?? false) return;
    sendAside(chat, r.text());
  }
}
