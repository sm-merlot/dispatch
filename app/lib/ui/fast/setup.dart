import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/brawl.dart' show Fighter;
import '../../words/tr.dart';
import '../brawl/painter.dart';
import 'nicknames.dart';

/// What a character is, does well, and doesn't, in a fight.
(String, String, String) aboutFighter(Fighter f) => switch (f) {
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

/// What makes a character special in one of the games: how much it has of
/// something, from nothing to one, and some lines.
typedef Stats = ({List<(String, double)> bars, List<String> lines});

/// How much of something this one has, next to all the others.
double among(Fighter f, num Function(Fighter) of) {
  final all = Fighter.values.map(of), least = all.reduce(min), most = all.reduce(max);
  return 0.12 + 0.88 * (of(f) - least) / (most - least);
}

/// One of the pages before a game. Going back leads to the one before, if there
/// is one.
class SetupPage extends StatelessWidget {
  const SetupPage({super.key, required this.title, this.onBack, this.onLeave, this.who, this.action, required this.child});
  final String title;
  final VoidCallback? onBack;

  /// Where going back isn't leaving.
  final VoidCallback? onLeave;

  /// Up in the corner, where they are always in sight.
  final WhoButton? who;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: onBack == null,
        onPopInvokedWithResult: (gone, _) => gone ? null : onBack?.call(),
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: 48,
            leading: onBack == null ? null : BackButton(onPressed: onBack),
            title: Text(title),
            actions: [if (onLeave != null) IconButton(tooltip: tr('Leave'), onPressed: onLeave, icon: const Icon(Icons.logout)), for (final one in [who, action].nonNulls) Padding(padding: const EdgeInsets.only(right: 12), child: one)],
          ),
          body: SafeArea(child: child),
        ),
      );
}

/// Several things below each other, in the middle.
class SetupList extends StatelessWidget {
  const SetupList(this.children, {super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(spacing: 14, children: children),
        ),
      );
}

/// All ways to play.
class ModeList extends StatelessWidget {
  const ModeList(this.cards, {super.key});
  final List<ModeCard> cards;

  @override
  Widget build(BuildContext context) => SetupList([Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: cards)]);
}

/// One way to play. A tap is all it needs.
class ModeCard extends StatelessWidget {
  const ModeCard(this.icon, this.title, this.about, this.onTap, {super.key});
  final IconData icon;
  final String title, about;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 250,
      child: Card.filled(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            // Mostly the same for all, so that they are in line.
            constraints: const BoxConstraints(minHeight: 100),
            padding: const EdgeInsets.all(14),
            child: Row(spacing: 12, children: [
              Icon(icon, size: 32, color: theme.colorScheme.primary),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: theme.textTheme.titleMedium),
                  Text(about, style: theme.textTheme.bodySmall),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Who one is, small, and a way to be somebody else.
class WhoButton extends StatelessWidget {
  const WhoButton(this.who, this.onTap, {super.key});
  final Fighter who;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tr('Change character'),
        child: FilledButton.tonalIcon(onPressed: onTap, icon: FighterView(who, who.index, size: 36), label: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [Text(who.title), const Icon(Icons.swap_horiz, size: 18)])),
      );
}

/// All characters, small, and the chosen one big beside them.
class FighterPage extends StatelessWidget {
  const FighterPage(this.now, this.onChange, {super.key, required this.stats, this.bot});
  final Fighter now;
  final void Function(Fighter) onChange;
  final Stats Function(Fighter) stats;

  /// Below it, where it is chosen for a bot, and not who the user likes to be.
  final Widget? bot;
  static const _gap = 5.0;

  void _take(Fighter f) {
    if (bot == null) unawaited(favourite.take(f));
    onChange(f);
  }

  Widget _all(ColorScheme colors) => LayoutBuilder(builder: (context, box) {
        // As big as they can be with all of them in sight, but still to be hit with a thumb.
        double size(int n) => (box.maxWidth + _gap) / n - _gap;
        final many = Fighter.values.length;
        var across = max(1, (box.maxWidth + _gap) ~/ (84 + _gap));
        while (size(across + 1) >= 44 && (many / across).ceil() * (size(across) + _gap) - _gap > box.maxHeight) {
          across++;
        }
        final wide = min(size(across), 96.0) - 0.01;
        return Center(
          child: SingleChildScrollView(
            child: Wrap(spacing: _gap, runSpacing: _gap, children: [
              for (final f in Fighter.values)
                Semantics(
                  selected: f == now,
                  button: true,
                  label: f.title,
                  child: Material(
                    color: f == now ? colors.primaryContainer : colors.surfaceContainerHigh,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: f == now ? BorderSide(color: colors.primary, width: 2.5) : BorderSide.none),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(onTap: () => _take(f), child: SizedBox.square(dimension: wide, child: Center(child: FighterView(f, f.index, size: wide - 6)))),
                  ),
                ),
            ]),
          ),
        );
      });

  Widget _one(ThemeData theme) {
    final about = stats(now);
    return SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
        Row(spacing: 12, children: [
          FighterView(now, now.index, size: 124),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
              Text(now.title, style: theme.textTheme.headlineSmall),
              Text(aboutFighter(now).$1, style: theme.textTheme.bodySmall),
            ]),
          ),
        ]),
        for (final (name, much) in about.bars)
          Row(spacing: 8, children: [
            SizedBox(width: 76, child: Text(name, style: theme.textTheme.labelMedium)),
            Expanded(child: LinearProgressIndicator(value: much, minHeight: 8, borderRadius: BorderRadius.circular(4))),
          ]),
        for (final line in about.lines) Text(line, style: theme.textTheme.bodySmall),
        bot ?? NicknameButton(now),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), wide = MediaQuery.sizeOf(context).width >= 600;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: wide
          ? Row(spacing: 18, children: [Expanded(child: _all(theme.colorScheme)), SizedBox(width: 290, child: _one(theme))])
          : Column(spacing: 12, children: [Flexible(child: _one(theme)), Expanded(child: _all(theme.colorScheme))]),
    );
  }
}
