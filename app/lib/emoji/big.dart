import 'package:flutter/widgets.dart' show StringCharacters;

/// A message of nothing but a few emojis, which is shown large. How large one
/// was held to grow goes along as invisible characters after it: so it is
/// encrypted and kept like any text, and other apps just show the emoji.
class BigEmoji {
  const BigEmoji(this.text, [this.size = 0]);
  final String text;

  /// 0 when it was not held, up to [most].
  final int size;

  static const most = 5;
  static const _sign = '\u{2063}';

  /// A sign as © is one only when it says so.
  static const _pattern = r'^(?![\u00A9\u00AE\u2122](?!\uFE0F))(\p{Extended_Pictographic}|(?:\p{Regional_Indicator}){2}|[0-9#*]\uFE0F?\u20E3)';
  static final _emoji = RegExp(_pattern, unicode: true);

  String get message => '$text${_sign * size}';

  double get fontSize => switch (size) {
        0 => text.characters.length == 1 ? 48 : 40,
        _ => 56.0 + 20 * size,
      };

  static BigEmoji? parse(String body) {
    var end = body.length;
    while (end > 0 && body[end - 1] == _sign) {
      end--;
    }
    final (text, size) = (body.substring(0, end), body.length - end);
    // Not worth counting in a long text.
    if (text.isEmpty || text.length > 60 || size > most) return null;
    final each = text.characters;
    if (each.length > (size > 0 ? 1 : 3) || !each.every(_emoji.hasMatch)) return null;
    return BigEmoji(text, size);
  }
}
