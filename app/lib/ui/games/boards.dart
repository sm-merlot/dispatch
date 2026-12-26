import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../games/battleships.dart';
import '../../games/chess.dart';
import '../../games/position.dart';
import '../../games/rows.dart';
import '../looks.dart';
import 'pieces.dart';
import 'sea.dart';
import '../../words/tr.dart';

/// The board of a game for two. [side]: from whose place it is seen, 0 or 1.
/// Those pieces have the colour of one's own bubbles. [looksOn]: it isn't the
/// user's, who isn't to see what is hidden.
/// Without [onPlay] nothing can be done on it. [still]: it was all there before,
/// so nothing is drawn bit by bit.
class Board extends StatelessWidget {
  const Board(this.position, {super.key, this.side = 0, this.onPlay, this.still = false, this.looksOn = false});
  final Position position;
  final int side;
  final void Function(String move)? onPlay;
  final bool still, looksOn;

  @override
  Widget build(BuildContext context) {
    final still = this.still || MediaQuery.disableAnimationsOf(context);
    return switch (position) {
        final TicTacToe p => AspectRatio(aspectRatio: 1, child: _TicTacToeBoard(p, side, onPlay, still)),
        final FourInARow p => AspectRatio(aspectRatio: 7 / 6, child: _FourBoard(p, side, onPlay, still)),
        final Chess p => AspectRatio(aspectRatio: 1, child: _ChessBoard(p, side, onPlay)),
        final Battleships p => SeaBoard(p, side: looksOn ? null : side, onPlay: onPlay, still: this.still),
        _ => const SizedBox(),
      };
  }
}

/// The colours of a game, from the chat's theme: [mine] as one's own bubbles,
/// also when those run into each other, lighter or darker where it would be lost on the board. [theirs] is from
/// across the colour wheel, as their bubbles are close to grey. [light] and
/// [dark] are the squares of a chessboard, whose pieces stay white and black.
typedef GameColors = ({List<Color> mine, List<Color> theirs, Color cell, Color rack, Color light, Color dark, Color mark});

GameColors gameColors(BuildContext context) {
  final chat = ChatLook.of(context);
  final cell = Theme.of(context).colorScheme.surfaceContainerHighest;
  final rack = Color.lerp(cell, chat.accent, 0.28)!;
  final hole = Theme.of(context).colorScheme.surface;
  double apart(Color a, List<Color> from) => [for (final b in from) contrast(a, b)].reduce(min);
  // The first that can be told from the others, or else the best one.
  Color pick(List<Color> shades, List<Color> from, double enough) =>
      shades.where((c) => apart(c, from) >= enough).firstOrNull ?? shades.reduce((a, b) => apart(b, from) > apart(a, from) ? b : a);

  // Lighter in the dark, or it would look like a hole.
  final way = Theme.of(context).brightness == Brightness.dark ? 1 : -1;
  final mine = [
    for (final own in chat.mine.map(HSLColor.fromColor))
      pick([
        for (var i = 0; i <= 60; i++)
          if (own.lightness + way * i / 100 case final l when l >= 0 && l <= 1) own.withLightness(l).toColor(),
      ], [cell, rack, hole], 1.9),
  ];
  final own = HSLColor.fromColor(chat.mine.first);
  // As lively as can be: neither light nor dark.
  final theirs = pick([
    for (var i = 0; i <= 35; i++)
      for (final l in [55 + way * i, 55 - way * i])
        HSLColor.fromAHSL(1, (own.hue + 165) % 360, own.saturation < 0.12 ? 0 : max(own.saturation, 0.65), l / 100).toColor(),
  ], [cell, rack, hole, ...mine], 1.45);

  final base = HSLColor.fromColor(chat.accent);
  final grey = base.saturation < 0.12;
  final tint = grey ? 0.0 : min(base.saturation, 0.45);
  return (
    mine: mine,
    theirs: [theirs],
    cell: cell,
    rack: rack,
    light: HSLColor.fromAHSL(1, base.hue, tint, 0.9).toColor(),
    dark: HSLColor.fromAHSL(1, base.hue, tint, 0.58).toColor(),
    mark: HSLColor.fromAHSL(1, grey ? 45 : (base.hue + 165) % 360, 0.8, 0.62).toColor(),
  );
}

class _TicTacToeBoard extends StatelessWidget {
  const _TicTacToeBoard(this.position, this.side, this.onPlay, this.still);
  final TicTacToe position;
  final int side;
  final void Function(String)? onPlay;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final colors = gameColors(context);
    return LayoutBuilder(builder: (context, box) {
      final gap = box.maxWidth * 0.025;
      return GridView.count(
        crossAxisCount: 3,
        mainAxisSpacing: gap,
        crossAxisSpacing: gap,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (final (i, who) in position.cells.indexed)
            Semantics(
              button: onPlay != null && who == null,
              label: tr('Row {0}, column {1}: {2}', [i ~/ 3 + 1, i % 3 + 1, switch (who) { 0 => tr('cross'), 1 => tr('nought'), _ => tr('empty') }]),
              child: Material(
                color: position.won.contains(i) ? (who == side ? colors.mine : colors.theirs).first.withValues(alpha: 0.3) : colors.cell,
                borderRadius: BorderRadius.circular(gap * 3),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onPlay == null || who != null ? null : () => onPlay!('${i + 1}'),
                  child: who == null
                      ? const SizedBox.expand()
                      : _Hop(
                          place: position.won.indexOf(i),
                          still: still,
                          child: TweenAnimationBuilder(
                            tween: Tween(begin: still ? 1.0 : 0.0, end: 1.0),
                            duration: const Duration(milliseconds: 260),
                            builder: (_, done, _) => CustomPaint(size: Size.infinite, painter: _Mark(who == 0, who == side ? colors.mine : colors.theirs, done)),
                          ),
                        ),
                ),
              ),
            ),
        ],
      );
    });
  }
}

/// Those that won jump for joy, one after the other. [place]: which of them it
/// is, or -1.
class _Hop extends StatelessWidget {
  const _Hop({required this.place, required this.still, required this.child});
  final int place;
  final bool still;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
        tween: Tween(begin: 0.0, end: place < 0 || still ? 0.0 : 1.0),
        duration: const Duration(milliseconds: 1500),
        builder: (_, t, child) {
          final own = ((t * 1500 - 260 - place * 140) / 900).clamp(0.0, 1.0);
          final up = sin(own * 2 * pi).abs() * (1 - own * 0.5);
          return FractionalTranslation(
            translation: Offset(0, -0.16 * up),
            child: Transform.rotate(angle: sin(own * 4 * pi) * 0.22 * (1 - own), child: child),
          );
        },
        child: child,
      );
}

/// One colour, or more that run into each other as on a bubble.
Paint gamePaint(List<Color> colors, Rect over) => colors.length == 1
    ? (Paint()..color = colors.single)
    : (Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors).createShader(over));

/// A cross or a nought, as far as it is drawn.
class _Mark extends CustomPainter {
  const _Mark(this.cross, this.colors, this.done);
  final bool cross;
  final List<Color> colors;
  final double done;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final pen = gamePaint(colors, (Offset.zero & size).deflate(s * 0.24))
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = s * 0.13;
    if (!cross) {
      canvas.drawArc(Rect.fromCircle(center: size.center(Offset.zero), radius: s * 0.27), -pi / 2, 2 * pi * done, false, pen);
      return;
    }
    void line(Offset a, Offset b, double part) {
      if (part > 0) canvas.drawLine(a * s, Offset.lerp(a, b, min(part, 1))! * s, pen);
    }

    line(const Offset(0.26, 0.26), const Offset(0.74, 0.74), done * 2);
    line(const Offset(0.74, 0.26), const Offset(0.26, 0.74), done * 2 - 1);
  }

  @override
  bool shouldRepaint(_Mark old) => old.done != done || !listEquals(old.colors, colors) || old.cross != cross;
}

class _FourBoard extends StatelessWidget {
  const _FourBoard(this.position, this.side, this.onPlay, this.still);
  final FourInARow position;
  final int side;
  final void Function(String)? onPlay;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final colors = gameColors(context);
    final last = position.last;
    final falls = last == null ? 1 : 380 + 70 * (last ~/ 7), all = falls + (position.won.isEmpty ? 0 : 700);
    return LayoutBuilder(builder: (context, box) {
      final cell = box.maxWidth / 7;
      return Stack(
        children: [
          // The last one falls into its place, and those that won smile.
          TweenAnimationBuilder(
            key: ValueKey(position.cells.where((c) => c != null).length),
            tween: Tween(begin: still ? 1.0 : 0.0, end: 1.0),
            duration: Duration(milliseconds: all),
            builder: (_, done, _) => CustomPaint(
              size: Size(box.maxWidth, cell * 6),
              painter: _FourPainter(position, side, colors,
                  fallen: Curves.bounceOut.transform(min(1, done * all / falls)), smile: falls == all ? 0 : max(0, (done * all - falls) / (all - falls))),
            ),
          ),
          Row(
            children: [
              for (var x = 0; x < 7; x++)
                Expanded(
                  child: Semantics(
                    button: onPlay != null,
                    label: tr('Column {0}: {1}', [x + 1, [for (var y = 5; y >= 0; y--) if (position.at(x, y) case final who?) who == side ? tr('own') : tr('other')].join(', ').ifEmpty(tr('empty'))]),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: onPlay == null || position.at(x, 0) != null ? null : () => onPlay!(String.fromCharCode(97 + x)),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
            ],
          ),
        ],
      );
    });
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class _FourPainter extends CustomPainter {
  const _FourPainter(this.position, this.side, this.colors, {required this.fallen, required this.smile});
  final FourInARow position;
  final int side;
  final GameColors colors;

  /// How far the last one is, and the faces, from 0 to 1.
  final double fallen, smile;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 7, r = cell * 0.4;
    Offset centre(int i) => Offset((i % 7 + 0.5) * cell, (i ~/ 7 + 0.5) * cell);
    for (final (i, who) in position.cells.indexed) {
      if (who == null) continue;
      final color = who == side ? colors.mine : colors.theirs;
      final at = i == position.last ? Offset.lerp(centre(i % 7) - Offset(0, cell), centre(i), fallen)! : centre(i);
      canvas
        ..drawCircle(at, r * 1.06, gamePaint(color, Rect.fromCircle(center: at, radius: r)))
        ..drawCircle(
            at,
            r * 0.68,
            Paint()
              ..color = Colors.black.withValues(alpha: 0.16)
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * 0.12);
      if (smile > 0 && position.won.contains(i)) _face(canvas, at, r * Curves.elasticOut.transform(smile));
    }
    // The frame is before them, with holes.
    final holes = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(cell * 0.3)));
    for (var i = 0; i < 42; i++) {
      holes.addOval(Rect.fromCircle(center: centre(i), radius: r));
    }
    canvas.drawPath(holes, Paint()..color = colors.rack);
  }

  static void _face(Canvas canvas, Offset at, double r) {
    final white = Paint()..color = Colors.white;
    for (final x in [-0.26, 0.26]) {
      canvas.drawOval(Rect.fromCenter(center: at + Offset(x * r, -0.18 * r), width: r * 0.2, height: r * 0.3), white);
    }
    canvas.drawArc(
        Rect.fromCircle(center: at, radius: r * 0.48),
        0.35,
        pi - 0.7,
        false,
        white
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = r * 0.14);
  }

  @override
  bool shouldRepaint(_FourPainter old) => old.position != position || old.fallen != fallen || old.smile != smile || old.colors != colors;
}

const _names = {'p': 'pawn', 'n': 'knight', 'b': 'bishop', 'r': 'rook', 'q': 'queen', 'k': 'king'};

class _ChessBoard extends StatefulWidget {
  const _ChessBoard(this.position, this.side, this.onPlay);
  final Chess position;
  final int side;
  final void Function(String)? onPlay;

  @override
  State<_ChessBoard> createState() => _ChessBoardState();
}

class _ChessBoardState extends State<_ChessBoard> with SingleTickerProviderStateMixin {
  int? _from;

  /// First the piece goes to its place, and then a king who is in check shakes
  /// or, when it is mate, falls over.
  late final _go = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100), value: 1);
  late final _glide = CurvedAnimation(parent: _go, curve: const Interval(0, 0.36, curve: Curves.easeInOut));
  late final _after = CurvedAnimation(parent: _go, curve: const Interval(0.36, 1));

  /// The board before the last move.
  List<String>? _before;

  @override
  void dispose() {
    _glide.dispose();
    _after.dispose();
    _go.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_ChessBoard old) {
    super.didUpdateWidget(old);
    if (old.position.last == widget.position.last) return;
    _from = null;
    final next = widget.position.last != null && !MediaQuery.disableAnimationsOf(context);
    _before = next ? old.position.board : null;
    next ? _go.forward(from: 0) : _go.value = 1;
  }

  Future<void> _tap(int square) async {
    final p = widget.position, from = _from;
    if (from == null || !p.movesFrom(from).contains(square)) {
      setState(() => _from = square == from || p.movesFrom(square).isEmpty ? null : square);
      return;
    }
    var move = '${Chess.nameOf(from)}${Chess.nameOf(square)}';
    if (p.becomes(from, square)) {
      final piece = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(tr('The pawn becomes')),
          children: [
            for (final kind in const ['q', 'r', 'b', 'n'])
              SimpleDialogOption(
                onPressed: () => Navigator.of(context).pop(kind),
                child: Row(
                  spacing: 12,
                  children: [
                    SizedBox(width: 40, height: 40, child: CustomPaint(painter: PiecePainter(p.turn == 0 ? kind.toUpperCase() : kind))),
                    Text('A ${_names[kind]}'),
                  ],
                ),
              ),
          ],
        ),
      );
      if (piece == null) return;
      move += piece;
    }
    if (!mounted) return;
    setState(() => _from = null);
    widget.onPlay?.call(move);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.position;
    final colors = gameColors(context);
    final targets = _from == null ? const <int>[] : p.movesFrom(_from!);
    final king = p.check ? p.board.indexOf(p.turn == 0 ? 'K' : 'k') : null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: AnimatedBuilder(
        animation: _go,
        builder: (context, _) {
          final goes = _going(p);
          return Stack(
            children: [
              Column(
                children: [
                  for (var row = 0; row < 8; row++)
                    Expanded(
                      child: Row(
                        children: [
                          for (var column = 0; column < 8; column++)
                            Expanded(child: _square(_place(row * 8 + column), colors, targets, king, goes)),
                        ],
                      ),
                    ),
                ],
              ),
              Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _Moving(goes, _glide.value, _place)))),
            ],
          );
        },
      ),
    );
  }

  /// The square of a place on the screen, and the other way round.
  int _place(int i) => widget.side == 0 ? i : 63 - i;

  /// The pieces on their way: two when castling.
  List<_Going> _going(Chess p) {
    final last = p.last, before = _before;
    if (_glide.isCompleted || last == null || before == null) return const [];
    final (:from, :to) = last;
    final castles = before[from].toLowerCase() == 'k' && (to - from).abs() == 2;
    return [
      (piece: before[from], from: from, to: to, takes: before[to]),
      if (castles) (piece: p.board[(from + to) ~/ 2], from: to > from ? from + 3 : from - 4, to: (from + to) ~/ 2, takes: ''),
    ];
  }

  /// The king who lost lies down, one in check shakes.
  double _lean(int i, int? king) {
    if (i != king) return 0;
    final t = _after.value;
    if (widget.position.end != null) return Curves.bounceOut.transform(t) * pi / 2;
    return sin(t * 8 * pi) * 0.2 * (1 - t);
  }

  Widget _square(int i, GameColors colors, List<int> targets, int? king, List<_Going> goes) {
    final p = widget.position, piece = p.board[i];
    final away = goes.any((g) => g.to == i);
    final plain = (i % 8 + i ~/ 8).isOdd ? colors.dark : colors.light;
    final marked = i == _from || i == p.last?.from || i == p.last?.to;
    final target = targets.contains(i);
    return Semantics(
      button: widget.onPlay != null,
      selected: i == _from,
      label: '${Chess.nameOf(i)}${piece.isEmpty ? '' : ', ${tr('${piece == piece.toUpperCase() ? 'white' : 'black'} ${_names[piece.toLowerCase()]}')}'}${target ? tr(', can go here') : ''}',
      excludeSemantics: true,
      onTap: widget.onPlay == null ? null : () => _tap(i),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPlay == null ? null : () => _tap(i),
        child: ColoredBox(
          color: i == king
              ? const Color(0xFFE06C5F)
              : marked
                  ? Color.lerp(plain, colors.mark, i == _from ? 0.75 : 0.5)!
                  : plain,
          child: CustomPaint(
            size: Size.infinite,
            foregroundPainter: target ? _Target(piece.isNotEmpty) : null,
            child: Transform.rotate(
              angle: _lean(i, king),
              alignment: const Alignment(0, 0.08),
              child: CustomPaint(size: Size.infinite, painter: piece.isEmpty || away ? null : PiecePainter(piece)),
            ),
          ),
        ),
      ),
    );
  }
}

/// [takes]: what stood where it goes, if anything.
typedef _Going = ({String piece, int from, int to, String takes});

/// Pieces between two squares. A knight jumps, the others are lifted a little.
class _Moving extends CustomPainter {
  const _Moving(this.goes, this.t, this.place);
  final List<_Going> goes;
  final double t;
  final int Function(int) place;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 8;
    Offset at(int i) => Offset(place(i) % 8 + 0.5, place(i) ~/ 8 + 0.5) * s;
    void piece(String what, Offset centre, double scale) {
      canvas
        ..save()
        ..translate(centre.dx, centre.dy)
        ..scale(scale)
        ..translate(-s / 2, -s / 2);
      PiecePainter(what).paint(canvas, Size.square(s));
      canvas.restore();
    }

    for (final g in goes) {
      final to = at(g.to);
      if (g.takes.isNotEmpty) {
        // It is there until the other lands, and leaves in a puff.
        final gone = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
        if (gone < 1) piece(g.takes, to, 1 - gone);
        if (gone > 0) {
          for (var i = 0; i < 7; i++) {
            canvas.drawCircle(to + Offset.fromDirection(i * 2 * pi / 7, s * 0.55 * gone), s * 0.17 * (1 - gone * 0.5), Paint()..color = Colors.white.withValues(alpha: 0.75 * (1 - gone)));
          }
        }
      }
      final up = sin(t * pi), jumps = g.piece.toLowerCase() == 'n';
      piece(g.piece, Offset.lerp(at(g.from), to, t)! - Offset(0, up * s * (jumps ? 0.55 : 0.08)), 1 + up * (jumps ? 0.3 : 0.1));
    }
  }

  @override
  bool shouldRepaint(_Moving old) => old.t != t || old.goes.isNotEmpty || goes.isNotEmpty;
}

/// Where the piece can go: a dot, or a ring around what it takes.
class _Target extends CustomPainter {
  const _Target(this.takes);
  final bool takes;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final paint = Paint()..color = const Color(0x66000000);
    if (takes) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.08;
    }
    canvas.drawCircle(size.center(Offset.zero), takes ? s * 0.45 : s * 0.15, paint);
  }

  @override
  bool shouldRepaint(_Target old) => old.takes != takes;
}
