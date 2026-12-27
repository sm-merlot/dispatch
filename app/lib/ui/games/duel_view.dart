import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../games/word_by_word.dart';
import '../../games/word_duel.dart';
import '../../games/word_list.dart';
import '../../words/tr.dart';
import 'tokens.dart';

/// A letter of a guess. One in its place is a full tile, one that belongs
/// elsewhere has a ring in it: the colour alone doesn't tell.
class DuelTile extends StatelessWidget {
  const DuelTile(this.letter, this.mark, {super.key, required this.size});
  final String letter;

  /// Null while it is typed.
  final Mark? mark;
  final double size;

  static Color colorOf(BuildContext context, Mark mark) => switch (mark) {
        Mark.right => suitOf('t').color,
        Mark.near => suitOf('a').color,
        Mark.none => Theme.of(context).colorScheme.outline,
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme, mark = this.mark;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.08),
      decoration: BoxDecoration(
        color: mark == null ? null : colorOf(context, mark),
        borderRadius: BorderRadius.circular(size * 0.16),
        border: mark == null ? Border.all(color: letter.isEmpty ? scheme.outlineVariant : scheme.outline, width: size * 0.04) : null,
      ),
      child: Container(
        alignment: Alignment.center,
        decoration: mark == Mark.near ? BoxDecoration(borderRadius: BorderRadius.circular(size * 0.1), border: Border.all(color: Colors.white, width: size * 0.05)) : null,
        child: letter.isEmpty
            ? null
            : FittedBox(
                child: Text(letter, style: TextStyle(fontSize: size * 0.5, height: 1.1, fontWeight: FontWeight.w800, color: mark == null ? scheme.onSurface : mark == Mark.none ? scheme.surface : Colors.white)),
              ),
      ),
    );
  }
}

String _markWords(Mark mark) => switch (mark) { Mark.right => tr('right'), Mark.near => tr('elsewhere'), Mark.none => tr('not in it') };

/// The guesses for a word. Without [letters] only how close they were.
class DuelGrid extends StatelessWidget {
  const DuelGrid(this.word, this.guesses, {super.key, required this.size, this.letters = true, this.typed, this.onTap, this.rows = WordDuel.tries});
  final String word;
  final List<String> guesses;
  final double size;
  final bool letters;

  /// What is being typed, on the next line.
  final String? typed;

  /// One of those was tapped.
  final void Function(int x)? onTap;
  final int rows;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        spacing: size * 0.1,
        children: [
          for (var y = 0; y < rows; y++)
            Semantics(
              label: y < guesses.length
                  ? [for (final (i, m) in WordDuel.marks(word, guesses[y]).indexed) '${letters ? '${guesses[y][i]} ' : ''}${_markWords(m)}'].join(', ')
                  : y == guesses.length
                      ? typed?.replaceAll(' ', '')
                      : null,
              excludeSemantics: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: size * 0.1,
                children: [
                  for (var x = 0; x < WordDuel.size; x++)
                    y < guesses.length
                        ? _Turned(
                            key: ValueKey((y, guesses[y], x)),
                            after: x,
                            child: DuelTile(letters ? guesses[y][x] : '', WordDuel.marks(word, guesses[y])[x], size: size),
                          )
                        : GestureDetector(
                            onTap: onTap == null || y > guesses.length || typed == null || typed![x] == ' ' ? null : () => onTap!(x),
                            child: DuelTile(y > guesses.length || typed == null ? '' : typed![x].trim(), null, size: size),
                          ),
                ],
              ),
            ),
        ],
      );
}

/// A tile that turns over when it comes, one after the other.
class _Turned extends StatelessWidget {
  const _Turned({super.key, required this.after, required this.child});
  final int after;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
        tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1.0 : 0.0, end: 1.0),
        duration: Duration(milliseconds: 260 + 140 * after),
        curve: Interval(140 * after / (260 + 140 * after), 1, curve: Curves.easeOutBack),
        builder: (_, done, child) => Transform.scale(scaleY: done, child: child),
        child: child,
      );
}

/// Word duel, for who sits at [seat]. Without it one looks on.
class DuelView extends ConsumerStatefulWidget {
  const DuelView(this.round, {super.key, required this.seat, required this.names, this.onPlay});
  final WordDuel round;
  final int? seat;
  final List<String> names;

  /// Null when there is nothing more to guess for now.
  final void Function(String move)? onPlay;

  @override
  ConsumerState<DuelView> createState() => _DuelViewState();
}

class _DuelViewState extends ConsumerState<DuelView> {
  static const _size = 32.0;
  final _focus = FocusNode();
  static final _none = ' ' * WordDuel.size;

  /// With a space where there is no letter.
  String _typed = _none, _wrong = '';

  /// How many of the words before were looked at.
  late int _seen = widget.round.past.length - (widget.seat != null && widget.round.guesses[widget.seat!].isNotEmpty ? 0 : 1);

  @override
  void didUpdateWidget(DuelView old) {
    super.didUpdateWidget(old);
    if (widget.onPlay == null) {
      _typed = _none;
      _wrong = '';
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  bool get _over => widget.round.end != null || _seen < widget.round.past.length && widget.round.past.isNotEmpty;

  void _type(String letter) {
    final free = _typed.indexOf(' ');
    if (widget.onPlay == null || _over || free < 0) return;
    unawaited(HapticFeedback.selectionClick());
    _set(free, letter);
  }

  void _erase() {
    final last = _typed.trimRight().length - 1;
    if (last >= 0) _set(last, ' ');
  }

  void _set(int x, String letter) => setState(() {
        _typed = _typed.replaceRange(x, x + 1, letter);
        _wrong = '';
      });

  void _guess() {
    final round = widget.round, play = widget.onPlay, seat = widget.seat;
    if (play == null || seat == null || _over) return;
    final list = round.checks ? ref.read(wordListProvider(round.letters)).value : null;
    final wrong = _typed.contains(' ')
        ? tr('Five letters, please')
        : round.guesses[seat].contains(_typed)
            ? tr('Already tried')
            : list != null && !list.has(_typed)
                ? tr('Not in the word list: {0}', [_typed])
                : switch (round.misses(seat, _typed)) { final letter? => tr('Use the letters you found: {0}', [letter]), _ => '' };
    if (wrong.isNotEmpty) {
      unawaited(HapticFeedback.heavyImpact());
      return setState(() => _wrong = wrong);
    }
    play(round.says(_typed));
    setState(() => _typed = _none);
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent || HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _erase();
    } else if (event.logicalKey == LogicalKeyboardKey.enter) {
      _guess();
    } else if (event.character?.toUpperCase() case final c? when RegExp(r'^[A-Z]$').hasMatch(c)) {
      _type(c);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final round = widget.round, seat = widget.seat, theme = Theme.of(context);
    if (_over) return _Result(round, names: widget.names, seat: seat, onNext: round.end != null ? null : () => setState(() => _seen = round.past.length));
    if (round.checks && seat != null) ref.watch(wordListProvider(round.letters));
    final word = round.word, own = seat == null || round.out.contains(seat) ? null : round.guesses[seat];
    final count = round.words.length;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          if (count > 1) Text(tr('Word {0} of {1}', [round.past.length + 1, count]), style: theme.textTheme.bodySmall),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 16,
            children: [
              if (own != null)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _focus.requestFocus,
                  child: DuelGrid(word, own, size: _size, typed: widget.onPlay == null ? null : _typed, onTap: (x) => _set(x, ' ')),
                ),
              // How the others get on, but not with what. Beside it: on a phone
              // the keys are to stay in sight.
              if (round.guesses.indexed.any((g) => g.$1 != seat && !round.out.contains(g.$1))) Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: _size * 6.5),
                  child: Wrap(
                    direction: own == null ? Axis.horizontal : Axis.vertical,
                    alignment: WrapAlignment.center,
                    spacing: 10,
                    runSpacing: 12,
                    children: [
                      for (final (i, guesses) in round.guesses.indexed)
                        if (i != seat && !round.out.contains(i))
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 3,
                            children: [
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 58),
                                child: Text(widget.names[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall),
                              ),
                              DuelGrid(word, guesses, size: 8, letters: false),
                            ],
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (own != null) ...[
            if (_wrong.isNotEmpty) Semantics(liveRegion: true, child: Text(_wrong, style: TextStyle(color: theme.colorScheme.error))),
            if (widget.onPlay != null)
              _Keys(round.letters, {
                for (final g in own)
                  for (final (i, m) in WordDuel.marks(word, g).indexed) (g[i], m),
              }, onLetter: _type, onErase: _erase, onDone: _typed.contains(' ') ? null : _guess)
            else
              Text(own.contains(word) ? tr('You got it! Waiting for the others') : tr('No more tries. You\'ll see the word when everyone\'s done'), textAlign: TextAlign.center),
          ],
        ],
      ),
    );
  }
}

class _Keys extends StatelessWidget {
  const _Keys(this.letters, this.known, {required this.onLetter, required this.onErase, required this.onDone});
  final Letters letters;
  final Set<(String, Mark)> known;
  final void Function(String) onLetter;
  final VoidCallback onErase;

  /// Null while letters are missing.
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The best that is known of it.
    Mark? markOf(String l) => Mark.values.where((m) => known.contains((l, m))).firstOrNull;
    Widget key({required VoidCallback onTap, required String label, required Widget child, Mark? mark, int flex = 2}) => Expanded(
          flex: flex,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Semantics(
              button: true,
              label: label,
              excludeSemantics: true,
              onTap: onTap,
              child: Material(
                color: mark == null ? scheme.surfaceContainerHighest : mark == Mark.none ? scheme.surfaceContainerHighest.withValues(alpha: 0.3) : DuelTile.colorOf(context, mark),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(7),
                  side: mark == Mark.near ? const BorderSide(color: Colors.white, width: 2.5, strokeAlign: -2) : BorderSide.none,
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  // The chat's own keyboard is to stay as it is.
                  canRequestFocus: false,
                  onTap: onTap,
                  child: SizedBox(
                    height: 44,
                    child: Center(
                      child: DefaultTextStyle.merge(
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16, color: mark == null ? scheme.onSurface : mark == Mark.none ? scheme.onSurface.withValues(alpha: 0.38) : Colors.white),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    // The M is where it is in English, so that both have the same shape.
    final rows = letters == Letters.french ? const ['AZERTYUIOP', 'QSDFGHJKL', 'WXCVBNM'] : const ['QWERTYUIOP', 'ASDFGHJKL', 'ZXCVBNM'];
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        for (final (i, row) in rows.indexed)
          Row(
            children: [
              if (i == 1) const Spacer(),
              for (final l in row.split('')) key(onTap: () => onLetter(l), label: [l, if (markOf(l) case final mark?) _markWords(mark)].join(', '), mark: markOf(l), child: Text(l)),
              if (i == 1) const Spacer(),
              if (i == 2) ...[
                key(onTap: onErase, label: tr('Erase'), child: const Icon(Icons.backspace_outlined, size: 18)),
                // Where a keyboard has Enter.
                Expanded(
                  flex: 4,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: FilledButton(
                      onPressed: onDone,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        minimumSize: const Size(0, 44),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
                      ),
                      child: FittedBox(child: Text(tr('Guess'))),
                    ),
                  ),
                ),
              ],
            ],
          ),
      ],
    );
  }
}

/// The word, and how all came to it.
class _Result extends StatelessWidget {
  const _Result(this.round, {required this.names, required this.seat, this.onNext});
  final WordDuel round;
  final List<String> names;
  final int? seat;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final word = round.words[round.past.length - 1], all = round.past.last;
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12,
      children: [
        Text(tr('It was {0}', [word]), style: theme.textTheme.titleMedium),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 18,
          runSpacing: 12,
          children: [
            for (final (i, guesses) in all.indexed)
              if (guesses.isNotEmpty)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    Text(names[i], style: TextStyle(fontWeight: i == seat ? FontWeight.w700 : null)),
                    DuelGrid(word, guesses, size: 25, rows: guesses.length),
                    Text(tr('Points: {0}', [round.out.contains(i) ? 0 : WordDuel.points(word, guesses)]), style: theme.textTheme.bodySmall),
                  ],
                ),
          ],
        ),
        if (onNext != null) FilledButton(onPressed: onNext, child: Text(tr('Next word'))),
      ],
    );
  }
}
