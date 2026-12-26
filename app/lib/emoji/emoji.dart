import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../games/guessing.dart' show plainLetters;
import '../words/tr.dart';
import 'data.dart';
import 'data_french.dart';
import 'data_german.dart';

class Emoji {
  Emoji._(this.text, this.category, this.names, this._description, this._tags);
  final String text;

  /// Its place in [emojiCategories].
  final int category;

  /// What goes between colons, the usual one first.
  final List<String> names;
  final String _description, _tags;

  /// What it is called, in the user's language.
  String get description => _own?.$1 ?? _description;

  (String, List<String>)? get _own => (language == Language.german ? _german : language.frenchToo ? _french : null)?[text];

  late final _words = [for (final n in names) ...n.split('_'), ...'$_description $_tags'.toLowerCase().split(' ')];

  /// The name to show for what was typed: that may be a second one.
  String nameFor(String typed) =>
      names.where((n) => n.startsWith(typed.toLowerCase())).firstOrNull ?? names.first;

  /// The lower the better a match, null for none. [words] are the search's.
  int? _rank(List<String> words) {
    final name = words.join('_');
    if (names.contains(name)) return 0;
    if (names.any((n) => n.startsWith(name))) return 1;
    final own = _own?.$2 ?? const [];
    return words.every((s) => _words.any((w) => w.startsWith(s)) || own.any((w) => w.startsWith(plainLetters(s)))) ? 2 : null;
  }
}

final _french = _told(emojiRowsFrench), _german = _told(emojiRowsGerman);

/// Their names in another language, and what else they are found by: in
/// capitals and without accents.
Map<String, (String, List<String>)> _told(String rows) => {
      for (final row in rows.split('\n'))
        if (row.split('|') case [final text, final name, final words])
          text: (name, plainLetters('$name $words').split(RegExp(r"[ ’'-]"))),
    };

final List<Emoji> allEmojis = [
  for (final row in emojiRows.trimRight().split('\n'))
    if (row.split('|') case [final text, final category, final names, final description, final tags])
      Emoji._(text, int.parse(category), names.split(' '), description, tags),
];

/// What each is called.
String emojiName(String emoji) => _byText[emoji]?.description ?? emoji;
final _byText = {for (final e in allEmojis) e.text: e};

final _byName = {for (final e in allEmojis) for (final n in e.names) n: e};

/// The emoji with exactly this name.
Emoji? emojiNamed(String name) => _byName[name.toLowerCase()];

/// Best matches first; among equals those in [recent], then in their usual order.
List<Emoji> findEmojis(String search, {List<String> recent = const [], int limit = 200}) {
  final words = [...search.toLowerCase().split(RegExp(r'[\s:_]+')).where((w) => w.isNotEmpty)];
  if (words.isEmpty) return const [];
  final found = <(int, int, int, Emoji)>[];
  for (final (i, e) in allEmojis.indexed) {
    final rank = e._rank(words);
    if (rank == null) continue;
    final used = recent.indexOf(e.text);
    found.add((rank, used < 0 ? recent.length : used, i, e));
  }
  found.sort((a, b) {
    if (a.$1 != b.$1) return a.$1 - b.$1;
    return a.$2 != b.$2 ? a.$2 - b.$2 : a.$3 - b.$3;
  });
  return [for (final f in found.take(limit)) f.$4];
}

/// The `:name` being typed right before the cursor at [cursor]: where it starts
/// and its letters. Not in 10:30 or https://.
({int start, String letters})? emojiTyped(String text, int cursor) {
  if (cursor < 0 || cursor > text.length) return null;
  final match = RegExp(r'(?:^|[\s(])(:([a-zA-Z0-9+_-]{2,}))$').firstMatch(text.substring(0, cursor));
  if (match == null) return null;
  return (start: cursor - match[1]!.length, letters: match[2]!);
}

/// A finished `:name:` right before the cursor.
({int start, Emoji emoji})? emojiFinished(String text, int cursor) {
  if (cursor < 0 || cursor > text.length) return null;
  final match = RegExp(r'(?:^|[\s(]):([a-zA-Z0-9+_-]+):$').firstMatch(text.substring(0, cursor));
  final emoji = match == null ? null : emojiNamed(match[1]!);
  return emoji == null ? null : (start: cursor - match![1]!.length - 2, emoji: emoji);
}

/// What is typed as a smiley. Those in [_lateSmileys] could be the start of
/// something else, such as `:party:` or `<30`.
const _smileys = {
  ':)': '🙂', ':-)': '🙂', '=)': '🙂', ':D': '😄', ':-D': '😄', '=D': '😄', ';)': '😉', ';-)': '😉', //
  ':(': '🙁', ':-(': '🙁', ":'(": '😢', ":')": '🥲', ':P': '😛', ':-P': '😛', ':-p': '😛', ';P': '😜', //
  ':O': '😮', ':-O': '😮', ':-o': '😮', ':|': '😐', ':-|': '😐', ':-/': '😕', ':-*': '😘', '>:(': '😠', '</3': '💔',
};
const _lateSmileys = {
  ':p': '😛', ';p': '😜', ':o': '😮', ':/': '😕', ':*': '😘', ':3': '😺', '<3': '❤️', 'xD': '😆', 'XD': '😆', //
};

/// Right after a word too: a phone's keyboard takes away the space it put there
/// when a sign follows.
final _onWord = RegExp(r'[a-zß-ÿ.!?](:-?[)(]|:-?D)$');

/// A smiley right before the cursor, once it can be nothing else: [end] is
/// where it ends. With [last] nothing comes after it. Not in code.
({int start, int end, String emoji})? smileyTyped(String text, int cursor, {bool last = false}) {
  if (cursor < 0 || cursor > text.length) return null;
  final before = text.substring(0, cursor);
  final start = switch (_onWord.firstMatch(before)) {
    final on? => cursor - on[1]!.length,
    null => before.lastIndexOf(RegExp(r'\s'), max(0, before.trimRight().length - 1)) + 1,
  };
  final word = before.substring(start);
  final smiley = word.trimRight();
  // One character after it.
  final late = last ? word == smiley : word.length == smiley.length + 1;
  final emoji = word == smiley ? _smileys[smiley] ?? (last ? _lateSmileys[smiley] : null) : late ? _lateSmileys[smiley] : null;
  if (emoji == null || '`'.allMatches(before).length.isOdd) return null;
  return (start: start, end: start + smiley.length, emoji: emoji);
}

/// The ones used last on this device, the newest first.
class RecentEmojis extends Notifier<List<String>> {
  static const _key = 'emoji_recent', _kept = 24;

  @override
  List<String> build() {
    SharedPreferences.getInstance().then((prefs) {
      if (ref.mounted && state.isEmpty) state = prefs.getStringList(_key) ?? const [];
    });
    return const [];
  }

  Future<void> used(String emoji) async {
    state = [emoji, ...state.where((e) => e != emoji)].take(_kept).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, state);
  }
}

final recentEmojisProvider = NotifierProvider<RecentEmojis, List<String>>(RecentEmojis.new);
