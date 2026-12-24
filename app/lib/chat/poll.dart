/// A question with answers to choose from. It is an ordinary message, and a
/// vote is a reaction to it with the number of the answer: so it is encrypted,
/// kept and counted like those, and other apps can take part.
class Poll {
  const Poll(this.question, this.options);
  final String question;
  final List<String> options;

  static const _sign = '📊 ';
  static const most = 10;

  /// The reaction that votes for the answer at [index].
  static String vote(int index) => index == 9 ? '🔟' : '${index + 1}\u{FE0F}\u{20E3}';

  // Some apps leave the variation selector out.
  static String _plain(String emoji) => emoji.replaceAll('\u{FE0F}', '');

  /// The answer that [emoji] votes for, or null.
  int? voted(String emoji) {
    for (var i = 0; i < options.length; i++) {
      if (_plain(vote(i)) == _plain(emoji)) return i;
    }
    return null;
  }

  String get message => ['$_sign${_line(question)}', for (final (i, o) in options.indexed) '${vote(i)} ${_line(o)}'].join('\n');

  static String _line(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');

  static Poll? parse(String body) {
    if (!body.startsWith(_sign)) return null;
    final lines = body.trimRight().split('\n');
    if (lines.length < 3 || lines.length > most + 1) return null;
    final options = <String>[];
    for (final (i, line) in lines.skip(1).indexed) {
      final space = line.indexOf(' ');
      if (space < 0 || _plain(line.substring(0, space)) != _plain(vote(i))) return null;
      final option = line.substring(space + 1).trim();
      if (option.isEmpty) return null;
      options.add(option);
    }
    final question = lines.first.substring(_sign.length).trim();
    return question.isEmpty ? null : Poll(question, options);
  }
}
