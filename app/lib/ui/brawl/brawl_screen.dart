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
import '../fast/controls.dart';
import '../fast/nicknames.dart';
import '../fast/room_screen.dart';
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

class _BrawlScreenState extends State<BrawlScreen> with Sideways {
  Fighter _me = Fighter.dot;
  int _others = 1, _skill = 1, _round = 0, _place = -1;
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
    return Scaffold(
      appBar: AppBar(title: Text(tr('Dust-up')), toolbarHeight: 42),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Column(
                  spacing: 8,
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
                    FighterChoice(_me, (f) => setState(() => _me = f)),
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
                        Choice(tr('Against how many'), [for (final n in const [1, 2, 3, 7]) (n, '$n')], _others, (n) => setState(() => _others = n)),
                        Choice(tr('How good they are'), skills, _skill, (n) => setState(() => _skill = n)),
                        PlaceChoice(_place, (n) => setState(() => _place = n)),
                      ],
                    ),
                    const FightHint(),
                  ],
                ),
              ),
            ),
          ),
          // Always in sight, also on a low screen.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.center, children: [
              FilledButton(onPressed: () => setState(() => _on = true), child: Text(_contest == Contest.fight ? tr('Fight!') : tr('Go!'))),
              if (_contest == Contest.fight && _share != null && widget.chat != widget.client!.account)
                FilledButton.tonalIcon(
                  onPressed: () => inviteToPlay(context, widget.client!, widget.chat!, FastKind.dustUp),
                  icon: const Icon(Icons.group),
                  label: Text(tr('Against each other')),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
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
  Widget build(BuildContext context) => Text(tr('Flick the stick and hit for a smash: hold it, and the special, to charge. Jump again in the air, and special with up saves you from falling. Hold block for a bubble, with a side to roll, and with hit to grab'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall);
}

/// Who one wants to be, and what they can do.
class FighterChoice extends StatelessWidget {
  const FighterChoice(this.now, this.onChange, {super.key, this.moves = true});

  /// Whether to say what they can do: only in a fight.
  final bool moves;
  final Fighter now;
  final void Function(Fighter) onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    (String, String, String) about(Fighter f) => switch (f) {
          Fighter.dot => (tr('A tennis ball that boxes'), tr('Quick fists, rolls into you, serves balls that bounce'), tr('Best at nothing')),
          Fighter.spike => (tr('A slice of pizza with a rapier'), tr('Reaches far with the blade, lunges, dives point first'), tr('Light, so it flies far')),
          Fighter.brick => (tr('A brick, and a grumpy builder'), tr('Slow fists that hurt, makes the ground shake, turns to stone'), tr('Slow, and jumps badly')),
          Fighter.plank => (tr('A plank, and a sleepy lumberjack'), tr('Throws the axe, falls on you like a tree, vaults back up'), tr('Easy to hit, and helpless after toppling')),
          Fighter.whirl => (tr('A spinning top that has to dance'), tr('Kicks while it turns, sends shots back, flies home like a helicopter'), tr('Slides about on its tip, and gets dizzy for longer')),
          Fighter.hoop => (tr('A donut, and the ringmaster'), tr('Pulls you near with the lasso, turns your hits against you, jumps through its own hole'), tr('Short arms')),
          Fighter.twinkle => (tr('A tree-top star that sings pop'), tr('High notes that hit, four jumps, calls a star down from the sky'), tr('The lightest of all')),
          Fighter.blob => (tr('Jelly out of a laboratory'), tr('Throws flasks, hides as a puddle, leaves slime behind where it jumps'), tr('Hits softly')),
          Fighter.roo => (tr('A kangaroo with a boomerang'), tr('Jumps higher than anybody, throws what comes back, and somebody hops out of the pouch'), tr('Has to wait for the boomerang')),
          Fighter.kip => (tr('A koala who would rather sleep'), tr('Drops on you from above, clings to you, naps until it feels better'), tr('Slow, and sleeps when it matters')),
          Fighter.gruyere => (tr('A cheese that thinks it is an emperor'), tr('Smells so bad that all near it can hardly run, and rolls a whole wheel of cheese at you'), tr('Heavy in the air')),
          Fighter.baton => (tr('A baguette, and very proud of it'), tr('Hits with its crusty tip, throws croissants, and goes up on the Eiffel Tower'), tr('Light, and breaks easily')),
          Fighter.digger => (tr('A wombat, and what it leaves behind is square'), tr('Turns its back on you and fires cubes. They lie around, because cubes don’t roll. Digs itself in'), tr('Short arms, and hardly jumps')),
          Fighter.shiraz => (tr('A glass of red: Shiraz in Australia, Syrah in France'), tr('Makes it rain wine: whoever gets a drop mixes up left and right'), tr('Made of glass')),
          Fighter.pretzel => (tr('A pretzel, from Germany and from Alsace'), tr('Throws salt, rolls into you, and ties you up in dough'), tr('Twists itself up now and then')),
          Fighter.zwerg => (tr('A garden gnome who lost its garden'), tr('Pulls you near with its fishing rod, and has a friend who explodes'), tr('Short legs')),
          Fighter.cigo => (tr('A stork from Alsace'), tr('Jumps three times, drops babies in bundles, and calls the whole family'), tr('Light as a feather')),
          Fighter.graoully => (tr('The dragon of Metz'), tr('Breathes fire, and leaves the ground burning where it lands'), tr('Big, and slow to turn')),
          Fighter.faience => (tr('A plate, painted by hand'), tr('Hits harder than all the others, and bursts into pieces that lie around'), tr('Fragile. Flies very far')),
          Fighter.tripel => (tr('A Belgian beer, brewed by monks'), tr('Shoots its cork, leaves foam to slip on, and rolls a barrel that bursts'), tr('Top-heavy')),
          Fighter.klomp => (tr('A Dutch clog with a garden in it'), tr('Kicks harder than anybody, flies on windmill sails, and lets the sea in'), tr('Clatters about slowly')),
          Fighter.fiets => (tr('A Dutch bicycle, late as always'), tr('The fastest of all, rides people over, rings its bell and plants tulips'), tr('No brakes')),
          Fighter.bath => (tr('A Roman bathtub, from Bath'), tr('A long brush, soap to slip on, and a giant rubber duck from the sky'), tr('Slow, and full to the brim')),
          Fighter.pie => (tr('A meat pie in a bowler hat'), tr('Flings pea soup, leaves puddles of it, and blows its lid'), tr('Sinks in the air')),
          Fighter.melusine => (tr('The mermaid of Luxembourg'), tr('Catches you in a bubble, pulls you into a whirlpool, jumps three times'), tr('Light. And never peek at her in the bath')),
          Fighter.freya => (tr('Goddess of love and war, from the north'), tr('Throws a golden spear, drives a cart pulled by two cats, and sends hearts that find you'), tr('Takes her time')),
          Fighter.moka => (tr('An Italian coffee pot'), tr('Hot steam, and when it boils over the lid flies off and comes down again'), tr('Slow to boil')),
          Fighter.toro => (tr('A Spanish bull'), tr('Charges the further the longer you hold it, throws you up, and brings the herd'), tr('Finds it hard to stop at the edge')),
          Fighter.nata => (tr('A custard tart from Lisbon'), tr('Small and quick, blows cinnamon in your face, and calls the tram'), tr('Crumbles easily')),
          Fighter.nessie => (tr('The monster of a Scottish lake'), tr('Dives, and comes up right below you. Plays the bagpipes, badly'), tr('Shy, and not very quick')),
          Fighter.medusa => (tr('A Greek lady with snakes for hair'), tr('One look turns you to stone. Snakes come out of the ground around her'), tr('Her looks don’t reach far')),
          Fighter.yaga => (tr('A witch’s hut on the legs of a hen'), tr('Kicks, throws potions that mix up left and right, and drops a giant pestle'), tr('A big target')),
          Fighter.daruma => (tr('A lucky doll from Japan'), tr('Always gets up again: hits stun it only half as long. Tilts, and sends shots back'), tr('Has no arms to speak of')),
          Fighter.pinata => (tr('A piñata from Mexico'), tr('Hit it, and sweets fly in your face. It can make them rain, too'), tr('Everybody wants to hit it')),
          Fighter.poutine => (tr('Chips with gravy, from Québec'), tr('Gravy on the floor, a toboggan, and a snowball that grows and grows'), tr('Very filling')),
          Fighter.kiwi => (tr('A kiwi from New Zealand'), tr('Kicks a ball that bounces wherever it wants, tackles, and lays an egg nobody should step on'), tr('Can’t fly, and jumps no higher than it must')),
          Fighter.shizi => (tr('A dancing lion from China, with two people in it'), tr('Throws firecrackers, and its back half can go and fight on its own'), tr('A big head to hit')),
          Fighter.dokkaebi => (tr('A goblin from Korea, with a magic club'), tr('Sends blue flames after you, puts on a hat nobody sees it in, and strikes where you don’t expect it'), tr('Shows itself right before it strikes')),
          Fighter.bagh => (tr('An Indian tiger with a cricket bat'), tr('Bats hard balls at you, and everything you throw right back, only faster'), tr('Open from behind while it bats')),
          Fighter.tuktuk => (tr('A tuk-tuk from Bangkok'), tr('Honks you out of the way, runs you over, and leaves black smoke behind'), tr('Falls like a car')),
          Fighter.pho => (tr('Noodle soup from Vietnam'), tr('Pulls you near with a noodle, then the hot broth boils over to both sides'), tr('Spills easily')),
          Fighter.durian => (tr('A durian from Malaysia, spiky and smelly'), tr('Whoever hits it is hurt too. Shoots spikes to all sides, and the smell takes your breath away'), tr('Slow, and banned from hotels')),
        };
    // In rows of the same length, on a phone that is held sideways two.
    final all = Fighter.values.length, room = MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal - 40;
    final rows = [for (var n = 2; n < 6; n++) n].firstWhere((n) => room / (all / n).ceil() >= 57, orElse: () => 6), across = (all / rows).ceil();
    final wide = ((room - 5 * (across - 1)) / across - 0.01).clamp(44.0, 64.0);
    return Column(
      spacing: 8,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: (wide + 5) * across),
          child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (final f in Fighter.values)
                      Semantics(
                        selected: f == now,
                        child: Material(
                          color: f == now ? theme.colorScheme.primaryContainer : theme.colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(16),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => onChange(f),
                            child: SizedBox(
                              width: wide,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                child: Column(children: [FighterView(f, f.index, size: wide - 8), Text(f.title, softWrap: false, overflow: TextOverflow.visible, style: wide < 60 ? theme.textTheme.labelSmall : theme.textTheme.labelMedium)]),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  children: [Text(about(now).$1, textAlign: TextAlign.center, style: theme.textTheme.titleSmall), NicknameButton(now)],
                ),
                if (moves)
                  // As high for all where there is room, so that nothing jumps.
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 36),
                    child: Text('${about(now).$2}. ${tr('Weak: {0}', [about(now).$3])}', textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                  ),
      ],
    );
  }
}

List<ArenaButton> brawlButtons() => [
      (bit: Press.hit, icon: Icons.sports_mma, label: tr('Hit'), on: true),
      (bit: Press.jump, icon: Icons.keyboard_double_arrow_up, label: tr('Jump'), on: true),
      (bit: Press.special, icon: Icons.auto_awesome, label: tr('Special'), on: true),
      (bit: Press.block, icon: Icons.shield, label: tr('Block'), on: true),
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
