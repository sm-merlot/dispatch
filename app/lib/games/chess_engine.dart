import 'dart:math';

import 'chess.dart';

/// Looks some moves ahead in chess. The moves it may choose from come from
/// [Chess]; what follows them it plays on a board of its own, where castling and
/// taking a pawn that went by are left out.
///
/// The board is ten wide with an edge around, so that no piece leaves it. White
/// is positive. What a piece is worth is in hundredths of a pawn.
class ChessEngine {
  ChessEngine({this.budget, this.most});

  /// It stops after this, with the best up to then.
  final Duration? budget;

  /// Or after this many positions, which is the same on every machine.
  final int? most;

  static const _edge = 99, _mate = 100000, _deepest = 40;
  static const _kinds = ' pnbrqk';
  static const _worth = [0, 100, 320, 330, 500, 900, 20000];
  static const _ways = [
    <int>[],
    <int>[],
    [-21, -19, -12, -8, 8, 12, 19, 21],
    [-11, -9, 9, 11],
    [-10, -1, 1, 10],
    [-11, -10, -9, -1, 1, 9, 10, 11],
    [-11, -10, -9, -1, 1, 9, 10, 11],
  ];

  /// What a square adds, as white sees the board. The last one is for a king
  /// when few pieces are left.
  static const _places = [
    <int>[],
    [
      0, 0, 0, 0, 0, 0, 0, 0, 50, 50, 50, 50, 50, 50, 50, 50, 10, 10, 20, 30, 30, 20, 10, 10, 5, 5, 10, 25, 25, 10, 5, 5, //
      0, 0, 0, 20, 20, 0, 0, 0, 5, -5, -10, 0, 0, -10, -5, 5, 5, 10, 10, -20, -20, 10, 10, 5, 0, 0, 0, 0, 0, 0, 0, 0,
    ],
    [
      -50, -40, -30, -30, -30, -30, -40, -50, -40, -20, 0, 0, 0, 0, -20, -40, -30, 0, 10, 15, 15, 10, 0, -30, -30, 5, 15, 20, 20, 15, 5, -30, //
      -30, 0, 15, 20, 20, 15, 0, -30, -30, 5, 10, 15, 15, 10, 5, -30, -40, -20, 0, 5, 5, 0, -20, -40, -50, -40, -30, -30, -30, -30, -40, -50,
    ],
    [
      -20, -10, -10, -10, -10, -10, -10, -20, -10, 0, 0, 0, 0, 0, 0, -10, -10, 0, 5, 10, 10, 5, 0, -10, -10, 5, 5, 10, 10, 5, 5, -10, //
      -10, 0, 10, 10, 10, 10, 0, -10, -10, 10, 10, 10, 10, 10, 10, -10, -10, 5, 0, 0, 0, 0, 5, -10, -20, -10, -10, -10, -10, -10, -10, -20,
    ],
    [
      0, 0, 0, 0, 0, 0, 0, 0, 5, 10, 10, 10, 10, 10, 10, 5, -5, 0, 0, 0, 0, 0, 0, -5, -5, 0, 0, 0, 0, 0, 0, -5, //
      -5, 0, 0, 0, 0, 0, 0, -5, -5, 0, 0, 0, 0, 0, 0, -5, -5, 0, 0, 0, 0, 0, 0, -5, 0, 0, 0, 5, 5, 0, 0, 0,
    ],
    [
      -20, -10, -10, -5, -5, -10, -10, -20, -10, 0, 0, 0, 0, 0, 0, -10, -10, 0, 5, 5, 5, 5, 0, -10, -5, 0, 5, 5, 5, 5, 0, -5, //
      0, 0, 5, 5, 5, 5, 0, -5, -10, 5, 5, 5, 5, 5, 0, -10, -10, 0, 5, 0, 0, 0, 0, -10, -20, -10, -10, -5, -5, -10, -10, -20,
    ],
    [
      -30, -40, -40, -50, -50, -40, -40, -30, -30, -40, -40, -50, -50, -40, -40, -30, -30, -40, -40, -50, -50, -40, -40, -30, -30, -40, -40, -50, -50, -40, -40, -30, //
      -20, -30, -30, -40, -40, -30, -30, -20, -10, -20, -20, -20, -20, -20, -20, -10, 20, 20, 0, 0, 0, 0, 20, 20, 20, 30, 10, 0, 0, 10, 30, 20,
    ],
    [
      -50, -40, -30, -20, -20, -30, -40, -50, -30, -20, -10, 0, 0, -10, -20, -30, -30, -10, 20, 30, 30, 20, -10, -30, -30, -10, 30, 40, 40, 30, -10, -30, //
      -30, -10, 30, 40, 40, 30, -10, -30, -30, -10, 20, 30, 30, 20, -10, -30, -30, -30, 0, 0, 0, 0, -30, -30, -50, -30, -30, -30, -30, -30, -30, -50,
    ],
  ];

  static int _cell(int square) => 21 + square ~/ 8 * 10 + square % 8;
  static int _square(int cell) => (cell ~/ 10 - 2) * 8 + cell % 10 - 1;

  final _board = List.filled(120, _edge);
  final _history = List.filled(120 * 120, 0);
  final _killers = List.filled(_deepest + 40, 0);
  final _watch = Stopwatch();
  int _nodes = 0;
  bool _late = false;

  void _set(Chess chess) {
    for (final (i, p) in chess.board.indexed) {
      final kind = p.isEmpty ? 0 : _kinds.indexOf(p.toLowerCase());
      _board[_cell(i)] = p.isEmpty || p == p.toUpperCase() ? kind : -kind;
    }
  }

  /// How good each move is for who makes it, the best first, looking [depth]
  /// moves ahead and then until nothing is taken any more ([calm]). All are
  /// exact with [exact], or else only the first.
  List<({String move, int score})> rate(Chess chess, {required int depth, bool calm = true, bool exact = true, Random? random}) {
    _watch
      ..reset()
      ..start();
    _late = false;
    _nodes = 0;
    _history.fillRange(0, _history.length, 0);
    _killers.fillRange(0, _killers.length, 0);
    var all = [for (final m in [...chess.allowed]..shuffle(random)) (move: m, score: 0)];
    final after = {for (final (:move, score: _) in all) move: chess.play(move)!};
    for (var d = 1; d <= min(depth, _deepest); d++) {
      final now = <({String move, int score})>[];
      var best = -_mate * 2;
      for (final (:move, score: _) in all) {
        final next = after[move]!;
        int score;
        if (next.end case final end?) {
          score = end.winner == null ? 0 : _mate;
        } else if (next.repeated) {
          // It could go on like that for ever.
          score = 0;
        } else {
          _set(next);
          score = -_search(next.turn == 0 ? 1 : -1, d - 1, -_mate * 2, exact ? _mate * 2 : -best, 1, calm);
        }
        if (_late) break;
        // Then it is only known to be no better than the best, which is not to
        // look like as good.
        if (!exact && score <= best) score = best - 1;
        now.add((move: move, score: score));
        best = max(best, score);
      }
      // One that was not looked at to the end tells nothing, but the best comes
      // first: when there is a better one so far, it is that.
      final done = {for (final n in now) n.move};
      if (_late && now.isEmpty) break;
      now.sort((a, b) => b.score.compareTo(a.score));
      all = [...now, for (final m in all) if (!done.contains(m.move)) m];
      if (_late || now.first.score >= _mate - _deepest) break;
    }
    _watch.stop();
    return all;
  }

  /// What the side to move could win at once, in pieces.
  int threat(Chess chess) {
    _late = false;
    _set(chess);
    final side = chess.turn == 0 ? 1 : -1;
    return _swaps(side, -_mate, _mate) - _material(side);
  }

  int _material(int side) {
    var sum = 0;
    for (var c = 21; c < 99; c++) {
      final p = _board[c];
      if (p != 0 && p != _edge) sum += p > 0 ? _worth[p] : -_worth[-p];
    }
    return sum * side;
  }

  /// Only taking, and only counting pieces.
  int _swaps(int side, int alpha, int beta) {
    final still = _material(side);
    if (still >= beta) return still;
    var low = max(alpha, still);
    for (final m in _moves(side, taking: true)..sort((a, b) => _gain(b).compareTo(_gain(a)))) {
      final from = m ~/ 120, to = m % 120, taken = _board[to], piece = _board[from];
      if (taken.abs() == 6) return _mate;
      _board[to] = _made(piece, to);
      _board[from] = 0;
      final score = -_swaps(-side, -beta, -low);
      _board[from] = piece;
      _board[to] = taken;
      if (score >= beta) return score;
      low = max(low, score);
    }
    return low;
  }

  static int _made(int piece, int to) => piece == 1 && to < 30 ? 5 : piece == -1 && to > 90 ? -5 : piece;
  int _gain(int m) => _worth[_board[m % 120].abs()] * 16 - _worth[_board[m ~/ 120].abs()] ~/ 16;

  int _value(int side) {
    var sum = 0, heavy = 0, white = 0, black = 0, whiteBishops = 0, blackBishops = 0;
    for (var c = 21; c < 99; c++) {
      final p = _board[c];
      if (p == 0 || p == _edge) continue;
      final kind = p.abs(), i = _square(c);
      if (kind > 1 && kind < 6) heavy += _worth[kind];
      if (kind == 6) {
        p > 0 ? white = i : black = i ^ 56;
        continue;
      }
      if (kind == 3) p > 0 ? whiteBishops++ : blackBishops++;
      sum += p > 0 ? _worth[kind] + _places[kind][i] : -_worth[kind] - _places[kind][i ^ 56];
    }
    if (whiteBishops > 1) sum += 30;
    if (blackBishops > 1) sum -= 30;
    final king = heavy <= 2600 ? 7 : 6;
    sum += _places[king][white] - _places[king][black];
    // To win with few pieces, the other king has to be driven to the edge.
    if (heavy <= 1400 && sum.abs() > 300) {
      int out(int i) => max(3 - i % 8, i % 8 - 4) + max(3 - i ~/ 8, i ~/ 8 - 4);
      final theirs = black ^ 56, near = 14 - (white % 8 - theirs % 8).abs() - (white ~/ 8 - theirs ~/ 8).abs();
      sum += sum > 0 ? out(theirs) * 10 + near * 4 : -out(white) * 10 - near * 4;
    }
    return sum * side;
  }

  List<int> _moves(int side, {bool taking = false}) {
    final all = <int>[];
    for (var from = 21; from < 99; from++) {
      final p = _board[from] * side;
      if (p <= 0 || p > 6) continue;
      if (p == 1) {
        final up = -10 * side, one = from + up;
        for (final to in [one - 1, one + 1]) {
          if (_board[to] != _edge && _board[to] * side < 0) all.add(from * 120 + to);
        }
        final last = side > 0 ? one < 30 : one > 90;
        if (_board[one] == 0 && (!taking || last)) {
          all.add(from * 120 + one);
          if (!taking && (side > 0 ? from > 80 : from < 40) && _board[one + up] == 0) all.add(from * 120 + one + up);
        }
        continue;
      }
      for (final way in _ways[p]) {
        for (var to = from + way; _board[to] != _edge; to += way) {
          final there = _board[to] * side;
          if (there > 0) break;
          if (!taking || there < 0) all.add(from * 120 + to);
          if (there < 0 || p == 2 || p == 6) break;
        }
      }
    }
    return all;
  }

  bool _checked(int side) {
    final king = _board.indexOf(6 * side);
    if (king < 0) return true;
    for (final way in _ways[2]) {
      if (_board[king + way] == -2 * side) return true;
    }
    for (final to in [king - 10 * side - 1, king - 10 * side + 1]) {
      if (_board[to] == -side) return true;
    }
    for (final way in _ways[5]) {
      final straight = way.abs() == 1 || way.abs() == 10;
      var to = king + way;
      if (_board[to] == -6 * side) return true;
      while (_board[to] == 0) {
        to += way;
      }
      final p = _board[to] == _edge ? 0 : -_board[to] * side;
      if (p == 5 || p == (straight ? 4 : 3)) return true;
    }
    return false;
  }

  int _search(int side, int depth, int alpha, int beta, int ply, bool calm) {
    _nodes++;
    if (_nodes == most || budget != null && _nodes % 1024 == 0 && _watch.elapsed > budget!) _late = true;
    if (_late) return 0;
    final check = depth <= 0 && !calm ? false : _checked(side);
    // One more when in check, so that a mate isn't missed.
    if (check && ply < _deepest) depth++;
    if (depth <= 0) return calm ? _quiet(side, alpha, beta) : _value(side);
    // When it stands well even without a move, there is no need to look closer.
    if (!check && depth >= 3 && beta < _mate - 200 && _value(side) >= beta) {
      if (-_search(-side, depth - 3, -beta, -beta + 1, ply + 1, calm) >= beta) return beta;
    }
    final killer = _killers[ply];
    int order(int m) => _board[m % 120] != 0 ? 1 << 30 | _gain(m) : m == killer ? 1 << 29 : _history[m];
    final moves = _moves(side), orders = {for (final m in moves) m: order(m)};
    moves.sort((a, b) => orders[b]! - orders[a]!);
    var low = alpha, any = false;
    for (final m in moves) {
      final from = m ~/ 120, to = m % 120, taken = _board[to], piece = _board[from];
      _board[to] = _made(piece, to);
      _board[from] = 0;
      final legal = !_checked(side);
      var score = 0;
      if (legal) {
        // The first is likely the best: of the others that is only to be shown.
        if (any) score = -_search(-side, depth - 1, -low - 1, -low, ply + 1, calm);
        if (!any || score > low && score < beta) score = -_search(-side, depth - 1, -beta, -low, ply + 1, calm);
      }
      _board[from] = piece;
      _board[to] = taken;
      if (_late) return 0;
      if (!legal) continue;
      any = true;
      if (score > low) low = score;
      if (low >= beta) {
        if (taken == 0) {
          _killers[ply] = m;
          _history[m] = min(_history[m] + depth * depth, 1 << 28);
        }
        return low;
      }
    }
    // The sooner the better.
    return any ? low : check ? ply - _mate : 0;
  }

  int _quiet(int side, int alpha, int beta) {
    final still = _value(side);
    if (still >= beta) return still;
    var low = max(alpha, still);
    for (final m in _moves(side, taking: true)..sort((a, b) => _gain(b) - _gain(a))) {
      final from = m ~/ 120, to = m % 120, taken = _board[to], piece = _board[from];
      if (taken.abs() == 6) return _mate - _deepest;
      if (still + _worth[taken.abs()] + 200 < low && piece.abs() != 1) continue;
      _board[to] = _made(piece, to);
      _board[from] = 0;
      final score = -_quiet(-side, -beta, -low);
      _board[from] = piece;
      _board[to] = taken;
      if (score >= beta) return score;
      low = max(low, score);
    }
    return low;
  }
}
