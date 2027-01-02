import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../chat/client.dart';
import '../../games/invite.dart';
import '../../games/cabinet.dart';
import '../../games/merge.dart';
import '../../games/secret.dart';
import '../../sound/sounds.dart';
import '../../words/tr.dart';
import '../games/cabinet_screen.dart';
import 'result_picture.dart';
import 'solo.dart';

Color mergeColour(int value) => switch (value) {
      2 => const Color(0xffe9dfd0),
      4 => const Color(0xffe6d2ae),
      8 => const Color(0xffeba868),
      16 => const Color(0xffe58a4b),
      32 => const Color(0xffde6a45),
      64 => const Color(0xffd0452f),
      128 => const Color(0xff2f9c8c),
      256 => const Color(0xff1f8377),
      512 => const Color(0xff2f6fc0),
      1024 => const Color(0xff5a4fc4),
      _ => const Color(0xff7a35b8),
    };

Color mergeInk(int value) => value < 8 ? const Color(0xff5b4a35) : Colors.white;

/// 2048. It goes on where one left it.
class MergeScreen extends StatefulWidget {
  const MergeScreen({super.key, required this.client});
  final ChatClient client;

  @override
  State<MergeScreen> createState() => _MergeScreenState();
}

class _MergeScreenState extends State<MergeScreen> {
  Merge? _game, _before;
  int _best = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final kept = Merge.read(await SoloStore.text('2048')), best = await SoloStore.best('2048');
    if (mounted) {
      setState(() {
        _game = kept ?? Merge.start();
        _best = best ?? 0;
      });
    }
  }

  void _set(Merge game, {Merge? before}) {
    setState(() {
      _game = game;
      _before = before;
    });
    unawaited(SoloStore.keep('2048', game.text));
    if (game.highest == Merge.goal && before != null && before.highest < Merge.goal) {
      unawaited(SoloStore.keepBest(Cabinet.tileKey, Merge.goal).then((_) => mounted ? tellTrophies(context, widget.client) : null));
    }
    if (game.score > _best) {
      _best = game.score;
      unawaited(SoloStore.keepBest('2048', _best));
    }
  }

  Future<void> _tap() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await secret.tap()) return;
    final two = [FastKind.dustUp.title, FastKind.football.title];
    unawaited(HapticFeedback.heavyImpact());
    sounds.play(secret.value ? Sfx.win : Sfx.over);
    messenger.showSnackBar(SnackBar(content: Text(secret.value ? tr('{0} and {1} are back', two) : tr('{0} and {1} are hidden again', two))));
    if (secret.value && mounted) await tellTrophies(context, widget.client);
  }

  void _move(Way way) {
    secret.way(way);
    final game = _game, next = game?.move(way);
    if (next == null) return;
    unawaited(HapticFeedback.selectionClick());
    sounds.play(next.score > game!.score ? Sfx.pop : Sfx.place, loud: 0.7);
    _set(next, before: game);
  }

  @override
  Widget build(BuildContext context) {
    final game = _game, scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(SoloKind.merge.title),
        actions: [
          IconButton(onPressed: _before == null ? null : () => _set(_before!), tooltip: tr('Undo'), icon: const Icon(Icons.undo)),
          IconButton(onPressed: () => _set(Merge.start(), before: _game), tooltip: tr('New game'), icon: const Icon(Icons.replay)),
        ],
      ),
      body: SafeArea(
        child: game == null
            ? const SizedBox()
            : Swipes(
                onWay: _move,
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _tap, child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    spacing: 16,
                    children: [
                      Text('${tr('Points: {0}', [game.score])}   ${tr('Best: {0}', [_best])}', style: Theme.of(context).textTheme.titleMedium),
                      Expanded(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 440),
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: LayoutBuilder(builder: (context, box) {
                                final size = box.maxWidth / Merge.side;
                                Widget tile(Widget? child, Color color) => Padding(
                                      padding: EdgeInsets.all(size * 0.05),
                                      child: DecoratedBox(decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * 0.14)), child: child ?? const SizedBox.expand()),
                                    );
                                return Stack(
                                  children: [
                                    for (var c = 0; c < Merge.side * Merge.side; c++)
                                      Positioned(left: c % Merge.side * size, top: c ~/ Merge.side * size, width: size, height: size, child: tile(null, scheme.surfaceContainerHighest)),
                                    for (final t in game.tiles)
                                      AnimatedPositioned(
                                        key: ValueKey(t.id),
                                        duration: const Duration(milliseconds: 110),
                                        left: t.cell % Merge.side * size,
                                        top: t.cell ~/ Merge.side * size,
                                        width: size,
                                        height: size,
                                        child: TweenAnimationBuilder(
                                          tween: Tween(begin: 0.6, end: 1.0),
                                          duration: const Duration(milliseconds: 160),
                                          curve: Curves.easeOutBack,
                                          builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
                                          child: tile(
                                            Center(
                                              child: Padding(
                                                padding: EdgeInsets.all(size * 0.08),
                                                child: FittedBox(
                                                  child: Text('${t.value}', style: TextStyle(fontSize: size * 0.38, fontWeight: FontWeight.w800, color: mergeInk(t.value))),
                                                ),
                                              ),
                                            ),
                                            mergeColour(t.value),
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              }),
                            ),
                          ),
                        ),
                      ),
                      if (game.stuck)
                        SoloEnd(
                          tr('No more moves'),
                          more: game.score == _best ? tr('Your best yet!') : '',
                          onShare: () => shareResult(context, widget.client, SoloKind.merge, '🔢 2048: ${tr('Points: {0}', [game.score])}', ResultPicture.merge(game)),
                          onAgain: () => _set(Merge.start()),
                        )
                      else
                        Text(tr('Swipe to move the tiles')),
                    ],
                  ),
                )),
              ),
      ),
    );
  }
}
