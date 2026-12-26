import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../games/battleships.dart';
import '../../games/guessing.dart' show hideWord;
import 'boards.dart';
import '../../words/tr.dart';

/// Battleships, from [side]'s place; null for who only looks on, and sees no
/// ships until they are sunk. Theirs is large, to shoot at, and one's own below.
/// [still]: both beside each other, for the chat.
class SeaBoard extends StatelessWidget {
  const SeaBoard(this.game, {super.key, required this.side, this.onPlay, this.still = false});
  final Battleships game;
  final int? side;
  final void Function(String move)? onPlay;
  final bool still;

  @override
  Widget build(BuildContext context) {
    final onPlay = this.onPlay, side = this.side;
    if (!game.ready) {
      if (onPlay != null) return PlaceFleet(button: tr('Ready'), onDone: (fleet) => onPlay(hideWord(fleet.text)));
      // Theirs is still to come. The own one can be seen meanwhile.
      return AspectRatio(aspectRatio: 1, child: Sea(ships: side == 1 ? game.fleets[1]!.ships : const [], mine: true));
    }
    final me = side ?? 0, theirs = 1 - me;
    Widget sea(int player, {void Function(int)? onShoot}) {
      final seen = player == side || game.end != null;
      return Sea(
        ships: [for (final s in game.fleets[player]!.ships) if (seen || game.isSunk(player, s)) s],
        sunk: {for (final s in game.fleets[player]!.ships) if (game.isSunk(player, s)) ...s.cells},
        hits: {for (final c in game.shots[1 - player]) c: game.isHit(player, c)},
        last: game.shots[1 - player].lastOrNull,
        mine: player == me,
        still: still || game.turn != player,
        onShoot: onShoot,
      );
    }

    if (still) {
      return Row(spacing: 8, children: [for (final p in [theirs, me]) Expanded(child: AspectRatio(aspectRatio: 1, child: sea(p)))]);
    }
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, box) => Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          SizedBox.square(dimension: box.maxWidth, child: sea(theirs, onShoot: onPlay == null ? null : (cell) => onPlay(Fleet.nameOf(cell)))),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              SizedBox.square(dimension: box.maxWidth * 0.34, child: sea(me)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(game.end != null ? tr('Their ships') : side == null ? tr('Still afloat above') : tr('Still to sink'), style: theme.textTheme.labelMedium),
                    _Afloat(game, theirs),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The ships of a player in small, those that are gone paler.
class _Afloat extends StatelessWidget {
  const _Afloat(this.game, this.player);
  final Battleships game;
  final int player;

  @override
  Widget build(BuildContext context) {
    final colors = gameColors(context);
    final ships = game.fleets[player]!.ships;
    return Semantics(
      label: tr('{0} of {1} ships', [game.afloat(player).length, ships.length]),
      child: Wrap(
        spacing: 10,
        runSpacing: 6,
        children: [
          for (final s in ships)
            Opacity(
              opacity: game.isSunk(player, s) ? 0.25 : 1,
              child: CustomPaint(
                size: Size(14.0 * s.size, 14),
                painter: _ShipPainter(s.kind, colors.theirs),
              ),
            ),
        ],
      ),
    );
  }
}

/// One alone, from left to right.
class _ShipPainter extends CustomPainter {
  const _ShipPainter(this.kind, this.colors);
  final ShipKind kind;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) => paintShip(canvas, Offset.zero & size, kind, colors, down: false);

  @override
  bool shouldRepaint(_ShipPainter old) => old.kind != kind || old.colors != colors;
}

/// From above, with the bow to the right or down. [over]: all of its cells.
void paintShip(Canvas canvas, Rect over, ShipKind kind, List<Color> colors, {required bool down}) {
  final u = min(over.width, over.height), n = kind.size.toDouble();
  canvas
    ..save()
    ..translate(over.left, over.top);
  // Drawn from left to right, in cells, and turned.
  if (down) canvas.transform(Matrix4(0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1).storage);
  canvas.scale(u);
  final all = Offset.zero & Size(n, 1);
  final hull = gamePaint(colors, all);
  final dark = Color.alphaBlend(Colors.black.withValues(alpha: 0.42), colors.last);
  final light = Color.alphaBlend(Colors.white.withValues(alpha: 0.38), colors.first);
  final low = Paint()..color = dark, high = Paint()..color = light;
  Paint line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width;
  void box(double x, double width, double height, Paint paint, [double y = 0.5]) => canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, y), width: width, height: height), const Radius.circular(0.07)), paint);

  /// Its guns point to the bow, or astern.
  void turret(double x, {bool back = false, double size = 1}) {
    final to = x + (back ? -0.36 : 0.36) * size;
    for (final y in [0.5 - 0.065 * size, 0.5 + 0.065 * size]) {
      canvas.drawLine(Offset(x, y), Offset(to, y), line(dark, 0.055 * size));
    }
    canvas
      ..drawCircle(Offset(x, 0.5), 0.17 * size, low)
      ..drawCircle(Offset(x, 0.5), 0.075 * size, high);
  }

  if (kind == ShipKind.submarine) {
    canvas
      // The rudders and the screw, then a slim round hull.
      ..drawLine(const Offset(0.2, 0.28), const Offset(0.2, 0.72), line(dark, 0.09))
      ..drawLine(const Offset(0.08, 0.4), const Offset(0.08, 0.6), line(dark, 0.06))
      ..drawPath(
          Path()
            ..moveTo(0.1, 0.5)
            ..quadraticBezierTo(0.45, 0.26, 0.8, 0.26)
            ..lineTo(2.55, 0.26)
            ..quadraticBezierTo(2.94, 0.28, 2.94, 0.5)
            ..quadraticBezierTo(2.94, 0.72, 2.55, 0.74)
            ..lineTo(0.8, 0.74)
            ..quadraticBezierTo(0.45, 0.74, 0.1, 0.5)
            ..close(),
          hull)
      ..drawLine(const Offset(2.3, 0.16), const Offset(2.3, 0.84), line(dark, 0.07));
    box(1.6, 0.58, 0.24, low);
    canvas
      ..drawCircle(const Offset(1.74, 0.5), 0.06, high)
      ..drawCircle(const Offset(1.54, 0.5), 0.04, high)
      ..drawLine(const Offset(0.75, 0.5), const Offset(1.15, 0.5), line(dark, 0.04));
  } else {
    final slim = kind == ShipKind.patrolBoat ? 0.05 : 0.0;
    final top = 0.15 + slim, bottom = 0.85 - slim;
    Path shape(double by) => Path()
      ..moveTo(0.16, top + by)
      ..lineTo(n - 0.85, top + by)
      ..quadraticBezierTo(n - 0.35, top + by, n - 0.05 - by * 1.6, 0.5)
      ..quadraticBezierTo(n - 0.35, bottom - by, n - 0.85, bottom - by)
      ..lineTo(0.16, bottom - by)
      ..quadraticBezierTo(0.06 + by, bottom - by, 0.06 + by, bottom - by - 0.12)
      ..lineTo(0.06 + by, top + by + 0.12)
      ..quadraticBezierTo(0.06 + by, top + by, 0.16, top + by)
      ..close();
    canvas
      ..drawPath(shape(0), hull)
      ..drawPath(shape(0.07), line(light.withValues(alpha: 0.6), 0.03));
    switch (kind) {
      case ShipKind.battleship:
        _helicopter(canvas, const Offset(0.52, 0.5), dark, light, line);
        turret(1.45, back: true);
        box(2.3, 0.9, 0.46, low);
        box(2.48, 0.34, 0.3, high);
        canvas
          ..drawCircle(const Offset(2.18, 0.5), 0.08, high)
          ..drawCircle(const Offset(1.98, 0.5), 0.08, high);
        turret(3.15);
        turret(3.85);
      case ShipKind.cruiser:
        turret(0.5, back: true, size: 0.9);
        box(1.55, 0.76, 0.42, low);
        box(1.72, 0.26, 0.26, high);
        canvas.drawCircle(const Offset(1.38, 0.5), 0.08, high);
        turret(2.35, size: 0.9);
        turret(2.95, size: 0.9);
      case ShipKind.destroyer:
        // Missiles astern, two funnels.
        for (final x in [0.32, 0.5, 0.68]) {
          for (final y in [0.4, 0.6]) {
            box(x, 0.12, 0.13, low, y);
          }
        }
        canvas
          ..drawCircle(const Offset(0.98, 0.5), 0.1, low)
          ..drawCircle(const Offset(1.24, 0.5), 0.1, low);
        box(1.62, 0.4, 0.44, low);
        box(1.7, 0.18, 0.28, high);
        turret(2.15, size: 0.9);
      case ShipKind.patrolBoat:
        box(0.72, 0.5, 0.34, low);
        box(0.84, 0.18, 0.22, high);
        turret(1.28, size: 0.75);
      case ShipKind.submarine:
        break;
    }
  }
  canvas.restore();
}

/// On its landing pad, the nose to the bow.
void _helicopter(Canvas canvas, Offset at, Color dark, Color light, Paint Function(Color, double) line) {
  final body = at + const Offset(0.07, 0);
  canvas
    ..drawCircle(at, 0.36, Paint()..color = dark)
    ..drawLine(body, at - const Offset(0.27, 0), line(light, 0.06))
    ..drawLine(at - const Offset(0.27, 0.08), at - const Offset(0.27, -0.08), line(light, 0.045))
    ..drawOval(Rect.fromCenter(center: body, width: 0.32, height: 0.2), Paint()..color = light)
    ..drawLine(body - const Offset(0.19, 0.19), body + const Offset(0.19, 0.19), line(light, 0.04))
    ..drawLine(body - const Offset(0.19, -0.19), body + const Offset(0.19, -0.19), line(light, 0.04))
    ..drawCircle(body, 0.045, Paint()..color = dark);
}

/// The water of one player with what is known about it.
class Sea extends StatelessWidget {
  const Sea({super.key, required this.ships, this.sunk = const {}, this.hits = const {}, this.last, required this.mine, this.wrong = const {}, this.still = true, this.onShoot});
  final List<Ship> ships;

  /// Cells of ships that are gone.
  final Set<int> sunk;

  /// Cells that were shot at, and whether something was there.
  final Map<int, bool> hits;
  final int? last;
  final bool mine;

  /// Cells with more than one ship.
  final Set<int> wrong;

  /// The last shot doesn't fall now.
  final bool still;
  final void Function(int cell)? onShoot;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final onShoot = this.onShoot;
    final sea = TweenAnimationBuilder(
      key: ValueKey(hits.length),
      tween: Tween(begin: still || MediaQuery.disableAnimationsOf(context) ? 1.0 : 0.0, end: 1.0),
      duration: Duration(milliseconds: hits[last] != true ? 700 : sunk.contains(last) ? 1500 : 1000),
      builder: (_, done, _) => CustomPaint(size: Size.infinite, painter: _SeaPainter(this, gameColors(context), scheme, done)),
    );
    if (onShoot == null) return Semantics(label: _words, child: sea);
    return Stack(
      fit: StackFit.expand,
      children: [
        sea,
        Column(
          children: [
            for (var y = 0; y < Fleet.side; y++)
              Expanded(
                child: Row(
                  children: [
                    for (var x = 0; x < Fleet.side; x++) Expanded(child: _cell(y * Fleet.side + x, onShoot)),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  String get _words => tr(mine ? 'Your sea: {0} hits, {1} misses' : 'Their sea: {0} hits, {1} misses', [hits.values.where((h) => h).length, hits.values.where((h) => !h).length]);

  Widget _cell(int cell, void Function(int) onShoot) => Semantics(
        button: !hits.containsKey(cell),
        label: '${Fleet.nameOf(cell)}${switch (hits[cell]) { true => sunk.contains(cell) ? tr(', sunk') : tr(', hit'), false => tr(', missed'), null => '' }}',
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: hits.containsKey(cell) ? null : () => onShoot(cell),
          child: const SizedBox.expand(),
        ),
      );
}

class _SeaPainter extends CustomPainter {
  const _SeaPainter(this.sea, this.colors, this.scheme, this.done);
  final Sea sea;
  final GameColors colors;
  final ColorScheme scheme;

  /// How far the last shot has come.
  final double done;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / Fleet.side;
    Rect of(int i) => Offset(i % Fleet.side * cell, i ~/ Fleet.side * cell) & Size.square(cell);
    final round = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(cell * 0.35));
    final last = sea.last, hit = sea.hits[last] ?? false;
    // Those that just went down burn from the first cell to the last.
    final sinking = done < 1 && sea.sunk.contains(last) ? sea.ships.where((s) => s.cells.contains(last)).firstOrNull : null;
    canvas
      ..save()
      ..clipRRect(round)
      ..drawRRect(round, Paint()..color = colors.rack);
    if (hit && done < 0.5) canvas.translate(sin(done * 60) * cell * 0.12 * (1 - 2 * done), cos(done * 47) * cell * 0.07 * (1 - 2 * done));
    final line = Paint()
      ..color = scheme.surface.withValues(alpha: 0.5)
      ..strokeWidth = max(0.7, cell * 0.035);
    for (var i = 1; i < Fleet.side; i++) {
      canvas
        ..drawLine(Offset(i * cell, 0), Offset(i * cell, size.height), line)
        ..drawLine(Offset(0, i * cell), Offset(size.width, i * cell), line);
    }
    for (final ship in sea.ships) {
      final over = of(ship.cells.first).expandToInclude(of(ship.cells.last));
      final wrong = ship.cells.any(sea.wrong.contains), gone = ship.cells.every(sea.sunk.contains);
      if (gone) canvas.saveLayer(over, Paint()..color = Colors.black.withValues(alpha: 1 - 0.45 * (ship == sinking ? done : 1)));
      paintShip(canvas, over, ship.kind, wrong ? [scheme.error] : sea.mine ? colors.mine : colors.theirs, down: ship.down);
      if (gone) canvas.restore();
    }
    for (final MapEntry(key: i, value: hit) in sea.hits.entries) {
      final at = of(i).center, falls = i == last ? Curves.easeOutBack.transform(min(1, done * 2)) : 1.0;
      if (!hit) {
        canvas.drawCircle(at, cell * 0.13 * falls, Paint()..color = scheme.onSurface.withValues(alpha: 0.55));
      } else {
        canvas
          ..drawCircle(at, cell * 0.31 * falls, Paint()..color = scheme.surface)
          ..drawCircle(at, cell * 0.25 * falls, Paint()..color = scheme.error);
      }
      // To find it.
      if (i == last) _ring(canvas, at, cell * 0.43, max(1.2, cell * 0.06), scheme.onSurface.withValues(alpha: 0.7 * done));
    }
    if (last != null && done < 1) {
      if (!hit) {
        _splash(canvas, of(last).center, cell);
      } else if (sinking != null) {
        for (final (i, c) in sinking.cells.indexed) {
          _explosion(canvas, of(c).center, cell, (done * 1.6 - i * 0.6 / sinking.size).clamp(0, 1), c);
        }
      } else {
        _explosion(canvas, of(last).center, cell, done, last);
      }
    }
    canvas.restore();
  }

  static void _ring(Canvas canvas, Offset at, double radius, double width, Color color) => canvas.drawCircle(
      at,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = color);

  /// Two rings going out, and drops.
  void _splash(Canvas canvas, Offset at, double cell) {
    final white = Colors.white.withValues(alpha: 0.9 * (1 - done));
    for (final late in [0.0, 0.25]) {
      final t = ((done - late) / (1 - late)).clamp(0.0, 1.0);
      if (t > 0) _ring(canvas, at, cell * (0.15 + 0.75 * Curves.easeOut.transform(t)), max(1, cell * 0.08 * (1 - t)), white);
    }
    for (var i = 0; i < 7; i++) {
      final way = Offset.fromDirection(i * 2 * pi / 7 + 0.4, cell * 0.65 * Curves.easeOut.transform(done));
      canvas.drawCircle(at + way - Offset(0, sin(done * pi) * cell * 0.35), cell * 0.07 * (1 - done * 0.6), Paint()..color = white);
    }
  }

  /// A flash, a ball of fire that turns to smoke, and sparks. [t]: from 0 to 1.
  static void _explosion(Canvas canvas, Offset at, double cell, double t, int seed) {
    if (t <= 0 || t >= 1) return;
    final out = Curves.easeOutCubic.transform(t), random = Random(seed);
    for (var i = 0; i < 6; i++) {
      final way = Offset.fromDirection(i * pi / 3 + random.nextDouble(), cell * 0.42 * out);
      // Yellow, red, and then smoke.
      final fire = t < 0.35
          ? Color.lerp(const Color(0xFFFFC107), const Color(0xFFFF5722), t / 0.35)!
          : Color.lerp(const Color(0xFFFF5722), const Color(0xFF55504C), min(1, (t - 0.35) * 3))!;
      canvas.drawCircle(at + way, cell * (0.2 + 0.2 * out), Paint()..color = fire.withValues(alpha: 0.9 * (1 - t * t)));
    }
    canvas.drawCircle(at, cell * 0.55 * out, Paint()..color = const Color(0xFFFFF3C4).withValues(alpha: max(0, 1 - t * 2.6)));
    for (var i = 0; i < 10; i++) {
      final angle = i * pi / 5 + random.nextDouble() * 0.5, far = cell * (0.7 + 0.8 * random.nextDouble());
      canvas.drawLine(
          at + Offset.fromDirection(angle, far * max(0, out - 0.18)),
          at + Offset.fromDirection(angle, far * out),
          Paint()
            ..color = Color.lerp(const Color(0xFFFFE082), const Color(0xFFE64A19), t)!.withValues(alpha: 1 - t)
            ..strokeCap = StrokeCap.round
            ..strokeWidth = max(1, cell * 0.07));
    }
  }

  @override
  bool shouldRepaint(_SeaPainter old) => true;
}

/// Where the own ships go: dragged, and turned with a tap.
class PlaceFleet extends StatefulWidget {
  const PlaceFleet({super.key, required this.button, required this.onDone});
  final String button;
  final void Function(Fleet) onDone;

  @override
  State<PlaceFleet> createState() => _PlaceFleetState();
}

class _PlaceFleetState extends State<PlaceFleet> {
  late List<Ship> _ships = [...Fleet.any().ships];

  /// The ship under the finger, on which of its cells, and where it was.
  int? _held;
  int _grip = 0;
  Ship? _from;
  bool _moved = false;

  Set<int> get _wrong {
    final seen = <int>{};
    return {for (final s in _ships) for (final c in s.cells) if (!seen.add(c)) c};
  }

  int _cell(Offset at, double size) {
    int on(double v) => (v / size * Fleet.side).floor().clamp(0, Fleet.side - 1);
    return on(at.dy) * Fleet.side + on(at.dx);
  }

  /// With all of it in the water.
  static Ship _inside(int column, int row, ShipKind kind, {required bool down}) {
    final size = kind.size;
    final x = column.clamp(0, Fleet.side - (down ? 1 : size)), y = row.clamp(0, Fleet.side - (down ? size : 1));
    return Ship(y * Fleet.side + x, kind, down: down);
  }

  void _down(int cell) {
    final i = _ships.lastIndexWhere((s) => s.cells.contains(cell));
    if (i < 0) return;
    setState(() {
      _held = i;
      _from = _ships[i];
      _grip = _ships[i].cells.indexOf(cell);
      _moved = false;
    });
  }

  void _drag(int cell) {
    final i = _held;
    if (i == null) return;
    final s = _ships[i];
    final to = _inside(cell % Fleet.side - (s.down ? 0 : _grip), cell ~/ Fleet.side - (s.down ? _grip : 0), s.kind, down: s.down);
    if (to.at == s.at) return;
    setState(() {
      _ships[i] = to;
      _moved = true;
    });
  }

  void _up() {
    final i = _held;
    if (i == null) return;
    final s = _ships[i];
    setState(() {
      _held = null;
      if (!_moved) _ships[i] = _inside(s.column + (s.down ? 0 : _grip), s.row + (s.down ? _grip : 0), s.kind, down: !s.down);
      // On top of another it stays, in red, for the user to sort out.
    });
  }

  @override
  Widget build(BuildContext context) {
    final fleet = Fleet(_ships);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(
            builder: (context, box) => RawGestureDetector(
              // Nothing around it scrolls away with a ship.
              gestures: {EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(EagerGestureRecognizer.new, (_) {})},
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => _down(_cell(e.localPosition, box.maxWidth)),
                onPointerMove: (e) => _drag(_cell(e.localPosition, box.maxWidth)),
                onPointerUp: (_) => _up(),
                onPointerCancel: (_) => setState(() {
                  if (_held case final i?) _ships[i] = _from!;
                  _held = null;
                }),
                child: Semantics(
                  label: tr('Your ships: {0}', [fleet.ships.map((s) => tr('{0}, {1} cells from {2} {3}', [s.kind.title, s.size, Fleet.nameOf(s.at), s.down ? tr('down') : tr('to the right')])).join(', ')]),
                  child: Sea(ships: _ships, mine: true, wrong: _wrong),
                ),
              ),
            ),
          ),
        ),
        Text(tr('Drag a ship to move it, tap it to turn it.'), style: Theme.of(context).textTheme.bodySmall),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(onPressed: () => setState(() => _ships = [...Fleet.any().ships]), icon: const Icon(Icons.shuffle), label: Text(tr('Shuffle'))),
            FilledButton(onPressed: fleet.sound ? () => widget.onDone(fleet) : null, child: Text(widget.button)),
          ],
        ),
      ],
    );
  }
}

/// Asks for the ships of a new game.
Future<Fleet?> askFleet(BuildContext context) => showDialog<Fleet>(
      context: context,
      builder: (context) => Dialog(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              Text(tr('Place your ships'), style: Theme.of(context).textTheme.headlineSmall),
              PlaceFleet(button: tr('Start'), onDone: Navigator.of(context).pop),
            ],
          ),
        ),
      ),
    );
