import 'guessing.dart';

/// Something to choose an answer to. An option can be one of the two who play:
/// [by] who asked for the game, and [other].
class Question {
  const Question(this.ask, this.options);
  final String ask;
  final List<String> options;

  static const by = '@by', other = '@other';
  static const us = [by, other];
  static const longest = 140, most = 5;

  /// As a line. Null when it isn't one.
  static Question? read(String line) {
    final parts = [for (final p in line.split('|')) p.trim()];
    final options = parts.length == 2 && parts[1] == '*' ? us : parts.skip(1).toList();
    if (parts.any((p) => p.isEmpty || p.length > longest) || options.length < 2 || options.length > most) return null;
    return options.toSet().length == options.length ? Question(parts.first, options) : null;
  }

  String get line => [ask, ...options].map((t) => t.replaceAll(RegExp(r'[|\n]'), ' ')).join('|');
}

/// Questions under a name.
class QuestionSet {
  const QuestionSet(this.title, this.questions);
  final String title;
  final List<Question> questions;

  /// How many are asked in one game, and how many there can be in a message.
  static const asked = 10, most = 20;

  static QuestionSet? read(String text) {
    final lines = text.split('\n');
    final questions = [for (final l in lines.skip(1)) Question.read(l)];
    if (lines.first.trim().isEmpty || lines.first.length > Question.longest || questions.isEmpty || questions.contains(null)) return null;
    return QuestionSet(lines.first.trim(), [for (final q in questions) q!]);
  }

  String get text => [title.replaceAll('\n', ' '), for (final q in questions) q.line].join('\n');

  /// Some of them, first those that are not in [before].
  QuestionSet some(Set<String> before) {
    final mixed = [...questions]..shuffle();
    final fresh = [...mixed.where((q) => !before.contains(q.ask)), ...mixed.where((q) => before.contains(q.ask))];
    return QuestionSet(title, fresh.take(asked).toList());
  }
}

/// What someone chose, and what they think that the other one chose.
class Answers {
  const Answers(this.own, this.guess);
  final List<int> own, guess;

  /// Hidden from a quick look, like all that is to be guessed.
  String get play => hideWord('${own.join()}-${guess.join()}');

  static Answers? read(String play, List<Question> questions) {
    final m = RegExp(r'^(\d+)-(\d+)$').firstMatch(showWord(play) ?? '');
    if (m == null) return null;
    final own = [for (final c in m[1]!.split('')) int.parse(c)], guess = [for (final c in m[2]!.split('')) int.parse(c)];
    bool fits(List<int> a) => a.length == questions.length && a.indexed.every((e) => e.$2 < questions[e.$1].options.length);
    return fits(own) && fits(guess) ? Answers(own, guess) : null;
  }
}

/// Both answer the same questions, and guess what the other one says. Nobody
/// waits for the other; what they said shows once both are done.
class Know {
  const Know(this.set, [this.said = const {}]);
  final QuestionSet set;

  /// By side, as in Game.sideOf.
  final Map<int, Answers> said;

  static Know? start(String? word) => switch (QuestionSet.read(showWord(word ?? '') ?? '')) {
        final set? when set.questions.length <= QuestionSet.most => Know(set),
        _ => null,
      };

  bool get done => said.length == 2;

  Know? answer(int side, String play) {
    final answers = Answers.read(play, set.questions);
    return answers == null || said.containsKey(side) ? null : Know(set, {...said, side: answers});
  }

  bool knew(int side, int question) => said[side]!.guess[question] == said[1 - side]!.own[question];

  /// How many this side guessed.
  int score(int side) => [for (var i = 0; i < set.questions.length; i++) knew(side, i)].where((k) => k).length;
  int percent(int side) => (score(side) * 100 / set.questions.length).round();

  /// Who guessed more, null for a draw.
  int? get winner => score(0) == score(1) ? null : score(0) > score(1) ? 0 : 1;
}
