import 'table.dart';

/// The letters of a language: how many there are of each, and what they count.
enum Letters {
  english('en', 'A9:1 B2:4 C3:4 D4:2 E12:1 F2:4 G3:3 H3:3 I8:1 J1:9 K1:5 L4:2 M3:3 N6:1 O7:1 P2:3 Q1:10 R6:1 S5:1 T7:1 U4:2 V2:5 W2:4 X1:8 Y2:4 Z1:10'),
  french('fr', 'A9:1 B2:4 C3:3 D3:2 E15:1 F2:4 G2:3 H2:4 I8:1 J1:8 K1:10 L5:1 M3:2 N6:1 O6:1 P3:3 Q1:8 R7:1 S7:1 T6:1 U6:1 V2:4 W1:10 X1:9 Y1:9 Z1:9');

  const Letters(this.code, this._letters);
  final String code, _letters;

  static const _blanks = 2;
  static final _part = RegExp(r'([A-Z])(\d+):(\d+)');

  /// All of them, [blank] too.
  List<String> get all => [
        for (final m in _part.allMatches(_letters)) ...List.filled(int.parse(m[2]!), m[1]!),
        ...List.filled(_blanks, blank),
      ];

  static final _worth = {for (final l in values) l: {for (final m in _part.allMatches(l._letters)) m[1]!: int.parse(m[3]!)}};
  int worth(String letter) => _worth[this]![letter] ?? 0;

  /// One that stands for any letter, and counts nothing.
  static const blank = '?';
}

/// A letter on the board.
typedef Tile = ({String letter, bool blank});

enum Square { plain, letter2, letter3, word2, word3 }

/// Why tiles can't lie like that.
enum Misplaced { line, gap, start, alone, taken, rack }

/// What tiles would bring, or [problem] when they can't go there.
typedef Laid = ({int points, List<String> words, Misplaced? problem});

/// Words that cross, on a board of 15 by 15. Cells count from 0, in rows.
class WordByWord extends Round {
  WordByWord._(this.setup, this.players, this.board, this.racks, this.bag, this.scores, this.turn, this.out, this.idle, this._chance, this.last, this.end);

  factory WordByWord.deal(Setup setup, int players) {
    final dice = Dice(setup.seed);
    final bag = lettersOf(setup).all;
    dice.shuffle(bag);
    final racks = [for (var i = 0; i < players; i++) _draw(bag, size)];
    return WordByWord._(setup, players, const {}, racks, bag, List.filled(players, 0), dice.next(players), const {}, 0, dice.state, null, null);
  }

  /// The choices: which letters and words, whether words have to be in the
  /// list, and the points for all seven tiles at once.
  static const language = 'words', check = 'check', bonus = 'bonus';
  static Letters lettersOf(Setup setup) => Letters.values[(setup.choices[language] ?? 0).clamp(0, Letters.values.length - 1)];

  static const side = 15, size = 7, middle = 112, allSeven = 50;
  static const pass = 'pass', _swap = 'swap-';

  final Setup setup;
  final int players;
  final Map<int, Tile> board;

  /// What each has. The bag is drawn from its end.
  final List<List<String>> racks;
  final List<String> bag;
  @override
  final List<int> scores;
  @override
  final int turn;
  @override
  final Set<int> out;

  /// Turns in a row in which nobody laid a word.
  final int idle;
  final int _chance;

  /// The move before: no words when somebody passed, or swapped so many.
  final ({int seat, int points, List<String> words, Set<int> cells, int swapped})? last;
  @override
  final ({int? winner})? end;

  Letters get letters => lettersOf(setup);
  bool get checks => setup.on(check, or: true);

  static List<String> _draw(List<String> bag, int most) => [for (var i = 0; i < most && bag.isNotEmpty; i++) bag.removeLast()];

  /// By how far a cell is from the middle, the longer way first.
  static const _squares = {
    (0, 0): Square.word2, (5, 5): Square.word2, (6, 6): Square.word2, (4, 1): Square.word2, //
    (7, 4): Square.word3,
    (2, 2): Square.letter3, (5, 2): Square.letter3, (7, 7): Square.letter3,
    (3, 0): Square.letter2, (7, 1): Square.letter2, (6, 3): Square.letter2, (4, 4): Square.letter2,
  };
  static Square squareAt(int cell) {
    final x = (cell % side - 7).abs(), y = (cell ~/ side - 7).abs();
    return _squares[x > y ? (x, y) : (y, x)] ?? Square.plain;
  }

  static String nameOf(int cell) => '${String.fromCharCode(97 + cell % side)}${cell ~/ side + 1}';

  /// The move that lays these.
  static String lay(Map<int, Tile> tiles) => [for (final MapEntry(:key, :value) in tiles.entries) '${nameOf(key)}${value.blank ? '*' : ''}${value.letter}'].join('.');
  static String swap(Iterable<String> tiles) => '$_swap${tiles.join()}';

  static final _laid = RegExp(r'^([a-o])(\d{1,2})(\*?)([A-Z])$');
  static Map<int, Tile>? _read(String move) {
    final tiles = <int, Tile>{};
    for (final part in move.split('.')) {
      final m = _laid.firstMatch(part);
      final row = m == null ? 0 : int.parse(m[2]!);
      if (row < 1 || row > side) return null;
      final cell = (row - 1) * side + m![1]!.codeUnitAt(0) - 97;
      if (tiles.containsKey(cell)) return null;
      tiles[cell] = (letter: m[4]!, blank: m[3]!.isNotEmpty);
    }
    return tiles;
  }

  /// [rack] without [tiles], or null when they are not all in it.
  static List<String>? _without(List<String> rack, Iterable<String> tiles) {
    final left = [...rack];
    return tiles.every(left.remove) ? left : null;
  }

  /// What it is to lay these, whether or not the words exist.
  Laid tryOut(Map<int, Tile> tiles) {
    Laid no(Misplaced why) => (points: 0, words: const [], problem: why);
    if (tiles.keys.any(board.containsKey)) return no(Misplaced.taken);
    final rows = {for (final c in tiles.keys) c ~/ side}, columns = {for (final c in tiles.keys) c % side};
    if (tiles.isEmpty || rows.length > 1 && columns.length > 1) return no(Misplaced.line);
    final all = {...board, ...tiles};

    /// The cells of the word through [cell].
    List<int> through(int cell, {required bool across}) {
      final step = across ? 1 : side;
      bool joined(int c) => c >= 0 && c < side * side && (!across || c ~/ side == cell ~/ side) && all.containsKey(c);
      var from = cell;
      while (joined(from - step)) {
        from -= step;
      }
      return [for (var c = from; joined(c); c += step) c];
    }

    final first = tiles.keys.first;
    final across = rows.length == 1 && (columns.length > 1 || through(first, across: true).length > 1);
    final main = through(first, across: across);
    if (!tiles.keys.every(main.contains)) return no(Misplaced.gap);
    final words = [main, for (final c in tiles.keys) through(c, across: !across)].where((w) => w.length > 1).toList();
    if (board.isEmpty) {
      if (!tiles.containsKey(middle) || tiles.length < 2) return no(Misplaced.start);
    } else if (!words.any((w) => w.any(board.containsKey))) {
      return no(Misplaced.alone);
    }
    var points = tiles.length == size && setup.on(bonus, or: true) ? allSeven : 0;
    for (final word in words) {
      var sum = 0, times = 1;
      for (final c in word) {
        final tile = all[c]!;
        final worth = tile.blank ? 0 : letters.worth(tile.letter);
        // A square counts once, for who covers it.
        final square = tiles.containsKey(c) ? squareAt(c) : Square.plain;
        sum += worth * switch (square) { Square.letter2 => 2, Square.letter3 => 3, _ => 1 };
        times *= switch (square) { Square.word2 => 2, Square.word3 => 3, _ => 1 };
      }
      points += sum * times;
    }
    return (points: points, words: [for (final w in words) [for (final c in w) all[c]!.letter].join()], problem: null);
  }

  int _after(int seat, Set<int> out) {
    var next = seat;
    do {
      next = (next + 1) % players;
    } while (out.contains(next));
    return next;
  }

  @override
  WordByWord? play(int seat, String move) {
    if (end != null || seat != turn) return null;
    final rack = racks[seat], bag = [...this.bag];
    if (move == pass || move.startsWith(_swap)) {
      final given = move == pass ? const <String>[] : move.substring(_swap.length).split('');
      final left = _without(rack, given);
      if (left == null || move != pass && given.isEmpty || given.length > bag.length) return null;
      final dice = Dice(_chance);
      final now = [...left, ..._draw(bag, given.length)];
      bag.addAll(given);
      if (given.isNotEmpty) dice.shuffle(bag);
      final done = idle + 1 >= 2 * (players - out.length);
      return _next(seat, board, now, bag, scores, idle + 1, dice.state, (seat: seat, points: 0, words: const [], cells: const {}, swapped: given.length), done: done);
    }
    final tiles = _read(move);
    if (tiles == null) return null;
    final left = _without(rack, [for (final t in tiles.values) t.blank ? Letters.blank : t.letter]);
    if (left == null) return null;
    final laid = tryOut(tiles);
    if (laid.problem != null) return null;
    final now = [...left, ..._draw(bag, tiles.length)];
    final sums = [...scores]..[seat] += laid.points;
    return _next(seat, {...board, ...tiles}, now, bag, sums, 0, _chance,
        (seat: seat, points: laid.points, words: laid.words, cells: tiles.keys.toSet(), swapped: 0), done: now.isEmpty);
  }

  WordByWord _next(int seat, Map<int, Tile> board, List<String> rack, List<String> bag, List<int> scores, int idle, int chance,
      ({int seat, int points, List<String> words, Set<int> cells, int swapped}) last, {required bool done}) {
    final racks = [...this.racks]..[seat] = rack;
    ({int? winner})? end;
    var sums = scores;
    if (done) {
      // What is left counts against who has it, and for who has none left.
      final rest = [for (final r in racks) r.fold(0, (n, t) => n + letters.worth(t))];
      sums = [for (var i = 0; i < players; i++) scores[i] - rest[i] + (racks[i].isEmpty && i == seat ? rest.fold(0, (a, b) => a + b) : 0)];
      final among = [for (var i = 0; i < players; i++) if (!out.contains(i)) i]..sort((a, b) => sums[b].compareTo(sums[a]));
      end = (winner: sums[among[0]] == sums[among[1]] ? null : among[0]);
    }
    return WordByWord._(setup, players, board, racks, bag, sums, _after(seat, out), out, idle, chance, last, end);
  }

  @override
  WordByWord leave(int seat) {
    final gone = {...out, seat};
    final bag = [...this.bag, ...racks[seat]];
    final dice = Dice(_chance)..shuffle(bag);
    return WordByWord._(setup, players, board, [...racks]..[seat] = const [], bag, scores, turn == seat ? _after(seat, gone) : turn, gone, 0, dice.state, last, null);
  }
}
