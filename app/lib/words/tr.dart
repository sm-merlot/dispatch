import 'dart:ui' show PlatformDispatcher;

import 'french.dart';

export 'french.dart' show spaced;

enum Language {
  english('en', 'English'),
  french('fr', 'Français');

  const Language(this.code, this.name);
  final String code, name;

  /// The device's, or English for one that the app doesn't speak.
  static Language get ofDevice => values.firstWhere((l) => l.code == PlatformDispatcher.instance.locale.languageCode, orElse: () => english);
}

/// What the app speaks.
Language get language => _chosen ?? Language.ofDevice;
Language? _chosen;

/// Null: the device's.
set language(Language? to) => _chosen = to;

/// Texts without a translation that came by. For the tests.
final untranslated = <String>{};

/// [english] in the user's language, with [parts] in the place of {0}, {1}…
///
/// What goes over the wire stays English, and is translated where it is shown.
String tr(String english, [List<Object?> parts = const []]) {
  var text = english;
  if (language == Language.french) {
    final french = inFrench[english];
    if (french == null) untranslated.add(english);
    text = french ?? english;
  }
  return parts.isEmpty ? text : text.replaceAllMapped(_place, (m) => '${parts[int.parse(m[1]!)]}');
}

/// For what can be the user's own words too, or somebody's: only what the app
/// itself said is translated.
String trKnown(String text) => language == Language.french ? inFrench[text] ?? text : text;

final _place = RegExp(r'\{(\d)\}');
