import 'package:flutter/material.dart';

import '../../games/brawl.dart' show Fighter;
import '../../games/kitchen.dart';
import '../../games/netplay.dart';
import '../../games/result.dart';
import '../../games/room.dart';
import '../../words/tr.dart';
import '../brawl/brawl_screen.dart';
import '../fast/arena.dart';
import '../fast/nicknames.dart';
import '../fast/controller.dart' show Pad;
import '../fast/controls.dart';
import '../fast/room_screen.dart';
import '../fast/setup.dart';
import '../fast/sparks.dart';
import 'painter.dart';

String starsWords(int stars) => '⭐' * stars + '☆' * (Kitchen.mostStars - stars);

/// Too many cooks: all against the clock.
class KitchenMeeting extends Meeting {
  /// Any of them, when it is -1.
  int _level = -1;

  /// What was reached with these people, by kitchen.
  Map<int, int> stars = const {};

  static Fighter _of(Guest g) => Fighter.values.asNameMap()[g['as']] ?? Fighter.dot;

  @override
  String get about => tr('Cook and serve what guests order before they lose patience. Each order shows what goes in. In most kitchens somebody has to wash up');

  @override
  Guest get mine => {'as': favourite.value.name};

  /// It matters little here.
  @override
  bool get asksWho => false;

  @override
  Stats stats(Fighter f) => (bars: const [], lines: [_good(f)]);

  /// What each is good at.
  static String _good(Fighter f) => switch (f) {
        Fighter.dot => tr('Dashes more often than the others'),
        Fighter.spike => tr('Chops twice as fast'),
        Fighter.brick => tr('Walks through shut doors, and nobody can shove it'),
        Fighter.plank => tr('Reaches over a gap with its long arms'),
        Fighter.whirl => tr('Its soup cooks twice as fast'),
        Fighter.hoop => tr('Its soup never burns'),
        Fighter.twinkle => tr('Gets better tips from the guests'),
        Fighter.blob => tr('Sticks to the floor: no ice, belt, sea or rocking ship moves it'),
        Fighter.roo => tr('Is quicker on its feet than the others'),
        Fighter.kip => tr('So cute that the guests wait longer'),
        Fighter.gruyere => tr('Cheese thickens the soup: one vegetable less'),
        Fighter.baton => tr('Talks to the guests: who waits in vain costs nothing'),
        Fighter.digger => tr('Digs itself out quickly after an accident'),
        Fighter.shiraz => tr('A drop of wine in every soup: guests pay more for it'),
        Fighter.pretzel => tr('Salts everything but the soup: guests pay more for it'),
        Fighter.zwerg => tr('Chops half as fast again as the others'),
        Fighter.cigo => tr('Flies over water and volcanoes'),
        Fighter.graoully => tr('Breathes fire at a full pot: half done already'),
        Fighter.faience => tr('Serves on the good plates: always the full tip'),
        Fighter.tripel => tr('One on the house: when it serves, the others wait longer'),
        Fighter.klomp => tr('Wood floats: it walks on water'),
        Fighter.fiets => tr('Delivers: is quickest with something in its hands'),
        Fighter.bath => tr('Washes up twice as fast, and smells so clean that guests tip well for longer'),
        Fighter.pie => tr('Knows what tastes good: a bit more for every dish'),
        Fighter.melusine => tr('Best water in town: guests pay more for soup'),
        Fighter.freya => tr('Guests forgive her for being late'),
        Fighter.moka => tr('Espresso for all cooks: everybody walks faster'),
        Fighter.toro => tr('Nobody can shove it out of the way'),
        Fighter.nata => tr('Every third dish comes with a dessert, and a big tip'),
        Fighter.nessie => tr('Swims: water doesn’t stop it'),
        Fighter.medusa => tr('Stares at the pot: her soup never burns'),
        Fighter.yaga => tr('Knows about cauldrons: its soup cooks twice as fast'),
        Fighter.daruma => tr('Is back on its feet quickly after an accident'),
        Fighter.pinata => tr('A sweet with every dish: guests pay a bit more'),
        Fighter.poutine => tr('Has cut a lot of potatoes: chops faster'),
        Fighter.kiwi => tr('A pavlova with every dish, its own invention, it says: guests pay a bit more'),
        Fighter.shizi => tr('Brings luck: guests tip better'),
        Fighter.dokkaebi => tr('Goblins need no doors, and nobody can shove it'),
        Fighter.bagh => tr('Has claws: chops half as fast again'),
        Fighter.tuktuk => tr('Delivers through any traffic: quick with something in its hands'),
        Fighter.pho => tr('Has simmered since last night: guests pay more for its soup'),
        Fighter.durian => tr('Guests pay more, so that it goes back to the kitchen'),
      };

  static String named(int level) => switch (level) {
        0 => tr('The corner café'),
        1 => tr('Two rooms'),
        2 => tr('The narrow door'),
        3 => tr('The rocking ship'),
        4 => tr('The ice rink'),
        5 => tr('The diner'),
        6 => tr('The volcano'),
        7 => tr('The madhouse'),
        8 => tr('The barbecue, with a thief'),
        _ => tr('The boulangerie'),
      };

  /// No computer can cook yet.
  @override
  bool get hasBots => false;

  @override
  int get least => 1;

  @override
  Map<String, Object?> get rules => {'level': _level};

  @override
  Widget rulesView(BuildContext context, int bots, VoidCallback onChange) => Choice(tr('Which kitchen'), [(-1, tr('Surprise me')), for (var i = 0; i < Kitchen.levels; i++) (i, '${named(i)} ${{for (final d in Kitchen.menuAt(i)) d.sign}.join()}${switch (stars[i]) { null => '', final n => ' ${starsWords(n)}' }}')], _level, (n) {
        _level = n;
        onChange();
      });

  @override
  Widget alone(Guest mine, int seed, {required VoidCallback onAgain, required VoidCallback onEnd}) {
    final sparks = Sparks();
    return Arena.alone(
      game: Kitchen(_level < 0 ? seed % Kitchen.levels : _level, [_of(mine)], seed: seed),
      presses: (_, press) => [press],
      painter: (g, frame) => KitchenPainter(g, sparks, names: [nicknames.of(_of(mine))], me: 0, repaint: frame),
      follow: (_, bangs, _) => sparks.follow(bangs),
      hud: _hud,
      buttons: (g) => _buttons(g, 0),
      go: tr('Cook!'),
      ending: _ending,
      onAgain: onAgain,
      onEnd: onEnd,
    );
  }

  @override
  Widget? game(Room room, List<Guest> guests, List<Guest> bots, List<String> names, Map<String, Object?> rules, int seed, {required void Function(Outcome) onOver, required VoidCallback onEnd}) {
    final level = rules['level'];
    if (level is! int || level < -1 || level >= Kitchen.levels) return null;
    final play = Netplay(Kitchen(level < 0 ? seed % Kitchen.levels : level, [for (final g in guests) _of(g)], seed: seed), me: room.me, seats: guests.length, ready: 120);
    room.join(play);
    final sparks = Sparks();
    return Arena.together(
      play: play,
      room: room,
      names: names,
      painter: (g, frame) => KitchenPainter(g, sparks, names: names, me: play.eye, repaint: frame),
      follow: (_, bangs, _) => sparks.follow(bangs),
      hud: _hud,
      buttons: (g) => _buttons(g, play.eye),
      go: tr('Cook!'),
      ending: _ending,
      onOver: (g) => onOver((won: const [], points: [g.points, g.level, g.stars])),
      onEnd: onEnd,
    );
  }

  static List<ArenaButton> _buttons(Kitchen g, int me) => [
        (bit: 32, pad: Pad.south, icon: Icons.back_hand, label: tr('Grab or drop'), on: true),
        (bit: 16, pad: Pad.east, icon: Icons.double_arrow, label: tr('Dash'), on: true),
        if (g.throws(g.cooks[me]))
          (bit: 64, pad: Pad.west, icon: Icons.sports_baseball, label: tr('Throw'), on: true)
        else
          (bit: 64, pad: Pad.west, icon: Icons.restaurant, label: tr('Chop or wash up'), on: true),
      ];

  static (String, String?) _ending(Kitchen g) => (
        '${g.stars == 0 ? tr('The guests are hungry') : starsWords(g.stars)}  ${g.points}',
        [
          tr('{0} served, {1} left hungry', [g.served, g.missed]),
          if (g.nextStar case final next?) tr('Next star at {0}', [next]),
        ].join('\n'),
      );

  static String _needs(Dish d) => d.soup
      ? d.parts.first.food.sign * Kitchen.inPot
      : d == Dish.pizza
          ? d.foods.map((f) => f.sign).join()
          : [for (final p in d.parts) '${p.food.sign}${p.way == Way.pan ? '🍳' : p.way == Way.pot ? '🍲' : ''}'].join(' ');

  static List<Widget> _hud(Kitchen g) {
    final left = (Kitchen.lasts - g.time) ~/ 60;
    return [
      _Slip(child: Text('${left ~/ 60}:${'${left % 60}'.padLeft(2, '0')}  ·  ${[g.points, ?g.nextStar].join('/')}  ${starsWords(g.stars)}', style: arenaStyle.copyWith(fontSize: 18))),
      for (final o in g.orders)
        _Slip(
          left: o.left / (75 * 60),
          // What it is, and what goes in: 🍳 where it has to be fried first.
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
            Text(o.dish.sign, style: const TextStyle(fontSize: 18)),
            Text(_needs(o.dish), style: const TextStyle(fontSize: 11, color: Color(0xff3e2f25))),
          ]),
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
