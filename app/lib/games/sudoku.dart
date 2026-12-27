import 'dart:convert';

import 'game.dart' show Level;
import 'table.dart' show Dice, Setup;

/// Sudoku. With the same seed it is the same everywhere, so what [_make] does
/// has to stay, or friends have different ones on the same day.
class Sudoku {
  Sudoku._(this.level, this.day, this.given, this.solution, this.cells, this.notes, this.seconds);

  /// [day]: the one that is the same for everybody.
  factory Sudoku.fresh(Level level, {int? day}) {
    final (given, solution) = _make(level, Dice(day == null ? Setup.newSeed() : (day.abs() * 69621 + 7) % 0x7ffffffe + 1));
    return Sudoku._(level, day, given, solution, [...given], List.filled(81, 0), 0);
  }

  final Level level;
  final int? day;

  /// What was there from the start, 0 for an empty cell.
  final List<int> given, solution, cells;

  /// Small numbers, a bit for each.
  final List<int> notes;
  int seconds;

  bool get won => [for (var i = 0; i < 81; i++) cells[i] == solution[i]].every((r) => r);

  static Sudoku? read(String? kept) {
    if (kept == null) return null;
    final m = jsonDecode(kept) as Map<String, Object?>;
    List<int> ints(String key) => (m[key]! as List).cast<int>().toList();
    return Sudoku._(Level.values.byName(m['level']! as String), m['day'] as int?, ints('given'), ints('solution'), ints('cells'), ints('notes'), m['seconds']! as int);
  }

  String get text => jsonEncode({'level': level.name, 'day': day, 'given': given, 'solution': solution, 'cells': cells, 'notes': notes, 'seconds': seconds});

  static int _box(int cell) => cell ~/ 27 * 3 + cell % 9 ~/ 3;
  static bool sees(int a, int b) => a != b && (a ~/ 9 == b ~/ 9 || a % 9 == b % 9 || _box(a) == _box(b));

  /// Another of the same is in sight.
  bool clashes(int cell) => cells[cell] != 0 && [for (var o = 0; o < 81; o++) o].any((o) => cells[o] == cells[cell] && sees(o, cell));

  /// Writes [number], or takes it away when it is there already.
  void put(int cell, int number) {
    if (given[cell] != 0) return;
    cells[cell] = cells[cell] == number ? 0 : number;
    if (cells[cell] == 0) return;
    notes[cell] = 0;
    // They can't be there any more.
    for (var o = 0; o < 81; o++) {
      if (sees(o, cell)) notes[o] &= ~(1 << number);
    }
  }

  void note(int cell, int number) {
    if (cells[cell] == 0) notes[cell] ^= 1 << number;
  }

  void clear(int cell) {
    if (given[cell] != 0) return;
    cells[cell] = 0;
    notes[cell] = 0;
  }

  bool full(int number) => cells.where((c) => c == number).length == 9;

  static (List<int>, List<int>) _make(Level level, Dice dice) {
    final solution = List.filled(81, 0);
    _solve(solution, 1, dice);
    final given = [...solution], order = [for (var i = 0; i < 41; i++) i];
    dice.shuffle(order);
    var left = 81;
    final least = switch (level) { Level.easy => 42, Level.medium => 34, Level.hard => 27 };
    // Always two that lie opposite, which looks better.
    for (final cell in order) {
      if (left <= least) break;
      final two = {cell, 80 - cell};
      for (final c in two) {
        given[c] = 0;
      }
      if (_solve([...given], 2, null) == 1) {
        left -= two.length;
      } else {
        for (final c in two) {
          given[c] = solution[c];
        }
      }
    }
    return (given, solution);
  }

  /// Fills [cells], and tells in how many ways it can be done, up to [most].
  /// With [most] 1 it stays filled.
  static int _solve(List<int> cells, int most, Dice? dice) {
    final rows = List.filled(9, 0), columns = List.filled(9, 0), boxes = List.filled(9, 0);
    for (var i = 0; i < 81; i++) {
      final bit = cells[i] == 0 ? 0 : 1 << cells[i];
      rows[i ~/ 9] |= bit;
      columns[i % 9] |= bit;
      boxes[_box(i)] |= bit;
    }
    var found = 0;
    bool go() {
      // The cell with the fewest numbers that fit.
      var cell = -1, free = 0, fewest = 10;
      for (var i = 0; i < 81 && fewest > 1; i++) {
        if (cells[i] != 0) continue;
        final fits = 0x3fe & ~(rows[i ~/ 9] | columns[i % 9] | boxes[_box(i)]);
        var n = 0;
        for (var rest = fits; rest != 0; rest &= rest - 1) {
          n++;
        }
        if (n < fewest) (cell, free, fewest) = (i, fits, n);
      }
      if (cell < 0) return ++found >= most;
      final numbers = [for (var n = 1; n <= 9; n++) if (free & (1 << n) != 0) n];
      dice?.shuffle(numbers);
      for (final n in numbers) {
        final bit = 1 << n;
        cells[cell] = n;
        rows[cell ~/ 9] |= bit;
        columns[cell % 9] |= bit;
        boxes[_box(cell)] |= bit;
        if (go()) return true;
        cells[cell] = 0;
        rows[cell ~/ 9] &= ~bit;
        columns[cell % 9] &= ~bit;
        boxes[_box(cell)] &= ~bit;
      }
      return false;
    }

    go();
    return found;
  }
}
