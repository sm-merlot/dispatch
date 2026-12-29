/// Someone in a group is named with an @. In the message that is the first part
/// of their address, `@mel`, or all of it when two members share that. So it
/// never tells what the writer calls them: each app shows its own name for them.
class Mentions {
  /// [names] is what this device calls each member, by address. [me] is one of
  /// them.
  Mentions(Map<String, String> names, this.me) {
    final firsts = <String, int>{};
    String first(String address) => address.split('@').first;
    for (final a in names.keys) {
      firsts.update(first(a), (n) => n + 1, ifAbsent: () => 1);
    }
    for (final MapEntry(key: address, value: name) in names.entries) {
      people.add((address: address, name: name, short: firsts[first(address)] == 1 ? first(address) : address));
    }
    for (final p in people) {
      _byShort[p.short] = p;
      _byShort[p.address] = p;
    }
  }

  final String me;
  final people = <Named>[];
  final _byShort = <String, Named>{};

  // Not in an address, a link or a word.
  static const _start = r'(?<![\p{L}\p{N}_@./:+-])@';
  static final _short = RegExp('$_start([a-z0-9][a-z0-9._+-]*(?:@[a-z0-9.-]+)?)', caseSensitive: false, unicode: true);

  Iterable<({int start, int end, Named who})> _in(String text) sync* {
    for (final m in _short.allMatches(text)) {
      // A full stop may end the sentence, not the name.
      var said = m[1]!.toLowerCase();
      while (!_byShort.containsKey(said) && RegExp(r'[.+-]$').hasMatch(said)) {
        said = said.substring(0, said.length - 1);
      }
      if (_byShort[said] case final who?) yield (start: m.start, end: m.start + 1 + said.length, who: who);
    }
  }

  /// A message as this device shows it, cut around the names.
  List<({String text, Named? who})> parts(String text) {
    final out = <({String text, Named? who})>[];
    var at = 0;
    for (final m in _in(text)) {
      if (m.start > at) out.add((text: text.substring(at, m.start), who: null));
      out.add((text: '@${m.who.name}', who: m.who));
      at = m.end;
    }
    if (at < text.length) out.add((text: text.substring(at), who: null));
    return out;
  }

  /// The same in one piece.
  String shown(String text) => [for (final p in parts(text)) p.text].join();

  /// What was typed, as it is sent.
  String written(String text) {
    // The longest first: "Anna Maria" is not "Anna".
    final sorted = [...people]..sort((a, b) => b.name.length - a.name.length);
    final names = [for (final p in sorted) if (p.name.isNotEmpty) RegExp.escape(p.name)];
    if (names.isEmpty) return text;
    return text.replaceAllMapped(RegExp('$_start(${names.join('|')})(?![\\p{L}\\p{N}_@])', caseSensitive: false, unicode: true), (m) {
      final said = m[1]!.toLowerCase();
      final who = sorted.where((p) => p.name.toLowerCase() == said);
      // Two with one name, or letters that change their case oddly.
      return who.length == 1 ? '@${who.single.short}' : m[0]!;
    });
  }

  bool namesMe(String text) => _in(text).any((m) => m.who.address == me);

  /// Whom one can mean with [letters], typed after an @.
  List<Named> find(String letters, {int limit = 6}) {
    final wanted = letters.toLowerCase();
    bool fits(Named p) => p.short.startsWith(wanted) || p.name.toLowerCase().split(' ').followedBy([p.name.toLowerCase()]).any((w) => w.startsWith(wanted));
    return ([for (final p in people) if (p.address != me && fits(p)) p]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()))).take(limit).toList();
  }
}

/// Someone in a group: what this device calls them, and how they are written.
typedef Named = ({String address, String name, String short});

/// The @ with the letters right before the [cursor], if there is one.
({int start, String letters})? mentionTyped(String text, int cursor) {
  if (cursor < 1 || cursor > text.length) return null;
  final m = _typed.firstMatch(text.substring(0, cursor));
  return m == null ? null : (start: m.start, letters: m[1]!);
}

final _typed = RegExp('${Mentions._start}([\\p{L}\\p{N}._-]{0,24})\$', unicode: true);
