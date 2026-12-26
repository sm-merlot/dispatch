import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'looks.dart' show Pattern;

/// What a motif is made of, one after the other: each around its middle, about
/// 28 across, and one shape, so that nothing in it is darker where parts meet.
/// Null for those that [ChatBackground] draws by itself. Kept: working out the
/// shapes takes a while.
List<Path>? drawingsOf(Pattern pattern) => _made[pattern] ??= switch (pattern) {
      Pattern.trees => [_fir(1), _roundTree, _twoFirs, _poplar],
      Pattern.leaves => [_leaf, _sprig, _oakLeaf, _ginkgo],
      Pattern.flowers => [_blossom, _tulip, _daisy],
      Pattern.hearts => [_heart(1.2), _outlinedHeart, _join([_heart(0.8).shift(const Offset(-5, 3)), _heart(0.55).shift(const Offset(7, -5))]), _heart(0.8), _shotHeart],
      Pattern.stars => [_sparkle(10), _sparkle(6), _star(9, 4), _sparkle(7), _shootingStar, _sparkle(5.5)],
      Pattern.moons => [_crescent, _disc(0, 0, 1.6), _planet, _disc(0, 0, 2.4), _fullMoon, _sparkle(6)],
      Pattern.clouds => [_cloud, _sunAndCloud, _longCloud],
      Pattern.snow => [_flake(const [(-7.5, 3.5)]), _flake(const [(-4.6, 2.6), (-8.2, 3.2)]), _snowman, _flakeWithDots],
      Pattern.paws => [_paw, _bone.turned(-0.6), _paw.turned(0.5), _bowl],
      Pattern.fish => [_fish, _whale, _shell, _mirrored(_fish), _starfish],
      Pattern.cats => [_sittingCat, _catFace, _mirrored(_sittingCat), _catFace],
      Pattern.birds => [_songbird, _gull, _owl, _mirrored(_songbird), _duck],
      Pattern.notes => [_flagged, _beamed, _quarter],
      Pattern.film => [_clapper, _strip],
      Pattern.cameras => [_camera, _videoCamera, _photo, _roll],
      Pattern.paint => [_brush.turned(0.5), _drop, _palette],
      Pattern.kitchen => [_fork.turned(0.35), _spoon.turned(-0.3), _pan],
      Pattern.tools => [_hammer.turned(0.6), _spanner.turned(-0.6), _gear, _screwdriver.turned(0.5)],
      Pattern.houses => [_house(door: true), _house(door: false), _flats],
      Pattern.stitches => [
          _crosses(const ['.x.x.', 'xxxxx', 'xxxxx', '.xxx.', '..x..']),
          _crosses(const ['..x..', '.x.x.', 'x.x.x', '.x.x.', '..x..']),
          _crosses(const ['..x..', '.xxx.', 'xxxxx', '..x..', '..x..']),
        ],
      Pattern.recycle => [_loop(3, 1.15), _triangle, _bin, _loop(2, 2.1)],
      Pattern.charts => [_bars, _graph, _pie],
      Pattern.brass => [_trumpet, _trombone, _tuba, _horn, _mirrored(_trumpet), _mirrored(_trombone), _mirrored(_tuba), _mirrored(_horn)],
      Pattern.documents => [_page(picture: false), _page(picture: true), _clipboard],
      Pattern.folders => [_folder(page: false), _folder(page: true)],
      Pattern.popcorn => [_tub, _ticket.turned(-0.35), _television],
      Pattern.chat => [_speech(dots: true), _plane, _mirrored(_speech(dots: false)), _speech(dots: true), _mirrored(_plane), _mirrored(_speech(dots: false))],
      Pattern.servers => [_rack, _plug.turned(0.5), _network],
      Pattern.ticks => [_cut(_disc(0, 0, 11), _tick), _tick, _cut(_box(-10, -10, 10, 10, 3), _tick)],
      _ => null,
    };
final _made = <Pattern, List<Path>?>{};

Path _poly(List<Offset> points) => Path()..addPolygon(points, true);
Path _disc(double x, double y, double r) => Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));
Path _oval(double left, double top, double right, double bottom) => Path()..addOval(Rect.fromLTRB(left, top, right, bottom));
Path _box(double left, double top, double right, double bottom, [double r = 0]) => Path()..addRRect(RRect.fromLTRBR(left, top, right, bottom, Radius.circular(r)));
Path _join(Iterable<Path> paths) => paths.reduce((a, b) => Path.combine(PathOperation.union, a, b));
Path _cut(Path from, Path what) => Path.combine(PathOperation.difference, from, what);

Path _placed(Path path, {double angle = 0, double scale = 1, double wide = 1}) {
  final (c, s) = (math.cos(angle) * scale, math.sin(angle) * scale);
  return path.transform(Float64List.fromList([c * wide, s * wide, 0, 0, -s, c, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]));
}

extension on Path {
  Path turned(double angle) => _placed(this, angle: angle);
}

Path _mirrored(Path path) => _placed(path, wide: -1);

/// A line with round ends.
Path _rod(double x, double y, double toX, double toY, [double wide = 1.5]) {
  final way = Offset(toX - x, toY - y);
  return _box(-wide / 2, -wide / 2, way.distance + wide / 2, wide / 2, wide / 2).turned(way.direction).shift(Offset(x, y));
}

/// The same along a curve, that gets thinner towards its end when [end] says so.
Path _bent(Path curve, [double wide = 1.5, double? end]) {
  final metric = curve.computeMetrics().single;
  final steps = (metric.length / 0.4).ceil();
  final left = <Offset>[], right = <Offset>[];
  for (var i = 0; i <= steps; i++) {
    final at = metric.getTangentForOffset(metric.length * i / steps)!;
    final half = Offset(-at.vector.dy, at.vector.dx) * (lerpDouble(wide, end ?? wide, i / steps)! / 2);
    left.add(at.position + half);
    right.add(at.position - half);
  }
  Path cap(Offset a, Offset b) => _disc((a.dx + b.dx) / 2, (a.dy + b.dy) / 2, (a - b).distance / 2);
  return _join([_poly([...left, ...right.reversed]), cap(left.first, right.first), cap(left.last, right.last)]);
}

/// It with some air around it, to cut from what is behind.
Path _wider(Path path) => _join([path, for (var i = 0; i < 24; i++) path.shift(Offset.fromDirection(math.pi / 12 * i, 1.2))]);

/// The same a few times around the middle.
Path _around(Path path, int times) => _join([for (var i = 0; i < times; i++) _placed(path, angle: math.pi * 2 / times * i)]);

// Trees, leaves and flowers.

Path _fir(double scale) => _placed(
    _join([
      _box(-1.6, 9, 1.6, 14),
      for (final (top, wide) in const [(-14.0, 6.0), (-8.0, 8.5), (-1.5, 11.0)]) _poly([Offset(0, top), Offset(wide, top + 11), Offset(-wide, top + 11)]),
    ]),
    scale: scale);
final _twoFirs = _join([_fir(0.58).shift(const Offset(-8.8, 3.4)), _fir(0.77).shift(const Offset(5.8, 0.8))]);
final _roundTree = _join([_box(-1.6, 7, 1.6, 14), _oval(-9, -11, 9, 9.5)]);
final _poplar = _join([
  _box(-1.3, 8, 1.3, 14),
  Path()
    ..moveTo(0, -15)
    ..cubicTo(6, -7, 7.5, 10, 0, 10)
    ..cubicTo(-7.5, 10, -6, -7, 0, -15),
]);

Path _blade(double long, double wide) => Path()
  ..moveTo(0, -long)
  ..quadraticBezierTo(wide, -long * 0.4, 0, 0)
  ..quadraticBezierTo(-wide, -long * 0.4, 0, -long);
final _leaf = _join([_cut(_blade(24, 13).shift(const Offset(0, 10)), _rod(0, -7, 0, 5, 1.1)), _rod(0, 8, 0, 14.5)]).turned(0.6);
final _sprig = _join([
  _rod(0, -6, 0, 14.5, 1.3),
  _blade(10, 6).shift(const Offset(0, -5)),
  for (final y in const [-3.4, 2.4, 8.2])
    for (final side in const [-1.0, 1.0]) _placed(_blade(11, 5), angle: side * 1.05).shift(Offset(0, y)),
]).turned(-0.4);
final _oakLeaf = _placed(
    _cut(
      _join([
        _oval(-4, -14, 4, 9),
        for (final (y, x, r) in const [(-7.5, 4.0, 3.4), (-1.0, 5.4, 3.9), (5.5, 4.0, 3.4)]) ...[_disc(x, y, r), _disc(-x, y, r)],
        _rod(0, 6, 0, 14.5),
      ]),
      _rod(0, -9, 0, 4, 1.1),
    ),
    angle: -0.5);
final _ginkgo = _placed(
    _cut(
      Path()
        ..moveTo(0, 5)
        ..cubicTo(-5, 2, -11, 1, -13, -3)
        ..cubicTo(-10, -11, -4, -12, 0, -11)
        ..cubicTo(4, -12, 10, -11, 13, -3)
        ..cubicTo(11, 1, 5, 2, 0, 5)
        ..addRect(const Rect.fromLTRB(-0.8, 4, 0.8, 14)),
      _poly(const [Offset(-1.6, -13), Offset(1.6, -13), Offset(0, -2)]),
    ),
    angle: 0.3);

final _blossom = _join([_around(_oval(-3.6, -12, 3.6, -3.4), 5), _disc(0, 0, 2.6)]);
final _tulip = _join([
  Path()
    ..moveTo(-6.5, -13)
    ..lineTo(-3, -9)
    ..lineTo(0, -14)
    ..lineTo(3, -9)
    ..lineTo(6.5, -13)
    ..cubicTo(8, -4, 5, 0, 0, 0)
    ..cubicTo(-5, 0, -8, -4, -6.5, -13),
  _box(-0.8, -1, 0.8, 13),
  _placed(_blade(12, 6), angle: 0.75).shift(const Offset(0, 13)),
  _placed(_blade(10, 5), angle: -0.75).shift(const Offset(0, 13)),
]);
final _daisy = _join([_cut(_around(_oval(-1.9, -12.5, 1.9, -2), 10), _disc(0, 0, 4.6)), _disc(0, 0, 3.4)]);

// Hearts and the sky.

Path _heart(double scale) => _placed(
    Path()
      ..moveTo(0, 8)
      ..cubicTo(-14, -2, -7, -12, 0, -4)
      ..cubicTo(7, -12, 14, -2, 0, 8),
    scale: scale);
final _outlinedHeart = _cut(_heart(1.2), _heart(0.86).shift(const Offset(0, 0.55)));
final _shotHeart = _placed(
    _join([
      _cut(_heart(1.15), _box(-20, -1.7, 20, 1.7)),
      _box(-13, -0.7, 12, 0.7),
      _poly(const [Offset(11, -3.6), Offset(16, 0), Offset(11, 3.6)]),
      _poly(const [Offset(-16, -3.4), Offset(-12.6, -3.4), Offset(-10.6, 0), Offset(-12.6, 3.4), Offset(-16, 3.4), Offset(-14, 0)]),
    ]),
    angle: -0.35);

Path _sparkle(double r) => _star(r, r * 0.31, points: 4);
Path _star(double r, double inner, {int points = 5}) =>
    _poly([for (var i = 0; i < points * 2; i++) Offset.fromDirection(math.pi * (i / points - 0.5), i.isEven ? r : inner)]);
final _shootingStar = _join([_star(6.5, 2.9).turned(0.3).shift(const Offset(6, -5)), _rod(-2, -2, -10.5, 3.2), _rod(0.6, 1.8, -10, 8.6), _rod(5.4, 3.8, -1.4, 9.4)]);

final _crescent = _placed(_cut(_disc(0, 0, 10), _disc(5, -2, 8.5)), angle: -0.4);
final _fullMoon = _cut(_disc(0, 0, 9), _join([_disc(-3, -3, 2.3), _disc(3.6, 0.6, 1.7), _disc(-1.6, 4.6, 1.4), _disc(3, -5, 1)]));
final _planet = _placed(
    _join([
      _cut(_disc(0, 0, 7.5), _cut(_oval(-14.4, -5.4, 14.4, 5.4), _join([_oval(-10, -1.6, 10, 1.6), _box(-15, -15, 15, 0)]))),
      _cut(_oval(-14, -4.2, 14, 4.2), _oval(-11.4, -2.4, 11.4, 2.4)),
    ]),
    angle: -0.35);

final _cloud = _join([_oval(-14, -3, -3, 7), _oval(-8, -9, 6, 6), _oval(2, -4, 14, 7), _box(-8.5, 0, 8, 7)]);
final _longCloud = _join([_box(-15, 0, 15, 5.5, 2.7), _oval(-9, -5, 2, 5), _oval(-1, -3, 9, 5)]);
final _sunAndCloud = () {
  final cloud = _placed(_cloud, scale: 0.85).shift(const Offset(-2, 4));
  final sun = _join([_disc(0, 0, 5), for (final i in const [-1, 0, 1, 2]) _rod(0, -7.4, 0, -9.4).turned(math.pi / 4 * i)]).shift(const Offset(6, -5));
  return _join([_cut(sun, _wider(cloud)), cloud]);
}();

/// Six arms, with twigs at a height, so far to the side.
Path _flake(List<(double, double)> twigs) => _around(
    _join([
      _rod(0, 0, 0, -12),
      for (final (y, side) in twigs)
        for (final x in [-side, side]) _rod(0, y, x, y - side),
    ]),
    6);
final _flakeWithDots = _join([
  _around(_join([_rod(0, -4, 0, -10), _disc(0, -11, 1.8), _rod(0, -6, -2, -8, 1.3), _rod(0, -6, 2, -8, 1.3)]), 6),
  _cut(_poly([for (var i = 0; i < 6; i++) Offset.fromDirection(math.pi / 3 * (i + 0.5), 5)]), _poly([for (var i = 0; i < 6; i++) Offset.fromDirection(math.pi / 3 * (i + 0.5), 3.2)])),
]);
final _snowman = _join([
  _cut(_disc(0, 6.4, 7), _join([_disc(0, 3.6, 0.9), _disc(0, 7.2, 0.9)])),
  _cut(_disc(0, -4, 4.8), _join([_disc(-1.7, -5, 0.8), _disc(1.7, -5, 0.8), _poly(const [Offset(-0.4, -3.6), Offset(3, -2.6), Offset(-0.4, -2.2)])])),
  _box(-5.4, -9.4, 5.4, -7.9, 0.6),
  _box(-3.2, -14, 3.2, -8.6, 0.6),
]);

// Animals.

final _paw = _placed(_join([_oval(-6.5, -1, 6.5, 9), _oval(-11, -5, -6, 2), _oval(-5.8, -10, -0.8, -2.5), _oval(0.8, -10, 5.8, -2.5), _oval(6, -5, 11, 2)]), angle: -0.2);
final _bone = _join([_box(-9, -2, 9, 2), for (final x in const [-9.5, 9.5]) for (final y in const [-2.6, 2.6]) _disc(x, y, 3.3)]);
final _bowl = _join([
  for (final (x, y, r) in const [(-5.0, -3.6, 2.6), (-1.4, -5.6, 2.8), (2.6, -5.2, 2.6), (5.6, -3.2, 2.2), (0.6, -2.6, 2.8)]) _disc(x, y, r),
  _box(-6, -4, 6.4, -1),
  _cut(_poly(const [Offset(-9.5, -1.6), Offset(9.5, -1.6), Offset(12.5, 9), Offset(-12.5, 9)]), _placed(_bone, scale: 0.42).shift(const Offset(0, 4))),
]);

final _fish = _cut(
    _join([
      Path()
        ..moveTo(-12, 0)
        ..quadraticBezierTo(-3, -10, 7, 0)
        ..quadraticBezierTo(-3, 10, -12, 0),
      _poly(const [Offset(4, 0), Offset(12.4, -5.4), Offset(10.6, 0), Offset(12.4, 5.4)]),
    ]),
    _disc(-7, -1.2, 1));
final _whale = _join([
  _cut(
      _join([
        Path()
          ..moveTo(-14, 2)
          ..cubicTo(-14, -8, 2, -9, 6, -1)
          ..cubicTo(7.5, 2, 9.6, 1, 10, -3)
          ..lineTo(12.6, -3)
          ..cubicTo(13, 5, 8, 9, 0, 9)
          ..cubicTo(-9, 9, -14, 7, -14, 2),
        // The tail.
        Path()
          ..moveTo(10, -2)
          ..cubicTo(9.6, -5, 7.6, -6.4, 5.4, -7)
          ..cubicTo(8, -8.6, 10.6, -7.8, 11.4, -6)
          ..cubicTo(12.4, -8, 14.6, -9, 17, -8.2)
          ..cubicTo(15, -6.8, 13, -5, 12.6, -2)
          ..close(),
      ]),
      _disc(-9, 1.6, 1)),
  _bent(
      Path()
        ..moveTo(-5.4, -8.4)
        ..quadraticBezierTo(-5.4, -13, -9, -12.6),
      1.4),
  _bent(
      Path()
        ..moveTo(-5.4, -8.4)
        ..quadraticBezierTo(-5.4, -13, -1.8, -12.6),
      1.4),
]);
final _shell = _cut(
    _join([
      Path()
        ..moveTo(0, 9)
        ..lineTo(-11.5, -2)
        ..cubicTo(-10, -13, 10, -13, 11.5, -2)
        ..close(),
      _box(-4.6, 7, 4.6, 10.4, 1.2),
    ]),
    _join([for (final x in const [-7.0, -2.5, 2.5, 7.0]) _poly([Offset(x - 0.6, -7 + x.abs() * 0.2), Offset(x + 0.6, -7 + x.abs() * 0.2), Offset(x * 0.12, 6)])]));
final _starfish = _cut(
    _around(_join([_disc(0, -10.2, 2.3), _poly(const [Offset(-4.4, 0), Offset(-2.3, -10.4), Offset(2.3, -10.4), Offset(4.4, 0)])]), 5),
    _join([_disc(0, 0, 0.9), _around(_disc(0, -4.4, 0.8), 5), _around(_disc(0, -8.4, 0.7), 5)]));

final _songbird = Path()
  // The body, from the beak to the tail.
  ..moveTo(15, -3)
  ..lineTo(10.5, -4.5)
  ..cubicTo(8, -9, 3, -7.5, 2, -3)
  ..lineTo(-15, 6)
  ..lineTo(-9, 6)
  ..lineTo(-11, 9)
  ..cubicTo(2, 9, 10.5, 7, 11, -1.5)
  ..close()
  // The wing.
  ..moveTo(1, -4)
  ..cubicTo(-2, -8, -7, -12, -10, -13)
  ..cubicTo(-11, -6, -9, -1, -6, 0)
  ..close();
final _gull = _placed(
    Path()
      ..moveTo(-15, -1)
      ..cubicTo(-10, -8, -4, -6, 0, 0)
      ..cubicTo(4, -6, 10, -8, 15, -1)
      ..cubicTo(9, -4, 5, -2, 0, 4.4)
      ..cubicTo(-5, -2, -9, -4, -15, -1),
    angle: -0.12);
final _owl = _cut(
    _join([_oval(-8, -10, 8, 12), _poly(const [Offset(-8, -13), Offset(0, -8.6), Offset(-7.1, -4)]), _poly(const [Offset(8, -13), Offset(0, -8.6), Offset(7.1, -4)])]),
    _join([
      for (final x in const [-3.4, 3.4]) _cut(_disc(x, -4, 2.7), _disc(x, -4, 1.2)),
      _poly(const [Offset(-1.2, -1.6), Offset(1.2, -1.6), Offset(0, 1)]),
      for (final (x, y) in const [(-3.0, 3.6), (0.0, 3.6), (3.0, 3.6), (-1.5, 6.6), (1.5, 6.6)]) _oval(x - 0.8, y, x + 0.8, y + 1.7),
    ]));
final _duck = _cut(
    _join([
      _disc(6, -6.4, 4.6),
      _poly(const [Offset(9.6, -7.6), Offset(15, -5.4), Offset(9.6, -4)]),
      Path()
        ..moveTo(2.4, -4)
        ..cubicTo(3, 0, -4, 0, -8, -1)
        ..lineTo(-14, -4)
        ..cubicTo(-14, 5, -9, 9, -1, 9)
        ..cubicTo(9, 9, 12, 1, 8.2, -3.4)
        ..close(),
    ]),
    _join([
      _disc(7.2, -7.4, 0.9),
      Path()
        ..moveTo(-6, 2)
        ..quadraticBezierTo(-1, 7.6, 4, 2)
        ..quadraticBezierTo(-1, 5.6, -6, 2),
    ]));

/// Two ears on a round head.
Path _catHead(double x, double y, double r) => _join([
      Path()..addOval(Rect.fromCenter(center: Offset(x, y), width: r * 2.2, height: r * 1.9)),
      for (final side in const [-1.0, 1.0]) _poly([Offset(x + side * r * 0.99, y - r * 0.4), Offset(x + side * r * 0.98, y - r * 1.55), Offset(x + side * r * 0.1, y - r * 0.8)]),
    ]);
final _sittingCat = _join([
  _catHead(0, -7, 5),
  // From behind.
  Path()
    ..moveTo(-3.5, -4)
    ..cubicTo(-7, 0, -9, 5, -8, 10)
    ..quadraticBezierTo(-7.6, 12, -5.6, 12)
    ..lineTo(5.6, 12)
    ..quadraticBezierTo(7.6, 12, 8, 10)
    ..cubicTo(9, 5, 7, 0, 3.5, -4)
    ..close(),
  _bent(
      Path()
        ..moveTo(5, 10.9)
        ..cubicTo(15, 12, 15.4, 5, 12, 0.6),
      2.2,
      1.6),
]);
final _catFace = _join([
  _cut(_catHead(0, 1.5, 8), _join([_oval(-5, -1.5, -2.4, 2), _oval(2.4, -1.5, 5, 2), _poly(const [Offset(-1.4, 3.4), Offset(1.4, 3.4), Offset(0, 5)])])),
  for (final side in const [-1.0, 1.0]) ...[_rod(side * 10.4, 2.6, side * 14, 1.6, 1.2), _rod(side * 10, 5.2, side * 13.6, 6, 1.2)],
]);

// Music and film.

Path _head(double x, double y) => _oval(-4.6, -3.3, 4.6, 3.3).turned(-0.35).shift(Offset(x, y));
final _quarter = _join([_head(-3, 8), _box(-0.6, -12, 1.2, 7.4, 0.6)]).turned(0.15);
final _flagged = _join([
  _head(-3, 8),
  _box(-0.6, -12, 1.2, 7.4, 0.6),
  Path()
    ..moveTo(0, -12)
    ..cubicTo(2, -6.5, 10, -5.5, 6.6, 3)
    ..cubicTo(7, -2.5, 3.5, -4.5, 0, -5)
    ..close(),
]).turned(-0.1);
final _beamed = _join([
  _head(-8, 9),
  _head(6, 6),
  _poly(const [Offset(-5.5, 8.4), Offset(-5.5, -9), Offset(10.3, -12.4), Offset(10.3, 5.4), Offset(8.5, 5.4), Offset(8.5, -7.6), Offset(-3.7, -4.9), Offset(-3.7, 8.4)]),
]);

final _clapper = _join([
  _cut(_box(-12, -2.4, 12, 11.6, 2), _join([_box(-9, 2.2, 9, 3.6), _box(-9, 6.4, 3, 7.8)])),
  // The stick, up, hinged on the left.
  _cut(_box(0, -5, 24, 0, 1.2), _join([for (final x in const [3.2, 9.4, 15.6]) _poly([Offset(x, 1), Offset(x + 3, -6), Offset(x + 6, -6), Offset(x + 3, 1)])])).turned(-0.28).shift(const Offset(-12, -3.6)),
]).turned(0.06);
final _strip = _cut(
    _box(-13, -9, 13, 9, 1.4),
    _join([
      _box(-7.6, -4.4, 7.6, 4.4, 0.8),
      for (var i = 0; i < 5; i++) ...[_box(-11 + i * 4.9, -7.6, -8.6 + i * 4.9, -5.8, 0.4), _box(-11 + i * 4.9, 5.8, -8.6 + i * 4.9, 7.6, 0.4)],
    ])).turned(-0.12);

// Things.

final _camera = _placed(
    _join([
      _cut(_join([_box(-12, -6, 12, 9, 3), _poly(const [Offset(-5, -5), Offset(-3, -9.5), Offset(3, -9.5), Offset(5, -5)])]), _join([_disc(0, 1.5, 5.2), _disc(9, -3, 1)])),
      _disc(0, 1.5, 3),
    ]),
    angle: -0.12);
final _videoCamera = _join([
  _cut(_box(-13, -3, 6, 9, 2.4), _box(-10, 0, -5, 2, 1)),
  _poly(const [Offset(7.4, 1.4), Offset(14, -2.6), Offset(14, 8.6), Offset(7.4, 4.6)]),
  _cut(_disc(-8, -7.6, 3.9), _disc(-8, -7.6, 1.4)),
  _cut(_disc(1, -7.6, 3.9), _disc(1, -7.6, 1.4)),
]);
final _photo = _placed(
    _join([
      _cut(_box(-10, -12, 10, 12, 1.4), _box(-7.6, -9.6, 7.6, 5.4)),
      _poly(const [Offset(-7.6, 5.6), Offset(-7.6, 1.6), Offset(-3, -4), Offset(0.6, 0.6), Offset(3, -1.8), Offset(7.6, 3), Offset(7.6, 5.6)]),
      _disc(3.8, -6, 1.7),
    ]),
    angle: 0.15);
final _roll = _join([
  _cut(_box(-11, -8, 1, 10, 1.4), _box(-11, -3.6, 1, -2.2)),
  _box(-7, -11.4, -3, -8),
  _cut(
      _box(2, -6, 14, 8.4),
      _join([
        for (final x in const [3.4, 7.0, 10.6])
          for (final y in const [-4.8, 5.2]) _box(x, y, x + 2, y + 2),
      ])),
]);

final _brush = _join([
  _box(-1.4, -15, 1.4, 0, 1.4),
  _box(-3, 1, 3, 4.5),
  Path()
    ..moveTo(-3, 5.5)
    ..lineTo(3, 5.5)
    ..cubicTo(5, 10, 1.5, 11, 0, 15)
    ..cubicTo(-1.5, 11, -5, 10, -3, 5.5),
]);
final _drop = Path()
  ..moveTo(0, -11)
  ..cubicTo(4, -4, 7, -1, 7, 4)
  ..cubicTo(7, 13, -7, 13, -7, 4)
  ..cubicTo(-7, -1, -4, -4, 0, -11);
final _palette = _cut(
    Path()
      ..moveTo(1, -11)
      ..cubicTo(10, -11, 14, -5, 13, 0)
      ..cubicTo(12, 4, 6, 1.5, 4.4, 4)
      ..cubicTo(3, 6.6, 7, 10, 1, 10)
      ..cubicTo(-8, 10, -13.5, 5, -13.5, -1)
      ..cubicTo(-13.5, -7, -7, -11, 1, -11),
    _join([_disc(-8.6, -0.6, 2), _disc(-5, -5.6, 2), _disc(1.4, -7, 2), _disc(7.4, -4.6, 2), _disc(-4.4, 4.8, 2.5)]));

final _hammer = _join([
  _box(-1.7, -7, 1.7, 14, 1.7),
  _poly(const [Offset(-8, -11), Offset(6, -11), Offset(6, -5.8), Offset(-2, -5.8), Offset(-8, -8)]),
  _box(6.8, -12, 9.5, -4.8),
]);
final _spanner = _cut(_join([_disc(0, -8, 6), _box(-2.2, -5, 2.2, 14, 2.2)]), _box(-2.2, -15, 2.2, -7.5));
final _screwdriver = _join([
  _cut(_box(-3.4, 1, 3.4, 15, 2.4), _join([_rod(-1.2, 4.6, -1.2, 11.6, 0.9), _rod(1.2, 4.6, 1.2, 11.6, 0.9)])),
  _box(-1.2, -11, 1.2, 1),
  _poly(const [Offset(-2.2, -11), Offset(2.2, -11), Offset(1.4, -15), Offset(-1.4, -15)]),
]);
final _gear = _cut(_join([_disc(0, 0, 8), _around(_poly(const [Offset(-2.6, -7), Offset(-1.8, -11.5), Offset(1.8, -11.5), Offset(2.6, -7)]), 8)]), _disc(0, 0, 3.4));

Path _house({required bool door}) => _cut(
    _poly(const [
      Offset(0, -12), Offset(5, -7.4), Offset(5, -11), Offset(8, -11), Offset(8, -4.7), Offset(13, 0), Offset(9.5, 0), //
      Offset(9.5, 10), Offset(-9.5, 10), Offset(-9.5, 0), Offset(-13, 0),
    ]),
    door ? _box(-2.5, 2, 2.5, 10) : _join([_box(-6, 0.5, -1.5, 5), _box(1.5, 0.5, 6, 5)]));
final _flats = _cut(
    _join([_box(-9, -13, 4, 11), _box(5, -4, 11, 11)]),
    _join([
      for (final y in const [-10.0, -5.6, -1.2]) for (final x in const [-6.6, -1.2]) _box(x, y, x + 2.8, y + 2.6),
      _box(-4, 5, -1, 11),
      for (final y in const [-1.4, 2.8]) _box(6.8, y, 9.2, y + 2.4),
    ]));

final _fork = _join([
  _box(-1.4, -3, 1.4, 14, 1.4),
  for (final x in const [-4.6, -0.9, 2.8]) _box(x, -13, x + 1.8, -3, 0.9),
  Path()..addRRect(RRect.fromLTRBAndCorners(-4.6, -5.4, 4.6, 0, bottomLeft: const Radius.circular(4.5), bottomRight: const Radius.circular(4.5))),
]);
final _spoon = _join([_oval(-4.6, -14, 4.6, -1), _box(-1.4, -3, 1.4, 14, 1.4)]);
final _pan = _join([
  Path()..addRRect(RRect.fromLTRBAndCorners(-9, -3, 9, 9, bottomLeft: const Radius.circular(4), bottomRight: const Radius.circular(4))),
  _box(-13, -1.5, -7, 1.5, 1.5),
  _box(7, -1.5, 13, 1.5, 1.5),
  _box(-10, -6.6, 10, -4.4, 1.1),
  _disc(0, -8.2, 2),
]);

/// Small ones in crosses, as on a pattern.
Path _crosses(List<String> rows) {
  const cell = 5.4, arm = 2.0, half = 0.6;
  final cross = Path()
    ..addPolygon(const [
      Offset(-half, -half), Offset(-half, -arm - half), Offset(half, -arm - half), Offset(half, -half), //
      Offset(arm + half, -half), Offset(arm + half, half), Offset(half, half), Offset(half, arm + half),
      Offset(-half, arm + half), Offset(-half, half), Offset(-arm - half, half), Offset(-arm - half, -half),
    ], true);
  final all = Path();
  for (final (y, row) in rows.indexed) {
    for (var x = 0; x < row.length; x++) {
      if (row[x] == 'x') all.addPath(cross.turned(math.pi / 4), Offset((x - 2) * cell, (y - 2) * cell));
    }
  }
  return all;
}

final _bars = _join([
  for (final (x, top) in const [(-11.6, 2.0), (-5.4, -4.0), (0.8, -1.0), (7.0, -11.0)])
    Path()..addRRect(RRect.fromLTRBAndCorners(x, top, x + 4.6, 11, topLeft: const Radius.circular(1.2), topRight: const Radius.circular(1.2))),
]);
final _graph = () {
  const points = [Offset(-7, 5.4), Offset(-2, -0.6), Offset(3, 2.4), Offset(10, -8)];
  return _join([
    _rod(-12, -11, -12, 11),
    _rod(-12, 11, 12, 11),
    for (var i = 1; i < points.length; i++) _rod(points[i - 1].dx, points[i - 1].dy, points[i].dx, points[i].dy),
    for (final p in points) _disc(p.dx, p.dy, 2.1),
  ]);
}();

/// With a piece taken out.
final _pie = _join([
  _cut(_disc(-1, 1, 11), _box(-1, -13, 13, 1)),
  Path.combine(PathOperation.intersect, _disc(1.4, -1.4, 11), _box(1.4, -15, 15, -1.4)),
]);

Path _folder({required bool page}) {
  const round = Radius.circular(2);
  return _join([
    Path()..addRRect(RRect.fromLTRBAndCorners(-13, -3.4, 13, 10.4, topRight: round, topLeft: round, bottomLeft: round, bottomRight: round)),
    // What is behind it: the back with its tab, or a page.
    page
        ? _cut(_poly(const [Offset(-8, -13), Offset(5, -13), Offset(9, -9), Offset(9, -5), Offset(-8, -5)]), _join([_box(-5, -10.4, 2, -9.2), _box(-5, -7.8, 6, -6.6)]))
        : _join([
            Path()..addRRect(RRect.fromLTRBAndCorners(-13, -10.4, -2, -5, topLeft: round, topRight: round)),
            Path()..addRRect(RRect.fromLTRBAndCorners(-13, -7.6, 13, -5, topRight: round)),
          ]),
  ]).turned(page ? 0.08 : -0.06);
}

/// Striped, and full.
final _tub = _join([
  for (final (left, right, end, low) in const [(-10.2, -6.3, -4.4, -7.2), (-4.7, -0.8, -0.6, -3.2), (0.8, 4.7, 3.2, 0.6), (6.3, 10.2, 7.2, 4.4)])
    _poly([Offset(left, -0.6), Offset(right, -0.6), Offset(end, 13), Offset(low, 13)]),
  for (final (x, y, r) in const [(-7.0, -5.4, 3.5), (-2.4, -5.6, 3.6), (2.8, -5.6, 3.6), (7.2, -5.2, 3.3), (-4.6, -9.6, 3.3), (0.6, -10.8, 3.5), (5.0, -9.2, 3.1)]) _disc(x, y, r),
]).turned(0.08);
final _ticket = _cut(_box(-13, -7, 13, 7, 1.5), _join([_disc(-13, 0, 3), _disc(13, 0, 3), for (var i = 0; i < 4; i++) _box(4.6, -5.8 + i * 3.2, 5.9, -3.8 + i * 3.2, 0.5)]));
final _television = _join([
  _cut(_box(-12, -5, 12, 10, 3), _join([_box(-9.5, -2.5, 5, 7.5, 2), _disc(8.4, 0, 1.3), _disc(8.4, 4, 1.3)])),
  _rod(-6, -12.4, 0, -5),
  _rod(6, -12.4, 0, -5),
  _box(-8.4, 9, -5.4, 12.4, 0.8),
  _box(5.4, 9, 8.4, 12.4, 0.8),
]);

Path _speech({required bool dots}) => _cut(
    _join([_box(-12, -10, 12, 6, 6), _poly(const [Offset(-9, 1), Offset(-9.6, 12), Offset(1, 5)])]),
    _join(dots ? [for (final x in const [-5.0, 0.0, 5.0]) _disc(x, -2, 1.6)] : [_box(-7, -5.8, 7, -4.2, 0.8), _box(-7, -0.8, 3, 0.8, 0.8)]));

/// Of paper: two wings with the fold between them.
final _plane = _join([
  _poly(const [Offset(14, -11), Offset(-14, -1.4), Offset(-5.6, 2.8)]),
  _poly(const [Offset(14, -11), Offset(-3.6, 4), Offset(-3.6, 11.6), Offset(0.4, 6.4)]),
  _poly(const [Offset(14, -11), Offset(2, 6.6), Offset(8.6, 9.6)]),
]);

final _rack = _join([
  for (final y in const [-12.0, -3.6, 4.8])
    _cut(_box(-11, y, 11, y + 7.2, 1.8), _join([_disc(-7.2, y + 3.6, 1.3), _disc(-3.2, y + 3.6, 1.3), _box(1.5, y + 2.9, 8, y + 4.3, 0.7)])),
]);
final _plug = _join([
  _box(-4.8, -13, -2.6, -4, 1),
  _box(2.6, -13, 4.8, -4, 1),
  Path()
    ..addRRect(RRect.fromLTRBAndCorners(-8, -5.4, 8, 5,
        topLeft: const Radius.circular(1.5), topRight: const Radius.circular(1.5), bottomLeft: const Radius.circular(7), bottomRight: const Radius.circular(7))),
  _box(-1.1, 4, 1.1, 14, 1.1),
]);
final _network = _join([
  _box(-5, -12, 5, -4, 1.5),
  _rod(0, -4, 0, 8),
  _rod(-10, 0, 10, 0),
  _rod(-10, 0, -10, 8),
  _rod(10, 0, 10, 8),
  for (final x in const [-10.0, 0.0, 10.0]) _disc(x, 8.4, 3.6),
]);

/// Arrows, each after the next in a circle.
Path _loop(int arrows, double long) {
  Offset at(double angle, double r) => Offset.fromDirection(angle, r);
  return _around(
      Path()
        ..addArc(Rect.fromCircle(center: Offset.zero, radius: 11), 0, long)
        ..arcTo(Rect.fromCircle(center: Offset.zero, radius: 7), long, -long, false)
        ..close()
        ..addPolygon([at(long, 14), at(long + 0.6, 9), at(long, 4)], true),
      arrows);
}

/// The recycling sign: arrows that bend around the corners of a triangle.
final _triangle = () {
  Path corners(double r) => _poly([for (var i = 0; i < 3; i++) Offset.fromDirection(math.pi * (i * 2 / 3 - 0.5), r)]);
  final band = _cut(Path.combine(PathOperation.intersect, corners(20), _disc(0, 0, 14.4)), corners(9.6));
  final gap = _poly(const [Offset(-1, 1.2), Offset(6.3, 1.2), Offset(6.3, 14), Offset(-1, 14)]);
  return _join([_cut(band, _around(gap, 3)), _around(_poly(const [Offset(-1.1, 1.8), Offset(4.7, 7.4), Offset(-1.1, 13)]), 3)]).shift(const Offset(0, 1.5));
}();
final _bin = _join([
  _box(-10, -9.6, 10, -7, 1),
  _cut(_box(-3.6, -12.8, 3.6, -8, 1.4), _box(-2, -11.2, 2, -8)),
  _cut(_poly(const [Offset(-8.4, -5.6), Offset(8.4, -5.6), Offset(6.8, 13), Offset(-6.8, 13)]), _join([for (final x in const [-4.2, 0.0, 4.2]) _box(x - 0.8, -2.6, x + 0.8, 10, 0.8)])),
]);

Path _page({required bool picture}) => _placed(
    _join([
      _cut(
          _poly(const [Offset(-9, -12), Offset(3, -12), Offset(3, -6), Offset(9, -6), Offset(9, 12), Offset(-9, 12)]),
          _join([
            if (picture) _box(-6, -8.5, 0, -3),
            for (final (y, right) in picture ? const [(0.0, 6.0), (3.6, 6.0), (7.2, 2.0)] : const [(-7.5, 0.0), (-3.0, 6.0), (0.6, 6.0), (4.2, 6.0), (7.8, 1.0)])
              _box(-6, y, right, y + 1.5),
          ])),
      _poly(const [Offset(4.4, -12), Offset(9, -7.4), Offset(4.4, -7.4)]),
    ]),
    angle: picture ? 0.12 : -0.15);
final _clipboard = _join([
  _cut(
      _box(-9.5, -10.5, 9.5, 13, 2),
      _join([
        _box(-5.4, -12, 5.4, -6.6, 1),
        for (final y in const [-3.0, 2.0, 7.0]) ...[_box(-6.4, y, -3.8, y + 2.6, 0.6), _box(-1.6, y + 0.6, 6.4, y + 2)],
      ])),
  _box(-4, -13, 4, -8, 1.4),
]);
final _tick = _poly(const [Offset(-6, 0.5), Offset(-3.6, -2), Offset(-1, 0.8), Offset(5, -5.4), Offset(7.2, -3), Offset(-1, 5.6)]);

// Brass.

final _trumpet = _placed(
    _join([
      _cut(_box(-9, -3.8, 6, 5, 4.4), _box(-7.2, -2, 4.2, 3.2, 2.6)),
      Path()..addRect(const Rect.fromLTRB(-15, -3.8, 5, -2)),
      _box(-16.5, -5.2, -14.4, -0.6, 0.8),
      Path()
        ..moveTo(4, -3.8)
        ..cubicTo(9, -4, 12, -5.5, 14, -10)
        ..lineTo(15.5, -10)
        ..lineTo(15.5, 4.2)
        ..lineTo(14, 4.2)
        ..cubicTo(12, -0.3, 9, -1.8, 4, -2)
        ..close(),
      for (final x in const [-5.0, -2.0, 1.0])
        Path()
          ..addRect(Rect.fromLTRB(x, -6, x + 2, 6.5))
          ..addRect(Rect.fromLTRB(x + 0.6, -8, x + 1.4, -6))
          ..addRect(Rect.fromLTRB(x - 0.2, -9.2, x + 2.2, -8)),
    ]),
    angle: -0.3);

final _trombone = _placed(
    _join([
      _cut(_box(-14, -6.4, 2, 3.8, 4.8), _box(-12.4, -4.8, 12, 2.2, 3.4)),
      Path()
        ..moveTo(0, -6.4)
        ..cubicTo(5, -6.6, 8, -8, 9.5, -11.5)
        ..lineTo(11, -11.5)
        ..lineTo(11, 0.3)
        ..lineTo(9.5, 0.3)
        ..cubicTo(8, -3.2, 5, -4.6, 0, -4.8)
        ..close(),
      _box(-9.2, -6.4, 0.5, -4.8),
      _box(-7, 6.2, 14, 7.8),
      _cut(_box(-7, 2.2, 17, 7.8, 2.7), _box(-20, 3.8, 15.4, 6.2, 1.2)),
      Path()..addRect(const Rect.fromLTRB(0, 2.2, 1.5, 7.8)),
      _box(-9, 5, -6.8, 9, 0.8),
    ]),
    angle: -0.35);

final _tuba = _placed(
    _join([
      _cut(_box(-8, -5, 9, 14, 7.5), _box(-5.4, -2.2, 4.8, 11.2, 4.8)),
      Path()
        ..moveTo(4.8, 2.6)
        ..cubicTo(4.8, -6, 2, -9, -1.5, -13)
        ..lineTo(-1.5, -14.5)
        ..lineTo(14, -14.5)
        ..lineTo(14, -13)
        ..cubicTo(10.5, -9, 9, -6, 9, 2.6)
        ..close(),
      Path()..addRect(const Rect.fromLTRB(-12, -4.6, -2, -3)),
      _box(-13.6, -6.2, -11.6, -1.4, 0.8),
      for (final x in const [-3.9, -1.2, 1.5]) _box(x, 0, x + 1.9, 8.5, 0.6),
    ]),
    angle: 0.12);

Path _middle(double r) => _disc(-2, -2, r);
final _horn = _join([
  _cut(_middle(10.5), _middle(8.5)),
  _cut(_middle(6.4), _middle(4.8)),
  Path()
    ..moveTo(1, 6.6)
    ..cubicTo(4, 8, 5, 11, 3.5, 14.5)
    ..lineTo(5, 15.5)
    ..lineTo(15.5, 5)
    ..lineTo(14.5, 3.5)
    ..cubicTo(11, 5, 8, 4, 6.6, 1)
    ..lineTo(4.6, 4.6)
    ..close(),
  // The mouthpiece and its pipe, in one line.
  _join([_box(0, -0.85, 8.3, 0.85), _box(-1.05, -2.4, 1.05, 2.4, 0.8)]).turned(0.262).shift(const Offset(-14.6, -12.4)),
]);
