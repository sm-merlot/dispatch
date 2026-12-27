import '../words/tr.dart';
import 'secret.dart';

/// The fast games one can meet for on the play server.
enum FastKind {
  dustUp('dust-up', 'Dust-up', '👾', rules: 17),
  kitchen('kitchen', 'Too many cooks', '🍲', rules: 15),
  football('football', 'Studs up', '⚽', rules: 16),
  party('party', 'Party games', '🎉', rules: 12);

  const FastKind(this.id, this.english, this.sign, {required this.rules});
  final String id, english, sign;

  /// Another number whenever the game goes on differently after the same
  /// presses: only apps with the same can play together.
  final int rules;

  String get title => tr(english);

  /// Whether one can begin it. Others can still ask for it: see [Secret].
  bool get offered => secret.value || this == kitchen || this == party;
}

/// A message that asks a chat to meet in a room for a fast game.
class Invite {
  const Invite(this.kind, this.room, {this.key});
  final FastKind kind;
  final String room;

  /// With what those in the room encrypt how to reach each other, to talk. The
  /// play server knows the room, but not this. An app before 0.100 sends none, and
  /// takes no notice of it in the first line.
  final String? key;

  static const sign = '👾 ';

  /// Its first line, without the key: to quote it.
  String get said => '$sign${kind.english}, who dares?';

  /// In English, as all that is sent.
  String text() => '$said${key == null ? '' : ' #$key'}\nplay: ${kind.id}, room: $room';
  String get line => '$sign${tr('{0}, who\'s in?', [kind.title])}';

  static final _said = RegExp(r'^👾 [^\n#]*(?:#([0-9a-f]{32}))?\nplay: ([a-z-]+), room: ([0-9a-f]{32})\s*$');

  static Invite? parse(String body) {
    if (!body.startsWith(sign)) return null;
    final m = _said.firstMatch(body), kind = FastKind.values.where((k) => k.id == m?[2]).firstOrNull;
    return kind == null ? null : Invite(kind, m![3]!, key: m[1]);
  }
}
