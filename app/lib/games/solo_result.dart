import 'game.dart' show Level;

/// What somebody reached in a game for one. Shared, it is a message like others
/// with a last line, in English, of which game it was.
class SoloResult {
  const SoloResult(this.text, this.game, this.level);

  /// What people read.
  final String text;

  /// The name of a `SoloKind`, which may be newer than this app.
  final String game;

  /// Null where there are none, and for the one of the day.
  final Level? level;

  static String lineOf(String game, Level? level) => 'solo: $game${level == null ? '' : ', level: ${level.name}'}';

  static final _said = RegExp(r'^(\S.*)\nsolo: ([a-z]+)(?:, level: ([a-z]+))?\s*$', dotAll: true);

  static SoloResult? parse(String body) {
    final m = _said.firstMatch(body);
    return m == null ? null : SoloResult(m[1]!.trim(), m[2]!, Level.values.asNameMap()[m[3]]);
  }
}
