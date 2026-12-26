import 'dart:math';

import 'guessing.dart' show showWord;
import 'position.dart';

/// Of [Fleet.side] by [Fleet.side] cells, as they are read. [cells] are those
/// it is on.
class Ship {
  const Ship(this.at, this.size, {required this.down});
  final int at, size;

  /// From top to bottom, or else from left to right.
  final bool down;

  List<int> get cells => [for (var i = 0; i < size; i++) at + i * (down ? Fleet.side : 1)];

  int get column => at % Fleet.side;
  int get row => at ~/ Fleet.side;

  bool get fits => (down ? row : column) + size <= Fleet.side;

  /// Its first cell and which way it goes: 'c5h', 'a1v'.
  String get text => '${Fleet.nameOf(at)}${down ? 'v' : 'h'}';
}

/// The ships of one player, one for each of [sizes].
class Fleet {
  const Fleet(this.ships);
  final List<Ship> ships;

  static const side = 8;
  static const sizes = [4, 3, 3, 2, 2];

  static String nameOf(int cell) => '${String.fromCharCode(97 + cell % side)}${cell ~/ side + 1}';

  static int? cellOf(String name) {
    if (name.length != 2) return null;
    final x = name.codeUnitAt(0) - 97, y = name.codeUnitAt(1) - 49;
    return x < 0 || y < 0 || x >= side || y >= side ? null : y * side + x;
  }

  Set<int> get cells => {for (final s in ships) ...s.cells};

  /// None on top of another, or partly outside.
  bool get sound => ships.every((s) => s.fits) && cells.length == ships.fold(0, (n, s) => n + s.size);

  Ship? on(int cell) => ships.where((s) => s.cells.contains(cell)).firstOrNull;

  /// 'a1h.c3v', in the order of [sizes].
  String get text => ships.map((s) => s.text).join('.');

  /// As it is in a message: hidden, or from an agent also as it is.
  static Fleet? read(String said) => _parse(said) ?? _parse(showWord(said) ?? '');

  static Fleet? _parse(String text) {
    final parts = text.split('.');
    if (parts.length != sizes.length) return null;
    final ships = <Ship>[];
    for (final (i, p) in parts.indexed) {
      final at = p.length == 3 ? cellOf(p.substring(0, 2)) : null;
      if (at == null || p[2] != 'h' && p[2] != 'v') return null;
      ships.add(Ship(at, sizes[i], down: p[2] == 'v'));
    }
    final fleet = Fleet(ships);
    return fleet.sound ? fleet : null;
  }

  /// Somewhere, with water between them.
  static Fleet any([Random? random]) {
    final r = random ?? Random();
    while (true) {
      final ships = <Ship>[];
      final taken = <int>{};
      for (final size in sizes) {
        final free = [
          for (var at = 0; at < side * side; at++)
            for (final down in const [true, false])
              if (Ship(at, size, down: down) case final s when s.fits && !s.cells.any(taken.contains)) s,
        ];
        if (free.isEmpty) break;
        final ship = free[r.nextInt(free.length)];
        ships.add(ship);
        for (final c in ship.cells) {
          for (var y = max(0, c ~/ side - 1); y <= min(side - 1, c ~/ side + 1); y++) {
            for (var x = max(0, c % side - 1); x <= min(side - 1, c % side + 1); x++) {
              taken.add(y * side + x);
            }
          }
        }
      }
      if (ships.length == sizes.length) return Fleet(ships);
    }
  }
}

/// Battleships. Player 1 asked for the game, with a fleet. The first move is
/// player 0's fleet, and then player 1 shoots first.
class Battleships extends Position {
  Battleships(Fleet fleet) : this._([null, fleet], const [[], []], 0);
  Battleships._(this.fleets, this.shots, this.turn);

  /// Of each player.
  final List<Fleet?> fleets;

  /// The cells each player shot at, the last one at the end.
  final List<List<int>> shots;

  @override
  final int turn;

  /// Both have their ships in the water.
  bool get ready => fleets[0] != null;

  bool isHit(int player, int cell) => shots[1 - player].contains(cell) && fleets[player]!.on(cell) != null;
  bool isSunk(int player, Ship ship) => ship.cells.every(shots[1 - player].contains);

  /// The ships of [player] that are still there.
  List<Ship> afloat(int player) => [for (final s in fleets[player]!.ships) if (!isSunk(player, s)) s];

  /// What the last shot did, by the one who isn't to move now.
  ({int cell, bool hit, bool sunk})? get last {
    final by = 1 - turn;
    if (shots[by].isEmpty) return null;
    final cell = shots[by].last, ship = fleets[1 - by]!.on(cell);
    return (cell: cell, hit: ship != null, sunk: ship != null && isSunk(1 - by, ship));
  }

  @override
  late final End? end = !ready
      ? null
      : afloat(0).isEmpty
          ? (winner: 1, how: '')
          : afloat(1).isEmpty
              ? (winner: 0, how: '')
              : null;

  @override
  List<String> get allowed => !ready
      ? [Fleet.any().text]
      : [if (end == null) for (var i = 0; i < Fleet.side * Fleet.side; i++) if (!shots[turn].contains(i)) Fleet.nameOf(i)];

  @override
  Battleships? play(String move) {
    if (!ready) {
      final fleet = Fleet.read(move);
      return fleet == null ? null : Battleships._([fleet, fleets[1]], shots, 1);
    }
    final cell = Fleet.cellOf(move);
    if (end != null || cell == null || shots[turn].contains(cell)) return null;
    return Battleships._(fleets, [for (final (who, s) in shots.indexed) who == turn ? [...s, cell] : s], 1 - turn);
  }

  /// The sea of [player] in letters: to others only what was shot at.
  List<String> lines(int player, {required bool own}) => [
        '  a b c d e f g h',
        for (var y = 0; y < Fleet.side; y++)
          '${y + 1} ${[
            for (var x = 0; x < Fleet.side; x++)
              switch ((fleets[player]!.on(y * Fleet.side + x), shots[1 - player].contains(y * Fleet.side + x))) {
                (final ship?, true) => isSunk(player, ship) ? '#' : 'X',
                (null, true) => 'o',
                (_?, false) when own => 'S',
                _ => '.',
              },
          ].join(' ')}',
      ];
}
