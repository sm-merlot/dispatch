import 'table.dart';

/// Connect the dots: whoever draws the last line of a box gets it.
///
/// A line is a number: first those that lie, as they are read, then those that
/// stand.
class Dots extends Round {
  Dots._(this.setup, this.lines, this.boxes, this.scores, this.turn, this.out, this.last, this.closed);

  factory Dots.deal(Setup setup, int players) {
    final n = sideOf(setup);
    return Dots._(setup, List.filled(2 * n * (n + 1), null), List.filled(n * n, null), List.filled(players, 0), Dice(setup.seed).next(players), const {}, null, const []);
  }

  /// The choices: how many boxes a side has, and whether closing one gives
  /// another turn.
  static const size = 'size', again = 'again';
  static int sideOf(Setup setup) => (setup.choices[size] ?? 5).clamp(2, 7);

  final Setup setup;
  int get side => sideOf(setup);

  /// Who drew each line, and who has each box.
  final List<int?> lines, boxes;
  @override
  final List<int> scores;
  @override
  final int turn;
  @override
  final Set<int> out;

  /// The line drawn last, and the boxes it closed.
  final int? last;
  final List<int> closed;

  @override
  late final ({int? winner})? end = boxes.contains(null) ? null : (winner: leader(scores, out));

  static String nameOf(int line) => '$line';

  int lying(int x, int y) => y * side + x;
  int standing(int x, int y) => side * (side + 1) + y * (side + 1) + x;

  /// The four lines around a box.
  List<int> around(int box) {
    final x = box % side, y = box ~/ side;
    return [lying(x, y), lying(x, y + 1), standing(x, y), standing(x + 1, y)];
  }

  int _after(int seat, Set<int> out) {
    var at = seat;
    do {
      at = (at + 1) % scores.length;
    } while (out.contains(at));
    return at;
  }

  @override
  Dots? play(int seat, String move) {
    final line = int.tryParse(move) ?? -1;
    if (end != null || seat != turn || line < 0 || line >= lines.length || lines[line] != null) return null;
    final now = [...lines]..[line] = seat;
    final closed = [for (var b = 0; b < boxes.length; b++) if (boxes[b] == null && around(b).contains(line) && around(b).every((l) => now[l] != null)) b];
    return Dots._(
      setup, now, [for (final (b, who) in boxes.indexed) closed.contains(b) ? seat : who], [...scores]..[seat] += closed.length,
      closed.isNotEmpty && setup.on(again, or: true) ? seat : _after(seat, out), out, line, closed,
    );
  }

  @override
  Dots leave(int seat) {
    final gone = {...out, seat};
    return Dots._(setup, lines, boxes, scores, turn == seat ? _after(seat, gone) : turn, gone, last, const []);
  }
}
