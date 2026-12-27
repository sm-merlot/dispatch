import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'game.dart' show Level;
import 'table.dart';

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

/// Something drawn, and what those who guess said it is.
class Drawing {
  const Drawing(this.by, this.level, this.word, this.sketch, this.tried);

  /// The seat of who drew it.
  final int by;
  final Level level;
  final String word;
  final Sketch sketch;

  /// By seat. Who passed has [passed] at the end.
  final List<List<String>> tried;

  static const longest = 40, passed = '';

  bool foundBy(int seat) => tried[seat].isNotEmpty && _close(tried[seat].last, word);
  bool get found => [for (var i = 0; i < tried.length; i++) i].any(foundBy);

  /// One slip is no reason to lose a guess, unless the word is short.
  static bool _close(String said, String word) {
    final a = _core(said), b = _core(word);
    if (a.isEmpty || a == b || b.length < 5 || (a.length - b.length).abs() > 1) return a.isNotEmpty && a == b;
    var from = 0;
    while (from < a.length && from < b.length && a[from] == b[from]) {
      from++;
    }
    var end = 0;
    while (end < min(a.length, b.length) - from && a[a.length - 1 - end] == b[b.length - 1 - end]) {
      end++;
    }
    final left = a.substring(from, a.length - end), right = b.substring(from, b.length - end);
    return max(left.length, right.length) <= 1 || left.length == 2 && left == right.split('').reversed.join();
  }
}

/// Draw and guess: one draws, the others each have some guesses, and then the
/// next one draws. The fewer guesses, the more points. Who draws gets points
/// too, more for a harder word, when somebody finds it.
class Drawings extends Round {
  Drawings._(this.setup, this.count, this.now, this.past, this.scores, this.out);
  factory Drawings.deal(Setup setup, int players) => Drawings._(setup, 0, null, const [], List.filled(players, 0), const {});

  /// The choices: how often everyone draws, and how many guesses there are.
  static const rounds = 'rounds', tries = 'tries';

  final Setup setup;
  int get ofRounds => (setup.choices[rounds] ?? 3).clamp(1, 9);
  int get ofTries => (setup.choices[tries] ?? 5).clamp(1, 9);

  /// How many were drawn before this one, also by those who left.
  final int count;

  /// Null while it is being drawn.
  final Drawing? now;

  /// Those before, the last one last.
  final List<Drawing> past;
  Drawing? get last => past.lastOrNull;
  @override
  final List<int> scores;
  @override
  final Set<int> out;

  /// From 1.
  int get round => count ~/ scores.length + 1;

  /// Everything says which drawing it is about.
  @override
  bool get together => true;
  @override
  int get turn => now == null ? count % scores.length : [for (var i = 0; i < scores.length; i++) if (canAct(i)) i].firstOrNull ?? 0;
  @override
  bool canAct(int seat) => end == null && !out.contains(seat) && (now == null ? seat == count % scores.length : seat != now!.by && !_done(now!, seat));
  bool _done(Drawing d, int seat) => d.foundBy(seat) || d.tried[seat].length >= ofTries || d.tried[seat].lastOrNull == Drawing.passed;
  int triesLeft(int seat) => ofTries - now!.tried[seat].length;

  @override
  ({int? winner})? get end => count >= ofRounds * scores.length ? (winner: leader(scores, out)) : null;

  /// Which points a seat got for [d].
  int pointsFor(Drawing d, int seat) => seat == d.by ? (d.found ? d.level.index + 1 : 0) : d.foundBy(seat) ? ofTries + 1 - d.tried[seat].length : 0;

  /// What there is to draw now, in English: the same when it is asked again.
  String wordFor(Level level) {
    final all = [...thingsToDraw[level]!];
    Dice(setup.seed).shuffle(all);
    return all[count % all.length];
  }

  String draws(Level level, String word, Sketch sketch) => '$count.${level.index}.${hideWord(word)}.${sketch.text}';
  String says(String guess) => '$count.${hideWord(guess.trim())}';
  String get passes => '$count';

  /// Whether a move is a new drawing.
  static bool isDrawing(String move) => move.split('.').length == 4;

  @override
  Drawings? play(int seat, String move) {
    final parts = move.split('.');
    if (!canAct(seat) || parts.first != '$count') return null;
    if (now case final d?) {
      if (parts.length > 2) return null;
      final said = parts.length == 1 ? Drawing.passed : showWord(parts[1])?.trim();
      if (said == null || said.length > Drawing.longest || parts.length == 2 && (_core(said).isEmpty || d.tried[seat].any((t) => sameWord(t, said)))) return null;
      return _next(Drawing(d.by, d.level, d.word, d.sketch, [for (final (i, t) in d.tried.indexed) i == seat ? [...t, said] : t]), out);
    }
    if (parts.length != 4) return null;
    final level = Level.values.where((l) => '${l.index}' == parts[1]).firstOrNull, word = showWord(parts[2])?.trim(), sketch = Sketch.parse(parts[3]);
    if (level == null || word == null || _core(word).isEmpty || word.length > Drawing.longest || sketch == null) return null;
    return Drawings._(setup, count, Drawing(seat, level, word, sketch, List.filled(scores.length, const [])), past, scores, out);
  }

  @override
  Drawings leave(int seat) => _next(now, {...out, seat});

  /// On to the next drawing, once nobody has anything left to do with [d].
  Drawings _next(Drawing? d, Set<int> out) {
    final all = scores.length;
    if (d != null && [for (var i = 0; i < all; i++) i].any((i) => i != d.by && !out.contains(i) && !_done(d, i))) return Drawings._(setup, count, d, past, scores, out);
    var next = d == null ? count : count + 1;
    while (next < ofRounds * all && out.contains(next % all)) {
      next++;
    }
    return Drawings._(setup, next, null, [...past, ?d], d == null ? scores : [for (final (i, s) in scores.indexed) s + pointsFor(d, i)], out);
  }
}

/// Things to draw.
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
