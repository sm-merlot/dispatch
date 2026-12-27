import 'position.dart';
/// Chess. The board has a8 first and h1 last, with pieces as in FEN: white's
/// in capitals, '' for an empty square. White is player 0. A move is where from
/// and where to, and what a pawn becomes: e2e4, e7e8q.
class Chess extends Position {
  Chess._(this.board, this.turn, this._castling, this._passant, this._quiet, this._seen, this.last);

  factory Chess() => Chess.fen('rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1');

  factory Chess.fen(String fen) {
    final [rows, side, castling, passant, quiet, ...] = fen.split(' ');
    final board = [
      for (final c in rows.replaceAll('/', '').split(''))
        if (int.tryParse(c) case final n?) ...List.filled(n, '') else c,
    ];
    return Chess._(board, side == 'w' ? 0 : 1, castling == '-' ? '' : castling, passant == '-' ? null : squareOf(passant), int.parse(quiet), const [], null).._note();
  }

  final List<String> board;
  @override
  final int turn;

  /// Which kings can still castle to which side: KQkq.
  final String _castling;

  /// The square that a pawn just went over.
  final int? _passant;

  /// Moves since a pawn moved or a piece was taken, by either side.
  final int _quiet;

  /// All that it looked like since then, this included.
  List<String> _seen;
  final ({int from, int to})? last;

  void _note() => _seen = [..._seen, '${board.join(',')} $turn $_castling ${_canPass ? _passant : ''}'];

  /// It has been like this before.
  bool get repeated => _seen.where((s) => s == _seen.last).length > 1;

  static int squareOf(String name) => (56 - name.codeUnitAt(1)) * 8 + name.codeUnitAt(0) - 97;
  static String nameOf(int square) => '${String.fromCharCode(97 + square % 8)}${8 - square ~/ 8}';

  static int? _side(String piece) => piece.isEmpty ? null : piece == piece.toUpperCase() ? 0 : 1;

  static const _straight = [(1, 0), (-1, 0), (0, 1), (0, -1)], _slant = [(1, 1), (1, -1), (-1, 1), (-1, -1)];
  static const _leaps = [(1, 2), (2, 1), (-1, 2), (-2, 1), (1, -2), (2, -1), (-1, -2), (-2, -1)];

  static int? _step(int from, int dx, int dy) {
    final x = from % 8 + dx, y = from ~/ 8 + dy;
    return x < 0 || y < 0 || x > 7 || y > 7 ? null : y * 8 + x;
  }

  /// Whether a piece of [by] could take what is on [square].
  bool _attacked(int square, int by) {
    bool isA(int? at, String kinds) => at != null && _side(board[at]) == by && kinds.contains(board[at].toLowerCase());
    for (final (dx, dy) in _leaps) {
      if (isA(_step(square, dx, dy), 'n')) return true;
    }
    // White's pawns take upwards, so they come from below.
    for (final dx in const [-1, 1]) {
      if (isA(_step(square, dx, by == 0 ? 1 : -1), 'p')) return true;
    }
    for (final (ways, kinds) in const [(_straight, 'rq'), (_slant, 'bq')]) {
      for (final (dx, dy) in ways) {
        var at = _step(square, dx, dy);
        if (isA(at, 'k')) return true;
        while (at != null && board[at].isEmpty) {
          at = _step(at, dx, dy);
        }
        if (isA(at, kinds)) return true;
      }
    }
    return false;
  }

  bool _checked(int side) => _attacked(board.indexOf(side == 0 ? 'K' : 'k'), 1 - side);

  late final bool check = _checked(turn);

  /// Without a look at the king.
  Iterable<int> _reach(int from) sync* {
    final kind = board[from].toLowerCase();
    if (kind == 'p') {
      final up = turn == 0 ? -1 : 1;
      final one = _step(from, 0, up);
      if (one != null && board[one].isEmpty) {
        yield one;
        final two = _step(one, 0, up);
        if (from ~/ 8 == (turn == 0 ? 6 : 1) && two != null && board[two].isEmpty) yield two;
      }
      for (final dx in const [-1, 1]) {
        final to = _step(from, dx, up);
        if (to != null && (_side(board[to]) == 1 - turn || to == _passant)) yield to;
      }
      return;
    }
    final slides = kind == 'r' || kind == 'b' || kind == 'q';
    for (final (dx, dy) in switch (kind) { 'n' => _leaps, 'r' => _straight, 'b' => _slant, _ => const [..._straight, ..._slant] }) {
      var to = _step(from, dx, dy);
      while (to != null && _side(board[to]) != turn) {
        yield to;
        if (!slides || board[to].isNotEmpty) break;
        to = _step(to, dx, dy);
      }
    }
    if (kind != 'k' || check) return;
    final (short, long) = turn == 0 ? ('K', 'Q') : ('k', 'q');
    bool free(Iterable<int> squares) => squares.every((s) => board[s].isEmpty);
    if (_castling.contains(short) && free([from + 1, from + 2]) && !_attacked(from + 1, 1 - turn)) yield from + 2;
    if (_castling.contains(long) && free([from - 1, from - 2, from - 3]) && !_attacked(from - 1, 1 - turn)) yield from - 2;
  }

  /// Where the piece on [from] can go.
  List<int> movesFrom(int from) => _moves[from] ??= [
        if (_side(board[from]) == turn)
          for (final to in _reach(from))
            if (!_after(from, to, 'q')._checked(turn)) to,
      ];
  final _moves = <int, List<int>>{};

  bool becomes(int from, int to) => board[from].toLowerCase() == 'p' && (to < 8 || to > 55);

  Chess _after(int from, int to, String become) {
    final now = [...board];
    final piece = board[from], kind = piece.toLowerCase();
    var passant = null as int?;
    now[from] = '';
    now[to] = becomes(from, to) ? (turn == 0 ? become.toUpperCase() : become) : piece;
    if (kind == 'p') {
      if (to == _passant) now[from ~/ 8 * 8 + to % 8] = '';
      if ((to - from).abs() == 16) passant = (from + to) ~/ 2;
    } else if (kind == 'k' && (to - from).abs() == 2) {
      final (rook, beside) = to > from ? (from + 3, from + 1) : (from - 4, from - 1);
      now[beside] = now[rook];
      now[rook] = '';
    }
    var castling = _castling;
    for (final (square, gone) in const [(60, 'KQ'), (63, 'K'), (56, 'Q'), (4, 'kq'), (7, 'k'), (0, 'q')]) {
      if (from == square || to == square) castling = castling.split('').where((c) => !gone.contains(c)).join();
    }
    final quiet = kind != 'p' && board[to].isEmpty;
    return Chess._(now, 1 - turn, castling, passant, quiet ? _quiet + 1 : 0, quiet ? _seen : const [], (from: from, to: to));
  }

  /// A pawn can take the one that went by, without giving up its king.
  bool get _canPass => _passant != null && [for (var i = 0; i < 64; i++) if (board[i].toLowerCase() == 'p') i].any((i) => movesFrom(i).contains(_passant));

  @override
  List<String> get allowed => [
        if (end == null)
          for (var from = 0; from < 64; from++)
            for (final to in movesFrom(from))
              for (final become in becomes(from, to) ? const ['q', 'r', 'b', 'n'] : const ['']) '${nameOf(from)}${nameOf(to)}$become',
      ];

  static final _move = RegExp(r'^([a-h][1-8])([a-h][1-8])([qrbn])?$');

  @override
  Chess? play(String move) {
    final said = _move.firstMatch(move);
    if (said == null || end != null) return null;
    final from = squareOf(said[1]!), to = squareOf(said[2]!);
    if (!movesFrom(from).contains(to) || becomes(from, to) != (said[3] != null)) return null;
    return _after(from, to, said[3] ?? '').._note();
  }

  late final bool canMove = [for (var i = 0; i < 64; i++) i].any((i) => movesFrom(i).isNotEmpty);

  @override
  late final End? end = !canMove
      ? check
          ? (winner: 1 - turn, how: 'checkmate')
          : (winner: null, how: 'stalemate')
      : _quiet >= 100
          ? (winner: null, how: 'fifty moves without a capture')
          : _seen.where((s) => s == _seen.last).length >= 3
              ? (winner: null, how: 'the same position three times')
              : _tooFew
                  ? (winner: null, how: 'too few pieces are left')
                  : null;

  /// Nobody can win any more: kings, with one bishop or knight, or with bishops
  /// that are all on one colour.
  bool get _tooFew {
    final rest = [for (final (i, p) in board.indexed) if (p.isNotEmpty && p.toLowerCase() != 'k') (kind: p.toLowerCase(), colour: (i % 8 + i ~/ 8) % 2)];
    return rest.isEmpty || rest.length == 1 && 'bn'.contains(rest.single.kind) || rest.every((p) => p.kind == 'b' && p.colour == rest.first.colour);
  }
}
