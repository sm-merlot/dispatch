import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'word_by_word.dart';

/// The words of a language, in capitals and without accents: in order, a line
/// each. As text it takes a tenth of the memory that a set would.
class WordList {
  WordList(this._text);
  final Uint8List _text;

  static const _line = 10;

  /// Those that were read, for where there is no waiting.
  static final known = <Letters, WordList>{};

  Iterable<String> get words sync* {
    for (var from = 0, end = 0; from < _text.length; from = end + 1) {
      end = _text.indexOf(_line, from);
      if (end < 0) end = _text.length;
      if (end > from) yield String.fromCharCodes(_text, from, end);
    }
  }

  bool has(String word) {
    final sought = word.codeUnits;
    var from = 0, to = _text.length;
    while (from < to) {
      var start = (from + to) ~/ 2;
      while (start > from && _text[start - 1] != _line) {
        start--;
      }
      var end = start;
      while (end < _text.length && _text[end] != _line) {
        end++;
      }
      final order = _compare(start, end, sought);
      if (order == 0) return true;
      order < 0 ? from = end + 1 : to = start;
    }
    return false;
  }

  int _compare(int start, int end, List<int> word) {
    for (var i = 0; i < word.length; i++) {
      if (start + i == end) return -1;
      if (_text[start + i] != word[i]) return _text[start + i] - word[i];
    }
    return end - start - word.length;
  }
}

Uint8List _unpack(Uint8List packed) => Uint8List.fromList(gzip.decode(packed));

final wordListProvider = FutureProvider.family<WordList, Letters>((_, letters) async {
  final packed = await rootBundle.load('assets/words/${letters.code}.txt.gz');
  return WordList.known[letters] = WordList(await compute(_unpack, packed.buffer.asUint8List(packed.offsetInBytes, packed.lengthInBytes)));
}, retry: (_, _) => null);
