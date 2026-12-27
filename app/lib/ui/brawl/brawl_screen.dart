import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../chat/client.dart';
import '../../games/brawl.dart';
import '../../games/invite.dart';
import '../../games/score.dart';
import '../../games/table.dart';
import '../../words/tr.dart';
import '../fast/arena.dart';
import '../fast/controller.dart' show Pad;
import '../fast/controls.dart';
import '../fast/nicknames.dart';
import '../fast/room_screen.dart';
import '../fast/setup.dart';
import 'painter.dart';
import 'score_view.dart';
import 'together.dart';

/// A fight against the computer. First who one is and against how many.
class BrawlScreen extends StatefulWidget {
  const BrawlScreen({super.key, this.seed, this.client, this.chat, this.contest});

  /// The chat it was opened from, to share results in.
  final ChatClient? client;
  final String? chat;

  /// Chosen already.
  final Contest? contest;

  /// Only for tests: otherwise each fight is another one.
  final int? seed;

  @override
  State<BrawlScreen> createState() => _BrawlScreenState();
}

class _BrawlScreenState extends State<BrawlScreen> with Sideways {
  Fighter _me = favourite.value;
  int _others = 1, _skill = 1, _round = 0, _place = -1;
  late Contest _contest = widget.contest ?? Contest.fight;

  /// Who, how, and the rest. To beat a result one goes right to the last.
  late int _page = widget.contest == null ? 0 : 2;

  /// Somebody else is chosen from a later page.
  bool _changing = false;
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
  }

  @override
  Widget build(BuildContext context) {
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
        place: PlaceChoice.of(_place, seed),
        seed: seed,
        onAgain: () => setState(() => _round++),
        onEnd: () => setState(() => _on = false),
      );
    }
    if (_page == 0 || _changing) {
      return SetupPage(
        title: tr('Who are you?'),
        onBack: _changing ? () => setState(() => _changing = false) : null,
        action: FilledButton(onPressed: () => setState(() => _changing ? _changing = false : _page = 1), child: Text(_changing ? tr('Done') : tr('Next'))),
        child: FighterPage(_me, (f) => setState(() => _me = f), stats: BrawlMeeting.statsOf),
      );
    }
    final who = WhoButton(_me, () => setState(() => _changing = true));
    if (_page == 1) {
      return SetupPage(
        title: tr('How do you want to play?'),
        onBack: () => setState(() => _page = 0),
        who: who,
        child: ModeList([
          for (final c in Contest.values) ...[
            ModeCard(
              switch (c) { Contest.fight => Icons.smart_toy, Contest.longShot => Icons.straighten, Contest.targets => Icons.gps_fixed, Contest.horde => Icons.groups },
              c.title,
              _about(c),
              () {
                setState(() {
                  _contest = c;
                  _bests = const {};
                  _page = 2;
                });
                unawaited(_load());
              },
            ),
            if (c == Contest.fight && _share != null && widget.chat != widget.client!.account)
              ModeCard(Icons.group, tr('Against each other'), tr('Invite this chat'), () => inviteToPlay(context, widget.client!, widget.chat!, FastKind.dustUp, mine: {'as': _me.name})),
          ],
        ]),
      );
    }
    return SetupPage(
      title: '${tr('Dust-up')}: ${_contest.title}',
      onBack: () => setState(() => _page = 1),
      who: who,
      action: FilledButton(onPressed: () => setState(() => _on = true), child: Text(_contest == Contest.fight ? tr('Fight!') : tr('Go!'))),
      child: SetupList([
        if (_contest == Contest.fight)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 32,
            runSpacing: 12,
            children: [
              Choice(tr('Opponents'), [for (final n in const [1, 2, 3, 7]) (n, '$n')], _others, (n) => setState(() => _others = n)),
              Choice(tr('Difficulty'), skills, _skill, (n) => setState(() => _skill = n)),
              PlaceChoice(_place, (n) => setState(() => _place = n)),
            ],
          )
        else ...[
          Text([_about(_contest), if (_bests[_me] case final best?) tr('Your best with {0}: {1}', [_me.title, Score.numberOf(_contest, best)])].join('\n'), textAlign: TextAlign.center),
          if (_share != null) SizedBox(width: 320, child: ScoreTable(widget.client!, widget.chat!, _contest)),
        ],
        const FightHint(),
      ]),
    );
  }

  static String _about(Contest c) => switch (c) {
        Contest.fight => tr('Against the computer'),
        Contest.longShot => tr('Beat up the sandbag for ten seconds, then hit it as far as you can'),
        Contest.targets => tr('Break all ten targets, as fast as you can'),
        Contest.horde => tr('They keep coming, and you have one life'),
      };
}

List<(int, String)> get skills => [(0, tr('Sleepy')), (1, tr('Awake')), (2, tr('Nasty'))];

/// A question with some answers.
class Choice extends StatelessWidget {
  const Choice(this.ask, this.options, this.now, this.onChange, {super.key});
  final String ask;
  final List<(int, String)> options;
  final int now;
  final void Function(int) onChange;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Text(ask, style: Theme.of(context).textTheme.titleSmall),
          Wrap(spacing: 8, children: [for (final (value, label) in options) ChoiceChip(label: Text(label), selected: value == now, onSelected: (_) => onChange(value))]),
        ],
      );
}

/// Where to fight: by the number of the place, or -1 for any.
class PlaceChoice extends StatelessWidget {
  const PlaceChoice(this.now, this.onChange, {super.key});
  final int now;
  final void Function(int) onChange;

  static Place of(int place, int seed) => Place.values[place < 0 ? seed % Place.values.length : place];

  @override
  Widget build(BuildContext context) => Choice(tr('Where'), [(-1, tr('Surprise me')), for (final p in Place.values) (p.index, p.title)], now, onChange);
}

/// What one should know about the buttons.
class FightHint extends StatelessWidget {
  const FightHint({super.key});

  @override
  Widget build(BuildContext context) => Text(tr('Smash: flick the stick and hit. Hold hit or special to charge. Double jump: jump again in the air. Save yourself from falling: up and special. Shield: hold block. Add a side to roll, or hit to grab'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall);
}

List<ArenaButton> brawlButtons() => [
      (bit: Press.hit, pad: Pad.west, icon: Icons.sports_mma, label: tr('Hit'), on: true),
      (bit: Press.jump, pad: Pad.south, icon: Icons.keyboard_double_arrow_up, label: tr('Jump'), on: true),
      (bit: Press.special, pad: Pad.east, icon: Icons.auto_awesome, label: tr('Special'), on: true),
      (bit: Press.block, pad: Pad.right, icon: Icons.shield, label: tr('Block'), on: true),
    ];

class BrawlFight extends StatefulWidget {
  const BrawlFight({super.key, required this.contest, required this.fighters, required this.skill, required this.seed, this.place = Place.meadow, required this.best, required this.onBest, required this.onShare, required this.onAgain, required this.onEnd});
  final Contest contest;

  /// With this fighter until now.
  final int? best;
  final void Function(Score) onBest;
  final void Function(Score)? onShare;

  /// The user is the first.
  final List<Fighter> fighters;
  final int skill, seed;
  final Place place;
  final VoidCallback onAgain, onEnd;

  @override
  State<BrawlFight> createState() => BrawlFightState();
}

class BrawlFightState extends State<BrawlFight> {
  late final game = _alone ? Brawl.alone(widget.contest, widget.fighters.first, seed: widget.seed) : Brawl(widget.fighters, seed: widget.seed, place: widget.place);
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
    final score = Score(widget.contest, widget.fighters.first, game.result), best = widget.best;
    setState(() {
      _score = score;
      _record = best == null || widget.contest.better(score.value, best);
    });
    if (_record) widget.onBest(score);
  }

  final _show = Show();

  (String, String?) _ending(Brawl _) {
    if (!_alone) return (game.winner == 0 ? tr('You won') : tr('The computer won'), null);
    final score = _score;
    if (score == null) return (tr('Missed it'), null);
    return (
      '${score.contest == Contest.horde ? tr('{0} knocked out', [score.value]) : score.number}${_record ? ' 🎉' : ''}',
      _record ? tr('Your best yet with {0}!', [score.fighter.title]) : tr('Your best with {0}: {1}', [score.fighter.title, Score.numberOf(widget.contest, widget.best!)]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Arena.alone(
      game: game,
      presses: (_, mine) => [mine, for (final (i, b) in game.bodies.indexed.skip(1)) b.bag ? 0 : _rivals[i - 1].press(game)],
      painter: (g, frame) => BrawlPainter(g, _show, dark: dark, me: 0, names: [nicknames.of(widget.fighters[0])], repaint: frame),
      follow: (g, bangs, shape) => _show.watch(g, shape, bangs),
      hud: (_) => [
        if (_alone)
          Text(
            switch (widget.contest) {
              Contest.longShot when game.from != null => Score.numberOf(widget.contest, game.result),
              Contest.longShot when game.time >= Brawl.beating => tr('Now hit it!'),
              Contest.longShot => '${((Brawl.beating - game.time) / Brawl.perSecond).ceil()} · ${game.bodies[1].harm}%',
              Contest.targets => '${game.targets.length} · ${Score.numberOf(widget.contest, game.time)}',
              _ => tr('{0} knocked out', [game.knocked]),
            },
            style: arenaStyle.copyWith(fontSize: 26),
          ),
        for (final (i, b) in game.bodies.indexed)
          if (!_alone || widget.contest == Contest.horde && i == 0) BrawlScore(b, i, mine: i == 0),
      ],
      buttons: (_) => brawlButtons(),
      go: _alone ? tr('Go!') : tr('Fight!'),
      ending: _ending,
      more: [
        if (_score case final score? when widget.onShare != null)
          FilledButton.tonalIcon(
            onPressed: _shared
                ? null
                : () {
                    setState(() => _shared = true);
                    widget.onShare!(score);
                  },
            icon: Icon(_shared ? Icons.check : Icons.emoji_events),
            label: Text(_shared ? tr('Shared') : tr('Share in the chat')),
          ),
      ],
      onOver: (_) => _over(),
      onAgain: widget.onAgain,
      onEnd: widget.onEnd,
    );
  }
}

/// How hurt somebody is, from white to red, and what is left of their lives.
class BrawlScore extends StatelessWidget {
  const BrawlScore(this.body, this.seat, {super.key, required this.mine});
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
