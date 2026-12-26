import 'package:flutter/material.dart';

import '../../games/brawl.dart' show Fighter;
import '../../games/kitchen.dart';
import '../../games/netplay.dart';
import '../../games/room.dart';
import '../../words/tr.dart';
import '../brawl/brawl_screen.dart';
import '../brawl/painter.dart';
import '../fast/arena.dart';
import '../fast/controls.dart';
import '../fast/room_screen.dart';
import '../fast/sparks.dart';
import 'painter.dart';

/// Too many cooks: all against the clock.
class KitchenMeeting extends Meeting {
  int _level = 0;

  static Fighter _of(Guest g) => Fighter.values.asNameMap()[g['as']] ?? Fighter.dot;

  @override
  String get about => tr('Chop, cook and serve what the guests ask for, before they lose patience. Three of the same make a soup, lettuce and tomato a salad');

  @override
  Guest get mine => {'as': Fighter.dot.name};

  @override
  Widget choices(BuildContext context, Guest mine, void Function(Guest) onChange) => FighterChoice(_of(mine), (f) => onChange({'as': f.name}), moves: false);

  @override
  Widget sign(Guest guest, int seat) => FighterView(_of(guest), seat, size: 26);

  @override
  Map<String, Object?> get rules => {'level': _level};

  @override
  Widget rulesView(BuildContext context, int people, VoidCallback onChange) => Choice(tr('Which kitchen'), [(0, tr('The corner café')), (1, tr('Two rooms')), (2, tr('The narrow door'))], _level, (n) {
        _level = n;
        onChange();
      });

  @override
  Widget alone(Guest mine, int seed, {required VoidCallback onAgain, required VoidCallback onEnd}) {
    final sparks = Sparks(), cooks = [_of(mine)];
    return Arena.alone(
      game: Kitchen(_level, 1, seed: seed),
      presses: (_, press) => [press],
      painter: (g, frame) => KitchenPainter(g, sparks, cooks, names: const [], me: 0, repaint: frame),
      follow: (_, bangs, _) => sparks.follow(bangs),
      hud: _hud,
      buttons: _buttons,
      go: tr('Cook!'),
      ending: _ending,
      onAgain: onAgain,
      onEnd: onEnd,
    );
  }

  @override
  Widget? game(Room room, List<Guest> guests, List<String> names, Map<String, Object?> rules, int seed, {required VoidCallback onEnd}) {
    final level = rules['level'];
    if (level is! int || level < 0 || level >= Kitchen.levels) return null;
    final play = Netplay(Kitchen(level, guests.length, seed: seed), me: room.me, seats: guests.length, ready: 120);
    room.join(play);
    final sparks = Sparks(), cooks = [for (final g in guests) _of(g)];
    return Arena.together(
      play: play,
      room: room,
      painter: (g, frame) => KitchenPainter(g, sparks, cooks, names: names, me: play.me, repaint: frame),
      follow: (_, bangs, _) => sparks.follow(bangs),
      hud: _hud,
      buttons: _buttons,
      go: tr('Cook!'),
      ending: _ending,
      onEnd: onEnd,
    );
  }

  static List<ArenaButton> get _buttons => [
        (bit: 32, icon: Icons.back_hand, label: tr('Take or put')),
        (bit: 16, icon: Icons.double_arrow, label: tr('Dash')),
        (bit: 64, icon: Icons.restaurant, label: tr('Chop')),
      ];

  static (String, String?) _ending(Kitchen g) => (
        '${g.stars == 0 ? tr('The guests are hungry') : '⭐' * g.stars}  ${g.points}',
        [
          tr('{0} served, {1} left hungry', [g.served, g.missed]),
          if (g.nextStar case final next?) tr('Next star at {0}', [next]),
        ].join('\n'),
      );

  static List<Widget> _hud(Kitchen g) {
    final left = (Kitchen.lasts - g.time) ~/ 60;
    return [
      _Slip(child: Text('${left ~/ 60}:${'${left % 60}'.padLeft(2, '0')}  ·  ${g.points}', style: arenaStyle.copyWith(fontSize: 18))),
      for (final o in g.orders)
        _Slip(
          left: o.left / (75 * 60),
          child: Text(o.dish.soup == null ? '🥗' : '🍲 ${o.dish.soup!.sign}', style: const TextStyle(fontSize: 18)),
        ),
    ];
  }
}

/// A note from a guest, that gets shorter with their patience.
class _Slip extends StatelessWidget {
  const _Slip({required this.child, this.left});
  final Widget child;
  final double? left;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(9, 3, 9, 4),
        decoration: BoxDecoration(color: left == null ? Colors.black45 : const Color(0xfffff8e7), borderRadius: BorderRadius.circular(8)),
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 2, children: [
          child,
          if (left case final left?)
            SizedBox(
              width: 48,
              height: 5,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: left.clamp(0, 1),
                  child: DecoratedBox(decoration: BoxDecoration(color: Color.lerp(const Color(0xffe53935), const Color(0xff43a047), left), borderRadius: BorderRadius.circular(3)), child: const SizedBox.expand()),
                ),
              ),
            ),
        ]),
      );
}
