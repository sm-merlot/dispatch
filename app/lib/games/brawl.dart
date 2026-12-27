import 'dart:math';

import '../words/tr.dart';
import 'fast.dart';
import 'table.dart' show Dice;

export 'fast.dart';

/// What is pressed, as bits. All that a device tells another about a fight.
abstract final class Press {
  static const left = 1, right = 2, up = 4, down = 8, jump = 16, hit = 32, special = 64, block = 128;
}

/// Who one can fight as. Speeds are in 1/256 of a step for each frame, and a
/// hundred is the usual weight and might. [radius] is half as wide as it is,
/// [foot] half as tall.
enum Fighter {
  dot('Dot', run: 1500, air: 1150, jump: 4500, fall: 190, weight: 96, radius: 34, special: Attack.dash, below: Attack.volley,
      jab: Attack.jab, side: Attack.side, up: Attack.up, down: Attack.down, rise: Attack.rise,
      aside: Attack.flurry, smashSide: Attack.cross, smashUp: Attack.uppercut, smashDown: Attack.twister),
  spike('Spike', run: 1900, air: 1450, jump: 4800, fall: 205, weight: 87, radius: 31, might: 127, special: Attack.shot, below: Attack.drill,
      jab: Attack.poke, side: Attack.lunge, up: Attack.skewer, down: Attack.pin, rise: Attack.rocket,
      aside: Attack.thrust, smashSide: Attack.impale, smashUp: Attack.zenith, smashDown: Attack.scythe),
  brick('Brick', run: 1150, air: 900, jump: 4250, fall: 215, weight: 118, radius: 40, might: 131, special: Attack.slam, below: Attack.stone,
      jab: Attack.bump, side: Attack.haymaker, up: Attack.lid, down: Attack.stomp, rise: Attack.heave,
      aside: Attack.ram, smashSide: Attack.wreck, smashUp: Attack.girder, smashDown: Attack.quake),
  plank('Plank', run: 1250, air: 950, jump: 4500, fall: 200, weight: 116, radius: 24, might: 158, foot: 56, reach: 26, special: Attack.topple, below: Attack.pole,
      jab: Attack.prod, side: Attack.swing, up: Attack.crane, down: Attack.sweep, rise: Attack.vault,
      aside: Attack.axe, smashSide: Attack.chop, smashUp: Attack.timber, smashDown: Attack.stumps),
  whirl('Whirl', run: 1700, air: 1300, jump: 4600, fall: 185, weight: 98, radius: 34, grip: 243, dizzy: 120, might: 117, special: Attack.spin, below: Attack.tornado,
      jab: Attack.buzz, side: Attack.blades, up: Attack.corkscrew, down: Attack.gust, rise: Attack.copter,
      aside: Attack.glide, smashSide: Attack.heelkick, smashUp: Attack.headspin, smashDown: Attack.windmill),
  hoop('Hoop', run: 1600, air: 1250, jump: 4600, fall: 180, weight: 90, radius: 35, reach: -12, might: 124, special: Attack.hoop, below: Attack.mirror,
      jab: Attack.hula, side: Attack.hook, up: Attack.crown, down: Attack.quoit, rise: Attack.portal,
      aside: Attack.lasso, smashSide: Attack.bigTop, smashUp: Attack.cannon, smashDown: Attack.whip),
  twinkle('Twinkle', run: 1600, air: 1450, jump: 4000, fall: 140, weight: 80, radius: 33, jumps: 4, might: 107, special: Attack.comet, below: Attack.starfall,
      jab: Attack.spark, side: Attack.cartwheel, up: Attack.flip, down: Attack.stardust, rise: Attack.soar,
      aside: Attack.note, smashSide: Attack.encore, smashUp: Attack.firework, smashDown: Attack.curtain),
  blob('Blob', run: 1400, air: 1200, jump: 4500, fall: 180, weight: 104, radius: 36, might: 135, special: Attack.puddle, below: Attack.spring,
      jab: Attack.slap, side: Attack.stretch, up: Attack.geyser, down: Attack.splat, rise: Attack.balloon,
      aside: Attack.flask, smashSide: Attack.bigFist, smashUp: Attack.eruption, smashDown: Attack.puddles),
  roo('Roo', run: 1850, air: 1500, jump: 5500, fall: 195, weight: 98, radius: 32, might: 118, foot: 46, special: Attack.boomerang, below: Attack.joey,
      jab: Attack.oneTwo, side: Attack.hopKick, up: Attack.header, down: Attack.tailWhack, rise: Attack.pogo,
      aside: Attack.dropKick, smashSide: Attack.bothFeet, smashUp: Attack.sky, smashDown: Attack.tailSpin),
  kip('Kip', run: 1200, air: 1050, jump: 4500, fall: 200, weight: 113, radius: 35, might: 102, special: Attack.dropBear, below: Attack.nap,
      jab: Attack.claw, side: Attack.swipe, up: Attack.reachUp, down: Attack.belly, rise: Attack.climb,
      aside: Attack.cling, smashSide: Attack.bearHug, smashUp: Attack.gumTree, smashDown: Attack.tantrum),
  gruyere('Gruyère', run: 1450, air: 1150, jump: 4400, fall: 190, weight: 108, radius: 36, grip: 240, might: 119, special: Attack.stink, below: Attack.roller,
      jab: Attack.nibble, side: Attack.wedge, up: Attack.peak, down: Attack.crumble, rise: Attack.souffle,
      aside: Attack.slide, smashSide: Attack.wheel, smashUp: Attack.raclette, smashDown: Attack.austerlitz),
  baton('Baton', run: 1700, air: 1250, jump: 4700, fall: 195, weight: 92, radius: 22, might: 149, foot: 56, reach: 16, special: Attack.croissant, below: Attack.tower,
      jab: Attack.tap, side: Attack.rap, up: Attack.salute, down: Attack.crunch, rise: Attack.leaven,
      aside: Attack.fleche, smashSide: Attack.estoc, smashUp: Attack.eiffel, smashDown: Attack.moulinet),
  digger('Digger', run: 1450, air: 1050, jump: 4300, fall: 205, weight: 122, radius: 36, might: 98, special: Attack.cube, below: Attack.burrow,
      jab: Attack.paw, side: Attack.shovel, up: Attack.snout, down: Attack.sit, rise: Attack.jet,
      aside: Attack.bulldoze, smashSide: Attack.rump, smashUp: Attack.cave, smashDown: Attack.landslide),
  shiraz('Shiraz', run: 1700, air: 1350, jump: 4900, fall: 180, weight: 86, radius: 31, might: 133, foot: 52, special: Attack.splash, below: Attack.cloud,
      jab: Attack.clink, side: Attack.twist, up: Attack.bouquet, down: Attack.stem, rise: Attack.fizz,
      aside: Attack.stagger, smashSide: Attack.magnum, smashUp: Attack.toast, smashDown: Attack.spill),
  pretzel('Pretzel', run: 1650, air: 1250, jump: 4700, fall: 185, weight: 97, radius: 35, might: 116, special: Attack.salt, below: Attack.knot,
      jab: Attack.pinch, side: Attack.strand, up: Attack.loop, down: Attack.crust, rise: Attack.untwist,
      aside: Attack.wheelie, smashSide: Attack.lash, smashUp: Attack.unfold, smashDown: Attack.pirouette),
  zwerg('Zwerg', run: 1300, air: 1150, jump: 4500, fall: 195, weight: 106, radius: 31, might: 117, foot: 42, special: Attack.angling, below: Attack.gnome,
      jab: Attack.nudge, side: Attack.rod, up: Attack.capUp, down: Attack.boots, rise: Attack.hatRocket,
      aside: Attack.barrow, smashSide: Attack.bigCatch, smashUp: Attack.pointy, smashDown: Attack.lawn),
  cigo('Cigo', run: 1600, air: 1550, jump: 4500, fall: 150, weight: 95, radius: 30, jumps: 3, might: 156, foot: 56, reach: 10, special: Attack.bundle, below: Attack.flock,
      jab: Attack.peck, side: Attack.beak, up: Attack.neck, down: Attack.stilts, rise: Attack.flap,
      aside: Attack.swoop, smashSide: Attack.spear, smashUp: Attack.chimney, smashDown: Attack.wings),
  graoully('Graoully', run: 1350, air: 1150, jump: 4300, fall: 200, weight: 121, radius: 38, might: 102, special: Attack.flame, below: Attack.crash,
      jab: Attack.snap, side: Attack.talons, up: Attack.horns, down: Attack.trample, rise: Attack.wingbeat,
      aside: Attack.rage, smashSide: Attack.jaws, smashUp: Attack.fireworks, smashDown: Attack.tailSweep),
  // Hits harder than all of them, and flies farther than all of them.
  faience('Faïence', run: 1700, air: 1300, jump: 4600, fall: 180, weight: 60, radius: 36, might: 140, special: Attack.shards, below: Attack.shatter,
      jab: Attack.clank, side: Attack.rim, up: Attack.juggle, down: Attack.crockery, rise: Attack.saucer,
      aside: Attack.roll, smashSide: Attack.banquet, smashUp: Attack.pile, smashDown: Attack.turntable),
  tripel('Tripel', run: 1450, air: 1200, jump: 4500, fall: 190, weight: 103, radius: 34, might: 122, foot: 50, special: Attack.cork, below: Attack.keg,
      jab: Attack.sip, side: Attack.tray, up: Attack.prost, down: Attack.coaster, rise: Attack.fountain,
      aside: Attack.foamSlide, smashSide: Attack.pour, smashUp: Attack.overflow, smashDown: Attack.lastRound),
  klomp('Klomp', run: 1500, air: 1150, jump: 4500, fall: 200, weight: 110, radius: 37, might: 111, foot: 42, special: Attack.clog, below: Attack.flood,
      jab: Attack.toe, side: Attack.hoof, up: Attack.spade, down: Attack.stampClog, rise: Attack.sails,
      aside: Attack.clogDance, smashSide: Attack.penalty, smashUp: Attack.dyke, smashDown: Attack.polder),
  fiets('Fiets', run: 2050, air: 1500, jump: 4500, fall: 180, weight: 97, radius: 35, might: 124, foot: 46, special: Attack.bell, below: Attack.flowers,
      jab: Attack.spoke, side: Attack.pedal, up: Attack.handlebar, down: Attack.kickstand, rise: Attack.bunnyHop,
      aside: Attack.ride, smashSide: Attack.lock, smashUp: Attack.lamp, smashDown: Attack.skid),
  bath('Bath', run: 1350, air: 1200, jump: 4500, fall: 190, weight: 124, radius: 41, might: 132, foot: 44, reach: 8, special: Attack.soap, below: Attack.duck,
      jab: Attack.sponge, side: Attack.brush, up: Attack.plunger, down: Attack.paws, rise: Attack.hotSpring,
      aside: Attack.tubRide, smashSide: Attack.longBrush, smashUp: Attack.shower, smashDown: Attack.splashdown),
  pie('Pie', run: 1450, air: 1200, jump: 4500, fall: 195, weight: 108, radius: 36, might: 110, foot: 44, special: Attack.peas, below: Attack.floater,
      jab: Attack.fork, side: Attack.ladle, up: Attack.crustUp, down: Attack.tin, rise: Attack.lidOff,
      aside: Attack.steamRoll, smashSide: Attack.ladleSwing, smashUp: Attack.boilOver, smashDown: Attack.pastry),
  melusine('Mélusine', run: 1500, air: 1400, jump: 4500, fall: 170, weight: 94, radius: 33, jumps: 3, might: 135, foot: 50, special: Attack.bubble, below: Attack.whirlpool,
      jab: Attack.comb, side: Attack.tailFin, up: Attack.crest, down: Attack.pearl, rise: Attack.spout,
      aside: Attack.surf, smashSide: Attack.scales, smashUp: Attack.siren, smashDown: Attack.ripple),
  freya('Freya', run: 1550, air: 1250, jump: 4600, fall: 185, weight: 104, radius: 34, might: 117, foot: 52, reach: 8, special: Attack.javelin, below: Attack.hearts,
      jab: Attack.shield, side: Attack.valkyrie, up: Attack.helmet, down: Attack.boot, rise: Attack.feathers,
      aside: Attack.catCart, smashSide: Attack.goldenSpear, smashUp: Attack.aurora, smashDown: Attack.ragnarok),
  moka('Moka', run: 1550, air: 1200, jump: 4500, fall: 190, weight: 98, radius: 33, might: 129, foot: 48, special: Attack.steam, below: Attack.boil,
      jab: Attack.handle, side: Attack.tamper, up: Attack.drip, down: Attack.filter, rise: Attack.pressure,
      aside: Attack.saucerRide, smashSide: Attack.ristretto, smashUp: Attack.geiser, smashDown: Attack.spillOver),
  toro('Toro', run: 1650, air: 1050, jump: 4300, fall: 205, weight: 126, radius: 41, might: 113, foot: 48, special: Attack.charge, below: Attack.herd,
      jab: Attack.snort, side: Attack.gore, up: Attack.headUp, down: Attack.hind, rise: Attack.ole,
      aside: Attack.toss, smashSide: Attack.lunges, smashUp: Attack.moon, smashDown: Attack.corrida),
  nata('Nata', run: 1700, air: 1350, jump: 4600, fall: 180, weight: 86, radius: 28, might: 125, foot: 38, special: Attack.cinnamon, below: Attack.tram,
      jab: Attack.flake, side: Attack.spoonful, up: Attack.bite, down: Attack.drop, rise: Attack.updraft,
      aside: Attack.crumbRoll, smashSide: Attack.caramel, smashUp: Attack.ovenHot, smashDown: Attack.crumbs),
  nessie('Nessie', run: 1300, air: 1200, jump: 4400, fall: 185, weight: 117, radius: 38, might: 117, foot: 52, reach: 8, special: Attack.bagpipes, below: Attack.lochDive,
      jab: Attack.nip, side: Attack.longNeck, up: Attack.lookOut, down: Attack.flipper, rise: Attack.spray,
      aside: Attack.humps, smashSide: Attack.bigBite, smashUp: Attack.periscope, smashDown: Attack.splashAll),
  medusa('Medusa', run: 1500, air: 1250, jump: 4500, fall: 185, weight: 99, radius: 33, might: 125, foot: 50, special: Attack.gaze, below: Attack.snakes,
      jab: Attack.hiss, side: Attack.venom, up: Attack.bun, down: Attack.sandal, rise: Attack.snakeLift,
      aside: Attack.slither, smashSide: Attack.fangs, smashUp: Attack.tiara, smashDown: Attack.coils),
  yaga('Yaga', run: 1550, air: 1150, jump: 4800, fall: 200, weight: 112, radius: 36, might: 119, foot: 56, special: Attack.potion, below: Attack.pestle,
      jab: Attack.door, side: Attack.henClaw, up: Attack.chimneyTop, down: Attack.perch, rise: Attack.mortar,
      aside: Attack.henRun, smashSide: Attack.bigKick, smashUp: Attack.roof, smashDown: Attack.scratch),
  daruma('Daruma', run: 1450, air: 1150, jump: 4400, fall: 200, weight: 114, radius: 36, might: 97, foot: 42, dizzy: 55, special: Attack.otoshi, below: Attack.tilt,
      jab: Attack.nudgeOff, side: Attack.roundUp, up: Attack.brow, down: Attack.sitDown, rise: Attack.stack,
      aside: Attack.tumble, smashSide: Attack.fullTilt, smashUp: Attack.goal, smashDown: Attack.spinTop),
  pinata('Piñata', run: 1600, air: 1300, jump: 4600, fall: 180, weight: 95, radius: 34, might: 124, foot: 50, special: Attack.candy, below: Attack.fiesta,
      jab: Attack.muzzle, side: Attack.hoofs, up: Attack.ears, down: Attack.buck, rise: Attack.swingUp,
      aside: Attack.swingBy, smashSide: Attack.bigBuck, smashUp: Attack.party, smashDown: Attack.confetti),
  poutine('Poutine', run: 1450, air: 1150, jump: 4400, fall: 195, weight: 113, radius: 36, might: 113, foot: 44, special: Attack.gravy, below: Attack.snowball,
      jab: Attack.fries, side: Attack.picker, up: Attack.steamUp, down: Attack.box, rise: Attack.sirup,
      aside: Attack.toboggan, smashSide: Attack.slapShot, smashUp: Attack.hotTop, smashDown: Attack.allIn),
  kiwi('Kiwi', run: 1650, air: 1100, jump: 4300, fall: 200, weight: 100, radius: 33, might: 121, foot: 46, special: Attack.dropGoal, below: Attack.egg,
      jab: Attack.billPoke, side: Attack.jandal, up: Attack.topKnot, down: Attack.scratchAbout, rise: Attack.bungee,
      aside: Attack.tackle, smashSide: Attack.gumboot, smashUp: Attack.lineout, smashDown: Attack.scrum),
  shizi('Shizi', run: 1550, air: 1200, jump: 4900, fall: 190, weight: 108, radius: 37, might: 115, foot: 50, special: Attack.crackers, below: Attack.hindHalf,
      jab: Attack.maneShake, side: Attack.pawStomp, up: Attack.earFlap, down: Attack.bow, rise: Attack.poles,
      aside: Attack.prance, smashSide: Attack.gulp, smashUp: Attack.headToss, smashDown: Attack.drumRoll),
  dokkaebi('Dokkaebi', run: 1500, air: 1200, jump: 4500, fall: 195, weight: 106, radius: 34, might: 112, foot: 50, special: Attack.wisp, below: Attack.hatTrick,
      jab: Attack.clubPoke, side: Attack.clubSwing, up: Attack.hornUp, down: Attack.clubLow, rise: Attack.oldBroom,
      aside: Attack.ssireum, smashSide: Attack.goldRush, smashUp: Attack.clubUp, smashDown: Attack.earthClub),
  bagh('Bagh', run: 1650, air: 1200, jump: 4700, fall: 195, weight: 107, radius: 35, might: 118, foot: 50, special: Attack.sixer, below: Attack.coverDrive,
      jab: Attack.pawJab, side: Attack.batSwing, up: Attack.batUp, down: Attack.batLow, rise: Attack.tigerLeap,
      aside: Attack.pounce, smashSide: Attack.slog, smashUp: Attack.skyer, smashDown: Attack.tailWhip),
  tuktuk('Tuk-tuk', run: 1950, air: 1050, jump: 4300, fall: 205, weight: 112, radius: 38, might: 114, foot: 42, special: Attack.honk, below: Attack.exhaust,
      jab: Attack.bumperTap, side: Attack.doorSwing, up: Attack.roofBump, down: Attack.wheelSpin, rise: Attack.ramp,
      aside: Attack.fullThrottle, smashSide: Attack.ramIt, smashUp: Attack.antenna, smashDown: Attack.handbrake),
  pho('Phở', run: 1450, air: 1200, jump: 4500, fall: 190, weight: 105, radius: 36, might: 123, foot: 44, reach: 6, special: Attack.noodle, below: Attack.broth,
      jab: Attack.stickPoke, side: Attack.stickPinch, up: Attack.beanSprout, down: Attack.lime, rise: Attack.steamLift,
      aside: Attack.bowlSlide, smashSide: Attack.starAnise, smashUp: Attack.noodleUp, smashDown: Attack.splashOut),
  durian('Durian', run: 1350, air: 1100, jump: 4400, fall: 205, weight: 120, radius: 37, might: 99, foot: 44, special: Attack.thorn, below: Attack.fumes,
      jab: Attack.prickle, side: Attack.spinyArm, up: Attack.crownPoke, down: Attack.stemKick, rise: Attack.popOpen,
      aside: Attack.spikeRoll, smashSide: Attack.husk, smashUp: Attack.spikeUp, smashDown: Attack.thump);

  const Fighter(this.title,
      {required this.run,
      required this.air,
      required this.jump,
      required this.fall,
      required this.weight,
      required this.radius,
      int? foot,
      this.reach = 0,
      this.might = 100,
      this.jumps = 2,
      this.grip = 200,
      this.dizzy = 100,
      required this.special,
      required this.below,
      required this.jab,
      required this.side,
      required this.up,
      required this.down,
      required this.rise,
      required this.aside,
      required this.smashSide,
      required this.smashUp,
      required this.smashDown})
      : foot = foot ?? radius;
  final String title;
  final int run, air, jump, fall, weight, radius, foot;

  /// How much further it hits than others, and how hard in percent.
  final int reach, might;

  /// In all until it lands again.
  final int jumps;

  /// How much of its speed it keeps on the ground when it wants to stand, of
  /// 256, and for how long it is stunned, in percent.
  final int grip, dizzy;

  /// By itself, with down, and to a side.
  final Attack special, below, aside;

  /// With the other button: by itself, forward, up and down.
  final Attack jab, side, up, down;

  /// The same with a flick of the stick: slow, can be held to get stronger, and
  /// what sends them flying.
  final Attack smashSide, smashUp, smashDown;

  /// The special with up: back to the stage, or nearly so.
  final Attack rise;
}

/// One way to hit. [x], [y] from the middle of who hits, forward and down;
/// [push] where it sends somebody, in 1/256. With [around] that is away from
/// the middle.
enum Attack {
  // For everybody: takes hold of who is right ahead, also through a bubble, and
  // then throws them where the stick says.
  grab(before: 6, on: 4, after: 20, x: 46, y: 0, size: 28, harm: 0, base: 0, growth: 0, push: (0, 0)),
  tossOut(before: 1, on: 5, after: 9, x: 40, y: 0, size: 0, harm: 7, base: 1900, growth: 17, push: (215, -140)),
  tossUp(before: 1, on: 5, after: 9, x: 0, y: -40, size: 0, harm: 6, base: 2000, growth: 16, push: (30, -254)),
  tossDown(before: 1, on: 5, after: 9, x: 30, y: 20, size: 0, harm: 9, base: 1700, growth: 9, push: (100, -235)),

  jab(before: 3, on: 4, after: 9, x: 44, y: 0, size: 30, harm: 4, base: 900, growth: 13, push: (225, -120), normal: true),
  side(before: 8, on: 5, after: 16, x: 58, y: 0, size: 36, harm: 9, base: 1500, growth: 23, push: (215, -140), normal: true),
  up(before: 6, on: 6, after: 14, x: 8, y: -52, size: 38, harm: 8, base: 1500, growth: 20, push: (40, -253), normal: true),
  down(before: 7, on: 6, after: 16, x: 16, y: 46, size: 36, harm: 10, base: 1200, growth: 26, push: (90, 240), normal: true),

  rise(before: 2, on: 14, after: 6, x: 0, y: -20, size: 42, harm: 7, base: 1500, growth: 18, push: (90, -240), around: true, lifts: true),

  // A fencer: thin, far and quick.
  poke(before: 3, on: 3, after: 7, x: 54, y: 0, size: 22, harm: 3, base: 800, growth: 11, push: (230, -110), normal: true),
  lunge(before: 6, on: 6, after: 14, x: 68, y: 0, size: 26, harm: 8, base: 1400, growth: 22, push: (225, -120), normal: true),
  skewer(before: 5, on: 6, after: 12, x: 4, y: -62, size: 26, harm: 7, base: 1450, growth: 20, push: (30, -254), normal: true),
  pin(before: 6, on: 10, after: 14, x: 0, y: 50, size: 26, harm: 9, base: 1200, growth: 26, push: (60, 245), normal: true),

  // Slow, and then it hurts.
  bump(before: 6, on: 5, after: 12, x: 42, y: 0, size: 38, harm: 7, base: 1200, growth: 16, push: (225, -120), normal: true),
  haymaker(before: 16, on: 6, after: 22, x: 58, y: 0, size: 46, harm: 14, base: 1900, growth: 28, push: (215, -140), normal: true),
  lid(before: 11, on: 8, after: 18, x: 0, y: -52, size: 50, harm: 11, base: 1800, growth: 23, push: (30, -254), normal: true),
  stomp(before: 12, on: 6, after: 20, x: 10, y: 44, size: 48, harm: 14, base: 1500, growth: 31, push: (110, 230), normal: true),

  // Arms like beams.
  prod(before: 5, on: 4, after: 11, x: 46, y: 0, size: 28, harm: 5, base: 1000, growth: 13, push: (225, -120), normal: true),
  swing(before: 10, on: 6, after: 16, x: 64, y: -6, size: 36, harm: 10, base: 1600, growth: 23, push: (210, -150), normal: true),
  crane(before: 9, on: 8, after: 16, x: 10, y: -84, size: 38, harm: 8, base: 1500, growth: 21, push: (40, -253), normal: true),
  sweep(before: 9, on: 6, after: 18, x: 46, y: 44, size: 34, harm: 9, base: 1400, growth: 25, push: (70, -246), normal: true),

  // Never stops turning, and hits again and again.
  buzz(before: 3, on: 10, after: 8, x: 0, y: 0, size: 50, harm: 3, base: 900, growth: 10, push: (225, -120), normal: true, around: true, again: 5),
  blades(before: 5, on: 18, after: 12, x: 30, y: 0, size: 42, harm: 3, base: 950, growth: 11, push: (210, -140), normal: true, again: 6),
  corkscrew(before: 4, on: 14, after: 12, x: 0, y: -44, size: 40, harm: 3, base: 1200, growth: 13, push: (20, -254), normal: true, again: 5),
  gust(before: 8, on: 8, after: 14, x: 0, y: 38, size: 50, harm: 8, base: 1400, growth: 24, push: (200, -160), normal: true, around: true),

  // Pulls them near, for the next one.
  hula(before: 4, on: 10, after: 9, x: 0, y: 0, size: 50, harm: 4, base: 1100, growth: 13, push: (225, -120), normal: true, around: true),
  hook(before: 8, on: 5, after: 12, x: 66, y: 0, size: 32, harm: 8, base: 1350, growth: 14, push: (-120, -225), normal: true),
  crown(before: 7, on: 8, after: 13, x: 0, y: -52, size: 44, harm: 8, base: 1500, growth: 20, push: (30, -254), normal: true),
  quoit(before: 8, on: 7, after: 15, x: 22, y: 44, size: 38, harm: 9, base: 1250, growth: 26, push: (100, 235), normal: true),

  // Light and always turning over, best in the air.
  spark(before: 2, on: 4, after: 7, x: 38, y: 0, size: 27, harm: 3, base: 850, growth: 12, push: (225, -120), normal: true),
  cartwheel(before: 6, on: 12, after: 11, x: 34, y: 0, size: 38, harm: 7, base: 1400, growth: 19, push: (205, -155), normal: true),
  flip(before: 5, on: 10, after: 10, x: 0, y: -42, size: 44, harm: 7, base: 1450, growth: 19, push: (30, -254), normal: true),
  stardust(before: 6, on: 8, after: 12, x: 0, y: 42, size: 36, harm: 9, base: 1250, growth: 25, push: (80, 242), normal: true),

  // Stretches, as far as it likes.
  slap(before: 5, on: 5, after: 10, x: 56, y: 0, size: 32, harm: 5, base: 1000, growth: 13, push: (225, -120), normal: true),
  stretch(before: 10, on: 8, after: 15, x: 92, y: 0, size: 42, harm: 10, base: 1500, growth: 22, push: (220, -130), normal: true),
  geyser(before: 10, on: 10, after: 15, x: 0, y: -68, size: 42, harm: 8, base: 1500, growth: 20, push: (30, -254), normal: true),
  splat(before: 9, on: 8, after: 17, x: 0, y: 38, size: 60, harm: 9, base: 1400, growth: 25, push: (180, -185), normal: true, around: true),

  // The ways back.
  rocket(before: 4, on: 12, after: 8, x: 0, y: -34, size: 30, harm: 7, base: 1500, growth: 20, push: (60, -249), lifts: true, around: true),
  heave(before: 5, on: 12, after: 8, x: 0, y: -24, size: 52, harm: 12, base: 1700, growth: 25, push: (120, -226), lifts: true, around: true),
  vault(before: 3, on: 14, after: 6, x: 20, y: -30, size: 44, harm: 8, base: 1500, growth: 20, push: (120, -226), lifts: true, around: true),
  copter(before: 3, on: 40, after: 8, x: 0, y: -20, size: 48, harm: 2, base: 900, growth: 8, push: (60, -249), lifts: true, around: true, again: 9),
  portal(before: 5, on: 2, after: 9, x: 0, y: 0, size: 46, harm: 6, base: 1300, growth: 16, push: (190, -170), lifts: true, around: true),
  soar(before: 2, on: 16, after: 6, x: 0, y: 0, size: 44, harm: 6, base: 1400, growth: 18, push: (110, -231), lifts: true, around: true),
  balloon(before: 4, on: 60, after: 8, x: 0, y: 0, size: 46, harm: 5, base: 1300, growth: 15, push: (200, -160), lifts: true, around: true),

  // With a flick: a boxer's best,
  cross(before: 13, on: 5, after: 22, x: 62, y: 0, size: 40, harm: 14, base: 1800, growth: 40, push: (222, -128), normal: true, smash: true),
  uppercut(before: 11, on: 7, after: 22, x: 12, y: -56, size: 42, harm: 13, base: 1750, growth: 38, push: (20, -255), normal: true, smash: true),
  twister(before: 10, on: 8, after: 24, x: 0, y: 30, size: 58, harm: 11, base: 1600, growth: 34, push: (215, -138), normal: true, smash: true, around: true),
  // the blade all the way,
  impale(before: 12, on: 5, after: 22, x: 82, y: 0, size: 30, harm: 13, base: 1700, growth: 41, push: (222, -128), normal: true, smash: true),
  zenith(before: 10, on: 7, after: 22, x: 4, y: -76, size: 32, harm: 12, base: 1650, growth: 39, push: (20, -255), normal: true, smash: true),
  scythe(before: 9, on: 8, after: 23, x: 0, y: 34, size: 60, harm: 10, base: 1500, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  // a wrecking ball,
  wreck(before: 19, on: 6, after: 28, x: 62, y: 0, size: 52, harm: 19, base: 2100, growth: 43, push: (222, -128), normal: true, smash: true),
  girder(before: 17, on: 8, after: 26, x: 0, y: -60, size: 56, harm: 17, base: 2000, growth: 40, push: (20, -255), normal: true, smash: true),
  quake(before: 16, on: 8, after: 28, x: 0, y: 40, size: 78, harm: 16, base: 1800, growth: 36, push: (215, -138), normal: true, smash: true, around: true),
  // a tree that is felled,
  chop(before: 17, on: 6, after: 26, x: 74, y: 4, size: 44, harm: 17, base: 1900, growth: 41, push: (222, -128), normal: true, smash: true),
  timber(before: 15, on: 8, after: 24, x: 8, y: -92, size: 44, harm: 15, base: 1850, growth: 38, push: (20, -255), normal: true, smash: true),
  stumps(before: 13, on: 8, after: 26, x: 0, y: 46, size: 66, harm: 13, base: 1650, growth: 34, push: (215, -138), normal: true, smash: true, around: true),
  // a dance,
  heelkick(before: 12, on: 8, after: 22, x: 58, y: 0, size: 42, harm: 13, base: 1700, growth: 38, push: (222, -128), normal: true, smash: true),
  headspin(before: 10, on: 16, after: 22, x: 0, y: -48, size: 48, harm: 5, base: 1200, growth: 24, push: (20, -255), normal: true, smash: true, again: 6),
  windmill(before: 10, on: 18, after: 22, x: 0, y: 30, size: 64, harm: 5, base: 1200, growth: 24, push: (215, -138), normal: true, smash: true, around: true, again: 7),
  // the greatest show there is,
  bigTop(before: 14, on: 6, after: 24, x: 64, y: 0, size: 46, harm: 15, base: 1800, growth: 39, push: (222, -128), normal: true, smash: true),
  cannon(before: 13, on: 6, after: 24, x: 6, y: -70, size: 46, harm: 14, base: 1850, growth: 39, push: (20, -255), normal: true, smash: true),
  whip(before: 12, on: 8, after: 24, x: 0, y: 32, size: 70, harm: 11, base: 1550, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  // one more song,
  encore(before: 11, on: 6, after: 20, x: 54, y: 0, size: 42, harm: 12, base: 1700, growth: 37, push: (222, -128), normal: true, smash: true),
  firework(before: 11, on: 10, after: 21, x: 0, y: -66, size: 50, harm: 12, base: 1700, growth: 37, push: (20, -255), normal: true, smash: true),
  curtain(before: 10, on: 8, after: 22, x: 0, y: 28, size: 60, harm: 10, base: 1500, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  // and whatever that is.
  bigFist(before: 15, on: 8, after: 24, x: 96, y: 0, size: 48, harm: 14, base: 1750, growth: 39, push: (222, -128), normal: true, smash: true),
  eruption(before: 14, on: 10, after: 23, x: 0, y: -74, size: 50, harm: 13, base: 1750, growth: 38, push: (20, -255), normal: true, smash: true),
  puddles(before: 12, on: 9, after: 25, x: 0, y: 38, size: 76, harm: 11, base: 1550, growth: 33, push: (215, -138), normal: true, smash: true, around: true),

  // The specials to a side.
  flurry(before: 5, on: 24, after: 16, x: 40, y: 0, size: 38, harm: 2, base: 700, growth: 14, push: (230, -110), again: 5),
  thrust(before: 9, on: 10, after: 20, x: 52, y: 0, size: 28, harm: 11, base: 1500, growth: 26, push: (210, -150)),
  ram(before: 14, on: 24, after: 24, x: 30, y: 0, size: 48, harm: 13, base: 1700, growth: 31, push: (200, -160)),
  axe(before: 14, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 11, base: 1400, growth: 24, push: (200, -160)),
  glide(before: 6, on: 28, after: 14, x: 0, y: 0, size: 50, harm: 3, base: 900, growth: 15, push: (210, -145), around: true, again: 7),
  lasso(before: 11, on: 8, after: 20, x: 128, y: -6, size: 44, harm: 8, base: 2300, growth: 4, push: (-236, -98)),
  note(before: 10, on: 1, after: 16, x: 0, y: 0, size: 0, harm: 7, base: 1100, growth: 17, push: (215, -140)),
  flask(before: 10, on: 1, after: 17, x: 0, y: 0, size: 0, harm: 10, base: 1400, growth: 24, push: (120, -226)),

  // The other specials.
  dash(before: 6, on: 18, after: 16, x: 14, y: 0, size: 44, harm: 10, base: 1500, growth: 27, push: (200, -160)),
  shot(before: 10, on: 1, after: 14, x: 0, y: 0, size: 0, harm: 6, base: 1000, growth: 12, push: (240, -90)),
  drill(before: 7, on: 40, after: 22, x: 0, y: 24, size: 32, harm: 12, base: 1500, growth: 27, push: (150, -205), around: true),
  slam(before: 10, on: 40, after: 18, x: 0, y: 26, size: 58, harm: 14, base: 1700, growth: 31, push: (170, -190), around: true),
  stone(before: 4, on: 40, after: 12, x: 0, y: 0, size: 0, harm: 0, base: 0, growth: 0, push: (0, 0)),
  topple(before: 15, on: 6, after: 30, x: 82, y: 22, size: 60, harm: 16, base: 1800, growth: 34, push: (210, -150)),
  pole(before: 8, on: 8, after: 18, x: 0, y: -88, size: 44, harm: 11, base: 1600, growth: 29, push: (30, -254)),
  spin(before: 5, on: 26, after: 18, x: 0, y: 0, size: 56, harm: 9, base: 1500, growth: 24, push: (220, -130), around: true),
  tornado(before: 30, on: 6, after: 18, x: 0, y: -14, size: 62, harm: 12, base: 1600, growth: 28, push: (60, -250), around: true),
  hoop(before: 9, on: 1, after: 14, x: 0, y: 0, size: 0, harm: 8, base: 1200, growth: 17, push: (215, -140)),
  mirror(before: 3, on: 24, after: 16, x: 0, y: 0, size: 0, harm: 12, base: 1600, growth: 26, push: (215, -140)),
  comet(before: 9, on: 40, after: 16, x: 12, y: 14, size: 42, harm: 11, base: 1500, growth: 27, push: (190, -170)),
  puddle(before: 30, on: 7, after: 16, x: 0, y: -12, size: 54, harm: 13, base: 1700, growth: 32, push: (50, -251), around: true),
  spring(before: 9, on: 16, after: 8, x: 0, y: -26, size: 44, harm: 9, base: 1500, growth: 24, push: (60, -248), around: true),

  // From Australia: fists, feet and a tail to stand on,
  oneTwo(before: 3, on: 4, after: 8, x: 46, y: -6, size: 29, harm: 4, base: 880, growth: 13, push: (226, -118), normal: true),
  hopKick(before: 7, on: 7, after: 14, x: 62, y: 4, size: 34, harm: 9, base: 1450, growth: 23, push: (205, -152), normal: true),
  header(before: 6, on: 6, after: 13, x: 10, y: -60, size: 36, harm: 8, base: 1500, growth: 20, push: (40, -253), normal: true),
  tailWhack(before: 7, on: 7, after: 15, x: 14, y: 48, size: 38, harm: 9, base: 1250, growth: 25, push: (100, 235), normal: true),
  pogo(before: 4, on: 14, after: 8, x: 0, y: 16, size: 40, harm: 8, base: 1500, growth: 19, push: (70, -246), lifts: true, around: true),
  bothFeet(before: 14, on: 7, after: 24, x: 70, y: 4, size: 42, harm: 15, base: 1850, growth: 40, push: (222, -128), normal: true, smash: true),
  sky(before: 11, on: 8, after: 22, x: 8, y: -68, size: 42, harm: 13, base: 1750, growth: 38, push: (20, -255), normal: true, smash: true),
  tailSpin(before: 11, on: 9, after: 24, x: 0, y: 34, size: 68, harm: 11, base: 1550, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  dropKick(before: 8, on: 14, after: 20, x: 34, y: 4, size: 38, harm: 10, base: 1500, growth: 26, push: (205, -152)),
  boomerang(before: 9, on: 1, after: 14, x: 0, y: 0, size: 0, harm: 7, base: 1150, growth: 17, push: (215, -140)),
  // and one that would rather sleep.
  claw(before: 4, on: 9, after: 9, x: 44, y: 0, size: 32, harm: 2, base: 850, growth: 11, push: (226, -118), normal: true, again: 4),
  swipe(before: 9, on: 6, after: 15, x: 56, y: 0, size: 40, harm: 10, base: 1500, growth: 23, push: (212, -143), normal: true),
  reachUp(before: 8, on: 8, after: 14, x: 4, y: -54, size: 42, harm: 8, base: 1500, growth: 20, push: (30, -254), normal: true),
  belly(before: 10, on: 7, after: 17, x: 10, y: 42, size: 44, harm: 11, base: 1350, growth: 27, push: (100, 235), normal: true),
  climb(before: 4, on: 18, after: 8, x: 0, y: -26, size: 44, harm: 3, base: 1000, growth: 12, push: (30, -254), lifts: true, around: true, again: 6),
  bearHug(before: 16, on: 7, after: 25, x: 58, y: 0, size: 48, harm: 17, base: 1900, growth: 41, push: (222, -128), normal: true, smash: true),
  gumTree(before: 14, on: 9, after: 24, x: 6, y: -72, size: 46, harm: 14, base: 1800, growth: 38, push: (20, -255), normal: true, smash: true),
  tantrum(before: 11, on: 20, after: 24, x: 0, y: 28, size: 66, harm: 5, base: 1200, growth: 24, push: (215, -138), normal: true, smash: true, around: true, again: 7),
  cling(before: 9, on: 24, after: 18, x: 32, y: 0, size: 42, harm: 3, base: 800, growth: 15, push: (215, -140), again: 6),
  dropBear(before: 14, on: 45, after: 20, x: 0, y: 28, size: 54, harm: 15, base: 1700, growth: 31, push: (170, -190), around: true),
  nap(before: 10, on: 56, after: 12, x: 0, y: 0, size: 0, harm: 0, base: 0, growth: 0, push: (0, 0)),
  // From France: an emperor who smells,
  nibble(before: 4, on: 5, after: 10, x: 48, y: 0, size: 32, harm: 5, base: 980, growth: 13, push: (225, -120), normal: true),
  wedge(before: 9, on: 6, after: 15, x: 62, y: 4, size: 38, harm: 10, base: 1500, growth: 23, push: (200, -160), normal: true),
  peak(before: 7, on: 8, after: 14, x: 6, y: -54, size: 42, harm: 8, base: 1500, growth: 20, push: (30, -254), normal: true),
  crumble(before: 9, on: 7, after: 16, x: 8, y: 44, size: 42, harm: 10, base: 1300, growth: 26, push: (100, 235), normal: true),
  souffle(before: 5, on: 44, after: 8, x: 0, y: 0, size: 46, harm: 5, base: 1300, growth: 15, push: (200, -160), lifts: true, around: true),
  wheel(before: 15, on: 7, after: 24, x: 64, y: 0, size: 46, harm: 15, base: 1850, growth: 40, push: (222, -128), normal: true, smash: true),
  raclette(before: 13, on: 9, after: 23, x: 0, y: -66, size: 50, harm: 13, base: 1800, growth: 38, push: (20, -255), normal: true, smash: true),
  austerlitz(before: 13, on: 8, after: 25, x: 0, y: 36, size: 72, harm: 13, base: 1650, growth: 34, push: (215, -138), normal: true, smash: true, around: true),
  slide(before: 8, on: 26, after: 18, x: 24, y: 12, size: 42, harm: 10, base: 1450, growth: 25, push: (150, -207)),
  stink(before: 12, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 8, base: 1100, growth: 18, push: (190, -170)),
  // and one too proud to bend.
  tap(before: 4, on: 4, after: 8, x: 48, y: -4, size: 26, harm: 4, base: 900, growth: 12, push: (226, -118), normal: true),
  rap(before: 8, on: 6, after: 14, x: 66, y: -4, size: 32, harm: 9, base: 1500, growth: 22, push: (214, -141), normal: true),
  salute(before: 7, on: 7, after: 13, x: 8, y: -80, size: 34, harm: 8, base: 1450, growth: 20, push: (30, -254), normal: true),
  crunch(before: 8, on: 7, after: 15, x: 12, y: 54, size: 34, harm: 9, base: 1250, growth: 25, push: (100, 235), normal: true),
  leaven(before: 5, on: 14, after: 8, x: 6, y: -34, size: 42, harm: 8, base: 1500, growth: 20, push: (70, -246), lifts: true, around: true),
  estoc(before: 13, on: 6, after: 23, x: 80, y: 0, size: 36, harm: 14, base: 1800, growth: 40, push: (222, -128), normal: true, smash: true),
  eiffel(before: 12, on: 8, after: 23, x: 4, y: -94, size: 40, harm: 13, base: 1750, growth: 38, push: (20, -255), normal: true, smash: true),
  moulinet(before: 11, on: 9, after: 24, x: 0, y: 40, size: 66, harm: 11, base: 1550, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  fleche(before: 9, on: 12, after: 20, x: 50, y: 0, size: 30, harm: 11, base: 1500, growth: 26, push: (215, -140)),
  croissant(before: 9, on: 1, after: 14, x: 0, y: 0, size: 0, harm: 7, base: 1100, growth: 16, push: (205, -153)),

  // Out of a burrow: with a spade, and what it is known for,
  paw(before: 4, on: 5, after: 9, x: 48, y: 4, size: 30, harm: 5, base: 940, growth: 13, push: (226, -118), normal: true),
  shovel(before: 9, on: 6, after: 15, x: 64, y: 0, size: 36, harm: 10, base: 1500, growth: 23, push: (205, -152), normal: true),
  snout(before: 7, on: 7, after: 14, x: 8, y: -54, size: 40, harm: 8, base: 1500, growth: 20, push: (30, -254), normal: true),
  sit(before: 10, on: 7, after: 17, x: 0, y: 44, size: 44, harm: 11, base: 1350, growth: 27, push: (100, 235), normal: true),
  jet(before: 4, on: 14, after: 8, x: 0, y: 24, size: 42, harm: 8, base: 1450, growth: 19, push: (90, -240), lifts: true, around: true),
  rump(before: 15, on: 7, after: 25, x: 60, y: 6, size: 48, harm: 16, base: 1900, growth: 41, push: (222, -128), normal: true, smash: true),
  cave(before: 14, on: 9, after: 24, x: 0, y: -62, size: 50, harm: 14, base: 1800, growth: 38, push: (20, -255), normal: true, smash: true),
  landslide(before: 13, on: 8, after: 25, x: 0, y: 36, size: 74, harm: 13, base: 1650, growth: 34, push: (215, -138), normal: true, smash: true, around: true),
  bulldoze(before: 10, on: 24, after: 18, x: 30, y: 6, size: 42, harm: 11, base: 1500, growth: 26, push: (180, -181)),
  cube(before: 10, on: 1, after: 16, x: 0, y: 0, size: 0, harm: 8, base: 1150, growth: 18, push: (150, -207)),
  burrow(before: 34, on: 8, after: 16, x: 0, y: -6, size: 56, harm: 12, base: 1650, growth: 30, push: (50, -251), around: true),
  // and out of the cellar: whoever gets a drop mixes up left and right.
  clink(before: 3, on: 4, after: 9, x: 46, y: -12, size: 29, harm: 4, base: 890, growth: 13, push: (226, -118), normal: true),
  twist(before: 8, on: 9, after: 14, x: 62, y: -4, size: 34, harm: 3, base: 1000, growth: 20, push: (214, -141), normal: true, again: 4),
  bouquet(before: 7, on: 7, after: 13, x: 8, y: -60, size: 40, harm: 8, base: 1450, growth: 20, push: (30, -254), normal: true),
  stem(before: 7, on: 7, after: 15, x: 10, y: 50, size: 36, harm: 9, base: 1250, growth: 25, push: (100, 235), normal: true),
  fizz(before: 4, on: 14, after: 8, x: 0, y: -20, size: 42, harm: 8, base: 1500, growth: 19, push: (70, -246), lifts: true, around: true),
  magnum(before: 14, on: 7, after: 23, x: 70, y: -4, size: 42, harm: 14, base: 1850, growth: 40, push: (222, -128), normal: true, smash: true),
  toast(before: 12, on: 8, after: 23, x: 6, y: -72, size: 44, harm: 13, base: 1750, growth: 38, push: (20, -255), normal: true, smash: true),
  spill(before: 12, on: 9, after: 24, x: 0, y: 40, size: 72, harm: 11, base: 1550, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  stagger(before: 9, on: 24, after: 18, x: 26, y: 0, size: 40, harm: 9, base: 1450, growth: 25, push: (200, -160)),
  splash(before: 9, on: 1, after: 15, x: 0, y: 0, size: 0, harm: 6, base: 950, growth: 14, push: (205, -153)),

  // From the bakery: twisted, and with a lot of salt.
  pinch(before: 3, on: 5, after: 9, x: 46, y: 0, size: 31, harm: 4, base: 900, growth: 13, push: (226, -118), normal: true),
  strand(before: 8, on: 7, after: 14, x: 64, y: 0, size: 36, harm: 9, base: 1480, growth: 23, push: (212, -143), normal: true),
  loop(before: 6, on: 8, after: 13, x: 4, y: -56, size: 42, harm: 8, base: 1480, growth: 20, push: (30, -254), normal: true),
  crust(before: 8, on: 7, after: 16, x: 8, y: 44, size: 42, harm: 10, base: 1300, growth: 26, push: (100, 235), normal: true),
  untwist(before: 4, on: 16, after: 8, x: 0, y: -18, size: 44, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  lash(before: 14, on: 7, after: 23, x: 74, y: 0, size: 42, harm: 14, base: 1850, growth: 40, push: (222, -128), normal: true, smash: true),
  unfold(before: 12, on: 9, after: 23, x: 0, y: -68, size: 46, harm: 13, base: 1780, growth: 38, push: (20, -255), normal: true, smash: true),
  pirouette(before: 11, on: 10, after: 24, x: 0, y: 32, size: 70, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  wheelie(before: 9, on: 24, after: 18, x: 20, y: 0, size: 42, harm: 10, base: 1450, growth: 25, push: (190, -170)),
  salt(before: 8, on: 1, after: 14, x: 0, y: 0, size: 0, harm: 4, base: 800, growth: 10, push: (226, -118)),
  // Holds on to whoever is near: tied up, they can only watch.
  knot(before: 12, on: 6, after: 22, x: 0, y: 0, size: 0, harm: 0, base: 0, growth: 0, push: (0, 0)),
  // From the garden: nobody notices it, until it is too late.
  nudge(before: 3, on: 4, after: 9, x: 44, y: 0, size: 29, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  rod(before: 8, on: 6, after: 15, x: 68, y: -4, size: 35, harm: 9, base: 1480, growth: 23, push: (208, -149), normal: true),
  capUp(before: 6, on: 7, after: 13, x: 0, y: -62, size: 36, harm: 9, base: 1500, growth: 20, push: (20, -255), normal: true),
  boots(before: 8, on: 7, after: 15, x: 10, y: 40, size: 40, harm: 10, base: 1300, growth: 25, push: (100, 235), normal: true),
  hatRocket(before: 5, on: 14, after: 8, x: 0, y: -36, size: 40, harm: 9, base: 1500, growth: 20, push: (60, -248), lifts: true, around: true),
  bigCatch(before: 15, on: 7, after: 24, x: 72, y: -4, size: 44, harm: 15, base: 1850, growth: 41, push: (215, -140), normal: true, smash: true),
  pointy(before: 12, on: 8, after: 23, x: 0, y: -76, size: 40, harm: 14, base: 1800, growth: 38, push: (10, -255), normal: true, smash: true),
  lawn(before: 12, on: 9, after: 24, x: 0, y: 30, size: 70, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  barrow(before: 10, on: 22, after: 18, x: 34, y: 8, size: 40, harm: 10, base: 1480, growth: 25, push: (185, -177)),
  angling(before: 11, on: 8, after: 20, x: 122, y: -6, size: 42, harm: 8, base: 2200, growth: 4, push: (-236, -98)),
  // From the chimney: long legs, a long beak, and somebody's baby.
  peck(before: 4, on: 9, after: 9, x: 54, y: -14, size: 27, harm: 2, base: 820, growth: 11, push: (226, -118), normal: true, again: 4),
  beak(before: 8, on: 6, after: 14, x: 72, y: -14, size: 31, harm: 9, base: 1480, growth: 22, push: (214, -141), normal: true),
  neck(before: 7, on: 7, after: 13, x: 8, y: -70, size: 38, harm: 8, base: 1450, growth: 20, push: (30, -254), normal: true),
  stilts(before: 7, on: 8, after: 15, x: 8, y: 56, size: 36, harm: 9, base: 1280, growth: 25, push: (100, 235), normal: true),
  flap(before: 4, on: 16, after: 8, x: 0, y: -6, size: 48, harm: 6, base: 1350, growth: 17, push: (150, -207), lifts: true, around: true),
  spear(before: 14, on: 6, after: 23, x: 84, y: -12, size: 36, harm: 14, base: 1850, growth: 40, push: (222, -128), normal: true, smash: true),
  chimney(before: 12, on: 8, after: 23, x: 4, y: -84, size: 42, harm: 13, base: 1780, growth: 38, push: (20, -255), normal: true, smash: true),
  wings(before: 11, on: 9, after: 24, x: 0, y: 20, size: 74, harm: 11, base: 1550, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  swoop(before: 8, on: 16, after: 19, x: 42, y: 0, size: 36, harm: 10, base: 1480, growth: 25, push: (205, -153)),
  bundle(before: 9, on: 1, after: 15, x: 0, y: 0, size: 0, harm: 9, base: 1200, growth: 19, push: (150, -207)),
  // And from under the cathedral of Metz.
  snap(before: 5, on: 5, after: 10, x: 52, y: -4, size: 33, harm: 5, base: 980, growth: 13, push: (226, -118), normal: true),
  talons(before: 10, on: 6, after: 16, x: 64, y: 2, size: 40, harm: 10, base: 1520, growth: 23, push: (205, -152), normal: true),
  horns(before: 8, on: 7, after: 14, x: 6, y: -58, size: 42, harm: 9, base: 1520, growth: 20, push: (30, -254), normal: true),
  trample(before: 10, on: 7, after: 17, x: 8, y: 46, size: 44, harm: 11, base: 1350, growth: 27, push: (100, 235), normal: true),
  wingbeat(before: 6, on: 16, after: 8, x: 0, y: 6, size: 50, harm: 7, base: 1450, growth: 18, push: (120, -226), lifts: true, around: true),
  jaws(before: 16, on: 7, after: 25, x: 68, y: -4, size: 48, harm: 16, base: 1900, growth: 41, push: (222, -128), normal: true, smash: true),
  fireworks(before: 14, on: 9, after: 24, x: 0, y: -74, size: 48, harm: 14, base: 1800, growth: 38, push: (20, -255), normal: true, smash: true),
  tailSweep(before: 13, on: 8, after: 25, x: 0, y: 36, size: 78, harm: 12, base: 1650, growth: 34, push: (215, -138), normal: true, smash: true, around: true),
  rage(before: 11, on: 24, after: 19, x: 32, y: 4, size: 44, harm: 11, base: 1520, growth: 26, push: (180, -181)),
  flame(before: 12, on: 26, after: 18, x: 88, y: -6, size: 46, harm: 4, base: 700, growth: 12, push: (226, -118), again: 7),
  crash(before: 9, on: 45, after: 18, x: 0, y: 30, size: 58, harm: 14, base: 1700, growth: 29, push: (160, -200), around: true),
  // Painted by hand, and thrown by hand.
  clank(before: 3, on: 4, after: 9, x: 48, y: 0, size: 30, harm: 5, base: 960, growth: 14, push: (226, -118), normal: true),
  rim(before: 8, on: 6, after: 15, x: 62, y: 0, size: 36, harm: 11, base: 1560, growth: 25, push: (212, -143), normal: true),
  juggle(before: 6, on: 8, after: 13, x: 4, y: -58, size: 42, harm: 9, base: 1520, growth: 21, push: (30, -254), normal: true),
  crockery(before: 8, on: 7, after: 16, x: 8, y: 44, size: 42, harm: 11, base: 1350, growth: 27, push: (100, 235), normal: true),
  saucer(before: 4, on: 18, after: 8, x: 0, y: -10, size: 50, harm: 8, base: 1450, growth: 19, push: (110, -231), lifts: true, around: true),
  banquet(before: 14, on: 7, after: 25, x: 72, y: 0, size: 44, harm: 20, base: 1950, growth: 44, push: (222, -128), normal: true, smash: true),
  pile(before: 13, on: 9, after: 24, x: 0, y: -78, size: 44, harm: 16, base: 1850, growth: 41, push: (15, -255), normal: true, smash: true),
  turntable(before: 11, on: 10, after: 25, x: 0, y: 30, size: 72, harm: 13, base: 1650, growth: 36, push: (215, -138), normal: true, smash: true, around: true),
  roll(before: 8, on: 24, after: 19, x: 20, y: 0, size: 42, harm: 12, base: 1520, growth: 27, push: (190, -170)),
  shards(before: 9, on: 1, after: 16, x: 0, y: 0, size: 0, harm: 6, base: 950, growth: 13, push: (215, -140)),
  shatter(before: 16, on: 8, after: 30, x: 0, y: 0, size: 98, harm: 22, base: 2050, growth: 44, push: (190, -170), around: true),

  // From an abbey in Belgium: strong, and with a lot of foam.
  sip(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  tray(before: 8, on: 6, after: 15, x: 66, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  prost(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  coaster(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  pour(before: 14, on: 7, after: 24, x: 72, y: 0, size: 46, harm: 14, base: 1840, growth: 40, push: (220, -131), normal: true, smash: true),
  overflow(before: 12, on: 8, after: 23, x: 0, y: -74, size: 48, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  lastRound(before: 12, on: 9, after: 24, x: 0, y: 34, size: 71, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  cork(before: 10, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 9, base: 1350, growth: 22, push: (226, -118)),
  foamSlide(before: 8, on: 24, after: 18, x: 24, y: 10, size: 42, harm: 9, base: 1430, growth: 25, push: (150, -207)),
  fountain(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 7, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  keg(before: 13, on: 1, after: 20, x: 0, y: 0, size: 0, harm: 14, base: 1650, growth: 28, push: (190, -170)),
  // Made of poplar, from below the sea: it kicks harder than anybody.
  toe(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  hoof(before: 8, on: 6, after: 15, x: 64, y: 0, size: 37, harm: 10, base: 1670, growth: 26, push: (212, -143), normal: true),
  spade(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  stampClog(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 11, base: 1440, growth: 29, push: (100, 235), normal: true),
  penalty(before: 16, on: 7, after: 26, x: 76, y: 0, size: 43, harm: 17, base: 2210, growth: 48, push: (220, -131), normal: true, smash: true),
  dyke(before: 12, on: 8, after: 23, x: 0, y: -74, size: 44, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  polder(before: 12, on: 9, after: 24, x: 0, y: 34, size: 71, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  clog(before: 11, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 11, base: 1450, growth: 25, push: (160, -200)),
  clogDance(before: 9, on: 28, after: 18, x: 18, y: 14, size: 42, harm: 3, base: 800, growth: 14, push: (212, -143), again: 6),
  sails(before: 4, on: 36, after: 8, x: 0, y: -20, size: 48, harm: 2, base: 900, growth: 9, push: (60, -249), lifts: true, around: true, again: 9),
  flood(before: 14, on: 1, after: 22, x: 0, y: 0, size: 0, harm: 10, base: 1450, growth: 24, push: (215, -140)),
  // Also from there. It has a bell, and no brakes.
  spoke(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 830, growth: 12, push: (226, -118), normal: true),
  pedal(before: 8, on: 6, after: 15, x: 64, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  handlebar(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  kickstand(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  lock(before: 14, on: 7, after: 24, x: 76, y: 0, size: 43, harm: 14, base: 1840, growth: 40, push: (220, -131), normal: true, smash: true),
  lamp(before: 12, on: 8, after: 23, x: 0, y: -74, size: 44, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  skid(before: 12, on: 9, after: 24, x: 0, y: 34, size: 73, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  bell(before: 7, on: 1, after: 14, x: 0, y: 0, size: 0, harm: 7, base: 1050, growth: 17, push: (200, -160)),
  ride(before: 7, on: 28, after: 16, x: 24, y: 4, size: 44, harm: 10, base: 1450, growth: 25, push: (170, -190)),
  bunnyHop(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 7, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  flowers(before: 11, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 8, base: 1300, growth: 20, push: (40, -253)),
  // Roman, from the city of the same name, with the feet of a lion.
  sponge(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  brush(before: 10, on: 6, after: 17, x: 78, y: 0, size: 33, harm: 9, base: 1560, growth: 24, push: (212, -143), normal: true),
  plunger(before: 7, on: 7, after: 13, x: 4, y: -64, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  paws(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 11, base: 1440, growth: 29, push: (100, 235), normal: true),
  longBrush(before: 16, on: 7, after: 26, x: 92, y: 0, size: 39, harm: 16, base: 2060, growth: 45, push: (220, -131), normal: true, smash: true),
  shower(before: 12, on: 8, after: 23, x: 0, y: -74, size: 44, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  splashdown(before: 12, on: 9, after: 24, x: 0, y: 34, size: 76, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  soap(before: 9, on: 1, after: 17, x: 0, y: 0, size: 0, harm: 8, base: 1300, growth: 21, push: (110, -231)),
  tubRide(before: 11, on: 26, after: 19, x: 28, y: 6, size: 46, harm: 11, base: 1530, growth: 26, push: (180, -181)),
  hotSpring(before: 5, on: 16, after: 8, x: 0, y: -14, size: 48, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  duck(before: 12, on: 1, after: 20, x: 0, y: 0, size: 0, harm: 14, base: 1700, growth: 30, push: (170, -190)),
  // Hot inside, and never without its peas.
  fork(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  ladle(before: 8, on: 6, after: 15, x: 69, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  crustUp(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  tin(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  ladleSwing(before: 14, on: 7, after: 24, x: 80, y: 0, size: 43, harm: 14, base: 1840, growth: 40, push: (220, -131), normal: true, smash: true),
  boilOver(before: 12, on: 8, after: 23, x: 0, y: -74, size: 47, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  pastry(before: 12, on: 9, after: 24, x: 0, y: 34, size: 71, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  peas(before: 10, on: 1, after: 17, x: 0, y: 0, size: 0, harm: 5, base: 850, growth: 11, push: (150, -207)),
  steamRoll(before: 10, on: 24, after: 18, x: 22, y: 2, size: 43, harm: 11, base: 1500, growth: 26, push: (185, -177)),
  lidOff(before: 5, on: 16, after: 8, x: 0, y: -14, size: 42, harm: 9, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  floater(before: 10, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 4, base: 500, growth: 8, push: (90, -240)),

  // The mermaid of Luxembourg, married to a count, until he peeked.
  comb(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  tailFin(before: 8, on: 6, after: 15, x: 67, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  crest(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  pearl(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  scales(before: 14, on: 7, after: 24, x: 72, y: 0, size: 45, harm: 14, base: 1840, growth: 40, push: (220, -131), normal: true, smash: true),
  siren(before: 12, on: 8, after: 23, x: 0, y: -74, size: 47, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  ripple(before: 12, on: 9, after: 24, x: 0, y: 34, size: 73, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  bubble(before: 10, on: 1, after: 16, x: 0, y: 0, size: 0, harm: 3, base: 0, growth: 0, push: (0, -256)),
  surf(before: 8, on: 24, after: 17, x: 22, y: 2, size: 42, harm: 10, base: 1450, growth: 25, push: (170, -190)),
  spout(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  whirlpool(before: 12, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 3, base: 350, growth: 5, push: (60, -249)),
  // Goddess of love, and of war, from the north. The cats are hers.
  shield(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  valkyrie(before: 9, on: 6, after: 16, x: 72, y: 0, size: 34, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  helmet(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  boot(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  goldenSpear(before: 16, on: 7, after: 26, x: 84, y: 0, size: 40, harm: 15, base: 1930, growth: 42, push: (220, -131), normal: true, smash: true),
  aurora(before: 12, on: 8, after: 23, x: 0, y: -74, size: 47, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  ragnarok(before: 12, on: 9, after: 24, x: 0, y: 34, size: 73, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  javelin(before: 12, on: 1, after: 19, x: 0, y: 0, size: 0, harm: 10, base: 1450, growth: 23, push: (222, -128)),
  catCart(before: 11, on: 26, after: 18, x: 36, y: 4, size: 46, harm: 11, base: 1500, growth: 26, push: (180, -181)),
  feathers(before: 5, on: 16, after: 8, x: 0, y: -14, size: 48, harm: 7, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  hearts(before: 10, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 5, base: 700, growth: 11, push: (150, -207)),
  // From an Italian kitchen, and always under pressure.
  handle(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  tamper(before: 8, on: 6, after: 15, x: 64, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  drip(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  filter(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  ristretto(before: 14, on: 7, after: 24, x: 72, y: 0, size: 43, harm: 14, base: 1840, growth: 40, push: (220, -131), normal: true, smash: true),
  geiser(before: 12, on: 8, after: 23, x: 0, y: -74, size: 47, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  spillOver(before: 12, on: 9, after: 24, x: 0, y: 34, size: 71, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  steam(before: 10, on: 28, after: 18, x: 80, y: -10, size: 44, harm: 3, base: 700, growth: 11, push: (226, -118), again: 7),
  saucerRide(before: 8, on: 24, after: 18, x: 22, y: 2, size: 42, harm: 10, base: 1450, growth: 25, push: (185, -177)),
  pressure(before: 5, on: 16, after: 8, x: 0, y: -14, size: 48, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  boil(before: 22, on: 7, after: 26, x: 0, y: -6, size: 92, harm: 14, base: 1750, growth: 34, push: (190, -170), around: true),
  // From Spain, with one idea in its head: straight on.
  snort(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  gore(before: 9, on: 6, after: 16, x: 64, y: 0, size: 37, harm: 10, base: 1610, growth: 25, push: (212, -143), normal: true),
  headUp(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  hind(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 11, base: 1410, growth: 28, push: (100, 235), normal: true),
  lunges(before: 16, on: 7, after: 26, x: 72, y: 0, size: 43, harm: 16, base: 2060, growth: 45, push: (220, -131), normal: true, smash: true),
  moon(before: 13, on: 8, after: 24, x: 0, y: -74, size: 44, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  corrida(before: 12, on: 9, after: 24, x: 0, y: 34, size: 71, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  charge(before: 12, on: 20, after: 22, x: 34, y: 2, size: 48, harm: 12, base: 1550, growth: 28, push: (205, -152)),
  toss(before: 9, on: 12, after: 20, x: 38, y: -6, size: 44, harm: 11, base: 1650, growth: 25, push: (40, -253)),
  ole(before: 5, on: 16, after: 8, x: 0, y: -14, size: 48, harm: 9, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  herd(before: 13, on: 1, after: 21, x: 0, y: 0, size: 0, harm: 8, base: 1250, growth: 19, push: (170, -190)),
  // A custard tart from Lisbon: small, sweet and far too hot inside.
  flake(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 870, growth: 12, push: (226, -118), normal: true),
  spoonful(before: 8, on: 6, after: 15, x: 64, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  bite(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  drop(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  caramel(before: 14, on: 7, after: 24, x: 72, y: 0, size: 45, harm: 14, base: 1840, growth: 40, push: (220, -131), normal: true, smash: true),
  ovenHot(before: 12, on: 8, after: 23, x: 0, y: -74, size: 46, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  crumbs(before: 12, on: 9, after: 24, x: 0, y: 34, size: 71, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  cinnamon(before: 9, on: 1, after: 15, x: 0, y: 0, size: 0, harm: 4, base: 600, growth: 8, push: (200, -160)),
  crumbRoll(before: 7, on: 24, after: 16, x: 18, y: 0, size: 38, harm: 9, base: 1430, growth: 24, push: (190, -170)),
  updraft(before: 5, on: 16, after: 8, x: 0, y: -14, size: 40, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  tram(before: 14, on: 1, after: 22, x: 0, y: 0, size: 0, harm: 12, base: 1600, growth: 26, push: (200, -160)),

  // From a lake in Scotland. Everybody has seen it, nobody has a sharp picture.
  nip(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  longNeck(before: 8, on: 6, after: 15, x: 73, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  lookOut(before: 7, on: 7, after: 13, x: 4, y: -68, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  flipper(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1380, growth: 27, push: (100, 235), normal: true),
  bigBite(before: 15, on: 7, after: 25, x: 80, y: 0, size: 43, harm: 15, base: 1930, growth: 42, push: (220, -131), normal: true, smash: true),
  periscope(before: 12, on: 8, after: 23, x: 0, y: -80, size: 47, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  splashAll(before: 12, on: 9, after: 24, x: 0, y: 34, size: 75, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  bagpipes(before: 10, on: 1, after: 17, x: 0, y: 0, size: 0, harm: 8, base: 1250, growth: 20, push: (222, -128)),
  humps(before: 9, on: 26, after: 18, x: 26, y: 6, size: 44, harm: 11, base: 1480, growth: 26, push: (170, -190)),
  spray(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  lochDive(before: 26, on: 8, after: 18, x: 0, y: -10, size: 54, harm: 12, base: 1600, growth: 29, push: (40, -253), around: true),
  // From Greece. Don't look at her. You did, didn't you?
  hiss(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  venom(before: 8, on: 6, after: 15, x: 68, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  bun(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  sandal(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  fangs(before: 14, on: 7, after: 24, x: 72, y: 0, size: 45, harm: 14, base: 1840, growth: 40, push: (220, -131), normal: true, smash: true),
  tiara(before: 12, on: 8, after: 23, x: 0, y: -74, size: 47, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  coils(before: 12, on: 9, after: 24, x: 0, y: 34, size: 74, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  gaze(before: 15, on: 1, after: 20, x: 0, y: 0, size: 0, harm: 2, base: 0, growth: 0, push: (0, 0)),
  slither(before: 8, on: 24, after: 17, x: 22, y: 8, size: 42, harm: 10, base: 1450, growth: 25, push: (180, -181)),
  snakeLift(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  snakes(before: 11, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 9, base: 1350, growth: 21, push: (30, -254)),
  // The hut of a witch, on the legs of a hen. It goes where it wants to.
  door(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  henClaw(before: 8, on: 6, after: 15, x: 64, y: 0, size: 37, harm: 9, base: 1560, growth: 24, push: (212, -143), normal: true),
  chimneyTop(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  perch(before: 8, on: 7, after: 16, x: 8, y: 50, size: 41, harm: 11, base: 1410, growth: 28, push: (100, 235), normal: true),
  bigKick(before: 15, on: 7, after: 25, x: 77, y: 0, size: 43, harm: 15, base: 2020, growth: 44, push: (220, -131), normal: true, smash: true),
  roof(before: 12, on: 8, after: 23, x: 0, y: -74, size: 47, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  scratch(before: 12, on: 9, after: 24, x: 0, y: 34, size: 73, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  potion(before: 11, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 9, base: 1300, growth: 21, push: (150, -207)),
  henRun(before: 9, on: 24, after: 18, x: 28, y: 14, size: 42, harm: 11, base: 1500, growth: 26, push: (195, -165)),
  mortar(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  pestle(before: 12, on: 1, after: 20, x: 0, y: 0, size: 0, harm: 14, base: 1700, growth: 30, push: (170, -190)),
  // From Japan: seven times down, eight times up.
  nudgeOff(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  roundUp(before: 8, on: 6, after: 15, x: 64, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  brow(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  sitDown(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1380, growth: 27, push: (100, 235), normal: true),
  fullTilt(before: 14, on: 7, after: 24, x: 72, y: 0, size: 46, harm: 15, base: 1930, growth: 42, push: (220, -131), normal: true, smash: true),
  goal(before: 12, on: 8, after: 23, x: 0, y: -74, size: 44, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  spinTop(before: 12, on: 9, after: 24, x: 0, y: 34, size: 73, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  otoshi(before: 10, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 6, base: 1000, growth: 14, push: (222, -128)),
  tumble(before: 8, on: 26, after: 18, x: 18, y: 0, size: 42, harm: 11, base: 1480, growth: 26, push: (190, -170)),
  stack(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 9, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  tilt(before: 8, on: 24, after: 22, x: 0, y: -4, size: 58, harm: 3, base: 750, growth: 12, push: (170, -190), around: true, again: 10),
  // From Mexico, full of sweets, and it knows what they want from it.
  muzzle(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  hoofs(before: 8, on: 6, after: 15, x: 64, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  ears(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  buck(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  bigBuck(before: 14, on: 7, after: 24, x: 72, y: 0, size: 45, harm: 15, base: 1930, growth: 42, push: (220, -131), normal: true, smash: true),
  party(before: 12, on: 8, after: 23, x: 0, y: -74, size: 46, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  confetti(before: 12, on: 9, after: 24, x: 0, y: 34, size: 73, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  candy(before: 9, on: 1, after: 16, x: 0, y: 0, size: 0, harm: 5, base: 900, growth: 13, push: (170, -190)),
  swingBy(before: 9, on: 22, after: 17, x: 26, y: 0, size: 44, harm: 10, base: 1450, growth: 25, push: (160, -200)),
  swingUp(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  fiesta(before: 13, on: 1, after: 20, x: 0, y: 0, size: 0, harm: 5, base: 850, growth: 12, push: (120, -226)),
  // From Québec: chips, gravy, and cheese that squeaks.
  fries(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  picker(before: 8, on: 6, after: 15, x: 68, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  steamUp(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  box(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1380, growth: 27, push: (100, 235), normal: true),
  slapShot(before: 15, on: 7, after: 25, x: 80, y: 0, size: 43, harm: 15, base: 1990, growth: 43, push: (220, -131), normal: true, smash: true),
  hotTop(before: 12, on: 8, after: 23, x: 0, y: -74, size: 46, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  allIn(before: 12, on: 9, after: 24, x: 0, y: 34, size: 73, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  gravy(before: 10, on: 1, after: 17, x: 0, y: 0, size: 0, harm: 8, base: 1200, growth: 19, push: (150, -207)),
  toboggan(before: 9, on: 28, after: 18, x: 28, y: 8, size: 44, harm: 11, base: 1480, growth: 26, push: (175, -187)),
  sirup(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  snowball(before: 13, on: 1, after: 20, x: 0, y: 0, size: 0, harm: 9, base: 1350, growth: 23, push: (180, -181)),

  // From New Zealand. It can't fly, and doesn't want to talk about it.
  billPoke(before: 4, on: 5, after: 9, x: 53, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  jandal(before: 8, on: 6, after: 15, x: 68, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  topKnot(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  scratchAbout(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1380, growth: 27, push: (100, 235), normal: true),
  gumboot(before: 15, on: 7, after: 25, x: 75, y: 0, size: 43, harm: 15, base: 1930, growth: 42, push: (220, -131), normal: true, smash: true),
  lineout(before: 12, on: 8, after: 23, x: 0, y: -74, size: 46, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  scrum(before: 12, on: 9, after: 24, x: 0, y: 34, size: 74, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  dropGoal(before: 10, on: 1, after: 17, x: 0, y: 0, size: 0, harm: 8, base: 1250, growth: 20, push: (190, -170)),
  tackle(before: 8, on: 20, after: 18, x: 28, y: 6, size: 42, harm: 11, base: 1500, growth: 26, push: (195, -165)),
  bungee(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 9, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  egg(before: 11, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 14, base: 1650, growth: 29, push: (150, -207)),

  // The lion of the Chinese new year. There are two in it, and they get along.
  maneShake(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  pawStomp(before: 8, on: 6, after: 15, x: 68, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  earFlap(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  bow(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1380, growth: 27, push: (100, 235), normal: true),
  gulp(before: 14, on: 7, after: 24, x: 72, y: 0, size: 47, harm: 15, base: 1930, growth: 42, push: (220, -131), normal: true, smash: true),
  headToss(before: 12, on: 8, after: 23, x: 0, y: -74, size: 47, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  drumRoll(before: 12, on: 9, after: 24, x: 0, y: 34, size: 73, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  crackers(before: 10, on: 1, after: 17, x: 0, y: 0, size: 0, harm: 5, base: 900, growth: 13, push: (120, -226)),
  prance(before: 8, on: 24, after: 18, x: 24, y: -6, size: 42, harm: 11, base: 1450, growth: 25, push: (170, -190)),
  poles(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 9, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  hindHalf(before: 12, on: 1, after: 20, x: 0, y: 0, size: 0, harm: 11, base: 1450, growth: 24, push: (170, -190)),
  // A goblin from Korea. Likes games, buckwheat and other people's things.
  clubPoke(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  clubSwing(before: 8, on: 6, after: 15, x: 71, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  hornUp(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  clubLow(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  goldRush(before: 14, on: 7, after: 24, x: 81, y: 0, size: 43, harm: 15, base: 1930, growth: 42, push: (220, -131), normal: true, smash: true),
  clubUp(before: 12, on: 8, after: 23, x: 0, y: -74, size: 46, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  earthClub(before: 12, on: 9, after: 24, x: 0, y: 34, size: 73, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  wisp(before: 11, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 8, base: 1200, growth: 19, push: (150, -207)),
  ssireum(before: 9, on: 20, after: 20, x: 28, y: 6, size: 42, harm: 12, base: 1550, growth: 27, push: (110, -231)),
  oldBroom(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  hatTrick(before: 62, on: 8, after: 16, x: 0, y: -6, size: 58, harm: 12, base: 1650, growth: 30, push: (60, -249), around: true),
  // An Indian tiger who has seen every match since 1983.
  pawJab(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  batSwing(before: 8, on: 6, after: 15, x: 72, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  batUp(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  batLow(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  slog(before: 14, on: 7, after: 24, x: 81, y: 0, size: 43, harm: 15, base: 1990, growth: 43, push: (220, -131), normal: true, smash: true),
  skyer(before: 12, on: 8, after: 23, x: 0, y: -74, size: 46, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  tailWhip(before: 12, on: 9, after: 24, x: 0, y: 34, size: 74, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  sixer(before: 12, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 8, base: 1250, growth: 19, push: (200, -160)),
  pounce(before: 9, on: 20, after: 18, x: 26, y: 0, size: 42, harm: 11, base: 1500, growth: 26, push: (180, -181)),
  tigerLeap(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 9, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  coverDrive(before: 4, on: 26, after: 18, x: 30, y: -6, size: 46, harm: 10, base: 1500, growth: 25, push: (205, -154)),
  // From Bangkok. Knows a short cut, and a cousin with a tailor's shop.
  bumperTap(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  doorSwing(before: 8, on: 6, after: 15, x: 64, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  roofBump(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  wheelSpin(before: 8, on: 7, after: 16, x: 8, y: 48, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  ramIt(before: 14, on: 7, after: 24, x: 72, y: 0, size: 46, harm: 15, base: 1930, growth: 42, push: (220, -131), normal: true, smash: true),
  antenna(before: 12, on: 8, after: 23, x: 0, y: -74, size: 44, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  handbrake(before: 12, on: 9, after: 24, x: 0, y: 34, size: 74, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  honk(before: 9, on: 1, after: 17, x: 0, y: 0, size: 0, harm: 7, base: 1300, growth: 16, push: (215, -140)),
  fullThrottle(before: 8, on: 24, after: 20, x: 30, y: 6, size: 44, harm: 12, base: 1550, growth: 27, push: (190, -170)),
  ramp(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 9, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  exhaust(before: 9, on: 1, after: 16, x: 0, y: 0, size: 0, harm: 4, base: 500, growth: 8, push: (90, -240)),
  // Soup from Vietnam, on the fire since last night.
  stickPoke(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  stickPinch(before: 8, on: 6, after: 15, x: 70, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  beanSprout(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  lime(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  starAnise(before: 14, on: 7, after: 24, x: 78, y: 0, size: 43, harm: 15, base: 1930, growth: 42, push: (220, -131), normal: true, smash: true),
  noodleUp(before: 12, on: 8, after: 23, x: 0, y: -74, size: 47, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  splashOut(before: 12, on: 9, after: 24, x: 0, y: 34, size: 75, harm: 11, base: 1580, growth: 33, push: (215, -138), normal: true, smash: true, around: true),
  noodle(before: 11, on: 8, after: 20, x: 126, y: -6, size: 44, harm: 8, base: 2250, growth: 4, push: (-236, -98)),
  bowlSlide(before: 9, on: 24, after: 18, x: 24, y: 8, size: 42, harm: 11, base: 1480, growth: 26, push: (180, -181)),
  steamLift(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 8, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  broth(before: 12, on: 1, after: 20, x: 0, y: 0, size: 0, harm: 11, base: 1500, growth: 25, push: (150, -207)),
  // The king of fruits, from Malaysia. Not allowed on the underground.
  prickle(before: 4, on: 5, after: 9, x: 48, y: -2, size: 31, harm: 4, base: 920, growth: 13, push: (226, -118), normal: true),
  spinyArm(before: 8, on: 6, after: 15, x: 64, y: 0, size: 37, harm: 9, base: 1490, growth: 23, push: (212, -143), normal: true),
  crownPoke(before: 7, on: 7, after: 13, x: 4, y: -58, size: 40, harm: 8, base: 1490, growth: 20, push: (30, -254), normal: true),
  stemKick(before: 8, on: 7, after: 16, x: 8, y: 44, size: 41, harm: 10, base: 1310, growth: 26, push: (100, 235), normal: true),
  husk(before: 14, on: 7, after: 24, x: 72, y: 0, size: 46, harm: 15, base: 1930, growth: 42, push: (220, -131), normal: true, smash: true),
  spikeUp(before: 12, on: 8, after: 23, x: 0, y: -74, size: 46, harm: 13, base: 1780, growth: 38, push: (18, -255), normal: true, smash: true),
  thump(before: 12, on: 9, after: 24, x: 0, y: 34, size: 75, harm: 12, base: 1660, growth: 35, push: (215, -138), normal: true, smash: true, around: true),
  thorn(before: 11, on: 1, after: 19, x: 0, y: 0, size: 0, harm: 7, base: 1150, growth: 17, push: (190, -170)),
  spikeRoll(before: 9, on: 26, after: 18, x: 16, y: 0, size: 42, harm: 12, base: 1500, growth: 27, push: (180, -181)),
  popOpen(before: 5, on: 16, after: 8, x: 0, y: -14, size: 46, harm: 9, base: 1480, growth: 19, push: (70, -246), lifts: true, around: true),
  fumes(before: 9, on: 28, after: 16, x: 0, y: -4, size: 88, harm: 3, base: 600, growth: 10, push: (170, -190), around: true, again: 12),

  // What is called with special and down, and does the rest by itself: balls
  // that bounce,
  volley(before: 9, on: 1, after: 16, x: 0, y: 0, size: 0, harm: 6, base: 1000, growth: 15, push: (180, -181)),
  // a star out of the sky,
  starfall(before: 9, on: 24, after: 16, x: 0, y: 0, size: 0, harm: 13, base: 1650, growth: 29, push: (170, -190)),
  // somebody from the pouch,
  joey(before: 10, on: 1, after: 16, x: 0, y: 0, size: 0, harm: 8, base: 1200, growth: 19, push: (150, -207)),
  // a whole wheel of cheese,
  roller(before: 14, on: 1, after: 20, x: 0, y: 0, size: 0, harm: 11, base: 1450, growth: 25, push: (170, -190)),
  // a tower out of the ground,
  tower(before: 11, on: 8, after: 18, x: 0, y: 0, size: 0, harm: 12, base: 1600, growth: 28, push: (70, -246)),
  // a cloud that it rains wine from,
  cloud(before: 12, on: 1, after: 18, x: 0, y: 0, size: 0, harm: 3, base: 350, growth: 3, push: (120, -226)),
  // a friend from another garden,
  gnome(before: 10, on: 1, after: 16, x: 0, y: 0, size: 0, harm: 15, base: 1700, growth: 30, push: (170, -190)),
  // and the family, on its way to Africa.
  flock(before: 14, on: 1, after: 20, x: 0, y: 0, size: 0, harm: 8, base: 1250, growth: 19, push: (190, -170)),

  // What falls out when somebody hits it, as they all want to.
  sweets(before: 0, on: 0, after: 0, x: 0, y: 0, size: 0, harm: 4, base: 700, growth: 9, push: (120, -226)),
  // What a pot under pressure loses.
  potLid(before: 0, on: 0, after: 0, x: 0, y: 0, size: 0, harm: 9, base: 1350, growth: 22, push: (120, -226)),

  // What is in the egg, if nobody breaks it before.
  chick(before: 0, on: 0, after: 0, x: 0, y: 0, size: 0, harm: 8, base: 1250, growth: 19, push: (150, -207)),

  // What the crackers do on the ground.
  crackle(before: 0, on: 0, after: 0, x: 0, y: 0, size: 0, harm: 3, base: 600, growth: 9, push: (60, -249)),

  // What is left behind: the ground shakes, burns, is full of pieces or sticks.
  wave(before: 0, on: 0, after: 0, x: 0, y: 0, size: 0, harm: 7, base: 1150, growth: 15, push: (90, -240)),
  embers(before: 0, on: 0, after: 0, x: 0, y: 0, size: 0, harm: 3, base: 500, growth: 7, push: (90, -240)),
  bits(before: 0, on: 0, after: 0, x: 0, y: 0, size: 0, harm: 5, base: 800, growth: 11, push: (110, -231)),
  goo(before: 0, on: 0, after: 0, x: 0, y: 0, size: 0, harm: 0, base: 0, growth: 0, push: (0, 0));

  const Attack(
      {required this.before,
      required this.on,
      required this.after,
      required this.x,
      required this.y,
      required this.size,
      required this.harm,
      required this.base,
      required this.growth,
      required this.push,
      this.around = false,
      this.normal = false,
      this.smash = false,
      this.lifts = false,
      this.again = 0});

  /// Frames until it can hit, while it can, and until something else can be
  /// done.
  final int before, on, after;
  final int x, y, size, harm, base, growth;
  final (int, int) push;
  final bool around;

  /// With an arm, with a flick, and one of the ways back.
  final bool normal, smash, lifts;

  /// After how many frames it can hit the same one once more, or 0.
  final int again;
  int get frames => before + on + after;

  /// Carries who does it forward, at this speed.
  int get rush => switch (this) { dash => 3000, flurry => 1300, thrust => 4600, ram => 2500, glide => 2300, dropKick => 3900, cling => 2500, slide => 2900, bulldoze => 2700, stagger => 3000, wheelie || roll => 3000, barrow => 2800, swoop => 3700, rage => 2600, foamSlide => 2900, clogDance => 2200, ride => 3300, tubRide => 2600, steamRoll => 2700, surf => 3100, catCart => 2900, saucerRide => 3000, charge => 3900, toss => 2600, crumbRoll => 3200, humps => 2700, slither => 3000, henRun => 3100, tumble => 2900, swingBy => 3300, toboggan => 3000, tackle => 3700, prance => 3000, ssireum => 3100, pounce => 3900, fullThrottle => 4100, bowlSlide => 2900, spikeRoll => 2800, fleche => 4400, _ => 0 };

  /// Goes on until it lands.
  bool get falls => this == slam || this == drill || this == comet || this == dropBear || this == crash;

  /// Thrown, it comes back to who threw it.
  bool get returns => this == hoop || this == boomerang;

  /// Thrown in a bow, until it hits the ground.
  bool get arcs => this == axe || this == flask || this == croissant || this == splash || this == bundle || this == clog || this == peas || this == potion || this == gravy || this == crackers;

  /// With what is in the glass: it goes to the head.
  bool get wets => this == splash || this == spill || this == cloud || this == hearts || this == potion;

  /// Falls down and stays where it lands.
  bool get lies => this == cube || this == gnome || this == bits || this == egg;
}

/// Something to stand on. The big one can't be jumped through.
typedef Ledge = ({int left, int right, int y, bool solid});

/// What one plays: against others, or alone for the best result.
enum Contest {
  fight,

  /// Hurt a sandbag for ten seconds, then send it as far as possible.
  longShot,

  /// Break ten targets, quickly.
  targets,

  /// They keep coming, and one has a single life.
  horde;

  /// Whether a result of [a] is better than [b].
  bool better(int a, int b) => this == targets ? a < b : a > b;
}

class Body {
  Body(this.fighter, this.x, this.y, this.facing, {this.bag = false});
  Body._of(Body o)
      : fighter = o.fighter, x = o.x, y = o.y, facing = o.facing, vx = o.vx, vy = o.vy, harm = o.harm, lives = o.lives, jumps = o.jumps,
        ground = o.ground, attack = o.attack, frame = o.frame, struck = o.struck, stun = o.stun, hold = o.hold, safe = o.safe, away = o.away,
        risen = o.risen, flung = o.flung, bag = o.bag, before = o.before, by = o.by, drop = o.drop, load = o.load, hang = o.hang, slips = o.slips, clung = o.clung, flick = o.flick, rushed = o.rushed, stinks = o.stinks, tipsy = o.tipsy, tied = o.tied,
        guard = o.guard, raised = o.raised, shield = o.shield, roll = o.roll, rolls = o.rolls, dodged = o.dodged, dizzy = o.dizzy, grips = o.grips, grip = o.grip;

  final Fighter fighter;

  /// A sandbag: it can't do anything, and rolls far.
  final bool bag;

  /// In 1/256 steps, down is more.
  int x, y, facing;
  int vx = 0, vy = 0;

  /// The more, the further one flies.
  int harm = 0, lives = Brawl.livesAtStart;
  late int jumps = fighter.jumps;
  bool ground = false;
  Attack? attack;

  /// Of the attack.
  int frame = 0;

  /// Bits of those that this attack has hit already.
  int struck = 0;

  /// Frames: can't do anything, stands still from a hit, can't be hurt, is not
  /// back yet, falls through what it stands on.
  int stun = 0, hold = 0, safe = 0, away = 0, drop = 0;
  bool risen = false;

  /// Went to a side in the air already.
  bool rushed = false;

  /// Frames in which a hit still belongs to the flick of the stick.
  int flick = 0;

  /// How long the button was held, up to [Brawl.loaded].
  int load = 0;

  /// Frames that it can still hang from the edge, and until it can again.
  int hang = 0, slips = 0;

  /// Since it stood somewhere: only the first time nobody can hurt it there.
  bool clung = false;

  /// Still getting stronger.
  bool get loads => _loadable && frame == Brawl.holdAt && load > 0;
  bool get _loadable => attack != null && (attack == fighter.special || attack!.smash);

  /// By a hit, and nothing done against it yet.
  bool flung = false;

  /// What was pressed the frame before.
  int before = 0;

  /// Frames that the cheese still sticks to it: it can hardly run for disgust.
  int stinks = 0;

  /// Frames that it mixes up left and right.
  int tipsy = 0;

  /// Tied up, while there are more than [Brawl.loose] left. After that nobody
  /// can do it again for a while.
  int tied = 0;
  bool get bound => tied > Brawl.loose;

  /// In its bubble, and how much of that is left, up to [Brawl.bubble].
  bool guard = false;
  int shield = Brawl.bubble;

  /// For how many frames it is up. Nobody is told what the first few are worth.
  int raised = 0;

  /// Frames of getting out of the way, to which side if any or 2 in the air,
  /// and whether it did that up there already.
  int roll = 0, rolls = 0;
  bool dodged = false;

  /// Frames, since its bubble burst.
  int dizzy = 0;

  /// Whom it has got hold of, or -1, and for how many frames yet.
  int grips = -1, grip = 0;

  /// Who hit last.
  int by = -1;

  bool get gone => lives <= 0;
  bool get here => !gone && away == 0;
  bool get hits => attack != null && frame >= attack!.before && frame < attack!.before + attack!.on;

  /// Flat on the ground: hits go over it.
  bool get flat => (attack == Attack.puddle || attack == Attack.burrow || attack == Attack.lochDive || attack == Attack.hatTrick) && frame > 4 && frame < attack!.before;
}

class Shot {
  Shot(this.by, this.what, this.x, this.y, this.vx, this.left, {this.vy = 0, this.struck = 0, this.load = 0});
  int by;
  final Attack what;
  int x, y, vx, vy, left;

  /// As the one of who shot it.
  final int load;
  int get size => switch (what) { Attack.hoop || Attack.boomerang || Attack.axe => 24, Attack.note => 28, Attack.stink => 32, Attack.flask => 17, Attack.croissant || Attack.splash || Attack.cube => 18, Attack.bundle => 20, Attack.salt => 10, Attack.shards => 13, Attack.volley || Attack.bits => 12, Attack.wave => 26, Attack.starfall => 34, Attack.joey => 17, Attack.roller => 34, Attack.gnome => 18, Attack.flock || Attack.embers => 20, Attack.goo => 34, Attack.keg => 24, Attack.clog => 18, Attack.flood => 34, Attack.bell => 30, Attack.flowers => 22, Attack.soap => 13, Attack.duck => 40, Attack.peas => 11, Attack.floater => 30, Attack.bubble => 26, Attack.whirlpool => 34, Attack.javelin => 16, Attack.hearts => 15, Attack.potLid => 20, Attack.herd => 20, Attack.cinnamon => 30, Attack.tram => 46, Attack.bagpipes => 30, Attack.gaze => 18, Attack.snakes => 22, Attack.potion => 17, Attack.pestle => 34, Attack.otoshi => 15, Attack.candy || Attack.fiesta || Attack.sweets => 12, Attack.gravy => 18, Attack.dropGoal => 16, Attack.egg => 26, Attack.chick => 14, Attack.crackers => 15, Attack.crackle => 26, Attack.hindHalf => 24, Attack.wisp => 16, Attack.sixer => 13, Attack.honk => 32, Attack.exhaust => 34, Attack.broth => 30, Attack.thorn => 13, Attack.snowball => 14 + (150 - left) ~/ 6, _ => 14 } + load ~/ 3;

  /// What comes back hits everybody on its way once each way. Sound and smell
  /// only go through them. Bits of those it has hit.
  bool get through => what.returns || const {Attack.note, Attack.stink, Attack.wave, Attack.roller, Attack.tower, Attack.cloud, Attack.embers, Attack.flood, Attack.bell, Attack.floater, Attack.whirlpool, Attack.javelin, Attack.cinnamon, Attack.tram, Attack.bagpipes, Attack.snowball, Attack.crackle, Attack.honk, Attack.exhaust, Attack.broth}.contains(what);
  int struck;
}

/// Where a fight is. All have the same big one in the middle, or the way back
/// would be another one everywhere.
enum Place {
  meadow('The meadow'),
  outback('The outback'),
  roofs('The roofs of Paris');

  const Place(this._title);
  final String _title;
  String get title => tr(_title);
}

/// A fight for up to eight.
class Brawl implements Fast {
  Brawl(List<Fighter> fighters, {required int seed, this.place = Place.meadow})
      : contest = Contest.fight,
        _dice = Dice(seed),
        bodies = [
          for (final (i, f) in fighters.indexed)
            Body(f, _startOf(i, fighters.length), -f.foot * one, _startOf(i, fighters.length) <= 0 ? 1 : -1)..ground = true,
        ];
  Brawl._(this.contest, this.place, this.bodies, this.shots, this.time, this._dice);

  /// Alone, or against the many of the horde.
  Brawl.alone(this.contest, Fighter me, {required int seed})
      : place = Place.meadow,
        _dice = Dice(seed),
        bodies = [
          Body(me, contest == Contest.longShot ? -120 * one : 0, -me.foot * one, 1)..ground = true,
          if (contest == Contest.longShot) Body(Fighter.brick, 0, -Fighter.brick.foot * one, -1, bag: true)..ground = true,
        ] {
    if (contest == Contest.targets) targets = [..._targets];
    if (contest == Contest.horde) {
      bodies.first.lives = 1;
      _more();
    }
  }

  /// In steps, for the long shot.
  static const metre = 12;

  /// Frames for a special to get as strong as it can, and where it waits.
  static const loaded = 54, holdAt = 3;

  /// Four seconds of holding it, or a few hard hits.
  static const bubble = 240;

  /// For how long somebody can't be tied up again.
  static const loose = 150;
  static const one = 256, perSecond = Fast.perSecond, livesAtStart = 3, most = 8;
  static const _targets = [
    (-285, -215), (285, -215), (0, -380), (0, -560), (-470, -40),
    (640, -120), (-650, -260), (610, 90), (-300, -470), (440, -400),
  ];

  /// How long one can hurt the sandbag, and then has to hit it once more.
  static const beating = 10 * perSecond, last = 6 * perSecond;

  final Contest contest;
  final Place place;
  List<Ledge> get ledges => contest == Contest.longShot
      ? _field
      : switch (place) {
          Place.meadow => _stage,
          Place.outback => _rocks,
          Place.roofs => [..._roofs, (left: balloon.$1 - 75, right: balloon.$1 + 75, y: balloon.$2, solid: false)],
        };

  /// The basket of the one over Paris: to and fro, up and down.
  (int, int) get balloon => (_swing(time, 1500, 230), -330 + _swing(time + 200, 1000, 75));

  /// From -[far] to [far] and back, in [frames].
  static int _swing(int t, int frames, int far) => (t % frames * 2 - frames).abs() * 2 * far ~/ frames - far;

  /// The whirlwind of the outback: where it is now, and to which side it goes.
  /// Null while there is none.
  static const _calm = 11 * perSecond, _blows = 6 * perSecond, devilHigh = 300;
  (int, int)? get devil {
    if (place != Place.outback) return null;
    final t = time % (_calm + _blows) - _calm, way = (time ~/ (_calm + _blows)).isEven ? 1 : -1;
    return t < 0 ? null : (way * (t * 1300 ~/ _blows - 650), way);
  }

  /// Who comes near the cheese smells of it, for a while.
  static const smelly = 3 * perSecond, _smells = 95;
  void _smell() {
    for (final b in bodies) {
      if (b.stinks > 0) b.stinks--;
    }
    for (final (i, c) in bodies.indexed) {
      if (!c.here || c.fighter != Fighter.gruyere) continue;
      for (final (j, o) in bodies.indexed) {
        if (i == j || !o.here || o.bag || o.fighter == Fighter.gruyere || _friends(i, j) || !_touch(c.x, c.y, _smells, o)) continue;
        o.stinks = max(o.stinks, perSecond);
      }
    }
  }

  void _blow() {
    final d = devil;
    if (d == null) return;
    for (final b in bodies) {
      if (!b.here || b.hang > 0 || (b.x ~/ one - d.$1).abs() > 48 || b.y < -devilHigh * one || b.y > 0 || b.vy < -3400) continue;
      // Up it goes, and round. Nobody gets hurt.
      b
        ..vy = -3400
        ..vx = d.$2 * max(500, b.vx * d.$2)
        ..ground = false;
    }
  }

  /// Who stands in the basket goes along.
  void _carry() {
    if (place != Place.roofs) return;
    final (x, y) = balloon;
    time--;
    final (wasX, wasY) = balloon;
    time++;
    for (final b in bodies) {
      if (!b.here || !b.ground || b.y + b.fighter.foot * one != wasY * one || (b.x - wasX * one).abs() > 75 * one) continue;
      b
        ..x += (x - wasX) * one
        ..y += (y - wasY) * one;
    }
  }

  /// Long enough for the longest shot.
  static const _field = <Ledge>[(left: -90000, right: 90000, y: 0, solid: true)];
  static const _stage = <Ledge>[
    (left: -520, right: 520, y: 0, solid: true),
    (left: -400, right: -170, y: -165, solid: false),
    (left: 170, right: 400, y: -165, solid: false),
    (left: -120, right: 120, y: -320, solid: false),
  ];

  static const _rocks = <Ledge>[
    (left: -520, right: 520, y: 0, solid: true),
    (left: -190, right: 190, y: -170, solid: false),
    (left: -470, right: -300, y: -310, solid: false),
    (left: 300, right: 470, y: -310, solid: false),
  ];
  static const _roofs = <Ledge>[
    (left: -520, right: 520, y: 0, solid: true),
    (left: -450, right: -270, y: -150, solid: false),
    (left: 270, right: 450, y: -150, solid: false),
  ];

  /// Beyond it one is out.
  static const wide = 960, high = -820, deep = 520;

  static int _startOf(int seat, int all) => all == 1 ? 0 : (-360 + 720 * seat ~/ (all - 1)) * one;

  final List<Body> bodies;
  List<Shot> shots = [];
  int time = 0;
  final Dice _dice;

  /// Those that are still whole.
  List<(int, int)> targets = [];

  /// How many of the horde are out.
  int knocked = 0;

  /// Where the sandbag was when the last hit sent it off.
  int? from;

  /// Steps for the long shot, frames for the targets, how many for the horde.
  int get result => switch (contest) {
        Contest.fight => 0,
        Contest.longShot => from == null ? 0 : (bodies[1].x - from!).abs() ~/ one,
        Contest.targets => time,
        Contest.horde => knocked,
      };

  @override
  final bangs = <Bang>[];

  @override
  Brawl copy() => Brawl._(contest, place, [for (final b in bodies) Body._of(b)], [for (final s in shots) Shot(s.by, s.what, s.x, s.y, s.vx, s.left, vy: s.vy, struck: s.struck, load: s.load)], time, Dice(_dice.state))
    ..targets = [...targets]
    ..knocked = knocked
    ..from = from;

  @override
  int get check {
    var n = time;
    void add(int v) => n = (n * 31 + v) & 0x3fffffff;
    for (final b in bodies) {
      [b.x, b.y, b.vx, b.vy, b.harm, b.lives, b.stun, b.frame, b.load, b.hang, b.flick, b.stinks, b.tipsy, b.tied, b.shield, b.roll, b.dizzy, b.grips].forEach(add);
    }
    for (final s in shots) {
      [s.x, s.y].forEach(add);
    }
    add(_dice.state);
    return n;
  }

  List<int> get standing => [for (final (i, b) in bodies.indexed) if (!b.gone) i];
  @override
  bool get over => switch (contest) {
        Contest.fight => standing.length < (bodies.length == 1 ? 1 : 2),
        Contest.longShot => from == null ? time >= beating + last : bodies[1].hold == 0 && bodies[1].ground && bodies[1].vx.abs() < 40,
        Contest.targets => targets.isEmpty,
        Contest.horde => bodies.first.gone,
      };

  /// Null while it goes on, or when the last ones went at the same time.
  int? get winner => over ? standing.firstOrNull : null;

  @override
  bool away(int seat) => false;

  @override
  void step(List<int> presses) {
    bangs.clear();
    if (over) return;
    time++;
    _carry();
    for (final (i, b) in bodies.indexed) {
      _act(i, b, presses[i]);
    }
    _blow();
    _smell();
    _shoot();
    for (final (i, b) in bodies.indexed) {
      if (b.here && b.hits && b.hold == 0) _strike(i, b);
    }
    shots.addAll(_late);
    _late.clear();
    for (final (i, b) in bodies.indexed) {
      if (contest != Contest.longShot && b.here && (b.x.abs() > wide * one || b.y < high * one && b.flung || b.y > deep * one)) _lose(i, b);
    }
    if (contest == Contest.targets) _break();
    if (contest == Contest.horde) {
      for (var i = 1; i < bodies.length; i++) {
        if (bodies[i].gone) {
          knocked++;
          bodies[i] = _another();
        }
      }
      _more();
    }
  }

  /// The more are out, the more come at the same time.
  void _more() {
    while (bodies.length - 1 < const [0, 3, 8, 15, 25].where((n) => knocked >= n).length) {
      bodies.add(_another());
    }
  }

  Body _another() => Body(Fighter.values[_dice.next(Fighter.values.length)], 0, 0, 1)
    ..lives = 1
    // Tired from the way, so that they fly.
    ..harm = 50
    ..away = 50;

  void _break() {
    bool hit((int, int) t) {
      final (x, y) = (t.$1 * one, t.$2 * one);
      bool near(int ax, int ay, int size) {
        final dx = (x - ax) ~/ one, dy = (y - ay) ~/ one;
        return dx * dx + dy * dy < (size + 26) * (size + 26);
      }

      final b = bodies.first, a = b.attack;
      return b.here && b.hits && a!.size > 0 && near(b.x + b.facing * (a.x + (a.x > 20 ? b.fighter.reach : 0)) * one, b.y + a.y * one, a.size + b.load ~/ 3) || shots.any((s) => near(s.x, s.y, s.size));
    }

    targets.removeWhere((t) {
      if (!hit(t)) return false;
      bangs.add((x: t.$1, y: t.$2, power: 2500, out: false, seat: 2));
      return true;
    });
  }

  void _act(int seat, Body b, int press) {
    if (b.tipsy > 0) {
      b.tipsy--;
      press = press & ~3 | (press & Press.left) << 1 | (press & Press.right) >> 1;
    }
    if (b.bound) press = 0;
    if (b.tied > 0) b.tied--;
    final fresh = press & ~b.before;
    b.before = press;
    b.flick = fresh & 15 != 0 ? 7 : max(0, b.flick - 1);
    if (b.gone) return;
    if (b.away > 0) {
      if (--b.away == 0) {
        b
          ..x = (_dice.next(5) - 2) * 90 * one
          ..y = -480 * one
          ..vx = 0
          ..vy = 0
          ..safe = 120;
      }
      return;
    }
    if (b.hold > 0) {
      b.hold--;
      // Not lost: a button pressed now counts afterwards.
      b.before &= ~fresh;
      return;
    }
    if (b.safe > 0) b.safe--;
    if (b.drop > 0) b.drop--;
    if (b.slips > 0) b.slips--;
    if (b.hang > 0) return _hang(b, press, fresh);
    final f = b.fighter, way = (press & Press.right != 0 ? 1 : 0) - (press & Press.left != 0 ? 1 : 0);
    if (b.ground) b.dodged = false;
    if (b.dizzy > 0) b.dizzy--;
    if (!b.guard && b.shield < bubble && time.isEven) b.shield++;
    if (!b.guard) b.raised = 0;
    b.guard = false;
    if (b.stun > 0) {
      b
        ..stun -= 1
        ..roll = 0;
      _letGo(b);
    } else if (!_blocks(seat, b, press, fresh, way)) {
      if (b.attack case final attack?) {
        if (b._loadable && b.frame == holdAt && press & (attack.smash ? Press.hit : Press.special) != 0 && b.load < loaded) {
          b.load++;
        } else {
          b.frame++;
        }
        if (attack.again > 0 && b.hits && (b.frame - attack.before) % attack.again == 0) b.struck = 0;
        if (b.frame >= attack.frames) b.attack = null;
      }
      if (b.attack == null) _choose(b, press, fresh, way);
      if (b.attack == null || !b.ground || const {Attack.spin, Attack.buzz, Attack.blades}.contains(b.attack) || b.flat) _move(b, way, f);
      if (!b.loads) _during(seat, b);
    }
    // Slower by itself: quickly on the ground, hardly in the air.
    if (b.ground && (way == 0 || b.attack != null || b.guard) && (b.attack?.rush ?? 0) == 0 && b.attack != Attack.spin) {
      b.vx = b.vx * (b.bag ? 247 : b.fighter.grip) ~/ 256;
    } else if (b.stun > 0) {
      b.vx = b.vx * 251 ~/ 256;
    }
    // Sent flying all fall alike, or the one that floats would never come down.
    if (!b.ground) b.vy = min(b.vy + (b.stun > 0 ? 190 : f.fall), b.attack != null && b.attack!.falls && b.hits ? 6400 : max(b.vy, press & Press.down != 0 && b.stun == 0 ? 4300 : 3000));
    _fly(b);
    if (press & Press.down == 0) _cling(b);
  }

  /// The bubble, getting out of the way, and holding somebody. Whether it does
  /// one of these, and so nothing else.
  bool _blocks(int seat, Body b, int press, int fresh, int way) {
    if (b.grips >= 0) {
      _hold(seat, b, fresh, way);
      return true;
    }
    if (b.roll > 0) {
      b.roll--;
      if (b.ground && b.rolls == 2) {
        // Down at a slant it slides on, and has its hands free. Who finds that
        // out may keep it.
        b
          ..roll = 0
          ..rolls = 0;
        return false;
      }
      if (b.ground) {
        b.vx = b.rolls * (b.roll > 5 ? 2500 : 500);
        // Not over the edge.
        final foot = b.y + b.fighter.foot * one;
        final on = ledges.where((l) => (l.y * one - foot).abs() < one * 2 && b.x > l.left * one && b.x < l.right * one).firstOrNull;
        if (on != null && ((b.x + b.vx) <= (on.left + 4) * one || (b.x + b.vx) >= (on.right - 4) * one)) b.vx = 0;
      }
      return true;
    }
    if (press & Press.block == 0 || b.attack != null || b.bag) return false;
    if (!b.ground) {
      if (fresh & Press.block == 0 || b.dodged) return false;
      b
        ..dodged = true
        ..roll = 28
        ..rolls = 2
        ..safe = max(b.safe, 20)
        ..flung = false;
      final down = (press & Press.down != 0 ? 1 : 0) - (press & Press.up != 0 ? 1 : 0);
      if (way != 0 || down != 0) {
        b
          ..vx = way * 2900
          ..vy = down * 2600;
      }
      return true;
    }
    if (fresh & Press.jump != 0) return false;
    if (fresh & Press.hit != 0) {
      if (way != 0) b.facing = way;
      _begin(b, Attack.grab);
      return true;
    }
    if (way != 0 && fresh & (Press.left | Press.right | Press.block) != 0 || press & Press.down != 0 && fresh & (Press.down | Press.block) != 0) {
      // To the side, or on the spot. It comes out of it looking back.
      b
        ..roll = way == 0 ? 24 : 26
        ..rolls = way
        ..safe = max(b.safe, 18);
      if (way != 0) b.facing = -way;
      return true;
    }
    b
      ..guard = true
      ..raised += 1;
    _wear(seat, b, 1);
    return true;
  }

  /// The bubble gets smaller, and bursts.
  void _wear(int seat, Body b, int by) {
    b.shield -= by;
    if (b.shield > 0) return;
    b
      ..guard = false
      ..shield = bubble ~/ 2
      ..vy = -2600
      ..ground = false
      ..stun = 130
      ..dizzy = 130;
    bangs.add((x: b.x ~/ one, y: b.y ~/ one, power: 5000, out: false, seat: seat));
  }

  void _letGo(Body b) => b
    ..grips = -1
    ..grip = 0;

  void _hold(int seat, Body b, int fresh, int way) {
    final i = b.grips, o = bodies[i];
    if (!o.here || o.safe > 0) return _letGo(b);
    o
      ..x = b.x + b.facing * (b.fighter.radius + o.fighter.radius) * one
      ..y = b.y + (b.fighter.foot - o.fighter.foot) * one
      ..vx = 0
      ..vy = 0
      ..attack = null
      ..stun = 3;
    if (--b.grip > 0 && fresh & 15 == 0) return;
    _letGo(b);
    if (fresh & 3 != 0) b.facing = way;
    final what = fresh & Press.up != 0 ? Attack.tossUp : fresh & Press.down != 0 ? Attack.tossDown : Attack.tossOut;
    _begin(b, what);
    _hurt(i, o, seat, what, b.facing);
  }

  /// Who falls past the edge gets hold of it.
  void _cling(Body b) {
    final main = ledges.first, side = b.x.sign, r = b.fighter.radius, beyond = b.x.abs() ~/ one - main.right, low = b.y ~/ one - main.y;
    if (b.bag || b.ground || b.stun > 0 || b.slips > 0 || b.vy < 0 || b.attack != null && !b.attack!.lifts || beyond < 0 || beyond > r + 30 || low < -20 || low > 75) return;
    b
      ..x = side * (main.right + r) * one
      ..y = (main.y + 24) * one
      ..vx = 0
      ..vy = 0
      ..facing = -side
      ..attack = null
      ..load = 0
      ..flung = false
      ..jumps = b.fighter.jumps
      ..risen = false
      ..rushed = false
      ..hang = 150
      ..safe = b.clung ? b.safe : max(b.safe, 30)
      ..clung = true;
  }

  void _hang(Body b, int press, int fresh) {
    final in_ = b.facing > 0 ? Press.right : Press.left, main = ledges.first;
    b.hang--;
    if (fresh & (Press.jump | Press.up) != 0) {
      b
        ..hang = 0
        ..slips = 24
        ..jumps -= 1
        ..vy = -b.fighter.jump
        ..vx = b.facing * 500;
    } else if (fresh & (in_ | Press.hit) != 0) {
      // Up onto it, and at once with a hit when that was the button.
      b
        ..hang = 0
        ..slips = 24
        ..x = b.facing * -(main.right - b.fighter.radius) * one
        ..y = (main.y - b.fighter.foot) * one
        ..ground = true;
      if (fresh & Press.hit != 0) _begin(b, b.fighter.side);
    } else if (b.hang == 0 || fresh & (Press.down | (Press.left | Press.right) & ~in_) != 0) {
      b
        ..hang = 0
        ..slips = 30;
    }
  }

  void _choose(Body b, int press, int fresh, int way) {
    if (way != 0) b.facing = way;
    if (fresh & Press.special != 0) {
      if (press & Press.up != 0) {
        if (b.risen) return;
        b.risen = true;
        _begin(b, b.fighter.rise);
      } else {
        final what = press & Press.down != 0 ? b.fighter.below : way != 0 ? b.fighter.aside : b.fighter.special;
        if (what == b.fighter.aside && !b.ground) {
          if (b.rushed) return;
          b.rushed = true;
        }
        // Without its ring there is nothing to throw.
        if (!what.returns || !shots.any((s) => s.what.returns && identical(bodies[s.by], b))) _begin(b, what);
      }
    } else if (fresh & Press.hit != 0) {
      final f = b.fighter, smash = b.ground && b.flick > 0;
      _begin(
        b,
        press & Press.up != 0
            ? (smash ? f.smashUp : f.up)
            : press & Press.down != 0
                ? (smash ? f.smashDown : f.down)
                : way != 0
                    ? (smash ? f.smashSide : f.side)
                    : f.jab,
      );
    } else if (fresh & Press.jump != 0 && b.jumps > 0) {
      b
        ..jumps -= 1
        ..flung = false
        ..vy = b.ground ? -b.fighter.jump : -b.fighter.jump * 230 ~/ 256
        ..ground = false;
    } else if (fresh & Press.down != 0 && b.ground && b.y + b.fighter.foot * one < 0) {
      b
        ..drop = 12
        ..ground = false;
    }
  }

  void _begin(Body b, Attack attack) => b
    ..flung = false
    ..attack = attack
    ..frame = 0
    ..load = 0
    ..struck = 0;

  void _move(Body b, int way, Fighter f) {
    if (way == 0) return;
    // Hard to breathe.
    final most = (b.ground ? f.run : f.air) * (b.stinks > 0 ? 3 : 4) ~/ 4, by = b.ground ? 260 : 110;
    // Who flies faster than they can run isn't held back.
    if (b.vx * way < most) b.vx = way * min(b.vx * way + by, most);
  }

  /// What some attacks do besides hitting.
  void _during(int seat, Body b) {
    final first = b.attack != null && b.frame == b.attack!.before;
    switch (b.attack) {
      case Attack.rise when first:
        b
          ..vy = -5600
          ..vx = b.facing * 700
          ..ground = false;
      case Attack.rocket when first:
        b
          ..vy = -6900
          ..vx = b.facing * 250
          ..ground = false;
      case Attack.heave when first:
        b
          ..vy = -5300
          ..vx = b.facing * 500
          ..ground = false;
      case Attack.vault when first:
        b
          ..vy = -5000
          ..vx = b.facing * 1900
          ..ground = false;
      case Attack.pogo when first:
        b
          ..vy = -6900
          ..vx = b.facing * 600
          ..ground = false;
      case Attack.climb when first:
        b
          ..vy = -6300
          ..vx = b.facing * 450
          ..ground = false;
      case Attack.leaven when first:
        b
          ..vy = -5900
          ..vx = b.facing * 1100
          ..ground = false;
      case Attack.nap when b.hits:
        // Sleep is the best medicine.
        if (b.ground && b.frame % 5 == 0) b.harm = max(0, b.harm - 1);
      case Attack.soar when first:
        b
          ..vy = -4200
          ..vx = b.facing * 1500
          ..ground = false;
      case Attack.copter || Attack.sails when b.hits:
        // These two can be steered all the way.
        b
          ..vy = -2500
          ..ground = false;
      case Attack.balloon || Attack.souffle when b.hits:
        b
          ..vy = b.attack == Attack.souffle ? -2250 : -1750
          ..ground = false;
      case Attack.portal when first:
        bangs.add((x: b.x ~/ one, y: b.y ~/ one, power: 1500, out: false, seat: seat));
        final up = b.before & Press.up != 0, to = b.before & (Press.left | Press.right) != 0;
        // To where the stick shows, but not into the ground.
        b
          ..y -= (up || !to ? (to ? 200 : 270) : 0) * one
          ..x += to ? b.facing * 190 * one : 0
          ..vy = -900
          ..vx = 0
          ..ground = false;
      case final a? when a.rush > 0 && b.hits:
        // Some leave a trail: fire, or melted cheese.
        if (b.ground && b.frame % 8 == 0) {
          final foot = b.y + b.fighter.foot * one;
          if (a == Attack.rage) _burn(seat, b.x, foot);
          if (a == Attack.slide || a == Attack.foamSlide) _put(Shot(seat, Attack.goo, b.x, foot, 0, 3 * perSecond), 4);
        }
        b
          ..vx = b.facing * (a.rush + b.load * 24)
          ..vy = min(b.vy, 0);
      case Attack.dropBear when b.frame < Attack.dropBear.before:
        // Up into the tree first.
        b
          ..vx = b.vx ~/ 2
          ..vy = b.y < -520 * one ? -600 : -4000
          ..ground = false;
      case Attack.slam || Attack.drill || Attack.crash when b.frame < b.attack!.before:
        b
          ..vx = b.attack == Attack.slam ? 0 : b.vx ~/ 2
          ..vy = b.ground ? -2600 : -900
          ..ground = false;
      case Attack.comet when b.frame < Attack.comet.before:
        b
          ..vx = 0
          ..vy = b.ground ? -3600 : -1000
          ..ground = false;
      case Attack.comet when first:
        b
          ..vx = b.facing * 3000
          ..vy = 4300;
      case Attack.slam || Attack.drill || Attack.dropBear || Attack.crash when first:
        b.vy = b.attack == Attack.drill ? 5600 : 6400;
      case Attack.slam || Attack.drill || Attack.comet || Attack.dropBear || Attack.crash when b.hits && b.ground:
        // It lands: that is the end of it, nearly.
        if (b.frame == b.attack!.before + b.attack!.on - 1) return;
        b.frame = b.attack!.before + b.attack!.on - 1;
        final floor = b.y + b.fighter.foot * one;
        if (b.attack == Attack.slam) {
          for (final way in const [-1, 1]) {
            shots.add(Shot(seat, Attack.wave, b.x + way * 40 * one, floor, way * 2300, 30));
          }
        } else if (b.attack == Attack.crash) {
          for (final x in const [-62, 0, 62]) {
            _burn(seat, b.x + x * one, floor);
          }
        }
      case Attack.flame when b.frame == Attack.flame.before + Attack.flame.on - 1:
        if (_floor(b.x + b.facing * 100 * one, b.y) case final floor?) _burn(seat, b.x + b.facing * 100 * one, floor);
      case Attack.volley when first:
        for (final (vx, vy) in const [(1500, -1500), (2300, -900), (3000, -2100)]) {
          _put(Shot(seat, Attack.volley, b.x + b.facing * 34 * one, b.y - 8 * one, b.facing * vx, 95, vy: vy), 6);
        }
      case Attack.starfall when first:
        _put(Shot(seat, Attack.starfall, b.x, high * one, 0, 60, vy: 9000), 1);
      case Attack.joey when first:
        _put(Shot(seat, Attack.joey, b.x + b.facing * 34 * one, b.y, b.facing * 1450, 2 * perSecond, vy: -1500), 1);
      case Attack.roller when first:
        _put(Shot(seat, Attack.roller, b.x + b.facing * 52 * one, b.y - 10 * one, b.facing * 1550, 4 * perSecond), 1);
      case Attack.tower when first:
        // It needs something to stand on.
        if (_floor(b.x, b.y) case final floor?) {
          _put(Shot(seat, Attack.tower, b.x, floor, 0, 34), 1);
          b
            ..vy = -4700
            ..ground = false;
        }
      case Attack.cork when first:
        shots.add(Shot(seat, Attack.cork, b.x + b.facing * 38 * one, b.y - 14 * one, b.facing * (5200 + b.load * 20), 40, load: b.load));
        // What drives it drives the glass, too.
        b.vx -= b.facing * 900;
      case Attack.keg when first:
        _put(Shot(seat, Attack.keg, b.x + b.facing * 46 * one, b.y - 10 * one, b.facing * 1900, 3 * perSecond), 1);
      case Attack.clog when first:
        shots.add(Shot(seat, Attack.clog, b.x + b.facing * 36 * one, b.y, b.facing * (2700 + b.load * 18), 90, vy: -1200, load: b.load));
      case Attack.flood when first:
        if (_floor(b.x, b.y) case final floor?) _put(Shot(seat, Attack.flood, b.x + b.facing * 30 * one, floor, b.facing * 1700, 75), 1);
      case Attack.bell when first:
        shots.add(Shot(seat, Attack.bell, b.x + b.facing * 34 * one, b.y - 10 * one, b.facing * (2300 + b.load * 14), 40, load: b.load));
      case Attack.flowers when first:
        for (final (x, wait) in const [(70, 0), (125, 5), (180, 10)]) {
          final at = b.x + b.facing * x * one;
          if (_floor(at, b.y) case final floor?) _put(Shot(seat, Attack.flowers, at, floor, 0, 110 + wait), 3);
        }
      case Attack.soap when first:
        _put(Shot(seat, Attack.soap, b.x + b.facing * 44 * one, b.y, b.facing * (2500 + b.load * 16), 100, load: b.load), 3);
      case Attack.duck when first:
        _put(Shot(seat, Attack.duck, b.x + (_ahead(seat, b) ?? b.facing * 170 * one), high * one, 0, 70, vy: 6500), 1);
      case Attack.peas when first:
        for (final (vx, vy) in const [(1500, -1700), (2200, -1500), (2900, -1200)]) {
          shots.add(Shot(seat, Attack.peas, b.x + b.facing * 36 * one, b.y - 16 * one, b.facing * (vx + b.load * 10), 80, vy: vy, load: b.load));
        }
      case Attack.floater when first:
        if (_floor(b.x, b.y) case final floor?) {
          for (final x in const [-58, 58]) {
            if (_floor(b.x + x * one, b.y) == floor) _put(Shot(seat, Attack.floater, b.x + x * one, floor, 0, 4 * perSecond), 2);
          }
        }
      case Attack.bubble when first:
        _put(Shot(seat, Attack.bubble, b.x + b.facing * 40 * one, b.y - 6 * one, b.facing * (1500 + b.load * 14), 85, vy: -60, load: b.load), 2);
      case Attack.whirlpool when first:
        if (_floor(b.x + b.facing * 130 * one, b.y) case final floor?) _put(Shot(seat, Attack.whirlpool, b.x + b.facing * 130 * one, floor, 0, 140), 1);
      case Attack.javelin when first:
        shots.add(Shot(seat, Attack.javelin, b.x + b.facing * 44 * one, b.y - 14 * one, b.facing * (4300 + b.load * 24), 55, load: b.load));
      case Attack.hearts when first:
        for (final (vx, vy) in const [(900, -1500), (1500, 0), (900, 1100)]) {
          _put(Shot(seat, Attack.hearts, b.x + b.facing * 30 * one, b.y - 16 * one, b.facing * vx, 110, vy: vy), 6);
        }
      case Attack.boil when first:
        // First up, and down again somewhere ahead.
        _put(Shot(seat, Attack.potLid, b.x, b.y - b.fighter.foot * one, b.facing * 700, 130, vy: -4700), 1);
      case Attack.herd when first:
        if (_floor(b.x, b.y) case final floor?) {
          for (final back in const [0, 90, 180]) {
            shots.add(Shot(seat, Attack.herd, b.x - b.facing * (380 + back) * one, floor, b.facing * 3300, 110));
          }
        }
      case Attack.cinnamon when first:
        _put(Shot(seat, Attack.cinnamon, b.x + b.facing * 46 * one, b.y - 8 * one, b.facing * (1100 + b.load * 12), 90, load: b.load), 2);
      case Attack.tram when first:
        if (_floor(b.x, b.y) case final floor?) _put(Shot(seat, Attack.tram, b.x - b.facing * 620 * one, floor, b.facing * 3600, 130), 1);
      case Attack.bagpipes when first:
        shots.add(Shot(seat, Attack.bagpipes, b.x + b.facing * 40 * one, b.y - 14 * one, b.facing * (2100 + b.load * 14), 44, load: b.load));
      case Attack.lochDive when first:
        // Up where somebody is, if not too far.
        final near = [for (final (i, o) in bodies.indexed) if (i != seat && o.here && !_friends(i, seat) && (o.x - b.x).abs() < 420 * one && _floor(o.x, o.y) != null) o.x]..sort((a, c) => (a - b.x).abs() - (c - b.x).abs());
        if (near.isNotEmpty) b.x = near.first;
        if (_floor(b.x, b.y - 300 * one) != null && b.ground) {
          b
            ..vy = -2600
            ..ground = false;
        }
      case Attack.gaze when first:
        shots.add(Shot(seat, Attack.gaze, b.x + b.facing * 30 * one, b.y - 18 * one, b.facing * 6200, 16 + b.load ~/ 4, load: b.load));
      case Attack.snakes when first:
        for (final (x, wait) in const [(62, 0), (-62, 0), (124, 6), (-124, 6)]) {
          if (_floor(b.x + x * one, b.y) case final floor?) _put(Shot(seat, Attack.snakes, b.x + x * one, floor, 0, 60 + wait), 4);
        }
      case Attack.potion when first:
        shots.add(Shot(seat, Attack.potion, b.x + b.facing * 34 * one, b.y - 12 * one, b.facing * (2100 + b.load * 14), 90, vy: -1500, load: b.load));
      case Attack.pestle when first:
        _put(Shot(seat, Attack.pestle, b.x + (_ahead(seat, b) ?? b.facing * 170 * one), high * one, 0, 70, vy: 7000), 1);
      case Attack.otoshi when first:
        // The blocks it stood on, one after the other.
        for (final (y, v) in const [(-18, 3000), (6, 3500), (30, 4000)]) {
          shots.add(Shot(seat, Attack.otoshi, b.x + b.facing * 38 * one, b.y + (y - 8) * one, b.facing * (v + b.load * 14), 34, load: b.load));
        }
      case Attack.candy when first:
        for (final (vx, vy) in const [(1300, -1900), (2000, -1500), (2700, -1000)]) {
          _put(Shot(seat, Attack.candy, b.x + b.facing * 32 * one, b.y - 14 * one, b.facing * (vx + b.load * 10), 70, vy: vy, load: b.load), 6);
        }
      case Attack.fiesta when first:
        for (final (i, x) in const [90, 150, 210, 270, 330].indexed) {
          _put(Shot(seat, Attack.fiesta, b.x + b.facing * x * one, (high + 60 - i * 34) * one, 0, 140, vy: 1500), 5);
        }
      case Attack.gravy when first:
        shots.add(Shot(seat, Attack.gravy, b.x + b.facing * 34 * one, b.y - 16 * one, b.facing * (1900 + b.load * 14), 90, vy: -1500, load: b.load));
      case Attack.snowball when first:
        // It gets bigger and bigger.
        _put(Shot(seat, Attack.snowball, b.x + b.facing * 44 * one, b.y - 10 * one, b.facing * 1700, 150), 1);
      case Attack.cloud when first:
        _put(Shot(seat, Attack.cloud, b.x + b.facing * 130 * one, b.y - 170 * one, b.facing * 260, 3 * perSecond), 1);
      case Attack.dropGoal when first:
        _put(Shot(seat, Attack.dropGoal, b.x + b.facing * 34 * one, b.y + 6 * one, b.facing * (2500 + b.load * 16), 110, vy: -1700, load: b.load), 2);
      case Attack.egg when first:
        _put(Shot(seat, Attack.egg, b.x - b.facing * 26 * one, b.y, b.facing * -300, 4 * perSecond, vy: -300), 1);
      case Attack.ramp when first:
        // Up, and a good bit on.
        b
          ..vy = -5700
          ..vx = b.facing * 2100
          ..ground = false;
      case Attack.crackers when first:
        for (final (vx, vy) in const [(1500, -1700), (2700, -1300)]) {
          shots.add(Shot(seat, Attack.crackers, b.x + b.facing * 34 * one, b.y - 12 * one, b.facing * (vx + b.load * 12), 90, vy: vy, load: b.load));
        }
      case Attack.hindHalf when first:
        _put(Shot(seat, Attack.hindHalf, b.x - b.facing * 30 * one, b.y + 6 * one, b.facing * 2300, 200), 1);
      case Attack.wisp when first:
        _put(Shot(seat, Attack.wisp, b.x + b.facing * 34 * one, b.y - 16 * one, b.facing * 1500, 120, load: b.load), 2);
      case Attack.hatTrick when b.frame > 4 && b.frame < b.attack!.before:
        // Nobody sees where it goes.
        b.vx = ((b.before & Press.right != 0 ? 1 : 0) - (b.before & Press.left != 0 ? 1 : 0)) * 1900;
      case Attack.sixer when first:
        shots.add(Shot(seat, Attack.sixer, b.x + b.facing * 38 * one, b.y - 14 * one, b.facing * (3900 + b.load * 18), 60, vy: -500, load: b.load));
      case Attack.honk when first:
        shots.add(Shot(seat, Attack.honk, b.x + b.facing * 44 * one, b.y - 8 * one, b.facing * (3300 + b.load * 14), 24, load: b.load));
      case Attack.exhaust when first:
        for (final (x, v) in const [(34, -260), (72, -520)]) {
          _put(Shot(seat, Attack.exhaust, b.x - b.facing * x * one, b.y, b.facing * v, 150), 2);
        }
      case Attack.broth when first:
        if (_floor(b.x, b.y) case final floor?) {
          for (final way in const [-1, 1]) {
            shots.add(Shot(seat, Attack.broth, b.x + way * 30 * one, floor, way * 2700, 26));
          }
        }
      case Attack.thorn when first:
        for (final (x, y) in const [(256, 0), (181, -181), (0, -256), (-181, -181), (-256, 0)]) {
          final fast = 13 + b.load ~/ 12;
          shots.add(Shot(seat, Attack.thorn, b.x + x * 34, b.y + y * 34, x * fast, 26, vy: y * fast, load: b.load));
        }
      case Attack.gnome when first:
        _put(Shot(seat, Attack.gnome, b.x + b.facing * 30 * one, b.y, b.facing * 900, 4 * perSecond, vy: -900), 1);
      case Attack.flock when first:
        for (final (back, up) in const [(0, 0), (70, -58), (70, 44)]) {
          shots.add(Shot(seat, Attack.flock, b.x - b.facing * (540 + back) * one, b.y + (up - 8) * one, b.facing * 4100, 100));
        }
      case Attack.knot when b.hits:
        for (final (i, o) in bodies.indexed) {
          if (i == seat || !o.here || o.bag || o.safe > 0 || o.tied > 0 || o.flat || _friends(i, seat) || !_touch(b.x, b.y, 150, o)) continue;
          o
            ..tied = loose + 62
            ..by = seat
            ..attack = null
            ..load = 0
            ..vx = 0;
          bangs.add((x: o.x ~/ one, y: o.y ~/ one, power: 900, out: false, seat: i));
        }
      case Attack.shot when first:
        shots.add(Shot(seat, Attack.shot, b.x + b.facing * 40 * one, b.y, b.facing * (2700 + b.load * 20), 70, load: b.load));
      case Attack.axe when first:
        shots.add(Shot(seat, Attack.axe, b.x + b.facing * 30 * one, b.y - 20 * one, b.facing * 2100, 80, vy: -900));
      case Attack.note when first:
        shots.add(Shot(seat, Attack.note, b.x + b.facing * 40 * one, b.y, b.facing * 1500, 60));
      case Attack.flask when first:
        shots.add(Shot(seat, Attack.flask, b.x + b.facing * 30 * one, b.y - 20 * one, b.facing * 1900, 90, vy: -1900));
      case Attack.jet when first:
        // What goes down pushes up.
        b
          ..vy = -6000
          ..vx = b.facing * 700
          ..ground = false;
        _lay(seat, b, 0, 1800);
      case Attack.cube when first:
        _lay(seat, b, b.facing * (1500 + b.load * 12), -900);
      case Attack.shatter when first:
        // Not for nothing: some of it stays on the floor.
        b.harm += 9;
        for (final (vx, vy) in const [(-1500, -1700), (-600, -2300), (600, -2300), (1500, -1700)]) {
          _put(Shot(seat, Attack.bits, b.x, b.y, vx, 5 * perSecond, vy: vy), 8);
        }
      case Attack.fizz || Attack.saucer || Attack.untwist || Attack.hatRocket || Attack.wingbeat || Attack.flap || Attack.fountain || Attack.bunnyHop || Attack.hotSpring || Attack.lidOff || Attack.spout || Attack.feathers || Attack.pressure || Attack.ole || Attack.updraft || Attack.spray || Attack.snakeLift || Attack.mortar || Attack.stack || Attack.swingUp || Attack.sirup || Attack.bungee || Attack.poles || Attack.oldBroom || Attack.tigerLeap || Attack.steamLift || Attack.popOpen when first:
        b
          ..vy = switch (b.attack) { Attack.hatRocket => -6700, Attack.wingbeat => -6500, Attack.flap => -5000, _ => -6300 }
          ..vx = b.facing * (b.attack == Attack.flap ? 1500 : 800)
          ..ground = false;
      case Attack.shards when first:
        for (final vy in const [-900, -300, 300]) {
          shots.add(Shot(seat, Attack.shards, b.x + b.facing * 40 * one, b.y, b.facing * (3400 + b.load * 14), 34, vy: vy, load: b.load));
        }
      case Attack.salt when first:
        for (final vy in const [-420, 0, 420]) {
          shots.add(Shot(seat, Attack.salt, b.x + b.facing * 40 * one, b.y, b.facing * (3000 + b.load * 12), 42, vy: vy, load: b.load));
        }
      case Attack.bundle when first:
        shots.add(Shot(seat, Attack.bundle, b.x + b.facing * 34 * one, b.y - 24 * one, b.facing * (2100 + b.load * 14), 90, vy: -1400, load: b.load));
      case Attack.splash when first:
        shots.add(Shot(seat, Attack.splash, b.x + b.facing * 30 * one, b.y - 20 * one, b.facing * (2300 + b.load * 14), 80, vy: -1100, load: b.load));
      case Attack.croissant when first:
        shots.add(Shot(seat, Attack.croissant, b.x + b.facing * 30 * one, b.y - 20 * one, b.facing * (2500 + b.load * 14), 80, vy: -1000, load: b.load));
      case Attack.stink when first:
        shots.add(Shot(seat, Attack.stink, b.x + b.facing * 44 * one, b.y, b.facing * (620 + b.load * 8), 110, load: b.load));
      case Attack.hoop || Attack.boomerang when first:
        shots.add(Shot(seat, b.attack!, b.x + b.facing * 40 * one, b.y, b.facing * (3000 + b.load * 12), 150, load: b.load));
      case Attack.spring when first:
        if (b.ground) _put(Shot(seat, Attack.goo, b.x, b.y + b.fighter.foot * one, 0, 4 * perSecond), 2);
        b
          ..vy = -5400
          ..ground = false;
      case Attack.tornado when b.frame < Attack.tornado.before && b.frame > 6:
        for (final (i, o) in bodies.indexed) {
          final far = b.x - o.x;
          if (i == seat || !o.here || o.safe > 0 || o.hold > 0 || far.abs() > 230 * one || (o.y - b.y).abs() > 150 * one) continue;
          o.x += far.sign * min(far.abs(), 620);
        }
      default:
    }
  }

  void _fly(Body b) {
    final r = b.fighter.radius * one, tall = b.fighter.foot * one, foot = b.y + tall;
    b.x += b.vx;
    b.y += b.vy;
    final wasOn = b.ground;
    b.ground = false;
    if (b.vy >= 0) {
      for (final l in ledges) {
        if (b.x < l.left * one || b.x > l.right * one || !l.solid && b.drop > 0) continue;
        final y = l.y * one;
        if (foot > y || b.y + tall < y) continue;
        // Hit hard into the floor one bounces.
        if (b.stun > 0 && b.vy > 2600) {
          b
            ..y = y - tall
            ..vy = -b.vy * 150 ~/ 256;
          return;
        }
        b
          ..y = y - tall
          ..vy = 0
          ..ground = true
          ..flung = false
          ..jumps = b.fighter.jumps
          ..clung = false
          ..rushed = false
          ..risen = b.risen && b.attack == b.fighter.rise;
        return;
      }
    }
    // The big one is solid from the side and from below.
    final main = ledges.first, depth = 70 * one;
    if (b.y + tall > main.y * one + one && b.y - tall < main.y * one + depth && b.x.abs() < main.right * one + r) {
      if (foot - tall > main.y * one + depth ~/ 2 && b.vy < 0 && b.x.abs() < main.right * one) {
        b
          ..y = main.y * one + depth + tall
          ..vy = 0;
      } else if (b.x.abs() > main.right * one - r) {
        b
          ..x = b.x.sign * (main.right * one + r)
          ..vx = 0;
      }
    }
    // Who walks off an edge has one jump less.
    if (wasOn && b.jumps == b.fighter.jumps) b.jumps--;
  }

  /// The horde sticks together.
  bool _friends(int a, int b) => contest == Contest.horde && a > 0 && b > 0;

  /// Whether something round touches somebody, who can be tall.
  bool _touch(int x, int y, int size, Body b) {
    final more = b.fighter.foot - b.fighter.radius, up = (y - b.y) ~/ one;
    final dx = (x - b.x) ~/ one, dy = up - up.clamp(-more, more), r = size + b.fighter.radius;
    return dx * dx + dy * dy < r * r;
  }

  void _strike(int seat, Body b) {
    final a = b.attack!;
    if (a.size == 0) return;
    final reach = a.x > 20 ? b.fighter.reach : 0, x = b.x + b.facing * (a.x + reach) * one, y = b.y + a.y * one;
    for (final (i, o) in bodies.indexed) {
      if (i == seat || b.struck & (1 << i) != 0 || _friends(i, seat) || !_touch(x, y, a.size + b.load ~/ 3, o)) continue;
      // For those that go to all sides, away from the middle.
      final way = a.around ? (o.x == b.x ? b.facing : (o.x - b.x).sign) : b.facing;
      if (o.attack == Attack.mirror && o.hits && o.safe == 0) {
        // Back at who hit.
        b.struck |= 1 << i;
        _hurt(seat, b, i, Attack.mirror, -way);
        return;
      }
      if (a == Attack.grab) {
        if (o.safe > 0 || o.flat || o.bag) continue;
        b
          ..attack = null
          ..vx = 0
          ..grips = i
          ..grip = 40;
        _letGo(o);
        o
          ..guard = false
          ..roll = 0
          ..stun = 3;
        bangs.add((x: o.x ~/ one, y: o.y ~/ one, power: 500, out: false, seat: i));
        return;
      }
      if (_hurt(i, o, seat, a, way, load: b.load)) {
        b
          ..struck |= 1 << i
          ..hold = 5;
        // Whoever touches that is hurt too.
        if (o.fighter == Fighter.durian && !o.guard) b.harm = min(b.harm + 2, 999);
      }
    }
  }

  /// They lie around for a while, because a cube doesn't roll away.
  void _lay(int seat, Body b, int vx, int vy) => _put(Shot(seat, Attack.cube, b.x + vx.sign * 34 * one, b.y + 10 * one, vx, 7 * perSecond, vy: vy, load: b.load), 3);

  /// The oldest makes room when somebody has [most] of them already.
  void _put(Shot shot, int most) {
    final old = [for (final s in shots) if (s.by == shot.by && s.what == shot.what) s];
    if (old.length >= most) shots.remove(old.first);
    shots.add(shot);
  }

  void _burn(int seat, int x, int y) {
    if (_floor(x, y - one) == y) _put(Shot(seat, Attack.embers, x, y, 0, 2 * perSecond), 4);
  }

  /// What is below, if anything.
  int? _floor(int x, int y) {
    int? found;
    for (final l in ledges) {
      if (x > l.left * one && x < l.right * one && l.y * one >= y && l.y * one < (found ?? 1 << 40)) found = l.y * one;
    }
    return found;
  }

  /// How far it is to whoever is nearest ahead, if anybody is.
  int? _ahead(int seat, Body b) => ([for (final (i, o) in bodies.indexed) if (i != seat && o.here && !_friends(i, seat) && (o.x - b.x) * b.facing > 0 && (o.x - b.x).abs() < 330 * one) o.x - b.x]..sort((a, c) => a.abs() - c.abs())).firstOrNull;

  /// All around get it at once.
  void _blast(Shot s, int size) {
    bangs.add((x: s.x ~/ one, y: s.y ~/ one, power: 6000, out: false, seat: s.by));
    for (final (i, o) in bodies.indexed) {
      if (i != s.by && o.here && !_friends(i, s.by) && _touch(s.x, s.y, size, o)) _hurt(i, o, s.by, s.what, o.x < s.x ? -1 : 1);
    }
  }

  /// What came into being while all others were on their way. Empty between
  /// two steps.
  final List<Shot> _late = [];

  void _shoot() {
    shots = [
      for (final s in shots)
        if (_flies(s)) s,
    ];
  }

  bool _flies(Shot s) {
    s
      ..x += s.vx
      ..y += s.vy;
    if (--s.left <= 0) return false;
    if (s.what.arcs) {
      s.vy += 130;
      // It breaks, or gets stuck in the ground.
      if (s.vy > 0 && ledges.any((l) => s.x > l.left * one && s.x < l.right * one && s.y >= l.y * one && s.y - s.vy < l.y * one)) {
        bangs.add((x: s.x ~/ one, y: s.y ~/ one, power: 700, out: false, seat: s.by));
        // Gravy stays where it falls.
        if (s.what == Attack.gravy) _late.add(Shot(s.by, Attack.goo, s.x, s.y, 0, 3 * perSecond));
        if (s.what == Attack.crackers) _late.add(Shot(s.by, Attack.crackle, s.x, s.y, 0, 60));
        return false;
      }
    }
    /// Whether it came down on something just now, and where.
    int? landed() => s.vy < 0 ? null : ledges.where((l) => s.x > l.left * one && s.x < l.right * one && s.y >= l.y * one && s.y - s.vy <= l.y * one).firstOrNull?.y;
    if (s.what.lies) {
      s.vy += 130;
      if (landed() case final y?) {
        s
          ..y = y * one
          ..vx = 0
          ..vy = 0;
      }
    }
    switch (s.what) {
      case Attack.volley || Attack.joey || Attack.candy || Attack.sweets || Attack.fiesta:
        s.vy += s.what == Attack.joey ? 170 : 130;
        if (landed() case final y?) {
          s
            ..y = y * one
            ..vy = s.what == Attack.joey ? -2300 : -s.vy * 215 ~/ 256;
        }
      case Attack.sixer:
        s.vy += 90;
        if (landed() case final y?) {
          s
            ..y = y * one
            ..vy = -1100;
        }
      case Attack.crackle:
        if (s.left % 12 == 0) s.struck = 0;
      case Attack.hindHalf:
        // It has no eyes, but it hears well.
        s.vy += 170;
        if (landed() case final y?) {
          s
            ..y = y * one
            ..vy = -1100;
          final near = [for (final (i, o) in bodies.indexed) if (i != s.by && o.here && !_friends(i, s.by)) o.x - s.x]..sort((a, c) => a.abs() - c.abs());
          if (near.isNotEmpty) s.vx = near.first < 0 ? -2300 : 2300;
        }
      case Attack.dropGoal:
        s.vy += 130;
        if (landed() case final y?) {
          // It isn't round: nobody knows where it goes next.
          final odd = (s.left * 7 + s.x ~/ one) % 4;
          s
            ..y = y * one
            ..vy = -1500 - odd * 450
            ..vx = odd == 3 ? -s.vx : s.vx;
        }
      case Attack.roller || Attack.keg || Attack.soap || Attack.snowball || Attack.chick:
        // Over the edge, if need be.
        s.vy += 150;
        if (landed() case final y?) {
          s
            ..y = y * one
            ..vy = 0;
        }
      case Attack.wave || Attack.flood || Attack.broth:
        // Only as far as there is ground to shake.
        if (_floor(s.x, s.y - one) != s.y) return false;
      case Attack.starfall || Attack.duck || Attack.pestle:
        // Through all but who called it, and the ground.
        final owner = bodies[s.by], home = owner.here && _touch(s.x, s.y, 20, owner);
        if (home || landed() == ledges.first.y) {
          if (home) s.y = owner.y;
          _blast(s, 92);
          return false;
        }
      case Attack.potLid:
        s.vy += 130;
        if (landed() == ledges.first.y) {
          bangs.add((x: s.x ~/ one, y: s.y ~/ one, power: 1200, out: false, seat: s.by));
          return false;
        }
      case Attack.hearts || Attack.wisp:
        // Love finds its way.
        Body? near;
        for (final (i, o) in bodies.indexed) {
          if (i != s.by && o.here && !_friends(i, s.by) && (near == null || (o.x - s.x).abs() + (o.y - s.y).abs() < (near.x - s.x).abs() + (near.y - s.y).abs())) near = o;
        }
        if (near != null) {
          s
            ..vx = (s.vx + (near.x - s.x).sign * 70).clamp(-1900, 1900)
            ..vy = (s.vy + (near.y - s.y).sign * 70).clamp(-1500, 1500);
        }
      case Attack.gnome:
        final near = s.left < 200 && bodies.indexed.any((b) => b.$1 != s.by && b.$2.here && !_friends(b.$1, s.by) && _touch(s.x, s.y - 18 * one, 26, b.$2));
        if (near || s.left == 1) {
          _blast(s, 88);
          return false;
        }
        return true;
      case Attack.egg:
        if (s.left < 210 && bodies.indexed.any((b) => b.$1 != s.by && b.$2.here && !_friends(b.$1, s.by) && _touch(s.x, s.y - 26 * one, 26, b.$2))) {
          _blast(s, 84);
          return false;
        }
        if (s.left == 1) {
          // Out it comes, and off it goes, to whoever is nearest.
          final near = [for (final (i, o) in bodies.indexed) if (i != s.by && o.here && !_friends(i, s.by)) o.x - s.x]..sort((a, c) => a.abs() - c.abs());
          _late.add(Shot(s.by, Attack.chick, s.x, s.y, (near.firstOrNull ?? 1) < 0 ? -2400 : 2400, 90));
          bangs.add((x: s.x ~/ one, y: s.y ~/ one, power: 900, out: false, seat: s.by));
          return false;
        }
        return true;
      case Attack.embers || Attack.cloud || Attack.floater || Attack.whirlpool || Attack.exhaust:
        if (s.left % 36 == 0) s.struck = 0;
        if (s.what == Attack.whirlpool) {
          // Round and round, and down.
          for (final (i, o) in bodies.indexed) {
            if (i == s.by || !o.here || o.bag || o.safe > 0 || _friends(i, s.by) || !_touch(s.x, s.y - 30 * one, 150, o)) continue;
            o.vx += (s.x - o.x).sign * 150;
          }
        }
      default:
    }
    if (s.what.returns) {
      final owner = bodies[s.by], was = s.vx.sign;
      s.vx += (s.left > 110 ? -was : (owner.x - s.x).sign) * 75;
      if (s.vx.sign != was) s.struck = 0;
      if (s.left <= 110) {
        s.y += (owner.y - s.y) ~/ 12;
        if (_touch(s.x, s.y, 20, owner)) return false;
      }
    }
    for (final (i, o) in bodies.indexed) {
      if (i == s.by || !o.here || _friends(i, s.by) || s.struck & (1 << i) != 0 || !_reaches(s, o)) continue;
      if (o.hits && (o.attack == Attack.spin || o.attack == Attack.mirror || o.attack == Attack.tilt || o.attack == Attack.coverDrive)) {
        // Now it is theirs.
        s
          ..by = i
          ..vx = o.attack == Attack.coverDrive ? -s.vx * 3 ~/ 2 : -s.vx
          ..struck = 0
          ..left = 70;
        // A ring goes home to who threw it only.
        return !s.what.returns;
      }
      if (s.what == Attack.bubble || s.what == Attack.gaze) {
        // Caught, and nothing to be done about it but wait.
        if (o.tied > 0 || o.safe > 0 || o.flat || o.bag) continue;
        o
          ..tied = loose + 50 + s.load ~/ 2
          ..by = s.by
          ..attack = null
          ..load = 0
          ..vx = s.what == Attack.gaze ? 0 : s.vx ~/ 3
          ..vy = s.what == Attack.gaze ? o.vy : min(o.vy, -700);
        o.harm = min(o.harm + s.what.harm + s.load ~/ 10, 999);
        bangs.add((x: o.x ~/ one, y: o.y ~/ one, power: 900, out: false, seat: i));
        return false;
      }
      // One of a heap is enough.
      // Nothing grows that fast.
      if (s.what == Attack.flowers && s.left > 104 || s.what == Attack.snakes && s.left > 54) continue;
      if (s.what == Attack.keg) {
        _blast(s, 84);
        return false;
      }
      // First the one who makes the ground shake.
      if (s.what == Attack.wave && s.left > 26) continue;
      if ((s.what.lies && s.vx == 0 || s.what == Attack.flock || s.what == Attack.herd || s.what == Attack.wave) && o.stun > 0) {
        // The ones it sent flying don't meet the wave again further on.
        if (s.what == Attack.wave) s.struck |= 1 << i;
        continue;
      }
      if (s.what == Attack.goo) {
        // It sticks to the feet.
        o.stinks = max(o.stinks, 20);
        continue;
      }
      // Right through the hole.
      if (o.fighter == Fighter.hoop && (s.what == Attack.shot || s.what == Attack.flask)) continue;
      s.struck |= 1 << i;
      if (_hurt(i, o, s.by, s.what, s.vx != 0 ? s.vx.sign : o.x < s.x ? -1 : 1, load: s.load) && !s.through) return false;
    }
    return true;
  }

  bool _reaches(Shot s, Body o) {
    final dx = (s.x - o.x).abs() ~/ one, up = (s.y - o.y) ~/ one;
    return switch (s.what) {
      // From the ground to its top, and all that is below the cloud.
      Attack.tower => dx < 30 + o.fighter.radius && up > -20 && up < towerHigh + o.fighter.foot,
      Attack.cloud => dx < cloudWide + o.fighter.radius ~/ 2 && up < 0 && up > -330,
      // They stand on the ground: their middle is above it.
      Attack.wave || Attack.embers || Attack.goo || Attack.joey || Attack.roller || Attack.cube || Attack.bits || Attack.keg || Attack.flood || Attack.flowers || Attack.soap || Attack.floater || Attack.whirlpool || Attack.herd || Attack.tram || Attack.snakes || Attack.snowball || Attack.chick || Attack.crackle || Attack.hindHalf || Attack.broth => _touch(s.x, s.y - s.size * one, s.size, o),
      _ => _touch(s.x, s.y, s.size, o),
    };
  }

  /// In steps.
  static const towerHigh = 190, cloudWide = 62;

  bool _hurt(int seat, Body o, int by, Attack a, int way, {int load = 0}) {
    if (!o.here || o.safe > 0 || o.flat || o.bag && from != null) return false;
    // Up to nearly twice as hard when it was held.
    final might = bodies[by].fighter.might * (100 + load * 3 ~/ 2) ~/ 100;
    if (o.attack == Attack.stone && o.hits) {
      // It hardly feels it.
      o.harm = min(o.harm + a.harm ~/ 3, 999);
      bangs.add((x: o.x ~/ one, y: o.y ~/ one, power: 600, out: false, seat: seat));
      return true;
    }
    // The bubble takes it, but not somebody's rope.
    if (o.guard && !const {Attack.lasso, Attack.angling, Attack.noodle}.contains(a)) {
      final who = bodies[by];
      if (o.raised <= 5) {
        // Just in time: it costs nothing, and who hit is open for a moment.
        o.hold = 2;
        if ((who.x - o.x).abs() < 170 * one && who.here) {
          who
            ..attack = null
            ..stun = 26
            ..vx = -way * 900;
        }
        bangs.add((x: o.x ~/ one, y: o.y ~/ one, power: 3500, out: false, seat: seat));
        return true;
      }
      o
        ..vx = way * a.harm * 90
        ..hold = 3;
      _wear(seat, o, 8 + a.harm * might ~/ 100 * 5);
      bangs.add((x: o.x ~/ one, y: o.y ~/ one, power: 300, out: false, seat: seat));
      return true;
    }
    _letGo(o);
    o.harm = min(o.harm + max(1, a.harm * might ~/ 100), 999);
    var power = (a.base + a.growth * o.harm) * might ~/ o.fighter.weight;
    if (o.bag && from == null) {
      // It stays near until its time has come.
      if (time < beating) {
        power = min(power, 1500);
      } else {
        from = o.x;
      }
    }
    o
      ..vx = way * power * a.push.$1 ~/ 256
      ..vy = power * a.push.$2 ~/ 256
      ..attack = null
      ..load = 0
      ..hang = 0
      ..ground = false
      ..flung = true
      ..stun = min((8 + power ~/ 200) * o.fighter.dizzy ~/ 100, 80)
      ..hold = min(4 + power ~/ 900, 12)
      ..by = by;
    // From the floor one can't be sent into it.
    if (o.vy > 0 && ledges.any((l) => (o.y + o.fighter.foot * one - l.y * one).abs() < one * 2 && o.x.abs() < l.right * one)) o.vy = -o.vy * 3 ~/ 4;
    if (a == Attack.stink || a == Attack.roller || a == Attack.fumes || a == Attack.exhaust) o.stinks = smelly;
    if (o.bound) o.tied = loose;
    if (a == Attack.peas || a == Attack.floater || a == Attack.gravy) o.stinks = max(o.stinks, 45);
    // Whoever hits it gets what they wanted.
    if (o.fighter == Fighter.pinata && a != Attack.sweets) {
      _late.add(Shot(seat, Attack.sweets, o.x, o.y - 20 * one, way * -1300, 80, vy: -1900));
    }
    if (a.wets) o.tipsy = 100;
    bangs.add((x: o.x ~/ one, y: o.y ~/ one, power: power, out: false, seat: seat));
    return true;
  }

  void _lose(int seat, Body b) {
    bangs.add((x: (b.x ~/ one).clamp(-wide, wide), y: (b.y ~/ one).clamp(high, deep), power: 9000, out: true, seat: seat));
    b
      ..lives -= contest == Contest.targets ? 0 : 1
      ..harm = 0
      ..stinks = 0
      ..tipsy = 0
      ..tied = 0
      ..shield = bubble
      ..guard = false
      ..roll = 0
      ..dizzy = 0
      ..grips = -1
      ..stun = 0
      ..hold = 0
      ..hang = 0
      ..load = 0
      ..clung = false
      ..attack = null
      ..ground = false
      ..jumps = b.fighter.jumps
      ..risen = false
      ..rushed = false
      ..flung = false
      ..vx = 0
      ..vy = 0
      ..away = 75;
  }
}

/// A fight of people on several devices, and with [rivals] of the computer. They
/// are in all devices the same.
class BrawlTogether implements Fast {
  BrawlTogether(List<Fighter> people, List<Fighter> computers, {required int skill, required int seed, Place place = Place.meadow})
      : fight = Brawl([...people, ...computers], seed: seed, place: place),
        rivals = [for (var i = 0; i < computers.length; i++) Rival(people.length + i, skill: skill, seed: seed ~/ 2 + i + 1)],
        standins = [for (var i = 0; i < people.length; i++) Rival(i, skill: skill, seed: seed ~/ 3 + i + 1)],
        _away = Standins(people.length);
  BrawlTogether._(this.fight, this.rivals, this.standins, this._away);
  final Brawl fight;

  /// The computer, for itself and for each of the people.
  final List<Rival> rivals, standins;
  final Standins _away;

  @override
  List<Bang> get bangs => fight.bangs;
  @override
  bool get over => fight.over;
  @override
  bool away(int seat) => _away.away(seat);
  @override
  int get check => [...standins, ...rivals].fold(fight.check + _away.check, (n, r) => (n * 31 + r._dice.state) & 0x3fffffff);
  @override
  void step(List<int> presses) {
    _away.see(presses, busy: (s) => fight.bodies[s].here);
    fight.step([for (final r in standins) away(r.seat) ? r.press(fight) : presses[r.seat], for (final r in rivals) r.press(fight)]);
  }

  @override
  BrawlTogether copy() => BrawlTogether._(fight.copy(), [for (final r in rivals) r._copy()], [for (final r in standins) r._copy()], _away.copy());
}

/// Plays against somebody. [skill] from 0 to 2: how fast it notices, and how
/// often it does the right thing.
class Rival {
  Rival(this.seat, {required this.skill, required int seed}) : _dice = Dice(seed);
  final int seat, skill;
  final Dice _dice;
  int _press = 0, _wait = 0, _load = 0;

  /// What it holds while [_load] lasts.
  int _held = 0;

  Rival._(this.seat, this.skill, this._dice, this._press, this._wait, this._load, this._held);
  Rival _copy() => Rival._(seat, skill, Dice(_dice.state), _press, _wait, _load, _held);

  int press(Brawl g) {
    // It takes its time for what gets stronger.
    if (_load > 0) {
      _load--;
      return _held;
    }
    // Buttons are let go again, or they count only once.
    if (--_wait > 0) return _press & (Press.left | Press.right | Press.up | Press.down);
    _wait = const [16, 9, 5][skill] + _dice.next(6);
    _press = _think(g);
    final me = g.bodies[seat];
    if (_press == Press.block) {
      _load = 10 + _dice.next(22);
      return _held = Press.block;
    }
    if (_press & ~(Press.left | Press.right) == Press.special && me.ground && me.attack == null && _dice.next(5) <= skill + 1 && !g.bodies.any((o) => o != me && o.here && (o.x - me.x).abs() < 170 * Brawl.one)) {
      _load = 12 + _dice.next(40);
      _held = Press.special;
      return _press = Press.special;
    }
    // Who is hurt a lot is worth a flick: for that the stick has to be let go.
    const quick = {Press.left | Press.hit, Press.right | Press.hit, Press.up | Press.hit, Press.down | Press.hit};
    if (me.ground && me.attack == null && quick.contains(_press) && _dice.next(8) <= skill + 1 && g.bodies.any((o) => o != me && o.here && o.harm > 45 && (o.x - me.x).abs() < 150 * Brawl.one)) {
      _held = _press;
      _load = 2 + _dice.next(14);
      return _press = 0;
    }
    return _press;
  }

  int _think(Brawl g) {
    final press = _wish(g), me = g.bodies[seat], x = me.x ~/ Brawl.one;
    // Nothing that carries it over the edge.
    if (press & Press.special == 0 || press & Press.up != 0 || !me.here) return press;
    final way = press & Press.right != 0 ? 1 : press & Press.left != 0 ? -1 : me.facing;
    return x * way > (press & Press.down != 0 ? 330 : switch (me.fighter) { Fighter.twinkle => 60, Fighter.fiets => 120, Fighter.toro => 170, _ => 330 }) ? press & ~Press.special | Press.hit : press;
  }

  int _wish(Brawl g) {
    final me = g.bodies[seat];
    if (!me.here) return 0;
    if (me.hang > 0) return _dice.next(3) == 0 ? Press.hit : Press.jump;
    final x = me.x ~/ Brawl.one, y = me.y ~/ Brawl.one;
    // Back to the stage before anything else.
    if (x.abs() > 500 || y > 20) {
      final back = x > 0 ? Press.left : Press.right;
      if (me.vy < 0) return back;
      return back | (me.jumps > 0 ? Press.jump : Press.up | Press.special);
    }
    Body? near;
    for (final (i, o) in g.bodies.indexed) {
      if (i == seat || !o.here || g._friends(i, seat)) continue;
      if (near == null || (o.x - me.x).abs() + (o.y - me.y).abs() < (near.x - me.x).abs() + (near.y - me.y).abs()) near = o;
    }
    if (near == null) return 0;
    final dx = near.x ~/ Brawl.one - x, dy = near.y ~/ Brawl.one - y, to = dx > 0 ? Press.right : Press.left;
    final f = me.fighter;
    // Doesn't run after somebody into the abyss.
    if (near.x.abs() > 540 * Brawl.one) return x.abs() > 400 ? (x > 0 ? Press.left : Press.right) : 0;
    // Now and then it dreams.
    if (_dice.next(10) >= const [5, 7, 9][skill]) return _dice.next(3) == 0 ? to ^ (Press.left | Press.right) : 0;
    // What is thrown at it, or a hit that comes: who can, does something.
    // Nobody near, and hurt: time for a nap.
    if (f == Fighter.kip && me.ground && me.harm > 25 && dx.abs() > 330 && _dice.next(3) <= skill) return Press.down | Press.special;
    if ((f == Fighter.hoop || f == Fighter.brick) && near.attack != null && dx.abs() < 130 && dy.abs() < 70 && _dice.next(3) == 0) return Press.down | Press.special;
    if (f == Fighter.whirl && g.shots.any((s) => s.by != seat && (s.x - me.x).abs() < 160 * Brawl.one)) return Press.special;
    // Who has somebody throws them out, by the shorter way.
    if (me.grips >= 0) return _dice.next(3) == 0 ? Press.up : x > 0 ? Press.right : Press.left;
    // A bubble keeps nothing out that takes hold of it.
    if (near.guard && me.ground && dx.abs() < 85 && dy.abs() < 40 && _dice.next(3) <= skill) return to | Press.block | Press.hit;
    if (me.ground && me.shield > 90 && near.attack != null && !near.hits && dx.abs() < 130 && dy.abs() < 70 && _dice.next(9) <= skill) return _dice.next(3) == 0 ? Press.block | to : Press.block;
    if (dx.abs() < 95 && dy.abs() < 60) {
      return switch (_dice.next(8)) {
        0 || 1 => Press.hit,
        2 => _dice.next(2) == 0 ? Press.special : to | Press.special,
        3 when me.ground && f != Fighter.brick && f != Fighter.hoop && f != Fighter.kip => Press.down | Press.special,
        _ => to | Press.hit,
      };
    }
    if (dx.abs() < 60 && dy < 0 && dy > -120) return Press.up | (_dice.next(4) == 0 ? Press.special : Press.hit);
    if (dx.abs() < 60 && dy > 0 && dy < 110) return Press.down | Press.hit;
    if (dy < -90 && me.jumps > 0 && me.vy >= 0) return to | Press.jump;
    if (dy > 90 && me.ground) return Press.down;
    // What finds its way by itself is good from far too.
    if (dx.abs() > 170 && me.ground && const {Attack.volley, Attack.joey, Attack.roller, Attack.cloud, Attack.gnome, Attack.flock, Attack.keg, Attack.flood, Attack.flowers, Attack.duck, Attack.whirlpool, Attack.hearts, Attack.herd, Attack.tram, Attack.lochDive, Attack.pestle, Attack.fiesta, Attack.snowball, Attack.egg, Attack.hindHalf, Attack.hatTrick}.contains(f.below) && _dice.next(7) == 0) return Press.down | Press.special;
    if (dx.abs() > 260 && _dice.next(6) == 0 && x.abs() < 300) return to | Press.special;
    return to | (_dice.next(9) == 0 ? Press.jump : 0);
  }
}
