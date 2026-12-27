import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/brawl.dart' show Fighter;
import '../../games/cup.dart';
import '../../games/football.dart';
import '../../games/netplay.dart';
import '../../games/result.dart';
import '../../games/room.dart';
import '../../words/tr.dart';
import '../brawl/brawl_screen.dart';
import '../brawl/painter.dart';
import '../fast/arena.dart';
import '../fast/nicknames.dart';
import '../fast/controls.dart';
import '../fast/room_screen.dart';
import '../fast/setup.dart';
import 'cups.dart';
import 'mate.dart';
import 'painter.dart';

/// Studs up: football without a referee.
class FootballMeeting extends Meeting {
  int _skill = 1;

  static Fighter _of(Guest g) => Fighter.values.asNameMap()[g['as']] ?? Fighter.dot;
  static int _team(Guest g) => g['team'] == 1 ? 1 : 0;

  /// Always two.
  static List<Mate> _mates(Guest g) => switch (g['mates']) {
        final List<Object?> all when all.length == 2 => [for (final m in all) Mate.values.asNameMap()[m] ?? Mate.sock],
        _ => const [Mate.sock, Mate.bucket],
      };

  /// Those of the first one in each team, as long as there is room for them.
  static List<List<Mate>> _both(List<Guest> guests) => [for (final team in const [0, 1]) guests.where((g) => _team(g) == team).map(_mates).firstOrNull ?? const []];

  @override
  int get most => Football.most;

  @override
  String get about => tr('Four against four, and no referee. Alone in a team you play all of it. Hold a pass to make it stronger. With a full star hold the shot for a super goal, and let go when the needle is in the middle. The golden crate makes your skill a super one for ten seconds');

  @override
  Guest get mine => {'as': favourite.value.name, 'team': 0, 'mates': [Mate.sock.name, Mate.bucket.name]};

  static String _knack(Fighter f) => switch (Knack.of(f)) {
        Knack.fast => tr('Faster than the others without the ball'),
        Knack.hard => tr('The hardest shot'),
        Knack.sticky => tr('The ball sticks to its foot, and often survives a tackle'),
        Knack.long => tr('Tackles from further away'),
        Knack.curve => tr('Shots and long passes with a curve'),
        Knack.tough => tr('Back on its feet in no time'),
        Knack.clever => tr('Its skill comes back sooner'),
        Knack.star => tr('Its star fills up faster'),
        Knack.steady => tr('Nothing slows it down, and it never slips'),
      };

  static String _shot(Fighter f) => switch (f) {
        Fighter.dot => tr('The needle is easier to stop in the middle'),
        Fighter.spike => tr('Its balls are the fastest'),
        Fighter.brick => tr('So hard that there is less time to save them'),
        Fighter.plank => tr('Two at a time, right behind each other'),
        Fighter.whirl => tr('Its balls swerve like mad'),
        Fighter.hoop => tr('The first one that is saved comes back'),
        Fighter.twinkle => tr('Nobody sees its balls on the last bit'),
        Fighter.blob => tr('Who grabs too early sticks to the slime'),
        Fighter.roo => tr('Its balls come hopping'),
        Fighter.kip => tr('Its balls doze off, and then wake up'),
        Fighter.gruyere => tr('Full of holes: its balls are hard to see'),
        Fighter.baton => tr('Always one ball more'),
        Fighter.digger => tr('Cubes, that tumble from side to side'),
        Fighter.shiraz => tr('One sees them double'),
        Fighter.pretzel => tr('Its balls fly in loops, like a pretzel'),
        Fighter.zwerg => tr('Its balls are tiny'),
        Fighter.cigo => tr('Its balls come down from high above'),
        Fighter.graoully => tr('Its balls are on fire'),
        Fighter.faience => tr('Plates instead of balls'),
        Fighter.tripel => tr('Its balls hide in foam'),
        Fighter.klomp => tr('Clogs instead of balls'),
        Fighter.fiets => tr('Its balls ride a slalom'),
        Fighter.bath => tr('Rubber ducks instead of balls'),
        Fighter.pie => tr('Its balls splash pea soup everywhere'),
        Fighter.melusine => tr('Its balls drift along in bubbles'),
        Fighter.freya => tr('Its balls have wings'),
        Fighter.moka => tr('Its balls come steaming'),
        Fighter.toro => tr('Straight on, and no time to think'),
        Fighter.nata => tr('A cloud of cinnamon around each ball'),
        Fighter.nessie => tr('Its balls dive, and come up again'),
        Fighter.medusa => tr('Balls of stone: less time to save them'),
        Fighter.yaga => tr('Its balls hop like a hen'),
        Fighter.daruma => tr('Its balls sway from side to side'),
        Fighter.pinata => tr('Its balls come in a shower of sweets'),
        Fighter.poutine => tr('Its balls drip with gravy'),
        Fighter.kiwi => tr('Its balls are oval: nobody knows where they go'),
        Fighter.shizi => tr('Firecrackers go off around its balls'),
        Fighter.dokkaebi => tr('Blue flames dance around its balls'),
        Fighter.bagh => tr('Cricket balls: hard, and less time to save them'),
        Fighter.tuktuk => tr('Its balls trail black smoke'),
        Fighter.pho => tr('Its balls have noodles hanging off them'),
        Fighter.durian => tr('Small durians instead of balls. Wear gloves'),
      };

  static String _trick(Fighter f) => switch (f) {
        Fighter.dot => tr('Rolls right over everybody in its way'),
        Fighter.spike => tr('Slips through everybody, in no time'),
        Fighter.brick => tr('Stamps so hard that all around fall over'),
        Fighter.plank => tr('Topples over, onto everybody ahead'),
        Fighter.whirl => tr('Sucks in the ball, also from their feet'),
        Fighter.hoop => tr('Ties up the nearest one with its ring'),
        Fighter.twinkle => tr('Floats away over everybody'),
        Fighter.blob => tr('Leaves slime behind that they get stuck in'),
        Fighter.roo => tr('One huge leap over everybody'),
        Fighter.kip => tr('Clings to the nearest one, who can hardly walk then'),
        Fighter.gruyere => tr('Smells so bad that all around drop the ball'),
        Fighter.baton => tr('Fences the ball away from their feet'),
        Fighter.digger => tr('Leaves a cube behind that others trip over'),
        Fighter.shiraz => tr('Staggers past everybody: nobody knows where to'),
        Fighter.pretzel => tr('Throws salt: all around can hardly walk'),
        Fighter.zwerg => tr('Fishes for the ball, from far away'),
        Fighter.cigo => tr('Flies away over everybody'),
        Fighter.graoully => tr('Breathes fire at everybody ahead'),
        Fighter.faience => tr('Shatters: all around fall over, and so does it'),
        Fighter.tripel => tr('Foams over: all around slide away'),
        Fighter.klomp => tr('Kicks the nearest one right across the pitch'),
        Fighter.fiets => tr('Rides off, without any brakes'),
        Fighter.bath => tr('Pours itself out: a wave washes away everybody ahead'),
        Fighter.pie => tr('Flings pea soup: everybody ahead gets stuck in it'),
        Fighter.melusine => tr('Shuts the nearest one up in a bubble'),
        Fighter.freya => tr('Whoever has the ball falls in love, and gives it away'),
        Fighter.moka => tr('Espresso for the whole team: all are quicker'),
        Fighter.toro => tr('Runs over everybody in its way'),
        Fighter.nata => tr('So small that nobody gets the ball off it'),
        Fighter.nessie => tr('Dives, and comes up where the ball is'),
        Fighter.medusa => tr('One look, and the nearest one is stone'),
        Fighter.yaga => tr('Kicks the nearest one over the hills'),
        Fighter.daruma => tr('Nobody can knock it over for a while'),
        Fighter.pinata => tr('Throws sweets: all around stop to pick them up'),
        Fighter.poutine => tr('Leaves gravy behind that they get stuck in'),
        Fighter.kiwi => tr('Tackles the nearest one. Wrong football, it says'),
        Fighter.shizi => tr('Stamps and drums: all around fall over'),
        Fighter.dokkaebi => tr('Puts on its hat, and is somewhere else'),
        Fighter.bagh => tr('Hits the nearest one for six'),
        Fighter.tuktuk => tr('Full throttle, right through the traffic'),
        Fighter.pho => tr('Ties up the nearest one with noodles'),
        Fighter.durian => tr('Opens up a little: all around run from the smell'),
      };

  @override
  Stats stats(Fighter f) => (
        bars: [(tr('Speed'), among(f, (f) => f.run)), (tr('Shot'), among(f, (f) => f.might)), (tr('Weight'), among(f, (f) => f.weight))],
        lines: [tr('Better at: {0}', [_knack(f)]), tr('Skill: {0}', [_trick(f)]), tr('Super goal: {0}', [_shot(f)])],
      );

  @override
  Widget options(BuildContext context, Guest mine, void Function(Guest) onChange) => Column(spacing: 12, children: [
        Choice(tr('Which team'), [(0, tr('Reds')), (1, tr('Blues'))], _team(mine), (t) => onChange({...mine, 'team': t})),
        _pick(mine, onChange),
      ]);

  static Widget _pick(Guest mine, void Function(Guest) onChange) => _Mates(_mates(mine), teamSeats[_team(mine)], (m) => onChange({...mine, 'mates': [for (final one in m) one.name]}));

  @override
  Widget sign(Guest guest, int seat) => FighterView(_of(guest), teamSeats[_team(guest)], size: 26);

  @override
  Map<String, Object?> get rules => {'skill': _skill};

  @override
  Widget rulesView(BuildContext context, int people, VoidCallback onChange) => Choice(tr('How good the computer is'), skills, _skill, (n) {
        _skill = n;
        onChange();
      });

  @override
  Career get career => (
        title: tr('Cups'),
        about: tr('Five matches, a final and a trophy'),
        // The mates stay the same for a whole cup.
        options: cups.value.run == null ? (mine, onChange) => _pick({...mine, 'team': 0}, (now) => onChange({...now, 'team': mine['team']})) : null,
        screen: (mine, onEnd) => CupScreen(_of(mine), _mates(mine), onEnd: onEnd),
      );

  @override
  Widget alone(Guest mine, int seed, {required VoidCallback onAgain, required VoidCallback onEnd}) =>
      match(Football([(fighter: _of(mine), team: _team(mine))], mates: _both([mine]), skill: _skill, seed: seed), onAgain: onAgain, onEnd: onEnd);

  /// One person against the computer.
  static Widget match(Football game, {void Function(Football)? onOver, VoidCallback? onAgain, String? after, required VoidCallback onEnd}) {
    final view = PitchView(), me = game.players[0];
    return Arena.alone(
      game: game,
      presses: (_, press) => [press],
      painter: (g, frame) => PitchPainter(g, view, names: [nicknames.of(me.fighter!)], me: 0, repaint: frame),
      follow: (g, bangs, _) => view.watch(g, 0, bangs),
      hud: (g) => _hud(g, 0),
      buttons: (g) => _buttons(g, 0),
      fine: true,
      steer: (g, press) => steer(press, me.team),
      go: tr('Kick-off!'),
      ending: _ending,
      onOver: onOver,
      onAgain: onAgain,
      after: after,
      onEnd: onEnd,
    );
  }

  @override
  Widget? game(Room room, List<Guest> guests, List<String> names, Map<String, Object?> rules, int seed, {required void Function(Outcome) onOver, required VoidCallback onEnd}) {
    final skill = rules['skill'];
    if (skill is! int || skill < 0 || skill > 2 || guests.length > most) return null;
    final play = Netplay(Football([for (final g in guests) (fighter: _of(g), team: _team(g))], mates: _both(guests), skill: skill, seed: seed), me: room.me, seats: guests.length, ready: 120);
    room.join(play);
    final view = PitchView();
    return Arena.together(
      play: play,
      room: room,
      painter: (g, frame) => PitchPainter(g, view, names: names, me: play.me, repaint: frame),
      follow: (g, bangs, _) => view.watch(g, play.me, bangs),
      hud: (g) => _hud(g, play.me),
      buttons: (g) => _buttons(g, play.me),
      fine: true,
      steer: (g, press) => steer(press, g.players[play.me].team),
      go: tr('Kick-off!'),
      ending: _ending,
      onOver: (g) => onOver((won: [for (var i = 0; i < guests.length; i++) if (g.players[i].team == g.winner) i], points: [...g.goals])),
      onEnd: onEnd,
    );
  }

  /// They say what they do right now.
  static List<ArenaButton> _buttons(Football g, int me) {
    final i = max(0, g.at[me]), p = g.players[i], has = g.ball.by == i;
    final (icon, label) = switch (g.duel) {
      final d? => d.by == i ? (Icons.sports_soccer, tr('Let go!')) : (Icons.back_hand, tr('Save!')),
      _ => has ? (Icons.sports_soccer, tr('Shoot')) : (Icons.sports_martial_arts, tr('Tackle')),
    };
    return [
      (bit: 32, icon: icon, label: label, on: g.duel != null || has || p.rest == 0),
      (bit: 16, icon: has ? Icons.double_arrow : Icons.swap_horiz, label: has ? tr('Pass it') : tr('Switch'), on: g.duel == null),
      (bit: 64, icon: p.fighter == null ? Icons.person_search : Icons.auto_awesome, label: p.fighter == null ? tr('Captain') : tr('Skill'), on: g.duel == null && (p.fighter == null ? has && p.role != 0 : p.cool == 0)),
      (bit: Football.lob, icon: Icons.moving, label: tr('Lob'), on: g.duel == null && has),
      (bit: Football.sprint, icon: Icons.directions_run, label: tr('Sprint'), on: g.duel == null && p.breath > 0),
      if (p.gift != null) (bit: 128, icon: Icons.card_giftcard, label: tr('Use it'), on: g.duel == null),
    ];
  }

  static (String, String?) _ending(Football g) => (
        '${g.goals[0]} : ${g.goals[1]}',
        switch (g.winner) { 0 => tr('The reds won'), 1 => tr('The blues won'), _ => tr('A draw') },
      );

  static List<Widget> _hud(Football g, int me) {
    final p = g.players[max(0, g.at[me])], star = p.fighter == null ? g.captain(p.team) : p, left = (Football.lasts - g.time) ~/ 60, power = star.power / Football.full;
    return [
      for (final team in const [0, 1]) ...[
        if (team == 1)
          _Chip(color: Colors.black45, child: Text(left > 0 ? '${left ~/ 60}:${'${left % 60}'.padLeft(2, '0')}' : tr('Golden goal'), style: arenaStyle.copyWith(fontSize: 18))),
        // A frame around who has the ball.
        _Chip(color: brawlColors[teamSeats[team]], frame: g.ball.by >= 0 && g.players[g.ball.by].team == team, child: Text('${g.goals[team]}', style: arenaStyle.copyWith(fontSize: 22))),
      ],
      _Chip(
        color: power >= 1 ? const Color(0xffffb300) : Colors.black45,
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
          SizedBox.square(dimension: 22, child: power >= 1 ? const Icon(Icons.star, color: Colors.white, size: 24) : CircularProgressIndicator(value: power, strokeWidth: 4, color: const Color(0xffffb300), backgroundColor: Colors.white24)),
          // The skill comes back. Mates have none, they look for their captain.
          Icon(p.fighter == null ? Icons.person_search : Icons.auto_awesome, size: 20, color: star.gold > 0 ? const Color(0xffffd23f) : p.cool == 0 ? Colors.white : Colors.white24),
          Text(p.gift?.sign ?? '–', style: const TextStyle(fontSize: 19, color: Colors.white)),
        ]),
      ),
      if (g.duel == null && g.ball.by >= 0 && g.ball.by == g.at[me] && p.role == 0)
        SizedBox(width: double.infinity, child: Text(tr('Your keeper has it: aim with the stick, then pass'), textAlign: TextAlign.center, style: arenaStyle.copyWith(fontSize: 20))),
      if (g.cheer > 0) SizedBox(width: double.infinity, child: Text(tr('GOAL!'), textAlign: TextAlign.center, style: arenaStyle)),
    ];
  }
}

/// The two next to the captain. Who is tapped comes in for the one who has been
/// there longer, so that twice the same is possible.
class _Mates extends StatelessWidget {
  const _Mates(this.now, this.seat, this.onChange);
  final List<Mate> now;
  final int seat;
  final void Function(List<Mate>) onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(spacing: 6, children: [
      Text(tr('Your two mates'), style: theme.textTheme.titleSmall),
      Wrap(alignment: WrapAlignment.center, spacing: 5, runSpacing: 5, children: [
        for (final m in Mate.values)
          Semantics(
            selected: now.contains(m),
            child: Material(
              color: now.contains(m) ? theme.colorScheme.primaryContainer : theme.colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onChange([now.last, m]),
                child: SizedBox(
                  width: 92,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                    child: Column(children: [
                      Badge(isLabelVisible: now.every((n) => n == m), label: const Text('×2'), child: MateView(m, seat)),
                      Text(mateAbout(m).$1, softWrap: false, overflow: TextOverflow.fade, style: theme.textTheme.labelMedium),
                    ]),
                  ),
                ),
              ),
            ),
          ),
      ]),
      Text([for (final m in {...now}) '${mateAbout(m).$1}: ${mateAbout(m).$2}'].join('\n'), textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
    ]);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.child, required this.color, this.frame = false});
  final bool frame;
  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(17), border: frame ? Border.all(color: Colors.white, width: 3) : null),
        child: Center(widthFactor: 1, child: child),
      );
}
