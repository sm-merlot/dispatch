import 'dart:convert';
import 'dart:math';

/// A tile of 2048. It keeps its [id] while it moves, so that one can see where
/// it goes.
typedef MergeTile = ({int id, int cell, int value});

enum Way { left, right, up, down }

/// 2048: all tiles go to one side, and two alike become one.
class Merge {
  Merge._(this.tiles, this.score, this._next);

  factory Merge.start([Random? random]) => Merge._(const [], 0, 0)._more(random)._more(random);

  static const side = 4, goal = 2048;

  final List<MergeTile> tiles;
  final int score, _next;

  static Merge? read(String? kept) {
    if (kept == null) return null;
    final said = jsonDecode(kept) as Map<String, Object?>;
    final cells = (said['cells']! as List).cast<int>();
    return Merge._([for (final (i, v) in cells.indexed) if (v > 0) (id: i, cell: i, value: v)], said['score']! as int, cells.length);
  }

  String get text => jsonEncode({'cells': [for (var c = 0; c < side * side; c++) at(c)?.value ?? 0], 'score': score});

  MergeTile? at(int cell) => tiles.where((t) => t.cell == cell).firstOrNull;
  int get highest => tiles.map((t) => t.value).fold(0, max);
  bool get stuck => Way.values.every((w) => _push(w) == null);

  Merge _more(Random? random) {
    final chance = random ?? Random();
    final free = [for (var c = 0; c < side * side; c++) if (at(c) == null) c];
    if (free.isEmpty) return this;
    return Merge._([...tiles, (id: _next, cell: free[chance.nextInt(free.length)], value: chance.nextInt(10) == 0 ? 4 : 2)], score, _next + 1);
  }

  /// Null when nothing moves.
  Merge? move(Way way, [Random? random]) => _push(way)?._more(random);

  Merge? _push(Way way) {
    final now = <MergeTile>[];
    var points = 0, next = _next;
    for (var line = 0; line < side; line++) {
      final cells = [
        for (var i = 0; i < side; i++)
          switch (way) { Way.left => line * side + i, Way.right => line * side + side - 1 - i, Way.up => i * side + line, Way.down => (side - 1 - i) * side + line },
      ];
      final row = [for (final c in cells) ?at(c)];
      for (var i = 0, to = 0; i < row.length; i++, to++) {
        final double = i + 1 < row.length && row[i].value == row[i + 1].value;
        now.add((id: double ? next++ : row[i].id, cell: cells[to], value: double ? row[i].value * 2 : row[i].value));
        if (double) {
          points += row[i].value * 2;
          i++;
        }
      }
    }
    final same = now.length == tiles.length && now.every((t) => at(t.cell)?.value == t.value);
    return same ? null : Merge._(now, score + points, next);
  }
}
