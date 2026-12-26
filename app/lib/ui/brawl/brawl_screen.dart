import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../games/brawl.dart';
import '../../games/table.dart';
import '../../words/tr.dart';
import 'controls.dart';
import 'painter.dart';

/// A fight against the computer. First who one is and against how many.
class BrawlScreen extends StatefulWidget {
  const BrawlScreen({super.key, this.seed});

  /// Only for tests: otherwise each fight is another one.
  final int? seed;

  @override
  State<BrawlScreen> createState() => _BrawlScreenState();
}

class _BrawlScreenState extends State<BrawlScreen> {
  Fighter _me = Fighter.dot;
  int _others = 1, _skill = 1, _round = 0;
  bool _on = false;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(const []);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    (String, String) about(Fighter f) => switch (f) {
          Fighter.dot => (tr('Rolls into you, or bounces on you'), tr('Best at nothing')),
          Fighter.spike => (tr('Shoots, or dives down point first'), tr('Light, so it flies far')),
          Fighter.brick => (tr('Drops on you, or turns to stone for a moment'), tr('Slow, and jumps badly')),
          Fighter.plank => (tr('Topples onto you like a tree, or stretches up. The longest arms'), tr('Easy to hit, and helpless after toppling')),
          Fighter.whirl => (tr('Spins and sends shots back, or sucks you in like a tornado'), tr('Slides about on its tip, and gets dizzy for longer')),
          Fighter.hoop => (tr('Throws a ring that comes back, or turns your hit against you. Shots fly through it'), tr('Short arms')),
          Fighter.twinkle => (tr('Falls on you like a shooting star, or bursts. Jumps four times'), tr('The lightest of all')),
          Fighter.blob => (tr('Melts into a puddle and pops up under you, or shoots up like a spring'), tr('Hits softly')),
        };
    if (_on) {
      final seed = (widget.seed ?? Setup.newSeed()) + _round;
      final chance = Random(seed);
      return BrawlFight(
        key: ValueKey(_round),
        fighters: [_me, for (var i = 0; i < _others; i++) Fighter.values[chance.nextInt(Fighter.values.length)]],
        skill: _skill,
        seed: seed,
        onAgain: () => setState(() => _round++),
        onEnd: () => setState(() => _on = false),
      );
    }
    final theme = Theme.of(context);
    Widget choose(String ask, List<(int, String)> options, int now, void Function(int) set) => Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Text(ask, style: theme.textTheme.titleSmall),
            Wrap(spacing: 8, children: [for (final (value, label) in options) ChoiceChip(label: Text(label), selected: value == now, onSelected: (_) => setState(() => set(value)))]),
          ],
        );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Dust-up')), toolbarHeight: 48),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              spacing: 14,
              children: [
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in Fighter.values)
                      Semantics(
                        selected: f == _me,
                        child: Material(
                          color: f == _me ? theme.colorScheme.primaryContainer : theme.colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(16),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => setState(() => _me = f),
                            child: SizedBox(
                              width: 86,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                child: Column(children: [FighterView(f, f.index, size: 58), Text(f.title, style: theme.textTheme.titleSmall)]),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                // As high for all, so that nothing jumps.
                SizedBox(
                  height: 44,
                  child: Column(children: [
                    Text(about(_me).$1, textAlign: TextAlign.center),
                    Text(tr('Weak: {0}', [about(_me).$2]), textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                  ]),
                ),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 32,
                  runSpacing: 12,
                  children: [
                    choose(tr('Against how many'), [for (final n in const [1, 2, 3, 7]) (n, '$n')], _others, (n) => _others = n),
                    choose(tr('How good they are'), [(0, tr('Sleepy')), (1, tr('Awake')), (2, tr('Nasty'))], _skill, (n) => _skill = n),
                  ],
                ),
                FilledButton(onPressed: () => setState(() => _on = true), child: Text(tr('Fight!'))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BrawlFight extends StatefulWidget {
  const BrawlFight({super.key, required this.fighters, required this.skill, required this.seed, required this.onAgain, required this.onEnd});

  /// The user is the first.
  final List<Fighter> fighters;
  final int skill, seed;
  final VoidCallback onAgain, onEnd;

  @override
  State<BrawlFight> createState() => BrawlFightState();
}

class BrawlFightState extends State<BrawlFight> with SingleTickerProviderStateMixin {
  late final game = Brawl(widget.fighters, seed: widget.seed);
  late final _rivals = [for (var i = 1; i < widget.fighters.length; i++) Rival(i, skill: widget.skill, seed: widget.seed + i)];
  final _pressed = Pressed(), _show = Show(), _keys = FocusNode();
  final _frame = ValueNotifier(0);
  late final Ticker _ticker = createTicker(_tick);
  late final AppLifecycleListener _life;
  static const _step = 1000000 ~/ Brawl.perSecond, _ready = 90;
  Duration _last = Duration.zero;
  int _owed = 0, _count = _ready;
  bool _paused = false;
  double _shape = 16 / 9;

  @override
  void initState() {
    super.initState();
    _ticker.start();
    _life = AppLifecycleListener(onInactive: () => _pause(true));
  }

  @override
  void dispose() {
    _life.dispose();
    _ticker.dispose();
    _frame.dispose();
    _keys.dispose();
    super.dispose();
  }

  void _pause(bool on) {
    if (!mounted || game.over || on == _paused) return;
    setState(() => _paused = on);
  }

  /// The fight goes at the same speed on every screen.
  void _tick(Duration now) {
    // After a hiccup it doesn't race to catch up.
    _owed = min(_owed + (now - _last).inMicroseconds, _step * 4);
    _last = now;
    if (_paused) {
      _owed = 0;
      return;
    }
    while (_owed >= _step) {
      _owed -= _step;
      if (_count > 0) {
        _count--;
      } else {
        final was = game.over;
        game.step([_pressed.all, for (final r in _rivals) r.press(game)]);
        for (final b in game.bangs) {
          if (b.seat == 0) b.out ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact();
        }
        if (game.over && !was) setState(() {});
      }
      _show.follow(game, _shape);
      if (game.over) game.bangs.clear();
    }
    _frame.value++;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const outline = [Shadow(blurRadius: 6), Shadow(blurRadius: 2)];
    const big = TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w900, shadows: outline);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (gone, _) => gone ? null : widget.onEnd(),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _keys,
          autofocus: true,
          onKeyEvent: (_, e) {
            if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
              _pause(!_paused);
              return KeyEventResult.handled;
            }
            return _pressed.key(e) ? KeyEventResult.handled : KeyEventResult.ignored;
          },
          child: LayoutBuilder(builder: (context, box) {
            _shape = box.maxWidth / box.maxHeight;
            return Stack(
              children: [
                Positioned.fill(child: CustomPaint(painter: BrawlPainter(game, _show, dark: dark, me: 0, repaint: _frame))),
                Positioned.fill(right: box.maxWidth * 0.52, child: Stick(_pressed)),
                Positioned(right: 14 + MediaQuery.paddingOf(context).right, bottom: 14, child: Buttons(_pressed, labels: [tr('Jump'), tr('Hit'), tr('Special')])),
                Positioned(
                  left: 60,
                  right: 60,
                  top: 6,
                  child: IgnorePointer(
                    child: ValueListenableBuilder(
                      valueListenable: _frame,
                      builder: (_, _, _) => Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [for (final (i, b) in game.bodies.indexed) _Score(b, i, mine: i == 0)],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 8 + MediaQuery.paddingOf(context).right,
                  top: 4,
                  child: IconButton(tooltip: tr('Pause'), color: Colors.white, icon: const Icon(Icons.pause), onPressed: () => _pause(true)),
                ),
                if (!_paused && !game.over)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: ValueListenableBuilder(
                          valueListenable: _frame,
                          builder: (_, _, _) => Text(_count > 0 ? '${(_count / 30).ceil()}' : game.time < 40 ? tr('Fight!') : '', style: big),
                        ),
                      ),
                    ),
                  ),
                if (_paused || game.over)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black45,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 16,
                        children: [
                          Text(!game.over ? tr('Pause') : game.winner == 0 ? tr('You won') : tr('The computer won'), style: big),
                          Wrap(spacing: 12, children: [
                            if (game.over)
                              FilledButton(autofocus: true, onPressed: widget.onAgain, child: Text(tr('Once more')))
                            else
                              FilledButton(autofocus: true, onPressed: () => _pause(false), child: Text(tr('Go on'))),
                            FilledButton.tonal(onPressed: widget.onEnd, child: Text(tr('Stop'))),
                          ]),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          }),
        ),
      ),
    );
  }
}

/// How hurt somebody is, from white to red, and what is left of their lives.
class _Score extends StatelessWidget {
  const _Score(this.body, this.seat, {required this.mine});
  final Body body;
  final int seat;
  final bool mine;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: body.gone ? 0.35 : 1,
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 3, 10, 3),
          decoration: BoxDecoration(
            color: Colors.black45,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: mine ? Colors.white : brawlColors[seat % brawlColors.length], width: 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              FighterView(body.fighter, seat, size: 26),
              Text('${body.harm}%', style: TextStyle(color: Color.lerp(Colors.white, const Color(0xffff5a4a), min(body.harm / 130, 1)), fontWeight: FontWeight.w800, fontSize: 17)),
              Row(
                spacing: 3,
                children: [for (var i = 0; i < body.lives; i++) Container(width: 7, height: 7, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle))],
              ),
            ],
          ),
        ),
      );
}
