import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../chat/client.dart';
import '../../games/brawl.dart';
import '../../games/score.dart';
import '../../games/table.dart';
import '../../words/tr.dart';
import 'controls.dart';
import 'painter.dart';
import 'score_view.dart';

/// A fight against the computer. First who one is and against how many.
class BrawlScreen extends StatefulWidget {
  const BrawlScreen({super.key, this.seed, this.client, this.chat, this.contest = Contest.fight});

  /// The chat it was opened from, to share results in.
  final ChatClient? client;
  final String? chat;

  /// Chosen at first.
  final Contest contest;

  /// Only for tests: otherwise each fight is another one.
  final int? seed;

  @override
  State<BrawlScreen> createState() => _BrawlScreenState();
}

class _BrawlScreenState extends State<BrawlScreen> {
  Fighter _me = Fighter.dot;
  int _others = 1, _skill = 1, _round = 0;
  late Contest _contest = widget.contest;
  Map<Fighter, int> _bests = const {};
  bool _on = false;

  Future<void> _load() async {
    final contest = _contest, bests = await Score.bests(contest);
    if (mounted && contest == _contest) setState(() => _bests = bests);
  }

  /// Null when there is nobody who could see it.
  void Function(Score)? get _share {
    final client = widget.client, chat = widget.chat;
    if (client == null || chat == null || client.takesOptions(chat)) return null;
    return (score) => client.sendAside(chat, score.text());
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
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
        contest: _contest,
        best: _bests[_me],
        onBest: (score) {
          _bests = {..._bests, score.fighter: score.value};
          unawaited(score.keep());
        },
        onShare: _share,
        fighters: [_me, if (_contest == Contest.fight) for (var i = 0; i < _others; i++) Fighter.values[chance.nextInt(Fighter.values.length)]],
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
                Wrap(spacing: 8, runSpacing: 4, alignment: WrapAlignment.center, children: [
                  for (final c in Contest.values)
                    ChoiceChip(
                      label: Text(c.title),
                      selected: c == _contest,
                      onSelected: (_) {
                        setState(() {
                          _contest = c;
                          _bests = const {};
                        });
                        unawaited(_load());
                      },
                    ),
                ]),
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
                // As high for all where there is room, so that nothing jumps.
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(about(_me).$1, textAlign: TextAlign.center),
                    Text(tr('Weak: {0}', [about(_me).$2]), textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                  ]),
                ),
                if (_contest != Contest.fight) ...[
                  Text(
                    [
                      switch (_contest) {
                        Contest.longShot => tr('Beat up the sandbag for ten seconds. Then hit it once more, as far as you can'),
                        Contest.targets => tr('Break all ten targets, as fast as you can'),
                        _ => tr('They keep coming, and you have one life. How many can you knock out?'),
                      },
                      if (_bests[_me] case final best?) tr('Your best with {0}: {1}', [_me.title, Score.numberOf(_contest, best)]),
                    ].join('\n'),
                    textAlign: TextAlign.center,
                  ),
                  if (_share != null) SizedBox(width: 320, child: ScoreTable(widget.client!, widget.chat!, _contest)),
                ] else Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 32,
                  runSpacing: 12,
                  children: [
                    choose(tr('Against how many'), [for (final n in const [1, 2, 3, 7]) (n, '$n')], _others, (n) => _others = n),
                    choose(tr('How good they are'), [(0, tr('Sleepy')), (1, tr('Awake')), (2, tr('Nasty'))], _skill, (n) => _skill = n),
                  ],
                ),
                FilledButton(onPressed: () => setState(() => _on = true), child: Text(_contest == Contest.fight ? tr('Fight!') : tr('Go!'))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class BrawlFight extends StatefulWidget {
  const BrawlFight({super.key, required this.contest, required this.fighters, required this.skill, required this.seed, required this.best, required this.onBest, required this.onShare, required this.onAgain, required this.onEnd});
  final Contest contest;

  /// With this fighter until now.
  final int? best;
  final void Function(Score) onBest;
  final void Function(Score)? onShare;

  /// The user is the first.
  final List<Fighter> fighters;
  final int skill, seed;
  final VoidCallback onAgain, onEnd;

  @override
  State<BrawlFight> createState() => BrawlFightState();
}

class BrawlFightState extends State<BrawlFight> with SingleTickerProviderStateMixin {
  late final game = _alone ? Brawl.alone(widget.contest, widget.fighters.first, seed: widget.seed) : Brawl(widget.fighters, seed: widget.seed);
  late final _rivals = [
    // The later ones of the horde are better.
    for (final (i, skill) in (_alone ? const [0, 1, 1, 2, 2] : [for (final _ in widget.fighters.skip(1)) widget.skill]).indexed) Rival(i + 1, skill: skill, seed: widget.seed + i + 1),
  ];
  bool get _alone => widget.contest != Contest.fight;

  /// Once it is over. Without a hit there is none.
  Score? _score;
  bool _record = false, _shared = false;

  void _over() {
    if (!_alone || game.result == 0) return;
    final score = _score = Score(widget.contest, widget.fighters.first, game.result);
    final best = widget.best;
    _record = best == null || widget.contest.better(score.value, best);
    if (_record) widget.onBest(score);
  }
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
        game.step([_pressed.all, for (final (i, b) in game.bodies.indexed.skip(1)) b.bag ? 0 : _rivals[i - 1].press(game)]);
        for (final b in game.bangs) {
          if (b.seat == 0) b.out ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact();
        }
        if (game.over && !was) setState(_over);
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
                        children: [
                          if (_alone)
                            Text(
                              switch (widget.contest) {
                                Contest.longShot when game.from != null => Score.numberOf(widget.contest, game.result),
                                Contest.longShot when game.time >= Brawl.beating => tr('Now hit it!'),
                                Contest.longShot => '${((Brawl.beating - game.time) / Brawl.perSecond).ceil()} · ${game.bodies[1].harm}%',
                                Contest.targets => '${game.targets.length} · ${Score.numberOf(widget.contest, game.time)}',
                                _ => tr('{0} knocked out', [game.knocked]),
                              },
                              style: big.copyWith(fontSize: 26, fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                          for (final (i, b) in game.bodies.indexed)
                            if (!_alone || widget.contest == Contest.horde && i == 0) _Score(b, i, mine: i == 0),
                        ],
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
                          builder: (_, _, _) => Text(_count > 0 ? '${(_count / 30).ceil()}' : game.time < 40 ? (_alone ? tr('Go!') : tr('Fight!')) : '', style: big),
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
                          Text(!game.over ? tr('Pause') : _alone ? _score == null ? tr('Missed it') : '${_score!.contest == Contest.horde ? tr('{0} knocked out', [_score!.value]) : _score!.number}${_record ? ' 🎉' : ''}' : game.winner == 0 ? tr('You won') : tr('The computer won'), style: big),
                          if (_score != null) Text(_record ? tr('Your best yet with {0}!', [_score!.fighter.title]) : tr('Your best with {0}: {1}', [_score!.fighter.title, Score.numberOf(widget.contest, widget.best!)]), style: big.copyWith(fontSize: 18)),
                          Wrap(spacing: 12, children: [
                            if (_score case final score? when widget.onShare != null)
                              FilledButton.tonalIcon(
                                onPressed: _shared ? null : () => setState(() {
                                  _shared = true;
                                  widget.onShare!(score);
                                }),
                                icon: Icon(_shared ? Icons.check : Icons.emoji_events),
                                label: Text(_shared ? tr('Shared') : tr('Share in the chat')),
                              ),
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
