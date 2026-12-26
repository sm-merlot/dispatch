import 'dart:ui' show PlatformDispatcher;

import 'french.dart';
import 'platt.dart';

export 'french.dart' show spaced;

enum Language {
  english('en', 'English'),
  french('fr', 'Français'),

  /// Of the Moselle. Who speaks it reads French too.
  platt('pfl', 'Platt');

  const Language(this.code, this.name);
  final String code, name;

  /// Whether what it has no words for is said in French.
  bool get frenchToo => this != english;

  /// What the system knows it by, for its own buttons and dates.
  String get system => frenchToo ? french.code : code;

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
  if (language.frenchToo) {
    final french = (language == Language.platt ? inPlatt[english] : null) ?? inFrench[english];
    if (french == null) untranslated.add(english);
    text = french ?? english;
  }
  return parts.isEmpty ? text : text.replaceAllMapped(_place, (m) => '${parts[int.parse(m[1]!)]}');
}

/// For what can be the user's own words too, or somebody's: only what the app
/// itself said is translated.
String trKnown(String text) => language.frenchToo ? (language == Language.platt ? inPlatt[text] : null) ?? inFrench[text] ?? text : text;

final _place = RegExp(r'\{(\d)\}');
