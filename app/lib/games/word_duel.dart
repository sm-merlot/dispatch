import 'duel_words.dart';
import 'guessing.dart';
import 'table.dart';
import 'word_by_word.dart';

/// A letter is in its place, elsewhere in the word, or not in it.
enum Mark { right, near, none }

/// Word duel: all guess the same word of five letters, each for themselves.
class WordDuel extends Round {
  WordDuel._(this.setup, this.words, this.guesses, this.scores, this.out, this.past);

  factory WordDuel.deal(Setup setup, int players) {
    final all = [...duelWords(WordByWord.lettersOf(setup))];
    Dice(setup.seed).shuffle(all);
    return WordDuel._(setup, all.sublist(0, (setup.choices[count] ?? 1).clamp(1, 9)), List.filled(players, const []), List.filled(players, 0), const {}, const []);
  }

  /// The choices: whether only real words can be guessed, and whether what was
  /// found has to be used. The language is as in [WordByWord]. [count] is of
  /// older games, which could be about several words.
  static const count = 'count', check = 'check', strict = 'strict';
  static const size = 5, tries = 6;

  final Setup setup;

  /// All that are to be guessed, one after the other.
  final List<String> words;

  /// Of each, for the word that is on.
  final List<List<String>> guesses;
  @override
  final List<int> scores;
  @override
  final Set<int> out;

  /// The words before, with what each guessed.
  final List<List<List<String>>> past;

  Letters get letters => WordByWord.lettersOf(setup);
  bool get checks => setup.on(check, or: true);
  @override
  ({int? winner})? get end => past.length < words.length ? null : (winner: leader(scores, out));
  @override
  bool get together => true;

  String get word => words[past.length];
  bool _done(List<String> guesses) => guesses.length == tries || guesses.contains(word);
  @override
  bool canAct(int seat) => end == null && !out.contains(seat) && !_done(guesses[seat]);
  @override
  int get turn => [for (var i = 0; i < scores.length; i++) if (canAct(i)) i].firstOrNull ?? 0;

  static List<Mark> marks(String word, String guess) {
    final left = [for (var i = 0; i < size; i++) if (word[i] != guess[i]) word[i]];
    return [for (var i = 0; i < size; i++) word[i] == guess[i] ? Mark.right : left.remove(guess[i]) ? Mark.near : Mark.none];
  }

  /// With as few guesses as possible, one that needs all six has 1.
  static int points(String word, List<String> guesses) => switch (guesses.indexOf(word)) { -1 => 0, final i => tries - i };

  /// The letter that has to be in it, when what was found is to be used.
  String? misses(int seat, String guess) {
    if (!setup.on(strict)) return null;
    for (final before in guesses[seat]) {
      final marks = WordDuel.marks(word, before);
      final has = guess.split('');
      for (var i = 0; i < size; i++) {
        if (marks[i] == Mark.right && guess[i] != before[i]) return before[i];
        if (marks[i] != Mark.none && !has.remove(before[i])) return before[i];
      }
    }
    return null;
  }

  static final _guess = RegExp(r'^(\d)-([A-Z]{5})$');

  /// Hidden from a quick look: the others may still be guessing.
  String says(String guess) => hideWord('${past.length + 1}-$guess');

  /// An agent can't hide its guess, and says it as it is.
  @override
  WordDuel? play(int seat, String move) {
    if (!canAct(seat)) return null;
    final m = _guess.firstMatch(move) ?? _guess.firstMatch(showWord(move) ?? '');
    if (m == null || int.parse(m[1]!) != past.length + 1) return null;
    final guess = m[2]!;
    if (guesses[seat].contains(guess) || misses(seat, guess) != null) return null;
    return _next([...guesses]..[seat] = [...guesses[seat], guess], out);
  }

  @override
  WordDuel leave(int seat) => _next(guesses, {...out, seat});

  WordDuel _next(List<List<String>> guesses, Set<int> out) {
    if ([for (var i = 0; i < guesses.length; i++) if (!out.contains(i)) guesses[i]].any((g) => !_done(g))) return WordDuel._(setup, words, guesses, scores, out, past);
    return WordDuel._(setup, words, List.filled(guesses.length, const []), [for (final (i, s) in scores.indexed) s + (out.contains(i) ? 0 : points(word, guesses[i]))], out, [...past, guesses]);
  }
}
