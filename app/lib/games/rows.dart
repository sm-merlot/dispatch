import 'position.dart';
import '../words/tr.dart';

/// Games in which so many of one's own in a row win.
abstract class Rows extends Position {
  Rows(this.cells, this.turn);
  final List<int?> cells;
  @override
  final int turn;

  int get width;
  int get height;
  int get goal;

  int? at(int x, int y) => x < 0 || y < 0 || x >= width || y >= height ? null : cells[y * width + x];

  /// The cells that won, for the player who did.
  late final List<int> won = _won();

  List<int> _won() {
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final who = at(x, y);
        if (who == null) continue;
        for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)]) {
          if ([for (var i = 1; i < goal; i++) at(x + i * dx, y + i * dy)].every((c) => c == who)) {
            return [for (var i = 0; i < goal; i++) (y + i * dy) * width + x + i * dx];
          }
        }
      }
    }
    return const [];
  }

  @override
  late final End? end = won.isNotEmpty
      ? (winner: cells[won.first], how: '')
      : cells.contains(null)
          ? null
          : (winner: null, how: tr('the board is full'));
}

/// The cells go from 1 to 9, as they are read.
class TicTacToe extends Rows {
  TicTacToe._(super.cells, super.turn);
  factory TicTacToe() => TicTacToe._(List.filled(9, null), 0);
  @override
  int get width => 3;
  @override
  int get height => 3;
  @override
  int get goal => 3;

  @override
  List<String> get allowed => [if (end == null) for (final (i, c) in cells.indexed) if (c == null) '${i + 1}'];

  @override
  TicTacToe? play(String move) {
    final i = (int.tryParse(move) ?? 0) - 1;
    if (end != null || i < 0 || i > 8 || cells[i] != null) return null;
    return TicTacToe._([...cells]..[i] = turn, 1 - turn);
  }
}

/// Four in a row. The columns go from a to g; the first row is on top.
class FourInARow extends Rows {
  FourInARow._(super.cells, super.turn, this.last);
  factory FourInARow() => FourInARow._(List.filled(42, null), 0, null);

  /// Where the last one fell.
  final int? last;
  @override
  int get width => 7;
  @override
  int get height => 6;
  @override
  int get goal => 4;

  @override
  List<String> get allowed => [if (end == null) for (var x = 0; x < 7; x++) if (at(x, 0) == null) String.fromCharCode(97 + x)];

  @override
  FourInARow? play(String move) {
    final x = move.length == 1 ? move.codeUnitAt(0) - 97 : -1;
    if (end != null || x < 0 || x > 6) return null;
    for (var y = 5; y >= 0; y--) {
      final i = y * 7 + x;
      if (cells[i] == null) return FourInARow._([...cells]..[i] = turn, 1 - turn, i);
    }
    return null;
  }
}
