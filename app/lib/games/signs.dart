import 'guessing.dart';
import 'table.dart';

enum Sign {
  rock('✊', 'rock'),
  paper('✋', 'paper'),
  scissors('✌️', 'scissors'),
  lizard('🦎', 'lizard'),
  alien('👽', 'alien');

  const Sign(this.emoji, this.english);
  final String emoji, english;

  bool beats(Sign other) => switch (this) {
        rock => other == scissors || other == lizard,
        paper => other == rock || other == alien,
        scissors => other == paper || other == lizard,
        lizard => other == paper || other == alien,
        alien => other == rock || other == scissors,
      };
}

/// Rock, paper, scissors: all throw at the same time. Each gets a point for
/// everyone they beat, so it works for however many there are.
class Signs extends Round {
  Signs._(this.setup, this.count, this.thrown, this.scores, this.out, this.last, this.end);
  factory Signs.deal(Setup setup, int players) => Signs._(setup, 1, List.filled(players, null), List.filled(players, 0), const {}, null, null);

  /// The choices: the points to win, for two, and whether there are five signs.
  static const target = 'target', five = 'five';

  final Setup setup;
  List<Sign> get signs => setup.on(five) ? Sign.values : const [Sign.rock, Sign.paper, Sign.scissors];

  /// The points that win: with more to beat, they come faster.
  int get goal => (setup.choices[target] ?? 3) * (scores.length - 1);

  /// The number of this throw, and what each has thrown so far.
  final int count;
  final List<Sign?> thrown;
  @override
  final List<int> scores;
  @override
  final Set<int> out;

  /// The throw before, and the points that each got for it.
  final ({List<Sign?> signs, List<int> points})? last;
  @override
  final ({int? winner})? end;

  @override
  bool get together => true;
  @override
  bool canAct(int seat) => end == null && !out.contains(seat) && thrown[seat] == null;
  @override
  int get turn => [for (var i = 0; i < scores.length; i++) if (canAct(i)) i].firstOrNull ?? 0;

  /// Hidden from a quick look, as the others may not have thrown yet.
  String throws(Sign sign) => hideWord('$count-${sign.name}');

  /// An agent can't hide its throw, and says it as it is.
  @override
  Signs? play(int seat, String move) {
    if (!canAct(seat)) return null;
    final said = {move, showWord(move)};
    final sign = signs.where((s) => said.contains('$count-${s.name}')).firstOrNull;
    return sign == null ? null : _shown([...thrown]..[seat] = sign, out);
  }

  @override
  Signs leave(int seat) => _shown([...thrown]..[seat] = null, {...out, seat});

  Signs _shown(List<Sign?> thrown, Set<int> out) {
    final all = [for (var i = 0; i < thrown.length; i++) if (!out.contains(i)) i];
    if (all.any((i) => thrown[i] == null)) return Signs._(setup, count, thrown, scores, out, last, null);
    final points = [for (var i = 0; i < thrown.length; i++) all.contains(i) ? all.where((o) => thrown[i]!.beats(thrown[o]!)).length : 0];
    final sums = [for (final (i, s) in scores.indexed) s + points[i]];
    // With two in front at the same time it goes on.
    final first = leader(sums, out);
    return Signs._(setup, count + 1, List.filled(thrown.length, null), sums, out, (signs: thrown, points: points), first != null && sums[first] >= goal ? (winner: first) : null);
  }
}
