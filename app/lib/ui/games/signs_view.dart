import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/signs.dart';
import '../../words/tr.dart';

/// Rock, paper, scissors, for who sits at [seat]. Without it one looks on.
class SignsView extends StatelessWidget {
  const SignsView(this.round, {super.key, required this.seat, required this.names, this.onPlay});
  final Signs round;
  final int? seat;
  final List<String> names;

  /// Null when the user has thrown already.
  final void Function(String move)? onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme, play = onPlay;
    final own = seat == null ? null : round.thrown[seat!];
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 14,
      children: [
        if (round.last case final last?)
          _Reveal(key: ValueKey(round.count), last, names: names, seat: seat)
        else
          Text(tr('All throw at the same time'), style: theme.textTheme.bodySmall),
        if (round.end == null) ...[
          if (play != null) Semantics(liveRegion: true, child: Text(tr('Throw {0}: what will it be?', [round.count]))),
          if (seat != null && !round.out.contains(seat))
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final sign in round.signs)
                  Semantics(
                    button: play != null,
                    selected: own == sign,
                    label: tr(sign.english),
                    excludeSemantics: true,
                    onTap: play == null ? null : () => play(round.throws(sign)),
                    child: Opacity(
                      opacity: play != null || own == sign ? 1 : 0.3,
                      child: Material(
                        color: own == sign ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(18),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: play == null ? null : () => play(round.throws(sign)),
                          child: SizedBox(
                            width: 84,
                            height: 88,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              spacing: 4,
                              children: [
                                Text(sign.emoji, style: const TextStyle(fontSize: 38, height: 1.1)),
                                Text(tr(sign.english), style: theme.textTheme.labelSmall),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          if (own != null) Text(tr('Thrown. The others don\'t see it yet.'), style: theme.textTheme.bodySmall),
        ],
      ],
    );
  }
}

/// The fists shake three times, and then it shows.
class _Reveal extends StatelessWidget {
  const _Reveal(this.last, {super.key, required this.names, required this.seat});
  final ({List<Sign?> signs, Set<int> won}) last;
  final List<String> names;
  final int? seat;

  static const _shaking = 0.75;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final said = switch (last.won.length) {
      0 => tr('Nobody gets a point'),
      _ when last.won.contains(seat) => tr('A point for you!'),
      _ => tr('A point for {0}', [last.won.map((i) => names[i]).join(', ')]),
    };
    return TweenAnimationBuilder(
      tween: Tween(begin: MediaQuery.disableAnimationsOf(context) ? 1.0 : 0.0, end: 1.0),
      duration: const Duration(milliseconds: 1300),
      builder: (context, done, _) {
        final shown = done >= _shaking;
        final up = shown ? 0.0 : -16 * sin(done / _shaking * 3 * pi).abs();
        final grown = shown ? 1 + 0.25 * sin((done - _shaking) / (1 - _shaking) * pi) : 1.0;
        return Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 18,
              runSpacing: 10,
              children: [
                for (final (i, sign) in last.signs.indexed)
                  if (sign != null)
                    Semantics(
                      label: '${names[i]}: ${tr(sign.english)}',
                      excludeSemantics: true,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Transform.translate(
                            offset: Offset(0, up),
                            child: Transform.scale(
                              scale: last.won.contains(i) ? grown : 1,
                              child: Opacity(
                                opacity: !shown || last.won.isEmpty || last.won.contains(i) ? 1 : 0.45,
                                child: Text((shown ? sign : Sign.rock).emoji, style: const TextStyle(fontSize: 54, height: 1.2)),
                              ),
                            ),
                          ),
                          Text(names[i], style: theme.textTheme.bodySmall?.copyWith(fontWeight: shown && last.won.contains(i) ? FontWeight.w700 : null)),
                        ],
                      ),
                    ),
              ],
            ),
            Opacity(opacity: shown ? 1 : 0, child: Text(said, textAlign: TextAlign.center, style: theme.textTheme.titleMedium)),
          ],
        );
      },
    );
  }
}
