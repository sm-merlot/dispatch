import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../games/battleships.dart';
import '../../games/guessing.dart' show hideWord;
import 'boards.dart';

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
      if (onPlay != null) return PlaceFleet(button: 'Ready', onDone: (fleet) => onPlay(hideWord(fleet.text)));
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
              SizedBox.square(dimension: box.maxWidth * 0.36, child: sea(me)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(game.end != null ? 'Their ships' : side == null ? 'Still afloat above' : 'Still to sink', style: theme.textTheme.labelMedium),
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
      label: '${game.afloat(player).length} of ${ships.length} ships',
      child: Wrap(
        spacing: 10,
        runSpacing: 6,
        children: [
          for (final s in ships)
            Opacity(
              opacity: game.isSunk(player, s) ? 0.25 : 1,
              child: CustomPaint(
                size: Size(13.0 * s.size, 13),
                painter: _ShipPainter(colors.theirs),
              ),
            ),
        ],
      ),
    );
  }
}

/// One alone, from left to right.
class _ShipPainter extends CustomPainter {
  const _ShipPainter(this.colors);
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) => paintShip(canvas, Offset.zero & size, colors, down: false);

  @override
  bool shouldRepaint(_ShipPainter old) => old.colors != colors;
}

/// A hull with a bow, and what stands on its deck. [over]: all of its cells.
void paintShip(Canvas canvas, Rect over, List<Color> colors, {required bool down}) {
  canvas.save();
  canvas.translate(over.left, over.top);
  // Drawn from left to right, and turned.
  if (down) canvas.transform(Matrix4(0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1).storage);
  final length = max(over.width, over.height), cell = min(over.width, over.height);
  final top = cell * 0.16, bottom = cell * 0.84, middle = cell / 2;
  final hull = Path()
    ..moveTo(cell * 0.2, top)
    ..lineTo(length - cell * 0.62, top)
    ..quadraticBezierTo(length - cell * 0.22, top, length - cell * 0.06, middle)
    ..quadraticBezierTo(length - cell * 0.22, bottom, length - cell * 0.62, bottom)
    ..lineTo(cell * 0.2, bottom)
    ..quadraticBezierTo(cell * 0.06, bottom, cell * 0.06, middle)
    ..quadraticBezierTo(cell * 0.06, top, cell * 0.2, top)
    ..close();
  canvas.drawPath(hull, gamePaint(colors, Offset.zero & Size(length, cell)));
  final deck = Paint()..color = Colors.black.withValues(alpha: 0.22);
  final n = (length / cell).round();
  for (var i = 0; i < n; i++) {
    final at = Offset((i + 0.5) * cell - (i == n - 1 ? cell * 0.12 : 0), middle);
    if (i == n ~/ 2 && n > 2) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: cell * 0.56, height: cell * 0.34), Radius.circular(cell * 0.1)), deck);
    } else {
      canvas.drawCircle(at, cell * 0.13, deck);
    }
  }
  canvas.restore();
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
      tween: Tween(begin: still ? 1.0 : 0.0, end: 1.0),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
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

  String get _words => '${mine ? 'Your' : 'Their'} sea: ${hits.values.where((h) => h).length} hits, ${hits.values.where((h) => !h).length} misses';

  Widget _cell(int cell, void Function(int) onShoot) => Semantics(
        button: !hits.containsKey(cell),
        label: '${Fleet.nameOf(cell)}${switch (hits[cell]) { true => sunk.contains(cell) ? ', sunk' : ', hit', false => ', missed', null => '' }}',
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
    canvas
      ..save()
      ..clipRRect(round)
      ..drawRRect(round, Paint()..color = colors.rack);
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
      final wrong = ship.cells.any(sea.wrong.contains);
      if (ship.cells.every(sea.sunk.contains)) canvas.saveLayer(over, Paint()..color = Colors.black.withValues(alpha: 0.55));
      paintShip(canvas, over, wrong ? [scheme.error] : sea.mine ? colors.mine : colors.theirs, down: ship.down);
      if (ship.cells.every(sea.sunk.contains)) canvas.restore();
    }
    for (final MapEntry(key: i, value: hit) in sea.hits.entries) {
      final at = of(i).center, falls = i == sea.last ? done : 1.0;
      if (!hit) {
        canvas.drawCircle(at, cell * 0.13 * falls, Paint()..color = scheme.onSurface.withValues(alpha: 0.55));
      } else {
        canvas
          ..drawCircle(at, cell * 0.31 * falls, Paint()..color = scheme.surface)
          ..drawCircle(at, cell * 0.25 * falls, Paint()..color = scheme.error);
      }
      if (i == sea.last) {
        // The splash, and then a ring to find it.
        final r = cell * (0.43 + 0.5 * (1 - (2 * done - 1).abs()) * (done < 1 ? 1 : 0));
        canvas.drawCircle(
            at,
            r,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = max(1.2, cell * 0.06)
              ..color = scheme.onSurface.withValues(alpha: 0.7 * done));
      }
    }
    canvas.restore();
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
  static Ship _inside(int column, int row, int size, {required bool down}) {
    final x = column.clamp(0, Fleet.side - (down ? 1 : size)), y = row.clamp(0, Fleet.side - (down ? size : 1));
    return Ship(y * Fleet.side + x, size, down: down);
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
    final to = _inside(cell % Fleet.side - (s.down ? 0 : _grip), cell ~/ Fleet.side - (s.down ? _grip : 0), s.size, down: s.down);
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
      if (!_moved) _ships[i] = _inside(s.column + (s.down ? 0 : _grip), s.row + (s.down ? _grip : 0), s.size, down: !s.down);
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
                  label: 'Your ships: ${fleet.ships.map((s) => '${s.size} cells from ${Fleet.nameOf(s.at)} ${s.down ? 'down' : 'to the right'}').join(', ')}',
                  child: Sea(ships: _ships, mine: true, wrong: _wrong),
                ),
              ),
            ),
          ),
        ),
        Text('Drag a ship to move it, tap it to turn it.', style: Theme.of(context).textTheme.bodySmall),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(onPressed: () => setState(() => _ships = [...Fleet.any().ships]), icon: const Icon(Icons.shuffle), label: const Text('Shuffle')),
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
              Text('Place your ships', style: Theme.of(context).textTheme.headlineSmall),
              PlaceFleet(button: 'Start', onDone: Navigator.of(context).pop),
            ],
          ),
        ),
      ),
    );
