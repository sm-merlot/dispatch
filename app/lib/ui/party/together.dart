import 'package:flutter/material.dart';

import '../../games/brawl.dart' show Fighter;
import '../../games/netplay.dart';
import '../../games/party.dart';
import '../../games/result.dart';
import '../../games/room.dart';
import '../../words/tr.dart';
import '../brawl/brawl_screen.dart';
import '../brawl/painter.dart';
import '../fast/arena.dart';
import '../fast/nicknames.dart';
import '../fast/controller.dart' show Pad;
import '../fast/controls.dart';
import '../fast/room_screen.dart';
import '../fast/setup.dart';
import '../fast/sparks.dart';
import 'painter.dart';

/// A few small games in a row.
class PartyMeeting extends Meeting {
  int _rounds = 4, _skill = 1;

  static Fighter _of(Guest g) => Fighter.values.asNameMap()[g['as']] ?? Fighter.dot;

  @override
  String get about => tr('Quick games with just the stick and one button. A point for each player you beat');

  @override
  Guest get mine => {'as': favourite.value.name};

  /// It matters little here.
  @override
  bool get asksWho => false;

  @override
  Stats stats(Fighter f) => (bars: const [], lines: [tr('Dash: {0}', [_dash(f)])]);

  static String _dash(Fighter f) => switch (f) {
        Fighter.dot => tr('the furthest of all'),
        Fighter.spike => tr('ready again sooner'),
        Fighter.brick => tr('and nobody can knock it about'),
        Fighter.plank => tr('hits whoever is only near it'),
        Fighter.whirl => tr('sends them flying further'),
        Fighter.hoop => tr('right through everybody'),
        Fighter.twinkle => tr('can turn on the way'),
        Fighter.blob => tr('and it hardly ever slips'),
        Fighter.roo => tr('nobody can hit it on the way'),
        Fighter.kip => tr('whoever it hits needs a long rest'),
        Fighter.gruyere => tr('whoever it hits is too disgusted to dash'),
        Fighter.baton => tr('the fastest of all'),
        Fighter.digger => tr('and stops where it wants to'),
        Fighter.shiraz => tr('whoever it hits mixes up left and right'),
        Fighter.pretzel => tr('and back again'),
        Fighter.zwerg => tr('pulls whoever it hits to the other side'),
        Fighter.cigo => tr('a long glide'),
        Fighter.graoully => tr('burns whoever is only near it'),
        Fighter.faience => tr('hits hard, and flies far when hit'),
        Fighter.tripel => tr('whoever it hits needs a moment to find left and right'),
        Fighter.klomp => tr('kicks harder than anybody'),
        Fighter.fiets => tr('the longest of all, but it has no brakes'),
        Fighter.bath => tr('washes them away to the side'),
        Fighter.pie => tr('whoever it hits sticks to the spot'),
        Fighter.melusine => tr('surfs a good bit further'),
        Fighter.freya => tr('after a hit she can go again at once'),
        Fighter.moka => tr('ready sooner and sooner, the longer the game goes'),
        Fighter.toro => tr('hits twice as hard, and has a headache after'),
        Fighter.nata => tr('gets up again before anybody else'),
        Fighter.nessie => tr('under water, where nobody can hit it'),
        Fighter.medusa => tr('whoever it hits is stone for a while'),
        Fighter.yaga => tr('with the kick of a very big hen'),
        Fighter.daruma => tr('and back up before anybody else'),
        Fighter.pinata => tr('whoever hits it gets sweets in the face'),
        Fighter.poutine => tr('whoever it hits is too sticky to dash'),
        Fighter.kiwi => tr('with a proper rugby tackle'),
        Fighter.shizi => tr('a long leap, as there are four legs'),
        Fighter.dokkaebi => tr('and nobody can hit what they don’t see'),
        Fighter.bagh => tr('and out of the ground they go'),
        Fighter.tuktuk => tr('a long way, and never on the brakes'),
        Fighter.pho => tr('its noodles pull them over to the other side'),
        Fighter.durian => tr('whoever it hits has to get some air first'),
      };

  @override
  Widget sign(Guest guest, int seat) => FighterView(_of(guest), seat, size: 26);

  @override
  Map<String, Object?> get rules => {'rounds': _rounds, 'skill': _skill};

  @override
  Widget rulesView(BuildContext context, int people, VoidCallback onChange) => Column(spacing: 12, children: [
        Choice(tr('How many games'), const [(2, '2'), (4, '4'), (6, '6')], _rounds, (n) {
          _rounds = n;
          onChange();
        }),
        // Up to four the computer joins in.
        if (people < 4)
          Choice(tr('Difficulty'), skills, _skill, (n) {
            _skill = n;
            onChange();
          }),
      ]);

  @override
  Widget alone(Guest mine, int seed, {required VoidCallback onAgain, required VoidCallback onEnd}) {
    final sparks = Sparks();
    return Arena.alone(
      game: Party([_of(mine)], rounds: _rounds, skill: _skill, seed: seed),
      presses: (_, press) => [press],
      painter: (g, frame) => PartyPainter(g, sparks, names: [nicknames.of(_of(mine))], me: 0, repaint: frame),
      follow: (_, bangs, _) => sparks.follow(bangs),
      hud: (g) => _hud(g, const []),
      buttons: (_) => _buttons,
      go: tr('Let\'s party!'),
      ending: (g) => _ending(g, const []),
      onAgain: onAgain,
      onEnd: onEnd,
    );
  }

  @override
  Widget? game(Room room, List<Guest> guests, List<String> names, Map<String, Object?> rules, int seed, {required void Function(Outcome) onOver, required VoidCallback onEnd}) {
    final rounds = rules['rounds'], skill = rules['skill'];
    if (rounds is! int || rounds < 1 || rounds > Mini.values.length || skill is! int || skill < 0 || skill > 2) return null;
    final play = Netplay(Party([for (final g in guests) _of(g)], rounds: rounds, skill: skill, seed: seed), me: room.me, seats: guests.length, ready: 120);
    room.join(play);
    final sparks = Sparks();
    return Arena.together(
      play: play,
      room: room,
      painter: (g, frame) => PartyPainter(g, sparks, names: names, me: play.me, repaint: frame),
      follow: (_, bangs, _) => sparks.follow(bangs),
      hud: (g) => _hud(g, names),
      buttons: (_) => _buttons,
      go: tr('Let\'s party!'),
      ending: (g) => _ending(g, names),
      onOver: (g) => onOver((won: [for (final i in g.winners) if (i < guests.length) i], points: [for (final p in g.guys.take(guests.length)) p.points])),
      onEnd: onEnd,
    );
  }

  static List<ArenaButton> get _buttons => [(bit: 32, pad: Pad.south, icon: Icons.double_arrow, label: tr('Dash'), on: true)];

  static String _name(Party g, List<String> names, int i) => i < names.length && names[i].isNotEmpty ? names[i] : g.guys[i].fighter.title;

  static (String, String?) _ending(Party g, List<String> names) {
    final order = [for (var i = 0; i < g.guys.length; i++) i]..sort((a, b) => g.guys[b].points.compareTo(g.guys[a].points));
    return ('🏆 ${g.winners.map((i) => _name(g, names, i)).join(' & ')}', [for (final i in order) '${_name(g, names, i)} ${g.guys[i].points}'].join('  ·  '));
  }

  static (String, String) _says(Mini m) => switch (m) {
        Mini.potato => (tr('Hot potato'), tr('Touch someone to pass on the bomb before it goes off')),
        Mini.paint => (tr('Wet paint'), tr('Walk all over the floor: the most tiles in your colour wins')),
        Mini.ice => (tr('Thin ice'), tr('The floor breaks behind you. A dash gets you over a hole')),
        Mini.coins => (tr('Pennies from heaven'), tr('Collect the coins and dodge the bombs')),
        Mini.shove => (tr('Shove off'), tr('Dash into the others to push them off the edge')),
        Mini.light => (tr('Red light'), tr('Cross the line, but don\'t let the eye see you move')),
      };

  static List<Widget> _hud(Party g, List<String> names) {
    final (title, rule) = _says(g.game);
    final left = g.lasts == null ? null : (g.lasts! - g.time) ~/ 60, counts = g.game == Mini.paint || g.game == Mini.coins;
    final playing = g.phase == Phase.play;
    return [
      if (playing && left != null) _Chip(child: Text('$left', style: arenaStyle.copyWith(fontSize: 18))),
      for (final (i, guy) in g.guys.indexed)
        _Chip(
          faded: playing && guy.out > 0 && g.game != Mini.light,
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
            FighterView(guy.fighter, i, size: 24),
            Text(playing && counts ? '${guy.score}' : '${guy.points}', style: arenaStyle.copyWith(fontSize: 17)),
          ]),
        ),
      if (g.phase == Phase.intro)
        _Card([
          Text(tr('Game {0} of {1}', [g.round + 1, g.games.length]), style: arenaStyle.copyWith(fontSize: 15)),
          Text(title, style: arenaStyle.copyWith(fontSize: 36), textAlign: TextAlign.center),
          Text(rule, style: arenaStyle.copyWith(fontSize: 18), textAlign: TextAlign.center),
        ]),
      if (g.phase == Phase.result && !g.over)
        _Card([
          Text(title, style: arenaStyle.copyWith(fontSize: 26)),
          Wrap(alignment: WrapAlignment.center, spacing: 18, runSpacing: 6, children: [
            for (final i in [for (var i = 0; i < g.guys.length; i++) i]..sort((a, b) => g.guys[b].won != g.guys[a].won ? g.guys[b].won.compareTo(g.guys[a].won) : a.compareTo(b)))
              Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                FighterView(g.guys[i].fighter, i, size: 34),
                Text('${_name(g, names, i)}  +${g.guys[i].won}', style: arenaStyle.copyWith(fontSize: 20)),
              ]),
          ]),
        ]),
    ];
  }
}

class _Card extends StatelessWidget {
  const _Card(this.lines);
  final List<Widget> lines;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: Center(
          child: Container(
            margin: const EdgeInsets.only(top: 40),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            decoration: BoxDecoration(color: const Color(0xcc241a38), borderRadius: BorderRadius.circular(22)),
            child: Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: lines),
          ),
        ),
      );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.child, this.faded = false});
  final Widget child;
  final bool faded;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: faded ? 0.35 : 1,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(17)),
          child: Center(widthFactor: 1, child: child),
        ),
      );
}
