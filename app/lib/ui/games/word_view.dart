import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../games/word_by_word.dart';
import '../../games/word_list.dart';
import '../../words/tr.dart';
import 'boards.dart';

/// Word by word, for who sits at [seat]: the board, and their tiles below it.
/// Tiles can be tried out while the others play. Without [seat] one looks on.
class WordView extends ConsumerStatefulWidget {
  const WordView(this.round, {super.key, required this.seat, this.onPlay, this.fits = false});

  /// Whether the height is given: then the board takes what the rest leaves.
  final bool fits;
  final WordByWord round;
  final int? seat;

  /// Null when it isn't the user's turn.
  final void Function(String move)? onPlay;

  @override
  ConsumerState<WordView> createState() => _WordViewState();
}

class _WordViewState extends ConsumerState<WordView> {
  /// The user's tiles in their own order, and where those lie that they try
  /// out: by cell, which one, and as which letter.
  late List<String> _rack = [...?_own];
  final _laid = <int, ({int slot, String letter})>{};
  int? _chosen;

  /// Those to be swapped, while they are chosen.
  Set<int>? _swaps;
  List<String> _wrong = const [];
  final _board = GlobalKey();

  List<String>? get _own => switch (widget.seat) { null => null, final seat => widget.round.racks[seat] };

  @override
  void didUpdateWidget(WordView old) {
    super.didUpdateWidget(old);
    final own = _own ?? const <String>[];
    if ([..._rack]..sort() case final before when before.join() != ([...own]..sort()).join()) {
      // The ones that stay keep their place.
      final fresh = [...own];
      _rack = [for (final t in _rack) if (fresh.remove(t)) t];
      _rack.addAll(fresh);
      _takeBack();
    }
    // Somebody was there first.
    _laid.removeWhere((cell, _) => widget.round.board.containsKey(cell));
    if (widget.onPlay == null) _swaps = null;
  }

  void _takeBack() {
    _laid.clear();
    _chosen = null;
    _swaps = null;
    _wrong = const [];
  }

  Map<int, Tile> get _tiles => {for (final MapEntry(:key, :value) in _laid.entries) key: (letter: value.letter, blank: _rack[value.slot] == Letters.blank)};

  Future<void> _put(int slot, int cell) async {
    if (widget.round.board.containsKey(cell) || _laid[cell] != null && _laid[cell]!.slot != slot) return;
    var letter = _rack[slot];
    if (letter == Letters.blank) {
      final was = _laid.values.where((l) => l.slot == slot).firstOrNull?.letter;
      final chosen = was ?? await showDialog<String>(context: context, builder: (_) => const _LetterDialog());
      // Something may have come in between.
      if (chosen == null || !mounted || slot >= _rack.length || _rack[slot] != Letters.blank || widget.round.board.containsKey(cell) || _laid.containsKey(cell)) return;
      letter = chosen;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _laid
        ..removeWhere((_, l) => l.slot == slot)
        ..[cell] = (slot: slot, letter: letter);
      _chosen = null;
      _wrong = const [];
    });
  }

  void _tapCell(int cell) {
    if (widget.seat == null || _swaps != null) return;
    if (_laid.containsKey(cell)) {
      return setState(() {
        _laid.remove(cell);
        _wrong = const [];
      });
    }
    if (_chosen case final slot?) unawaited(_put(slot, cell));
  }

  void _tapTile(int slot) => setState(() {
        if (_swaps case final swaps?) {
          swaps.remove(slot) || swaps.add(slot);
        } else {
          _chosen = _chosen == slot ? null : slot;
        }
      });

  void _play(Laid laid) {
    final list = widget.round.checks ? ref.read(wordListProvider(widget.round.letters)).value : null;
    final wrong = list == null ? const <String>[] : [for (final w in laid.words) if (!list.has(w)) w];
    if (wrong.isNotEmpty) {
      unawaited(HapticFeedback.heavyImpact());
      return setState(() => _wrong = wrong);
    }
    widget.onPlay!(WordByWord.lay(_tiles));
  }

  Future<void> _pass() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Pass this turn?')),
        content: Text(tr('When everyone passes twice in a row, the game is over.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Pass'))),
        ],
      ),
    );
    if (sure == true && mounted) widget.onPlay?.call(WordByWord.pass);
  }

  @override
  Widget build(BuildContext context) {
    final round = widget.round, theme = Theme.of(context), mine = widget.onPlay != null;
    final checks = round.checks && widget.seat != null;
    final list = checks ? ref.watch(wordListProvider(round.letters)) : null;
    final laid = _laid.isEmpty ? null : round.tryOut(_tiles);
    final words = laid?.words.join(', ') ?? '';
    final said = switch (laid) {
      _ when _swaps != null => tr('Tap the tiles to swap'),
      _ when _wrong.isNotEmpty => tr('Not in the word list: {0}', [_wrong.join(', ')]),
      null => _last(round),
      Laid(problem: Misplaced.line) => tr('In one row or one column'),
      Laid(problem: Misplaced.gap) => tr('Without a gap'),
      Laid(problem: Misplaced.start) => tr('The first word goes over the star, with two letters or more'),
      Laid(problem: Misplaced.alone) => tr('It has to touch a word that is there'),
      Laid(problem: _?) => '',
      _ => tr('{0}: {1} points', [words, laid.points]),
    };
    final board = DragTarget<int>(
      onAcceptWithDetails: (d) {
        if (_cellAt(d.offset) case final cell?) unawaited(_put(d.data, cell));
      },
      builder: (context, _, _) => AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(
          builder: (context, box) {
            final cell = box.maxWidth / WordByWord.side;
            return GestureDetector(
              key: _board,
              onTapUp: (d) => _tapCell((d.localPosition.dy ~/ cell).clamp(0, 14) * 15 + (d.localPosition.dx ~/ cell).clamp(0, 14)),
              child: Stack(
                children: [
                  Positioned.fill(child: WordBoard(round, tried: _tiles, wrong: _wrong.isNotEmpty, onTap: _chosen == null && _laid.isEmpty ? null : _tapCell)),
                  // Those that can still be moved.
                  for (final MapEntry(key: at, value: l) in _laid.entries)
                    Positioned(
                      left: at % 15 * cell,
                      top: at ~/ 15 * cell,
                      width: cell,
                      height: cell,
                      child: _drag(l.slot, l.letter, const SizedBox.expand(), onTap: () => _tapCell(at)),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        widget.fits ? Flexible(child: board) : board,
        Semantics(
          liveRegion: true,
          child: Text(said, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: _wrong.isEmpty ? null : theme.colorScheme.error)),
        ),
        if (widget.seat != null && round.end == null && !round.out.contains(widget.seat)) ...[
          // Dropped here they come back.
          DragTarget<int>(
            onAcceptWithDetails: (d) => setState(() => _laid.removeWhere((_, l) => l.slot == d.data)),
            builder: (context, _, _) => LayoutBuilder(
              builder: (context, box) {
                final size = min(52.0, (box.maxWidth - 24) / WordByWord.size);
                return Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: gameColors(context).rack, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (slot, letter) in _rack.indexed)
                        SizedBox.square(
                          dimension: size,
                          child: _laid.values.any((l) => l.slot == slot)
                              ? const SizedBox()
                              : Semantics(
                                  button: true,
                                  selected: _chosen == slot || (_swaps?.contains(slot) ?? false),
                                  label: letter == Letters.blank ? tr('Any letter') : letter,
                                  excludeSemantics: true,
                                  onTap: () => _tapTile(slot),
                                  child: _drag(
                                    slot,
                                    letter,
                                    AnimatedSlide(
                                      offset: Offset(0, _chosen == slot || (_swaps?.contains(slot) ?? false) ? -0.18 : 0),
                                      duration: const Duration(milliseconds: 120),
                                      child: WordTile(letter, worth: round.letters.worth(letter), chosen: _swaps?.contains(slot) ?? false),
                                    ),
                                    onTap: () => _tapTile(slot),
                                  ),
                                ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (_swaps case final swaps?)
            Wrap(
              spacing: 8,
              children: [
                TextButton(onPressed: () => setState(_takeBack), child: Text(tr('Cancel'))),
                FilledButton(
                  onPressed: swaps.isEmpty || !mine ? null : () => widget.onPlay!(WordByWord.swap([for (final s in swaps) _rack[s]])),
                  child: Text(tr('Swap {0}', [swaps.length])),
                ),
              ],
            )
          else
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                if (_laid.isEmpty)
                  IconButton(onPressed: () => setState(() {
                        _rack.shuffle();
                        _chosen = null;
                      }), tooltip: tr('Shuffle'), icon: const Icon(Icons.shuffle))
                else
                  IconButton(onPressed: () => setState(_takeBack), tooltip: tr('Take them back'), icon: const Icon(Icons.undo)),
                IconButton(
                  onPressed: mine && round.bag.isNotEmpty
                      ? () => setState(() {
                            _takeBack();
                            _swaps = {};
                          })
                      : null,
                  tooltip: tr('Swap tiles'),
                  icon: const Icon(Icons.swap_horiz),
                ),
                IconButton(onPressed: mine ? _pass : null, tooltip: tr('Pass'), icon: const Icon(Icons.skip_next_outlined)),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: mine && laid != null && laid.problem == null && (!checks || !list!.isLoading) ? () => _play(laid) : null,
                  child: Text(laid == null || laid.problem != null ? tr('Play it') : tr('Play it, +{0}', [laid.points])),
                ),
              ],
            ),
          if (list?.hasError ?? false) Text(tr('The word list can\'t be read, so words are not checked.')),
        ],
        Text(
          round.bag.isEmpty ? tr('No tiles left to draw') : tr('{0} tiles left to draw', [round.bag.length]),
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  /// What was laid before.
  static String _last(WordByWord round) => switch (round.last) {
        null => '',
        (:final swapped, words: [], seat: _, points: _, cells: _) => swapped == 0 ? tr('Passed') : tr('Swapped {0}', [swapped]),
        final l => tr('{0}: {1} points', [l.words.join(', '), l.points]),
      };

  int? _cellAt(Offset finger) {
    final box = _board.currentContext!.findRenderObject()! as RenderBox;
    // The tile is held above the finger; its middle counts.
    final at = box.globalToLocal(finger) / (box.size.width / 15);
    return at.dx < 0 || at.dy < 0 || at.dx >= 15 || at.dy >= 15 ? null : at.dy.floor() * 15 + at.dx.floor();
  }

  static const _held = 46.0, _above = 30.0;

  Widget _drag(int slot, String letter, Widget child, {required VoidCallback onTap}) {
    final tile = GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child);
    if (_swaps != null) return tile;
    return Draggable<int>(
      data: slot,
      dragAnchorStrategy: (_, _, _) => const Offset(0, _above),
      feedback: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: SizedBox.square(dimension: _held, child: WordTile(letter, worth: widget.round.letters.worth(_rack[slot]))),
      ),
      childWhenDragging: const SizedBox(),
      onDragStarted: () => setState(() => _chosen = null),
      child: tile,
    );
  }
}

class _LetterDialog extends StatelessWidget {
  const _LetterDialog();

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Which letter is it?')),
        content: SingleChildScrollView(
          child: Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (var c = 65; c < 91; c++)
                SizedBox.square(
                  dimension: 48,
                  child: TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => Navigator.of(context).pop(String.fromCharCode(c)),
                    child: Text(String.fromCharCode(c), style: const TextStyle(fontSize: 20)),
                  ),
                ),
            ],
          ),
        ),
      );
}

String? _fontOf(BuildContext context) => Theme.of(context).textTheme.bodyMedium?.fontFamily;

/// A tile of one's own.
class WordTile extends StatelessWidget {
  const WordTile(this.letter, {super.key, required this.worth, this.chosen = false});
  final String letter;
  final int worth;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final colors = gameColors(context);
    return Padding(
      padding: const EdgeInsets.all(2),
      child: CustomPaint(
        size: Size.infinite,
        painter: _TilePainter(letter == Letters.blank ? '' : letter, worth, chosen ? colors.mark : colors.light, _fontOf(context)),
      ),
    );
  }
}

class _TilePainter extends CustomPainter {
  _TilePainter(this.letter, this.worth, this.color, this.font);
  final String letter;
  final int worth;
  final Color color;
  final String? font;

  @override
  void paint(Canvas canvas, Size size) => _paintTile(canvas, Offset.zero & size, letter, worth, color, font);

  @override
  bool shouldRepaint(_TilePainter old) => (old.letter, old.worth, old.color, old.font) != (letter, worth, color, font);
}

void _write(Canvas canvas, String text, Offset middle, double size, Color color, String? font, {FontWeight weight = FontWeight.w700}) {
  final p = TextPainter(text: TextSpan(text: text, style: TextStyle(fontFamily: font, fontSize: size, color: color, fontWeight: weight, height: 1)), textDirection: TextDirection.ltr)..layout();
  p.paint(canvas, middle - Offset(p.width / 2, p.height / 2));
  p.dispose();
}

/// The squares of a chessboard are light in every theme, so what is on them is
/// dark.
const _ink = Color(0xff24202c);

void _paintTile(Canvas canvas, Rect at, String letter, int worth, Color color, String? font) {
  final shape = RRect.fromRectAndRadius(at, Radius.circular(at.width * 0.18));
  canvas
    ..drawRRect(shape.shift(Offset(0, at.width * 0.05)), Paint()..color = Color.lerp(color, Colors.black, 0.35)!)
    ..drawRRect(shape, Paint()..color = color);
  _write(canvas, letter, at.center - Offset(worth > 0 ? at.width * 0.06 : 0, at.width * 0.03), at.width * 0.62, _ink, font);
  if (worth > 0) _write(canvas, '$worth', at.bottomRight - Offset(at.width * (worth > 9 ? 0.22 : 0.17), at.width * 0.18), at.width * 0.24, _ink, font, weight: FontWeight.w600);
}

/// Only the board. [tried]: tiles that aren't there yet.
class WordBoard extends StatelessWidget {
  const WordBoard(this.round, {super.key, this.tried = const {}, this.wrong = false, this.onTap});
  final WordByWord round;
  final Map<int, Tile> tried;
  final bool wrong;

  /// For who can't see the board: a cell was chosen.
  final void Function(int cell)? onTap;

  @override
  Widget build(BuildContext context) => AspectRatio(
        aspectRatio: 1,
        child: CustomPaint(
          size: Size.infinite,
          painter: _BoardPainter(round, tried, wrong, onTap, gameColors(context), Theme.of(context).colorScheme, _fontOf(context)),
        ),
      );
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.round, this.tried, this.wrong, this.onTap, this.colors, this.scheme, this.font);
  final WordByWord round;
  final Map<int, Tile> tried;
  final bool wrong;
  final void Function(int cell)? onTap;
  final GameColors colors;
  final ColorScheme scheme;
  final String? font;

  Rect _at(int cell, Size size) {
    final s = size.width / 15;
    return Rect.fromLTWH(cell % 15 * s, cell ~/ 15 * s, s, s);
  }

  static String _name(Square square) => switch (square) {
        Square.letter2 => tr('2L'),
        Square.letter3 => tr('3L'),
        Square.word2 => tr('2W'),
        Square.word3 => tr('3W'),
        Square.plain => '',
      };

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 15, gap = s * 0.05;
    for (var cell = 0; cell < 225; cell++) {
      final at = _at(cell, size).deflate(gap);
      if (round.board[cell] ?? tried[cell] case final tile?) {
        final fresh = tried.containsKey(cell);
        _paintTile(canvas, at, tile.letter, tile.blank || s < 14 ? 0 : round.letters.worth(tile.letter),
            fresh ? (wrong ? scheme.errorContainer : colors.mark) : round.last?.cells.contains(cell) ?? false ? Color.lerp(colors.light, colors.mark, 0.4)! : colors.light, font);
        // It counts nothing.
        if (tile.blank) canvas.drawCircle(at.bottomRight - Offset(s * 0.18, s * 0.18), s * 0.06, Paint()..color = _ink);
        continue;
      }
      final square = WordByWord.squareAt(cell);
      final color = switch (square) {
        Square.plain => colors.cell,
        Square.letter2 => Color.lerp(colors.cell, colors.mine.first, 0.3)!,
        Square.letter3 => Color.lerp(colors.cell, colors.mine.first, 0.65)!,
        Square.word2 => Color.lerp(colors.cell, colors.theirs.first, 0.35)!,
        Square.word3 => Color.lerp(colors.cell, colors.theirs.first, 0.75)!,
      };
      canvas.drawRRect(RRect.fromRectAndRadius(at, Radius.circular(s * 0.18)), Paint()..color = color);
      if (s < 14 || square == Square.plain) continue;
      final ink = color.computeLuminance() > 0.35 ? _ink : Colors.white;
      if (cell == WordByWord.middle) {
        _write(canvas, String.fromCharCode(Icons.star.codePoint), at.center, s * 0.75, ink.withValues(alpha: 0.85), Icons.star.fontFamily);
      } else {
        _write(canvas, _name(square), at.center, s * 0.4, ink.withValues(alpha: 0.85), font, weight: FontWeight.w600);
      }
    }
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) => [
        for (var cell = 0; cell < 225; cell++)
          if (round.board[cell] ?? tried[cell] case final tile?)
            CustomPainterSemantics(rect: _at(cell, size), properties: SemanticsProperties(label: '${WordByWord.nameOf(cell)}: ${tile.letter}', textDirection: TextDirection.ltr))
          else if (onTap case final onTap?)
            CustomPainterSemantics(
              rect: _at(cell, size),
              properties: SemanticsProperties(label: '${WordByWord.nameOf(cell)} ${_name(WordByWord.squareAt(cell))}'.trim(), button: true, onTap: () => onTap(cell), textDirection: TextDirection.ltr),
            ),
      ];

  @override
  bool shouldRepaint(_BoardPainter old) => true;
}
