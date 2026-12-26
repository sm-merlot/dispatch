/// A theme in a message, from a person or an agent. It is an ordinary message
/// that can be read as it is:
///
///     🎨 Beach
///     theme: ocean, bubbles: candy, background: honeycomb, motif: fish, shape: tailed, font: rounded
///
/// The motif can be a few emojis too. What the words mean is up to ui/looks.dart. Any but the theme can be left out.
class SharedTheme {
  const SharedTheme(this.name, this.parts);
  final String name;

  /// By the names in [keys].
  final Map<String, String> parts;

  static const _sign = '🎨 ';
  static const keys = {'theme', 'bubbles', 'background', 'motif', 'shape', 'font'};
  static const longestName = 24;

  String get message => '$_sign$name\n${[for (final MapEntry(:key, :value) in parts.entries) '$key: $value'].join(', ')}';

  /// In one line, for lists and quotes.
  String get line => '$_sign$name';

  static SharedTheme? parse(String body) {
    if (!body.startsWith(_sign)) return null;
    final lines = body.trimRight().split('\n');
    if (lines.length != 2) return null;
    final name = lines.first.substring(_sign.length).trim();
    final parts = <String, String>{};
    for (final part in lines.last.split(',')) {
      final said = RegExp(r'^\s*(\w+)\s*:\s*(\S+)\s*$').firstMatch(part);
      if (said == null) return null;
      parts[said[1]!.toLowerCase()] = said[2]!.toLowerCase();
    }
    if (name.isEmpty || !parts.containsKey('theme') || !keys.containsAll(parts.keys)) return null;
    return SharedTheme(name.length > longestName ? '${name.substring(0, longestName - 1).trimRight()}…' : name, parts);
  }
}
