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
  int _computers = 0, _skill = 1, _place = -1;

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
        lines: [aboutFighter(f).$2, tr('Weak: {0}', [aboutFighter(f).$3])],
      );

  @override
  Widget? options(BuildContext context, Guest mine, void Function(Guest) onChange) => const FightHint();

  @override
  Widget sign(Guest guest, int seat) => FighterView(_of(guest), seat, size: 26);

  @override
  Map<String, Object?> get rules => {'computers': _computers, 'skill': _skill, 'place': _place};

  @override
  Widget rulesView(BuildContext context, int people, VoidCallback onChange) {
    final most = Brawl.most - people;
    if (_computers > most) _computers = most;
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 32,
      runSpacing: 12,
      children: [
        Choice(tr('Computer players'), [for (final n in const [0, 1, 2, 4, 6]) if (n <= most) (n, '$n')], _computers, (n) {
          _computers = n;
          onChange();
        }),
        if (_computers > 0)
          Choice(tr('How good they are'), skills, _skill, (n) {
            _skill = n;
            onChange();
          }),
        PlaceChoice(_place, (n) {
          _place = n;
          onChange();
        }),
      ],
    );
  }

  @override
  Widget? game(Room room, List<Guest> guests, List<String> names, Map<String, Object?> rules, int seed, {required void Function(Outcome) onOver, required VoidCallback onEnd}) {
    final (computers, skill, place) = (rules['computers'], rules['skill'], rules['place']);
    if (computers is! int || skill is! int || computers < 0 || computers + guests.length > Brawl.most || skill < 0 || skill > 2 || place is! int || place < -1 || place >= Place.values.length) return null;
    final play = Netplay(
      BrawlTogether([for (final g in guests) _of(g)], [for (var i = 0; i < computers; i++) Fighter.values[(seed + i * 3) % Fighter.values.length]], skill: skill, seed: seed, place: PlaceChoice.of(place, seed)),
      me: room.me,
      seats: guests.length,
      ready: 120,
    );
    room.join(play);
    final show = Show(), all = [...names, for (var i = 0; i < computers; i++) ''];
    return Builder(
      builder: (context) => Arena.together(
        play: play,
        room: room,
        painter: (g, frame) => BrawlPainter(g.fight, show, dark: Theme.of(context).brightness == Brightness.dark, me: play.me, names: all, repaint: frame),
        follow: (g, bangs, shape) => show.watch(g.fight, shape, bangs),
        hud: (g) => [for (final (i, b) in g.fight.bodies.indexed) BrawlScore(b, i, mine: i == play.me)],
        buttons: (_) => brawlButtons(),
        go: tr('Fight!'),
        ending: (g) => (
          switch (g.fight.winner) {
            null => tr('A draw'),
            final w when w == play.me => '${tr('You won')} 🎉',
            final w when w < names.length => tr('{0} won', [names[w]]),
            _ => tr('The computer won'),
          },
          null,
        ),
        onOver: (g) => onOver((won: [if (g.fight.winner case final w? when w < guests.length) w], points: const [])),
        onEnd: onEnd,
      ),
    );
  }
}
