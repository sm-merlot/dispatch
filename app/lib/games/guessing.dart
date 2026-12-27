import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'game.dart' show Level;

/// A word that is not to be read at a glance: it is there for the app, and in
/// the message like all else.
String hideWord(String word) => base64Url.encode(utf8.encode(word)).replaceAll('=', '');

String? showWord(String hidden) {
  try {
    return utf8.decode(base64Url.decode(base64Url.normalize(hidden)));
  } on FormatException {
    return null;
  }
}

const _accents = {'ÀÁÂÃÄÅ': 'A', 'Ç': 'C', 'ÈÉÊË': 'E', 'ÌÍÎÏ': 'I', 'Ñ': 'N', 'ÒÓÔÕÖØ': 'O', 'ÙÚÛÜ': 'U', 'ÝŸ': 'Y', 'Œ': 'OE', 'Æ': 'AE'};
final _plain = {for (final MapEntry(:key, :value) in _accents.entries) for (final c in key.split('')) c: value};

/// In capitals, without accents: how words are compared.
String plainLetters(String text) => text.toUpperCase().split('').map((c) => _plain[c] ?? c).join();

/// Only its letters and numbers count.
String _core(String text) => plainLetters(text).replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
bool sameWord(String a, String b) => _core(a).isNotEmpty && _core(a) == _core(b);

/// Hangman: the others guess the letters of a word together.
class Hangman {
  const Hangman(this.word, [this.tried = const [], this.solved = false]);
  final String word;

  /// Letters, and whole words, in the order they were tried.
  final List<String> tried;

  /// Someone said the whole word.
  final bool solved;

  static const lives = 8;
  static const longest = 30;
  static final alphabet = [for (var c = 65; c < 91; c++) String.fromCharCode(c)];

  /// Whether it can be guessed: with letters from A to Z.
  static bool fits(String word) {
    final plain = plainLetters(word);
    return word.length <= longest && RegExp(r"^[A-Z][A-Z '’\-]*[A-Z]$").hasMatch(plain);
  }

  bool has(String letter) => plainLetters(word).contains(letter);
  int get wrong => tried.where((t) => t.length > 1 ? !sameWord(t, word) : !has(t)).length;
  bool get found => solved || shown.every((c) => c != null);
  bool get lost => wrong >= lives;

  /// Its characters, with null for a letter that is still to be found.
  List<String?> get shown => [
        for (final c in word.split(''))
          if (plainLetters(c).split('').every((p) => !alphabet.contains(p) || tried.contains(p))) c.toUpperCase() else null,
      ];

  /// Null when it was tried before, or isn't a guess.
  Hangman? guess(String what) {
    final said = plainLetters(what.trim());
    if (said.isEmpty || said.length > longest || tried.contains(said) || said.length == 1 && !alphabet.contains(said)) return null;
    return Hangman(word, [...tried, said], solved || said.length > 1 && sameWord(said, word));
  }
}

/// A line drawn with a finger. Points are from 0 to 255 both ways.
class Stroke {
  const Stroke(this.colour, this.width, this.points);

  /// In [Sketch.colours], and [Sketch.widths].
  final int colour, width;
  final List<Point<int>> points;
}

/// A drawing, small enough to go in a message.
class Sketch {
  const Sketch(this.strokes);
  final List<Stroke> strokes;

  static const colours = [0xFF1D1B20, 0xFFD32F2F, 0xFFF57C00, 0xFFFBC02D, 0xFF388E3C, 0xFF1976D2, 0xFF7B1FA2, 0xFF6D4C41, 0xFFFFFFFF];
  static const widths = [3.0, 7.0, 16.0];

  /// More than this doesn't fit.
  static const most = 12000;
  int get points => strokes.fold(0, (n, s) => n + s.points.length);

  String get text => base64Url.encode([
        for (final s in strokes) ...[
          s.colour << 4 | s.width,
          s.points.length >> 8,
          s.points.length & 0xFF,
          for (final p in s.points) ...[p.x, p.y],
        ],
      ]).replaceAll('=', '');

  static Sketch? parse(String text) {
    final Uint8List bytes;
    try {
      bytes = base64Url.decode(base64Url.normalize(text));
    } on FormatException {
      return null;
    }
    final strokes = <Stroke>[];
    for (var i = 0; i < bytes.length;) {
      if (i + 3 > bytes.length) return null;
      final colour = bytes[i] >> 4, width = bytes[i] & 0xF, n = bytes[i + 1] << 8 | bytes[i + 2];
      i += 3;
      if (colour >= colours.length || width >= widths.length || n == 0 || i + 2 * n > bytes.length) return null;
      strokes.add(Stroke(colour, width, [for (var p = i; p < i + 2 * n; p += 2) Point(bytes[p], bytes[p + 1])]));
      i += 2 * n;
    }
    return strokes.isEmpty ? null : Sketch(strokes);
  }
}

/// Draw and guess: the others say what it is.
class Drawing {
  const Drawing(this.word, this.sketch, [this.tried = const []]);
  final String word;
  final Sketch sketch;
  final List<String> tried;

  static const longest = 40;

  bool get found => tried.isNotEmpty && sameWord(tried.last, word);

  Drawing? guess(String what) {
    final said = what.trim();
    if (said.isEmpty || said.length > longest || tried.any((t) => sameWord(t, said))) return null;
    return Drawing(word, sketch, [...tried, said]);
  }
}

/// Things to draw, when nothing comes to mind.
const thingsToDraw = {
  Level.easy: [
    'Cat', 'Snail', 'Butterfly', 'House', 'Tent', 'Island', 'Mountain', 'Rainbow', 'Snowman', 'Pizza', 'Ice cream', //
    'Banana', 'Carrot', 'Egg', 'Umbrella', 'Glasses', 'Clock', 'Key', 'Candle', 'Ladder', 'Ghost', 'King', //
    'Baby', 'Tree', 'Flower', 'Cactus', 'Leaf', 'Sun', 'Moon', 'Cloud', 'Lightning', 'Football', 'Kite', //
    'Balloon', 'Crown', 'Present', 'Bed', 'Chair', 'Lamp', 'Sock', 'Hat', 'Shoe', 'Mushroom', 'Cheese', //
    'Shooting star', 'Anchor', 'Swing', 'Hammer', 'Scissors', //
  ],
  Level.medium: [
    'Dog', 'Elephant', 'Giraffe', 'Penguin', 'Octopus', 'Hedgehog', 'Shark', 'Dragon', 'Unicorn', 'Dinosaur', 'Castle', //
    'Lighthouse', 'Bridge', 'Windmill', 'Igloo', 'Volcano', 'Waterfall', 'Bicycle', 'Train', 'Rocket', 'Submarine', 'Tractor', //
    'Sailing boat', 'Hot air balloon', 'Helicopter', 'Fire engine', 'Skateboard', 'Pineapple', 'Croissant', 'Birthday cake', 'Coffee', 'Popcorn', 'Guitar', //
    'Trumpet', 'Piano', 'Drum', 'Camera', 'Telephone', 'Robot', 'Pirate', 'Witch', 'Mermaid', 'Astronaut', 'Vampire', //
    'Cowboy', 'Clown', 'Angel', 'Chef', 'Knight', 'Scarecrow', 'Treasure', 'Toothbrush', 'Bathtub', 'Backpack', 'Spider web', //
    'Roller coaster', //
  ],
  Level.hard: [
    'Traffic jam', 'Homework', 'Sunburn', 'Jet lag', 'Hide and seek', 'Lost luggage', 'Time travel', 'Sleepwalker', 'First date', 'Karaoke', 'Haunted house', //
    'Power cut', 'Hiccups', 'Treasure map', 'Black hole', 'Tug of war', 'Marathon', 'Bank robbery', 'Invisible man', 'Earthquake', 'Magician', 'Nightmare', //
    'Snowball fight', 'Window cleaner', 'Flea market', 'Seasick', 'Toothache', 'Echo', 'Gravity', 'Flying carpet', 'Message in a bottle', 'Queue', 'Alarm clock', //
    'Lucky charm', //
  ],
};
