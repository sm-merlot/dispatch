/// Markdown in a message, as far as it helps in a chat: bold, struck out,
/// headings, lists, quotes, links and `code`. Code blocks are apart (code.dart).
library;

import '../chat/mentions.dart';

/// A run of text as it is on the screen, without its marks.
class Bit {
  const Bit(this.text, {this.bold = false, this.italic = false, this.struck = false, this.quiet = false, this.heading = 0, this.code = false, this.url, this.named = false, this.me = false});
  final String text;
  final bool bold, italic, struck;

  /// Quoted.
  final bool quiet;

  /// 1 is the largest; 0 is none.
  final int heading;
  final bool code;

  /// An @ with someone's name; [me] when it is the user's.
  final bool named, me;

  /// Where a tap goes.
  final String? url;

  Bit _with(String text, {bool? bold, bool? italic, bool? struck, bool? code, String? url, bool named = false, bool me = false}) => Bit(text,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      struck: struck ?? this.struck,
      quiet: quiet,
      heading: heading,
      code: code ?? this.code,
      url: url ?? this.url,
      named: named,
      me: me);

  @override
  bool operator ==(Object other) => other is Bit && other.toString() == toString();
  @override
  int get hashCode => toString().hashCode;
  @override
  String toString() => [
        text,
        if (bold) 'bold',
        if (italic) 'italic',
        if (struck) 'struck',
        if (quiet) 'quiet',
        if (heading > 0) 'h$heading',
        if (code) 'code',
        ?url,
      ].join('|');
}

const _address = r'https?://[^\s<>"]*[^\s<>".,;:!?)\]}\x27]';
// Stars next to a slash are paths: src/**/*.dart.
const _always = r'`(?<code>[^`\n]+)`'
    r'|\[(?<label>[^\[\]\n]+)\]\((?<to>https?://[^\s<>")]+)\)'
    '|(?<url>$_address)'
    r'|(?<![\p{L}\p{N}*/\\])\*\*(?=[^\s*/])(?<bold>[^\n]*?[^\s*])\*\*(?![\p{L}\p{N}*/])'
    r'|(?<![\p{L}\p{N}~])~~(?=[^\s~])(?<struck>[^\n]*?[^\s~])~~(?![\p{L}\p{N}~])';
final _agents = RegExp(_always, unicode: true);

/// Also *bold*, _italic_ and ~struck out~ (XEP-0393), as other apps have it.
/// Not for agents, whose words are full of stars and underscores.
final _people = RegExp('$_always'
    r'|(?<![\p{L}\p{N}*_~/])(?<mark>[*_~])(?!\k<mark>)(?=\S)(?<inner>[^\n]*?\S)\k<mark>(?!\k<mark>|[\p{L}\p{N}])',
    unicode: true);

final _heading = RegExp(r'^ {0,3}(#{1,6}) +(\S.*?)(?: +#+)? *$');
final _item = RegExp(r'^(\s*)[-*+] +(?:\[([ xX])\] +)?(?=\S)');
final _quote = RegExp(r'^> ?');

/// Takes a message apart.
List<Bit> bitsOf(String text, {required bool agent, Mentions? names}) {
  final out = <Bit>[];
  final lines = text.split('\n');
  for (final (i, line) in lines.indexed) {
    if (i > 0) out.add(const Bit('\n'));
    if (_heading.firstMatch(line) case final m?) {
      _inline(m[2]!, Bit('', heading: m[1]!.length, bold: true), agent, out);
      continue;
    }
    final quoted = _quote.firstMatch(line);
    var rest = quoted == null ? line : line.substring(quoted.end);
    final style = Bit('', quiet: quoted != null);
    if (quoted != null) out.add(style._with('▎ '));
    if (_item.firstMatch(rest) case final m?) {
      out.add(style._with('${m[1]}${switch (m[2]) { null => '•', ' ' => '☐', _ => '☑' }} '));
      rest = rest.substring(m.end);
    }
    _inline(rest, style, agent, out);
  }
  return [
    for (final b in out)
      if (b.text.isNotEmpty)
        if (names == null || b.code || b.url != null)
          b
        else
          for (final p in names.parts(b.text)) p.who == null ? b._with(p.text) : b._with(p.text, named: true, me: p.who!.address == names.me),
  ];
}

void _inline(String text, Bit style, bool agent, List<Bit> out) {
  var at = 0;
  for (final m in (agent ? _agents : _people).allMatches(text)) {
    out.add(style._with(text.substring(at, m.start)));
    at = m.end;
    String? part(String name) => m.namedGroup(name);
    if (part('code') case final code?) {
      out.add(style._with(code, code: true));
    } else if (part('url') case final url?) {
      out.add(style._with(url, url: url));
    } else if (part('label') case final label?) {
      final to = part('to')!;
      // A name that is itself an address must not hide another one.
      final honest = !label.contains(RegExp(r'\w\.\w|://')) || to.contains(label.trim());
      out.add(honest ? style._with(label, url: to) : style._with('$label ($to)', url: to));
    } else if (part('bold') case final s?) {
      _inline(s, style._with('', bold: true), agent, out);
    } else if (part('struck') case final s?) {
      _inline(s, style._with('', struck: true), agent, out);
    } else {
      final mark = m.namedGroup('mark');
      _inline(
          m.namedGroup('inner')!,
          switch (mark) {
            '*' => style._with('', bold: true),
            '_' => style._with('', italic: true),
            _ => style._with('', struck: true),
          },
          agent,
          out);
    }
  }
  out.add(style._with(text.substring(at)));
}

/// The text as it is on the screen.
String shownText(String text, {required bool agent, Mentions? names}) =>
    [for (final b in bitsOf(text, agent: agent, names: names)) b.text].join();
