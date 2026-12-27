import 'dart:math';

import 'merge.dart' show Way;

/// Snake, on a field with walls around it.
class Snake {
  Snake({Random? random}) : _random = random ?? Random() {
    _feed();
  }

  static const width = 15, height = 20;
  final Random _random;

  /// The head comes first.
  final body = [for (var i = 0; i < 4; i++) (x: 6 - i, y: 10)];
  late ({int x, int y}) food;
  bool over = false;
  int eaten = 0;
  Way way = Way.right;

  /// Turns that are still to come: two quick ones are both meant.
  final _turns = <Way>[];

  /// It gets faster and faster.
  Duration get pace => Duration(milliseconds: max(85, 190 - 3 * eaten));

  void turn(Way to) {
    final last = _turns.lastOrNull ?? way;
    const across = {Way.left, Way.right};
    if (across.contains(last) == across.contains(to) || _turns.length == 2) return;
    _turns.add(to);
  }

  void step() {
    if (over) return;
    if (_turns.isNotEmpty) way = _turns.removeAt(0);
    final (dx, dy) = switch (way) { Way.left => (-1, 0), Way.right => (1, 0), Way.up => (0, -1), Way.down => (0, 1) };
    final head = (x: body.first.x + dx, y: body.first.y + dy), eats = head == food;
    // Its end moves on, so there it can go.
    final rest = eats ? body : body.take(body.length - 1);
    if (head.x < 0 || head.y < 0 || head.x >= width || head.y >= height || rest.contains(head)) {
      over = true;
      return;
    }
    if (!eats) body.removeLast();
    body.insert(0, head);
    if (eats) {
      eaten++;
      _feed();
    }
  }

  void _feed() {
    final taken = body.toSet();
    final free = [for (var y = 0; y < height; y++) for (var x = 0; x < width; x++) if (!taken.contains((x: x, y: y))) (x: x, y: y)];
    if (free.isEmpty) {
      over = true;
    } else {
      food = free[_random.nextInt(free.length)];
    }
  }
}
