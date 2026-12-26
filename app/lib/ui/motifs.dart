import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'looks.dart' show Pattern;

/// Something small on a background, around its middle and about 28 across: what
/// is filled, and what is only a line.
typedef Drawing = ({Path? full, Path? line});

/// What a motif is made of, one after the other. Null for those that
/// [ChatBackground] draws by itself. Kept: working out the shapes takes a while.
List<Drawing>? drawingsOf(Pattern pattern) => _made[pattern] ??= switch (pattern) {
      Pattern.trees => [_full(_fir(1)), _full(_roundTree), _full(_join([_fir(0.72).shift(const Offset(-6, 3.4)), _fir(0.95).shift(const Offset(5, 0))])), _full(_poplar)],
      Pattern.leaves => [_leaf, _sprig, _full(_oakLeaf), _full(_ginkgo)],
      Pattern.flowers => [_full(_blossom), _full(_tulip), _full(_daisy)],
      Pattern.hearts => [
          _full(_heart(1.2)),
          _line(_heart(1)),
          _full(_join([_heart(0.8).shift(const Offset(-5, 3)), _heart(0.55).shift(const Offset(7, -5))])),
          _full(_heart(0.8)),
          _full(_shotHeart),
        ],
      Pattern.stars => [_full(_sparkle(10)), _full(_sparkle(6)), _full(_star(9, 4)), _full(_sparkle(7)), _shootingStar, _full(_sparkle(5.5))],
      Pattern.moons => [_full(_crescent), _full(_disc(0, 0, 1.6)), _full(_planet), _full(_disc(0, 0, 2.4)), _full(_fullMoon), _full(_sparkle(6))],
      Pattern.clouds => [_full(_cloud), _full(_sunAndCloud), _full(_longCloud)],
      Pattern.snow => [_line(_flake(const [(-7.5, 3.5)])), _line(_flake(const [(-4.5, 2.6), (-8, 3.4)])), _full(_snowman), _flakeWithDots],
      Pattern.paws => [_full(_paw), _full(_bone.turned(-0.6)), _full(_paw.turned(0.5)), _full(_bowl)],
      Pattern.fish => [_full(_fish), _whale, _full(_shell), _full(_mirrored(_fish)), _full(_starfish)],
      Pattern.birds => [_full(_songbird), _full(_gull), _full(_owl), _full(_mirrored(_songbird)), _full(_duck)],
      Pattern.cameras => [_full(_camera), _full(_videoCamera), _full(_photo), _full(_roll)],
      Pattern.paint => [_full(_brush.turned(0.5)), _full(_drop), _full(_palette)],
      Pattern.tools => [_full(_hammer.turned(0.6)), _full(_spanner.turned(-0.6)), _full(_gear), _full(_screwdriver.turned(0.5))],
      Pattern.houses => [_full(_house(door: true)), _full(_house(door: false)), _full(_flats)],
      Pattern.recycle => [_full(_loop(3, 1.15)), _full(_triangle), _full(_bin), _full(_loop(2, 2.1))],
      Pattern.brass => [_full(_trumpet), _full(_trombone), _full(_tuba), _full(_horn), _full(_mirrored(_trumpet)), _full(_mirrored(_trombone)), _full(_mirrored(_tuba)), _full(_mirrored(_horn))],
      Pattern.documents => [_full(_page(picture: false)), _full(_page(picture: true)), _full(_clipboard)],
      Pattern.ticks => [_full(_cut(_disc(0, 0, 11), _tick)), _full(_tick), _full(_cut(_box(-10, -10, 10, 10, 3), _tick))],
      _ => null,
    };
final _made = <Pattern, List<Drawing>?>{};

Drawing _full(Path path) => (full: path, line: null);
Drawing _line(Path path) => (full: null, line: path);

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

Path _strip(Offset from, Offset to) => Path()
  ..moveTo(from.dx, from.dy)
  ..lineTo(to.dx, to.dy);

/// The same a few times around the middle.
Path _around(Path path, int times) => _join([for (var i = 0; i < times; i++) _placed(path, angle: math.pi * 2 / times * i)]);

// Trees, leaves and flowers.

Path _fir(double scale) => _placed(
    _join([
      _box(-1.6, 9, 1.6, 14),
      for (final (top, wide) in const [(-14.0, 6.0), (-8.0, 8.5), (-1.5, 11.0)]) _poly([Offset(0, top), Offset(wide, top + 11), Offset(-wide, top + 11)]),
    ]),
    scale: scale);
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
final Drawing _leaf = (full: _blade(24, 13).shift(const Offset(0, 10)).turned(0.6), line: _strip(const Offset(0, -5), const Offset(0, 15)).turned(0.6));
final Drawing _sprig = (
  full: _join([
    _blade(10, 6).shift(const Offset(0, -5)),
    for (final y in const [-4.0, 2.0, 8.0])
      for (final side in const [-1.0, 1.0]) _placed(_blade(11, 6), angle: side * 1.05).shift(Offset(0, y)),
  ]).turned(-0.4),
  line: _strip(const Offset(0, -6), const Offset(0, 15)).turned(-0.4),
);
final _oakLeaf = _placed(
    _cut(
      _join([
        _oval(-4, -14, 4, 9),
        for (final (y, x, r) in const [(-7.5, 4.0, 3.4), (-1.0, 5.4, 3.9), (5.5, 4.0, 3.4)]) ...[_disc(x, y, r), _disc(-x, y, r)],
        _box(-0.9, 7, 0.9, 15),
      ]),
      _box(-0.6, -9, 0.6, 7),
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
  _box(-0.9, -1, 0.9, 14),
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
final _shotHeart = _placed(
    _join([
      _cut(_heart(1.15), _box(-20, -1.9, 20, 1.9)),
      _box(-15, -0.7, 12, 0.7),
      _poly(const [Offset(11, -3.6), Offset(16, 0), Offset(11, 3.6)]),
      _poly(const [Offset(-16, -3.4), Offset(-12.6, -3.4), Offset(-10.6, 0), Offset(-12.6, 3.4), Offset(-16, 3.4), Offset(-14, 0)]),
    ]),
    angle: -0.35);

Path _sparkle(double r) => _star(r, r * 0.31, points: 4);
Path _star(double r, double inner, {int points = 5}) =>
    _poly([for (var i = 0; i < points * 2; i++) Offset.fromDirection(math.pi * (i / points - 0.5), i.isEven ? r : inner)]);
final Drawing _shootingStar = (
  full: _placed(_star(6.5, 2.9), angle: 0.3).shift(const Offset(6, -5)),
  line: Path()
    ..moveTo(-1, -2.5)
    ..lineTo(-10, 3)
    ..moveTo(1.5, 1.5)
    ..lineTo(-10, 9.5)
    ..moveTo(6, 3.5)
    ..lineTo(-1, 9.5),
);

final _crescent = _placed(_cut(_disc(0, 0, 10), _disc(5, -2, 8.5)), angle: -0.4);
final _fullMoon = _cut(_disc(0, 0, 9), _join([_disc(-3, -3, 2.3), _disc(3.6, 0.6, 1.7), _disc(-1.6, 4.6, 1.4), _disc(3, -5, 1)]));
final _planet = _placed(
    _join([
      _cut(_disc(0, 0, 7.5), _cut(_oval(-14.4, -5.4, 14.4, 5.4), _join([_oval(-10, -1.6, 10, 1.6), _box(-15, -15, 15, 0)]))),
      _cut(_oval(-14, -4.2, 14, 4.2), _oval(-11.4, -2.4, 11.4, 2.4)),
    ]),
    angle: -0.35);

final _cloud = _join([_oval(-14, -3, -3, 7), _oval(-8, -9, 6, 6), _oval(2, -4, 14, 7), _box(-9, 0, 9, 7)]);
final _longCloud = _join([_box(-15, 0, 15, 5.5, 2.7), _oval(-9, -5, 2, 5), _oval(-1, -3, 9, 5)]);
final _sunAndCloud = () {
  final cloud = _placed(_cloud, scale: 0.85).shift(const Offset(-2, 4));
  final sun = _join([_disc(0, 0, 5), _around(_box(-0.8, -10, 0.8, -6.6, 0.8), 8)]).shift(const Offset(6, -5));
  // A little air between them.
  return _join([_cut(sun, _placed(_cloud, scale: 1.02).shift(const Offset(-2, 3.6))), cloud]);
}();

/// Six arms, with twigs at a height, so far to the side.
Path _flake(List<(double, double)> twigs) {
  final flake = Path();
  for (var arm = 0; arm < 6; arm++) {
    final one = Path()
      ..moveTo(0, -1.5)
      ..lineTo(0, -12);
    for (final (y, side) in twigs) {
      one
        ..moveTo(-side, y - side)
        ..lineTo(0, y)
        ..lineTo(side, y - side);
    }
    flake.addPath(_placed(one, angle: math.pi / 3 * arm), Offset.zero);
  }
  return flake;
}

final Drawing _flakeWithDots = (
  full: _around(_disc(0, -11, 1.7), 6),
  line: _flake(const [(-3, 2.6)])..addPolygon([for (var i = 0; i < 6; i++) Offset.fromDirection(math.pi / 3 * i, 4)], true),
);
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
  _cut(_poly(const [Offset(-9.5, -1.6), Offset(9.5, -1.6), Offset(12.5, 9), Offset(-12.5, 9)]), _placed(_bone, scale: 0.42).shift(const Offset(0, 4))),
]);

final _fish = _cut(
    Path()
      ..moveTo(-12, 0)
      ..quadraticBezierTo(-3, -9, 6, 0)
      ..lineTo(12, -5)
      ..lineTo(12, 5)
      ..lineTo(6, 0)
      ..quadraticBezierTo(-3, 9, -12, 0),
    _disc(-7, -1.2, 1));
final Drawing _whale = (
  full: _cut(
      _join([
        Path()
          ..moveTo(-14, 2)
          ..cubicTo(-14, -8, 2, -9, 6, -1)
          ..cubicTo(7.5, 2, 9.6, 1, 10, -3)
          ..lineTo(12.4, -3)
          ..cubicTo(13, 5, 8, 9, 0, 9)
          ..cubicTo(-9, 9, -14, 7, -14, 2),
        _poly(const [Offset(11.2, -2), Offset(6, -7.4), Offset(11, -6.6), Offset(16, -8.4), Offset(13, -2.4)]),
      ]),
      _disc(-9, 1.6, 1)),
  line: Path()
    ..moveTo(-6, -7.5)
    ..lineTo(-6, -10.5)
    ..quadraticBezierTo(-7, -14, -10, -12.5)
    ..moveTo(-6, -10.5)
    ..quadraticBezierTo(-5, -14, -2, -12.5),
);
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
    _join([_around(_box(-2.6, -12.5, 2.6, 0, 2.6), 5), _star(9.5, 5.2)]),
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
    _join([_oval(-8, -10, 8, 12), _poly(const [Offset(-8, -13), Offset(0, -8.6), Offset(-7.6, -3)]), _poly(const [Offset(8, -13), Offset(0, -8.6), Offset(7.6, -3)])]),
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
        ..cubicTo(9, 9, 12, 2, 9, -3)
        ..close(),
    ]),
    _join([
      _disc(7.2, -7.4, 0.9),
      Path()
        ..moveTo(-6, 2)
        ..quadraticBezierTo(-1, 7.6, 4, 2)
        ..quadraticBezierTo(-1, 5.6, -6, 2),
    ]));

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
  _box(-1.7, -7, 1.7, 14, 1.5),
  _poly(const [Offset(-8, -11), Offset(6, -11), Offset(6, -5.8), Offset(-2, -5.8), Offset(-8, -8)]),
  _box(6.8, -12, 9.5, -4.8),
]);
final _spanner = _cut(_join([_disc(0, -8, 6), _box(-2.2, -5, 2.2, 14, 2.2)]), _box(-2.2, -15, 2.2, -7.5));
final _screwdriver = _join([
  _cut(_box(-3.4, 1, 3.4, 15, 2.4), _join([_box(-1.6, 4, -0.8, 12), _box(0.8, 4, 1.6, 12)])),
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
  final gap = _poly(const [Offset(-0.5, 1), Offset(2.6, 1), Offset(8, 7.4), Offset(2.6, 14), Offset(-0.5, 14)]);
  return _join([_cut(band, _around(gap, 3)), _around(_poly(const [Offset(-0.6, 1.6), Offset(5.4, 7.4), Offset(-0.6, 13.2)]), 3)]).shift(const Offset(0, 1.5));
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
