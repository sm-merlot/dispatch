import '../words/tr.dart';

/// The fast games one can meet for on the play server.
enum FastKind {
  dustUp('dust-up', 'Dust-up', rules: 15),
  kitchen('kitchen', 'Too many cooks', rules: 11),
  football('football', 'Studs up', rules: 14),
  party('party', 'Party games', rules: 10);

  const FastKind(this.id, this.english, {required this.rules});
  final String id, english;

  /// Another number whenever the game goes on differently after the same
  /// presses: only apps with the same can play together.
  final int rules;

  String get title => tr(english);
}

/// A message that asks a chat to meet in a room for a fast game.
class Invite {
  const Invite(this.kind, this.room);
  final FastKind kind;
  final String room;

  static const sign = '👾 ';

  /// In English, as all that is sent.
  String text() => '$sign${kind.english}, who dares?\nplay: ${kind.id}, room: $room';
  String get line => '$sign${tr('{0}, who dares?', [kind.title])}';

  static final _said = RegExp(r'^👾 .*\nplay: ([a-z-]+), room: ([0-9a-f]{32})\s*$');

  static Invite? parse(String body) {
    if (!body.startsWith(sign)) return null;
    final m = _said.firstMatch(body), kind = FastKind.values.where((k) => k.id == m?[1]).firstOrNull;
    return kind == null ? null : Invite(kind, m![2]!);
  }
}
