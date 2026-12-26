import '../words/tr.dart';
import 'questions.dart';
import 'questions_french.dart';
import 'questions_german.dart';

/// A question of a set that comes with the app, an answer or a set's name in
/// the user's language. Messages have them in English, so each of the two reads
/// their own. What people wrote themselves stays as it is.
String trQuestion(String text) => (language == Language.german ? _german : language.frenchToo ? _french : null)?[text] ?? text;

final _french = _told(questionTextsFrench, spaced), _german = _told(questionTextsGerman, (t) => t);

Map<String, String> _told(List<String> sets, String Function(String) as) => {
      for (final (i, set) in questionTexts.indexed)
        for (final (english, own) in _pairs(set.trim().split('\n'), sets[i].trim().split('\n')))
          for (final (n, part) in english.split('|').indexed)
            if (part != '*') part: as(own.split('|')[n]),
    };

Iterable<(String, String)> _pairs(List<String> a, List<String> b) => [for (var i = 0; i < a.length; i++) (a[i], b[i])];
