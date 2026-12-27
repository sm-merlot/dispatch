import 'dart:convert';

import 'table.dart';
import 'word_by_word.dart';
import 'word_duel.dart';

/// A word to guess that is the same for everybody, another one each day. It
/// needs no server: the day says which it is.
class Daily {
  const Daily(this.letters, this.day, {this.guesses = const [], this.streak = 0, this.played = 0, this.lastWon});

  final Letters letters;

  /// The first was on 27 December 2026.
  final int day;
  final List<String> guesses;

  /// Days in a row on which it was found, up to [lastWon], and how many were
  /// played to the end.
  final int streak, played;
  final int? lastWon;

  static int dayOf(DateTime at) => DateTime.utc(at.year, at.month, at.day).difference(DateTime.utc(2026, 12, 26)).inDays;

  /// The day of what was [kept], or a new one at [now].
  factory Daily.read(Letters letters, String? kept, DateTime now) {
    final today = dayOf(now);
    if (kept == null) return Daily(letters, today);
    final said = jsonDecode(kept) as Map<String, Object?>;
    final won = said['won'] as int?, day = said['day']! as int;
    return Daily(
      letters,
      today,
      guesses: day == today ? (said['guesses']! as List).cast<String>() : const [],
      streak: won != null && won >= today - 1 ? said['streak']! as int : 0,
      played: said['played']! as int,
      lastWon: won,
    );
  }

  String get text => jsonEncode({'day': day, 'guesses': guesses, 'streak': streak, 'played': played, 'won': lastWon});

  /// Where it is, for who sits there alone. What it makes of the day has to stay,
  /// or friends have different words.
  WordDuel get round {
    final setup = Setup(seats: Setup.fewest, seed: (day.abs() * 48271 + 12) % 0x7ffffffe + 1, choices: {WordByWord.language: letters.index, WordDuel.check: 1});
    var round = WordDuel.deal(setup, 1);
    for (final guess in guesses) {
      round = round.play(0, round.says(guess)) ?? round;
    }
    return round;
  }

  String get word => round.words.single;
  bool get won => guesses.contains(word);
  bool get over => won || guesses.length == WordDuel.tries;

  Daily guess(String move) {
    final next = round.play(0, move);
    if (next == null) return this;
    final all = next.past.isEmpty ? next.guesses[0] : next.past.last[0], now = Daily(letters, day, guesses: all);
    return Daily(letters, day, guesses: all, streak: now.won ? streak + 1 : now.over ? 0 : streak, played: now.over ? played + 1 : played, lastWon: now.won ? day : lastWon);
  }

  /// How it went, without giving the word away.
  String get squares => [
        for (final guess in guesses) [for (final m in WordDuel.marks(word, guess)) switch (m) { Mark.right => '🟩', Mark.near => '🟨', Mark.none => '⬜' }].join(),
      ].join('\n');
  String get tries => '${won ? guesses.length : 'X'}/${WordDuel.tries}';
}
