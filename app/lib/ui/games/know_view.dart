import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/questions_told.dart';
import '../../games/know.dart';
import '../celebration.dart';
import '../../words/tr.dart';

/// How well do you know me: the questions, the wait for the other one, and what
/// came of it.
class KnowView extends StatefulWidget {
  const KnowView(this.game, {super.key, required this.id, required this.side, required this.names, required this.over, this.onDone, required this.onAgain});
  final Know game;
  final String id;

  /// Which one the user is, null for who only looks on.
  final int? side;

  /// By side. The user is "You".
  final List<String> names;
  final bool over;

  /// Null when there is nothing to answer.
  final void Function(Answers)? onDone;

  /// Another game. Null when it isn't offered.
  final VoidCallback? onAgain;

  @override
  State<KnowView> createState() => _KnowViewState();
}

class _KnowViewState extends State<KnowView> {
  /// What was answered so far, also while the game is closed: the user's own
  /// answer and the guess, in turn.
  static final _begun = <String, List<int>>{};

  /// The games whose answers were turned over already.
  static final _seen = <String>{};

  List<int> get _said => _begun[widget.id] ??= [];
  List<Question> get _questions => widget.game.set.questions;

  /// The answer that turns over.
  int _shown = 0;
  DateTime? _ended;

  String _word(String option) => switch (option) { Question.other => widget.names[0], Question.by => widget.names[1], _ => trQuestion(option) };

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: widget.game.done
            ? _seen.contains(widget.id) ? _end(context) : _turn(context)
            : widget.over ? _again
            : widget.onDone != null ? _ask(context) : _wait(context),
      );

  Widget get _again => Center(
        child: widget.onAgain == null ? null : FilledButton.icon(onPressed: widget.onAgain, icon: const Icon(Icons.replay), label: Text(tr('More questions'))),
      );

  Widget _ask(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final them = widget.names[1 - (widget.side ?? 0)];
    final n = _said.length;
    if (n == _questions.length * 2) {
      return Column(
        spacing: 12,
        children: [
          Text('${tr('That\'s all.')} ${widget.game.said.isEmpty ? tr('You\'ll see the answers once {0} is done.', [them]) : tr('Ready for the answers?')}', textAlign: TextAlign.center),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 8,
            children: [
              TextButton(onPressed: () => setState(_said.removeLast), child: Text(tr('Back'))),
              FilledButton(
                onPressed: () {
                  final said = _begun.remove(widget.id)!;
                  widget.onDone!(Answers([for (var i = 0; i < said.length; i += 2) said[i]], [for (var i = 1; i < said.length; i += 2) said[i]]));
                },
                child: Text(tr('Send answers')),
              ),
            ],
          ),
        ],
      );
    }
    final question = _questions[n ~/ 2], guessing = n.isOdd;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: n == 0 ? null : IconButton(onPressed: () => setState(_said.removeLast), tooltip: tr('Back'), icon: const Icon(Icons.arrow_back)),
            ),
            Expanded(child: LinearProgressIndicator(value: n / (_questions.length * 2), borderRadius: BorderRadius.circular(4), semanticsLabel: tr('Answered'))),
            SizedBox(width: 64, child: Text(tr('{0} of {1}', [n ~/ 2 + 1, _questions.length]), textAlign: TextAlign.end, style: theme.textTheme.bodySmall)),
          ],
        ),
        const SizedBox(height: 8),
        Text(trQuestion(question.ask), textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        // The two look different: it is easily mixed up.
        Text(
          guessing ? tr('And what does {0} say?', [them]) : tr('What do you say?'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleSmall?.copyWith(color: guessing ? scheme.tertiary : scheme.primary),
        ),
        const SizedBox(height: 8),
        for (final (i, option) in question.options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: guessing ? scheme.tertiaryContainer : scheme.secondaryContainer,
                foregroundColor: guessing ? scheme.onTertiaryContainer : scheme.onSecondaryContainer,
              ),
              onPressed: () => setState(() => _said.add(i)),
              child: Text(_word(option), textAlign: TextAlign.center),
            ),
          ),
      ],
    );
  }

  Widget _wait(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          spacing: 12,
          children: [
            Icon(Icons.hourglass_top, size: 40, color: Theme.of(context).colorScheme.primary),
            Text(
              widget.side == null ? tr('They are still answering.') : tr('Answers sent. You\'ll see them once {0} is done.', [widget.names[1 - widget.side!]]),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );

  /// Whose guess comes first: the user's.
  List<int> get _sides => widget.side == 1 ? const [1, 0] : const [0, 1];

  String _guessed(int side) => side == widget.side ? tr('You guessed') : tr('{0} guessed', [widget.names[side]]);
  String _says(int side) => side == widget.side ? tr('You say') : tr('{0} says', [widget.names[side]]);

  Widget _turn(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final question = _questions[_shown], last = _shown == _questions.length - 1;
    void end() => setState(() {
          _seen.add(widget.id);
          _ended = DateTime.now();
        });
    return TweenAnimationBuilder(
      key: ValueKey(_shown),
      tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1.0 : 0.0, end: 1.0),
      duration: const Duration(milliseconds: 1500),
      builder: (_, t, _) {
        // One after the other.
        double open(int n) => ((t - 0.25 - 0.35 * n) / 0.3).clamp(0.0, 1.0);
        final upTo = _shown + (open(1) > 0.5 ? 1 : 0);
        int score(int side) => [for (var i = 0; i < upTo; i++) widget.game.knew(side, i)].where((k) => k).length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final side in _sides) Text('${widget.names[side]}: ${score(side)}', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
            Text(trQuestion(question.ask), textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
            for (final (n, side) in _sides.indexed)
              Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, 0.0012)
                  ..rotateX(sin(open(n) * pi) * pi / 2),
                child: _Answer(
                  guess: '${_guessed(side)}: ${_word(question.options[widget.game.said[side]!.guess[_shown]])}',
                  answer: '${_says(1 - side)}: ${_word(question.options[widget.game.said[1 - side]!.own[_shown]])}',
                  right: open(n) > 0.5 ? widget.game.knew(side, _shown) : null,
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: [
                if (!last) TextButton(onPressed: end, child: Text(tr('Skip to the end'))),
                FilledButton(
                  onPressed: last ? end : () => setState(() => _shown++),
                  style: FilledButton.styleFrom(backgroundColor: last ? scheme.tertiary : null, foregroundColor: last ? scheme.onTertiary : null),
                  child: Text(last ? tr('Who won?') : tr('Next')),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _end(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final game = widget.game;
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            for (final side in _sides)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 4,
                children: [
                  Text(
                    side == widget.side
                        ? tr('You know {0} {1}%', [widget.names[1 - side], game.percent(side)])
                        : tr('{0} knows {1} {2}%', [widget.names[side], 1 - side == widget.side ? tr('you') : widget.names[1 - side], game.percent(side)]),
                    style: theme.textTheme.titleMedium,
                  ),
                  TweenAnimationBuilder(
                    tween: Tween(begin: 0.0, end: game.percent(side) / 100),
                    duration: const Duration(milliseconds: 1200),
                    curve: Curves.easeOutCubic,
                    builder: (_, much, _) => ExcludeSemantics(
                      child: LinearProgressIndicator(
                        value: much,
                        minHeight: 12,
                        borderRadius: BorderRadius.circular(6),
                        color: side == _sides.first ? scheme.primary : scheme.tertiary,
                      ),
                    ),
                  ),
                ],
              ),
            Text(verdict(game, widget.side, widget.names), textAlign: TextAlign.center, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            _again,
            for (final (i, question) in _questions.indexed) ...[
              const Divider(height: 8),
              Text(trQuestion(question.ask), style: theme.textTheme.titleSmall),
              for (final side in _sides)
                _Answer(
                  guess: '${_guessed(side)}: ${_word(question.options[game.said[side]!.guess[i]])}',
                  answer: '${_says(1 - side)}: ${_word(question.options[game.said[1 - side]!.own[i]])}',
                  right: game.knew(side, i),
                  small: true,
                ),
            ],
          ],
        ),
        if (_ended case final at?) Positioned.fill(child: Celebration(newest: (id: widget.id, text: confetti, at: at))),
      ],
    );
  }
}

/// Who won, and what to think of it.
String verdict(Know game, int? side, List<String> names) {
  final both = game.score(0) + game.score(1), all = game.set.questions.length * 2;
  final won = switch (game.winner) { null => tr('A draw!'), final w when w == side => tr('You win!'), final w => tr('{0} wins!', [names[w]]) };
  final much = both / all;
  return '$won ${much == 1 ? tr('Are you the same person?') : much >= 0.8 ? tr('You two finish each other\'s sandwiches.') : much >= 0.6 ? tr('Not bad at all.') : much >= 0.4 ? tr('Still some secrets left.') : much > 0.15 ? tr('Oh dear. You should talk more.') : tr('Have you met?')}';
}

/// A guess, and what it was. [right] is null while it isn't told.
class _Answer extends StatelessWidget {
  const _Answer({required this.guess, required this.answer, required this.right, this.small = false});
  final String guess, answer;
  final bool? right;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final color = right == true ? scheme.onPrimaryContainer : scheme.onSurface;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: small ? 6 : 12),
      decoration: BoxDecoration(color: right == true ? scheme.primaryContainer : scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
      child: Row(
        spacing: 10,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(right == null ? '…' : answer, style: (small ? theme.textTheme.bodyMedium : theme.textTheme.titleMedium)?.copyWith(color: color, fontWeight: FontWeight.w600)),
                Text(guess, style: theme.textTheme.bodySmall?.copyWith(color: color)),
              ],
            ),
          ),
          switch (right) {
            null => Icon(Icons.question_mark, color: color),
            true => Icon(Icons.check_circle, color: scheme.primary, semanticLabel: tr('Right')),
            false => Icon(Icons.close, color: scheme.error, semanticLabel: tr('Wrong')),
          },
        ],
      ),
    );
  }
}
