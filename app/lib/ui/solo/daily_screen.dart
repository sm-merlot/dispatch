import 'dart:async';

import 'package:flutter/material.dart';

import '../../chat/client.dart';
import '../../games/daily.dart';
import '../../games/word_by_word.dart';
import '../../sound/sounds.dart';
import '../../words/tr.dart';
import '../games/duel_view.dart';
import 'result_picture.dart';
import 'solo.dart';

/// The word of the day, in the same words as a word duel.
class DailyScreen extends StatefulWidget {
  const DailyScreen({super.key, required this.client});
  final ChatClient client;

  @override
  State<DailyScreen> createState() => _DailyScreenState();
}

class _DailyScreenState extends State<DailyScreen> with WidgetsBindingObserver {
  Letters _letters = language.frenchToo ? Letters.french : Letters.english;
  Daily? _now;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// It may be another day by now.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _now?.day != Daily.dayOf(DateTime.now())) unawaited(_load());
  }

  Future<void> _load() async {
    final letters = _letters, kept = await SoloStore.text('daily ${letters.code}');
    if (mounted && letters == _letters) setState(() => _now = Daily.read(letters, kept, DateTime.now()));
  }

  void _guess(String move) {
    final next = _now!.guess(move);
    unawaited(SoloStore.keep('daily ${next.letters.code}', next.text));
    sounds.play(!next.over ? Sfx.place : next.won ? Sfx.win : Sfx.lose);
    setState(() => _now = next);
  }

  @override
  Widget build(BuildContext context) {
    final now = _now, round = now?.round;
    return Scaffold(
      appBar: AppBar(title: Text(SoloKind.daily.title)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                spacing: 16,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final l in Letters.values)
                        ChoiceChip(
                          label: Text(switch (l) { Letters.english => tr('English'), Letters.french => tr('French') }),
                          selected: l == _letters,
                          onSelected: (_) {
                            setState(() {
                              _letters = l;
                              _now = null;
                            });
                            unawaited(_load());
                          },
                        ),
                    ],
                  ),
                  if (now != null && round != null)
                    if (now.over) ...[
                      DuelGrid(now.word, now.guesses, size: 44, rows: now.guesses.length),
                      SoloEnd(
                        now.won ? tr('You got it') : tr('It was {0}', [now.word]),
                        more: [if (now.streak > 1) tr('{0} days in a row', [now.streak]), tr('Next word tomorrow')].join('\n'),
                        onShare: () => shareResult(context, widget.client, SoloKind.daily, '${tr('Daily word')} ${now.day}: ${now.tries}', ResultPicture.daily(now), instead: '\n${now.squares}'),
                      ),
                    ] else
                      DuelView(round, key: ValueKey((now.letters, now.day)), seat: 0, names: [tr('You')], onPlay: _guess),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
