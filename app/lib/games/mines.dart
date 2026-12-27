import 'dart:math';

import 'game.dart' show Level;

/// Minesweeper. The mines are laid after the first tap, away from it.
class Mines {
  Mines(this.level, {Random? random}) : _random = random ?? Random();

  final Level level;
  final Random _random;

  int get width => switch (level) { Level.easy => 8, Level.medium => 10, Level.hard => 12 };
  int get height => switch (level) { Level.easy => 10, Level.medium => 14, Level.hard => 18 };
  int get count => switch (level) { Level.easy => 10, Level.medium => 23, Level.hard => 42 };

  Set<int> mines = {};
  final open = <int>{}, flags = <int>{};

  /// The mine that was hit.
  int? hit;

  bool get begun => mines.isNotEmpty;
  bool get won => begun && hit == null && open.length == width * height - count;
  bool get over => hit != null || won;

  Iterable<int> around(int cell) sync* {
    final x = cell % width, y = cell ~/ width;
    for (var v = max(0, y - 1); v <= min(height - 1, y + 1); v++) {
      for (var u = max(0, x - 1); u <= min(width - 1, x + 1); u++) {
        if (u != x || v != y) yield v * width + u;
      }
    }
  }

  int near(int cell) => around(cell).where(mines.contains).length;

  void flag(int cell) {
    if (over || open.contains(cell)) return;
    if (!flags.remove(cell)) flags.add(cell);
  }

  /// Opens a cell. On an open one with as many flags around as it says, all the
  /// others around it.
  void tap(int cell) {
    if (over || flags.contains(cell)) return;
    if (!begun) {
      final safe = {cell, ...around(cell)};
      mines = ([for (var c = 0; c < width * height; c++) if (!safe.contains(c)) c]..shuffle(_random)).take(count).toSet();
    }
    if (open.contains(cell)) {
      if (around(cell).where(flags.contains).length == near(cell)) [for (final c in around(cell)) if (!flags.contains(c)) c].forEach(_open);
    } else {
      _open(cell);
    }
  }

  void _open(int cell) {
    final next = [cell];
    while (next.isNotEmpty && hit == null) {
      final c = next.removeLast();
      if (flags.contains(c) || !open.add(c)) continue;
      if (mines.contains(c)) {
        open.remove(c);
        hit = c;
      } else if (near(c) == 0) {
        next.addAll(around(c));
      }
    }
  }
}
