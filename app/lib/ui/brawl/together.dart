import 'package:flutter/material.dart';

import '../../games/brawl.dart';
import '../../games/netplay.dart';
import '../../games/result.dart';
import '../../games/room.dart';
import '../../words/tr.dart';
import '../fast/arena.dart';
import '../fast/nicknames.dart';
import '../fast/room_screen.dart';
import '../fast/setup.dart';
import 'brawl_screen.dart';
import 'painter.dart';

/// Dust-up against each other, and against the computer if there is room.
class BrawlMeeting extends Meeting {
  int _skill = 1, _place = -1;

  static Fighter _of(Guest g) => Fighter.values.asNameMap()[g['as']] ?? Fighter.dot;

  @override
  String get about => tr('Knock the others off the stage');

  /// See [BrawlScreen].
  @override
  Widget alone(Guest mine, int seed, {required VoidCallback onAgain, required VoidCallback onEnd}) => throw UnsupportedError('has a screen of its own');

  @override
  Guest get mine => {'as': favourite.value.name};

  @override
  Stats stats(Fighter f) => statsOf(f);

  static Stats statsOf(Fighter f) => (
        bars: [
          (tr('Speed'), among(f, (f) => f.run)),
          (tr('Power'), among(f, (f) => f.might)),
          (tr('Weight'), among(f, (f) => f.weight)),
          (tr('Jumps'), among(f, (f) => f.jump * f.jump ~/ f.fall * f.jumps)),
        ],
        lines: [aboutFighter(f).$2, tr('Weakness: {0}', [aboutFighter(f).$3])],
      );

  @override
  Widget? options(BuildContext context, Guest mine, void Function(Guest) onChange) => const FightHint();

  @override
  Map<String, Object?> get rules => {'skill': _skill, 'place': _place};

  @override
  Widget rulesView(BuildContext context, int bots, VoidCallback onChange) => Wrap(
        alignment: WrapAlignment.center,
        spacing: 32,
        runSpacing: 12,
        children: [
          if (bots > 0)
            Choice(tr('Difficulty'), skills, _skill, (n) {
              _skill = n;
              onChange();
            }),
          PlaceChoice(_place, (n) {
            _place = n;
            onChange();
          }),
        ],
      );

  @override
  Widget? game(Room room, List<Guest> guests, List<Guest> bots, List<String> names, Map<String, Object?> rules, int seed, {required void Function(Outcome) onOver, required VoidCallback onEnd}) {
    final (skill, place) = (rules['skill'], rules['place']);
    if (skill is! int || skill < 0 || skill > 2 || place is! int || place < -1 || place >= Place.values.length) return null;
    final play = Netplay(
      BrawlTogether([for (final g in guests) _of(g)], [for (final b in bots) _of(b)], skill: skill, seed: seed, place: PlaceChoice.of(place, seed)),
      me: room.me,
      seats: guests.length,
      ready: 120,
    );
    room.join(play);
    final show = Show();
    return Builder(
      builder: (context) => Arena.together(
        play: play,
        room: room,
        names: names,
        painter: (g, frame) => BrawlPainter(g.fight, show, dark: Theme.of(context).brightness == Brightness.dark, me: play.eye, names: names, away: g.away, repaint: frame),
        follow: (g, bangs, shape) => show.watch(g.fight, shape, bangs),
        hud: (g) => [for (final (i, b) in g.fight.bodies.indexed) BrawlScore(b, i, mine: i == play.eye)],
        buttons: (_) => brawlButtons(),
        go: tr('Fight!'),
        ending: (g) => (
          switch (g.fight.winner) {
            null => tr('A draw'),
            final w when w == play.me => '${tr('You won')} 🎉',
            final w => tr('{0} won', [names[w]]),
          },
          null,
        ),
        onOver: (g) => onOver((won: [if (g.fight.winner case final w? when w < guests.length) w], points: const [])),
        onEnd: onEnd,
      ),
    );
  }
}
