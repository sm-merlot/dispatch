import 'dart:math';

import 'battleships.dart';
import 'chess.dart';
import 'chess_engine.dart';
import 'dots.dart';
import 'duel_words.dart';
import 'for_bots.dart';
import 'game.dart';
import 'gin.dart';
import 'last_card.dart';
import 'position.dart';
import 'rows.dart';
import 'signs.dart';
import 'table.dart';
import 'word_by_word.dart';
import 'word_duel.dart';
import 'word_list.dart';

/// All that it takes to find the computer's next move, to be sent where there
/// is time to think. [seat] is the computer's side. It never looks at what a
/// player in its place could not see.
typedef Thought = ({Position? position, Round? round, int seat, Level level, WordList? words});

/// Whether the computer has something to do now. In games where all play at the
/// same time it doesn't run ahead.
bool computerIsOn(Game game) {
  final seat = game.sideOf(Game.computer);
  if (game.level == null || seat == null || !game.turnOf(Game.computer)) return false;
  return switch (game.table?.round) {
    final WordDuel r => r.guesses[seat].length < r.guesses[1 - seat].length || !r.canAct(1 - seat),
    _ => true,
  };
}

/// The computer's next move.
String computerMove(Thought t, {Random? random, Duration time = const Duration(milliseconds: 1200)}) {
  final chance = random ?? Random();
  return switch (t) {
    (position: final Chess p, round: _, seat: _, :final level, words: _) => _chess(p, level, chance, time),
    (position: final FourInARow p, round: _, seat: _, :final level, words: _) => _four(p, level, chance, time),
    (position: final TicTacToe p, round: _, seat: _, :final level, words: _) => _threeInARow(p, level, chance),
    (position: final Battleships p, round: _, seat: _, :final level, words: _) => p.ready ? _shot(p, level, chance) : Fleet.any(chance).text,
    (position: _, round: final Dots r, seat: _, :final level, words: _) => _dots(r, level, chance),
    (position: _, round: final LastCard r, :final seat, :final level, words: _) => _lastCard(r, seat, level, chance),
    (position: _, round: final GinRummy r, :final seat, :final level, words: _) => _gin(r, seat, level, chance),
    (position: _, round: final Signs r, seat: _, level: _, words: _) => r.throws(r.signs[chance.nextInt(r.signs.length)]),
    (position: _, round: final WordDuel r, :final seat, :final level, words: _) => _duel(r, seat, level, chance),
    (position: _, round: final WordByWord r, :final seat, :final level, :final words) => _words(r, seat, level, words, chance),
    _ => throw UnsupportedError('The computer cannot play this'),
  };
}

T _any<T>(List<T> of, Random chance) => of[chance.nextInt(of.length)];

/// Those with the most of something.
List<T> _best<T>(Iterable<T> of, num Function(T) worth) {
  final all = [for (final o in of) (o, worth(o))];
  final most = all.map((a) => a.$2).reduce(max);
  return [for (final (o, n) in all) if (n == most) o];
}

String _chess(Chess p, Level level, Random chance, Duration time) {
  if (level == Level.hard) return ChessEngine(budget: time).rate(p, depth: 40, exact: false, random: chance).first.move;
  final easy = level == Level.easy;
  final all = ChessEngine().rate(p, depth: easy ? 1 : 2, calm: !easy, random: chance);
  // The better one sees, the less is left to chance.
  final off = easy ? 120 : 30;
  return _best(all, (m) => m.score + chance.nextInt(off)).first.move;
}

String _threeInARow(TicTacToe p, Level level, Random chance) {
  if (chance.nextInt(10) < const {Level.easy: 6, Level.medium: 2, Level.hard: 0}[level]!) return _any(p.allowed, chance);
  int worth(TicTacToe p) => switch (p.end) {
        (winner: null, how: _) => 0,
        // The sooner the better.
        (winner: _, how: _) => -1 - p.cells.where((c) => c == null).length,
        null => p.allowed.map((m) => -worth(p.play(m)!)).reduce(max),
      };
  return _any(_best(p.allowed, (m) => -worth(p.play(m)!)), chance);
}

String _four(FourInARow p, Level level, Random chance, Duration time) {
  final search = _FourSearch(p);
  return String.fromCharCode(97 + switch (level) {
    Level.easy => search.best(2, chance, off: 12),
    Level.medium => search.best(4, chance, off: 3),
    Level.hard => search.best(42, chance, time: time),
  });
}

/// Four in a row with a bit for each cell: seven for a column, of which the
/// uppermost stays free. The cells of a column count from below.
class _FourSearch {
  _FourSearch(FourInARow p) {
    for (final (i, who) in p.cells.indexed) {
      if (who == null) continue;
      final bit = 1 << (i % 7 * 7 + 5 - i ~/ 7);
      who == p.turn ? _mine |= bit : _theirs |= bit;
    }
  }

  int _mine = 0, _theirs = 0;
  final _watch = Stopwatch();
  Duration? _time;
  int _nodes = 0;
  bool _late = false;

  static const _won = 10000, _order = [3, 2, 4, 1, 5, 0, 6];
  static final _lines = [
    for (var x = 0; x < 7; x++)
      for (var y = 0; y < 6; y++)
        for (final (dx, dy) in const [(1, 0), (0, 1), (1, 1), (1, -1)])
          if (x + 3 * dx < 7 && y + 3 * dy < 6 && y + 3 * dy >= 0) [for (var i = 0; i < 4; i++) 1 << ((x + i * dx) * 7 + y + i * dy)].reduce((a, b) => a | b),
  ];

  static bool _wins(int b) {
    for (final way in const [1, 7, 6, 8]) {
      final two = b & (b >> way);
      if (two & (two >> (2 * way)) != 0) return true;
    }
    return false;
  }

  /// Where a piece in this column falls. Null when it is full.
  static int? _falls(int all, int column) {
    final bit = (all + (1 << (column * 7))) & (0x3f << (column * 7));
    return bit == 0 ? null : bit;
  }

  static int _count(int b) {
    var n = 0;
    for (var rest = b; rest != 0; rest &= rest - 1) {
      n++;
    }
    return n;
  }

  static int _value(int mine, int theirs) {
    var sum = 0;
    for (final line in _lines) {
      final own = mine & line, other = theirs & line;
      if (own != 0 && other != 0) continue;
      sum += const [0, 1, 4, 16, 0][_count(own)] - const [0, 1, 4, 16, 0][_count(other)];
    }
    return sum;
  }

  int best(int depth, Random chance, {int off = 0, Duration? time}) {
    _time = time;
    _watch.start();
    final all = _mine | _theirs;
    var columns = [for (final c in _order) if (_falls(all, c) != null) c];
    var found = columns.first;
    final deepest = min(depth, 42 - _count(all));
    // With chance in it, all have to be known, but only once.
    for (var d = time == null ? deepest : 1; d <= deepest; d++) {
      final scores = <int, int>{};
      var low = -_won * 2;
      for (final c in columns) {
        final mine = _mine | _falls(all, c)!;
        var score = _wins(mine) ? _won : -_search(_theirs, mine, d - 1, -_won * 2, off > 0 ? _won * 2 : -low, 1);
        if (_late) break;
        // No better than the best is all that is known of it then.
        if (off == 0 && score <= low) score = low - 1;
        scores[c] = score + (off > 0 ? chance.nextInt(off) : 0);
        low = max(low, score);
      }
      if (scores.isEmpty) break;
      columns = [...scores.keys.toList()..sort((a, b) => scores[b]! - scores[a]!), for (final c in columns) if (!scores.containsKey(c)) c];
      found = columns.first;
      if (_late || scores[found]!.abs() > _won - 100) break;
    }
    return found;
  }

  int _search(int mine, int theirs, int depth, int alpha, int beta, int ply) {
    if (_time != null && ++_nodes % 64 == 0 && _watch.elapsed > _time!) _late = true;
    if (_late) return 0;
    final all = mine | theirs;
    var low = alpha, any = false;
    for (final c in _order) {
      if (_falls(all, c) case final bit? when _wins(mine | bit)) return _won - ply;
    }
    for (final c in _order) {
      final bit = _falls(all, c);
      if (bit == null) continue;
      any = true;
      final score = depth <= 1 ? _value(mine | bit, theirs) : -_search(theirs, mine | bit, depth - 1, -beta, -low, ply + 1);
      if (score > low) low = score;
      if (low >= beta) return low;
    }
    return any ? low : 0;
  }
}

String _shot(Battleships p, Level level, Random chance) {
  const side = Fleet.side;
  final me = p.turn, other = 1 - me;
  final free = [for (var c = 0; c < side * side; c++) if (!p.shots[me].contains(c)) c];
  // Of a ship that is hit but not sunk.
  final sunk = {for (final s in p.fleets[other]!.ships) if (p.isSunk(other, s)) ...s.cells};
  final open = [for (final c in p.shots[me]) if (p.isHit(other, c) && !sunk.contains(c)) c];
  if (level == Level.easy) {
    final beside = [for (final c in free) if (open.any((o) => (o % side - c % side).abs() + (o ~/ side - c ~/ side).abs() == 1)) c];
    return Fleet.nameOf(_any(beside.isNotEmpty && chance.nextInt(4) > 0 ? beside : free, chance));
  }
  // In how many ways the ships that are left could lie on each cell.
  final missed = List.filled(side * side, false), hit = List.filled(side * side, false);
  for (final c in p.shots[me]) {
    missed[c] = true;
  }
  for (final c in open) {
    missed[c] = false;
    hit[c] = true;
  }
  final ways = List.filled(side * side, 0);
  for (final ship in p.afloat(other)) {
    for (final step in const [1, side]) {
      for (var at = 0; at < side * side; at++) {
        if ((step == 1 ? at % side : at ~/ side) + ship.size > side) continue;
        var hits = 0, fits = true;
        for (var i = 0; i < ship.size && fits; i++) {
          fits = !missed[at + i * step];
          if (hit[at + i * step]) hits++;
        }
        if (!fits || open.isNotEmpty && hits == 0) continue;
        for (var i = 0; i < ship.size; i++) {
          ways[at + i * step] += hits == 0 ? 1 : 10 * hits * hits;
        }
      }
    }
  }
  // Looking for one, half does without counting so closely.
  if (level == Level.medium && open.isEmpty) return Fleet.nameOf(_any([for (final c in free) if (ways[c] > 0) c], chance));
  return Fleet.nameOf(_any(_best(free, (c) => ways[c]), chance));
}

String _dots(Dots r, Level level, Random chance) {
  final free = [for (final (l, by) in r.lines.indexed) if (by == null) l];
  int left(Dots r, int box) => r.around(box).where((l) => r.lines[l] == null).length;
  Iterable<int> boxes(int line) => [for (var b = 0; b < r.boxes.length; b++) if (r.around(b).contains(line)) b];
  final closing = [for (final l in free) if (boxes(l).any((b) => left(r, b) == 1)) l];
  if (level == Level.easy && chance.nextInt(5) < 2) return Dots.nameOf(_any(free, chance));
  if (closing.isNotEmpty) return Dots.nameOf(_any(_best(closing, (l) => boxes(l).where((b) => left(r, b) == 1).length), chance));
  final safe = [for (final l in free) if (boxes(l).every((b) => left(r, b) > 2)) l];
  if (safe.isNotEmpty) return Dots.nameOf(_any(safe, chance));
  if (level != Level.hard) return Dots.nameOf(_any(free, chance));
  // Something has to be given away: as little as possible.
  int given(int line) {
    var now = r.play(r.turn, Dots.nameOf(line))!, boxes = 0;
    while (now.end == null) {
      final next = [for (var b = 0; b < now.boxes.length; b++) if (left(now, b) == 1) b].firstOrNull;
      if (next == null) break;
      final before = now.boxes.where((b) => b != null).length;
      now = now.play(now.turn, Dots.nameOf(now.around(next).firstWhere((l) => now.lines[l] == null)))!;
      boxes += now.boxes.where((b) => b != null).length - before;
    }
    return boxes;
  }

  return Dots.nameOf(_any(_best(free, (l) => -given(l)), chance));
}

String _lastCard(LastCard r, int seat, Level level, Random chance) {
  final hand = r.hands[seat], easy = level == Level.easy, hard = level == Level.hard;
  if (r.catchable case final who? when who != seat && !r.said && chance.nextInt(10) < (easy ? 2 : hard ? 10 : 6)) return LastCard.catchOut(who);
  final fits = [for (final c in {...hand}) if (r.fits(c)) c];
  if (fits.isEmpty) return r.due > 0 ? LastCard.take : r.drawn != null ? LastCard.keep : LastCard.draw;
  int count(String color) => hand.where((c) => c[0] == color).length;
  final few = r.hands[1 - seat].length <= 2;
  int worth(String card) {
    final slows = 'SRDF'.contains(card[1]);
    // A wild one goes with everything, so it is kept for later.
    if (LastCard.wild(card)) return few && slows ? 40 : -20;
    return (few && slows ? 30 : 0) + count(card[0]) + (hard ? LastCard.worth(card) ~/ 5 : 0);
  }

  final card = _any(easy ? fits : _best(fits, worth), chance);
  final color = LastCard.wild(card) ? _any(_best(LastCard.colors, count), chance) : null;
  final calls = r.asksToCall && hand.length == 2 && chance.nextInt(10) < (easy ? 5 : hard ? 10 : 8);
  return LastCard.put(card, color: color, call: calls);
}

String _gin(GinRummy r, int seat, Level level, Random chance) {
  final hand = r.hands[seat], drew = r.drew, easy = level == Level.easy;
  int left(Iterable<int> cards) => GinRummy.sum(GinRummy.sorted([...cards]).rest);
  if (drew == null) {
    final up = r.pile.last, all = [...hand, up];
    final fits = !GinRummy.sorted(all).rest.contains(up);
    final less = left(hand) - [for (final c in hand) left(all.where((o) => o != c))].reduce(min);
    final takes = easy ? fits && chance.nextInt(4) > 0 || chance.nextInt(6) == 0 : fits && less > 0 || less >= (level == Level.hard ? 7 : 4);
    return takes ? GinRummy.take : r.offered > 0 ? GinRummy.pass : GinRummy.draw;
  }
  final drops = [for (final c in hand) if (c != drew.taken) (card: c, left: left(hand.where((o) => o != c)))]..sort((a, b) => a.left - b.left);
  // Cards that could still become something are worth keeping.
  int hopes(int card) => hand.where((o) => o != card && (o % 13 == card % 13 || o ~/ 13 == card ~/ 13 && (o - card).abs() <= 2)).length;
  final pick = easy ? _any(drops.take(3).toList(), chance) : _best(drops, (d) => -d.left * 2 - hopes(d.card) * (level == Level.hard ? 3 : 1)).first;
  final knocks = r.canKnock(pick.card) && (pick.left == 0 || !easy || chance.nextInt(3) > 0);
  return knocks ? GinRummy.knock(pick.card) : GinRummy.drop(pick.card);
}

String _duel(WordDuel r, int seat, Level level, Random chance) {
  final before = r.guesses[seat], all = duelWords(r.letters);
  final known = [for (final g in before) (g, WordDuel.marks(r.word, g).join())];
  bool could(String word, Iterable<(String, String)> known) => !before.contains(word) && known.every((k) => WordDuel.marks(word, k.$1).join() == k.$2);
  final able = [for (final w in all) if (could(w, known)) w];
  // Easily forgets something, where the rules let it.
  if (level == Level.easy && known.length > 1 && !r.setup.on(WordDuel.strict)) {
    return r.says(_any([for (final w in all) if (could(w, known.skip(known.length - 1))) w], chance));
  }
  if (level != Level.hard || able.length < 3 || known.isEmpty) return r.says(_any(able, chance));
  // The one after which the fewest are left, on the average.
  final tries = ([...able]..shuffle(chance)).take(60).toList(), some = ([...able]..shuffle(chance)).take(200).toList();
  int groups(String guess) => {for (final w in some) WordDuel.marks(w, guess).join()}.length;
  return r.says(_any(_best(tries, groups), chance));
}

String _words(WordByWord r, int seat, Level level, WordList? words, Random chance) {
  final found = wordsToLay(r, seat, chance, most: level == Level.hard ? 200 : 30, list: words)..sort((a, b) => b.points - a.points);
  if (found.isEmpty) {
    final rack = r.racks[seat];
    return r.bag.length >= rack.length ? WordByWord.swap(rack) : WordByWord.pass;
  }
  return found[switch (level) { Level.hard => 0, Level.medium => found.length ~/ 4, Level.easy => found.length * 3 ~/ 4 }].move;
}
