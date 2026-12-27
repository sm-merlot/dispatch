import 'dart:math';

import 'word_duel.dart';

/// The rules that were chosen when a game for a table was begun, the same for
/// all who play. With the seed every app shuffles alike, so nothing else has to
/// be sent: what is hidden from the others is only not shown to them.
class Setup {
  const Setup({required this.seats, required this.seed, this.choices = const {}});

  /// For how many it is, at the most.
  final int seats, seed;

  /// By name, a number each. What a game doesn't know, or is missing, is up to
  /// the game.
  final Map<String, int> choices;

  static const fewest = 2, most = 6;
  static int newSeed() => Random.secure().nextInt(0x7ffffffe) + 1;

  bool on(String choice, {bool or = false}) => switch (choices[choice]) { null => or, final n => n != 0 };

  String get text => ['seats=$seats', 'seed=$seed', for (final MapEntry(:key, :value) in choices.entries) '$key=$value'].join(';');

  static Setup? read(String text) {
    final all = <String, int>{};
    for (final part in text.split(';')) {
      final m = RegExp(r'^([a-z]+)=(\d{1,10})$').firstMatch(part);
      if (m == null) return null;
      all[m[1]!] = int.parse(m[2]!);
    }
    final seats = all.remove('seats'), seed = all.remove('seed');
    if (seats == null || seats < fewest || seats > most || seed == null || seed < 1 || seed > 0x7fffffff) return null;
    return Setup(seats: seats, seed: seed, choices: all);
  }

  /// The same rules, dealt anew. A word duel is about one word, only older
  /// ones had a [WordDuel.count].
  Setup get again => Setup(seats: seats, seed: newSeed(), choices: {...choices}..remove(WordDuel.count));
}

/// Chance that is the same on every device and in every version: Dart doesn't
/// promise that of its own.
class Dice {
  Dice(this.state);

  /// From 1 to 2^31 - 2.
  int state;

  /// From 0 up to [below], which is small.
  int next(int below) {
    state = state * 48271 % 0x7fffffff;
    return state ~/ 7 % below;
  }

  void shuffle<T>(List<T> things) {
    for (var i = things.length - 1; i > 0; i--) {
      final j = next(i + 1);
      final t = things[i];
      things[i] = things[j];
      things[j] = t;
    }
  }
}

/// Where a game for two or more is. Like a Position it never changes. Who plays
/// is known here by their seat.
abstract class Round {
  const Round();

  int get turn;

  /// All do something at the same time, so what they do is not numbered. Then it
  /// may not matter in which order it arrives.
  bool get together => false;

  /// Something that can be said at any time. It isn't counted as a move, so it
  /// may cross with one: what comes of it must not depend on which was first.
  bool aside(String move) => false;

  /// Whether this one has something to do now.
  bool canAct(int seat) => end == null && seat == turn;

  /// Null while it goes on. No winner: a draw.
  ({int? winner})? get end;

  /// What each has, to be shown beside their name.
  List<int> get scores;

  /// Who gave up.
  Set<int> get out;

  /// Null when the rules don't allow it. Anything can be in [move].
  Round? play(int seat, String move);

  /// The game goes on without this one. At least two others are still in it.
  Round leave(int seat);
}

/// Who of those still in it has the most. Null when it is more than one.
int? leader(List<int> scores, Set<int> out) {
  final all = [for (var i = 0; i < scores.length; i++) if (!out.contains(i)) i];
  final most = all.map((i) => scores[i]).reduce(max);
  final first = all.where((i) => scores[i] == most);
  return first.length == 1 ? first.single : null;
}

/// Who sits at it, and the game once it has begun.
class GameTable {
  const GameTable(this.setup, this.seated, this.round, this._deal);

  /// [seated]: in a chat of two both sit already.
  factory GameTable.lay(Setup setup, List<String> seated, Round Function(Setup setup, int players) deal) {
    final all = GameTable(setup, seated, null, deal);
    return seated.length == setup.seats ? all._begun : all;
  }

  final Setup setup;
  final List<String> seated;
  final Round? round;
  final Round Function(Setup setup, int players) _deal;

  /// Takes a seat, and begins before all of them are taken.
  static const join = 'join', begin = 'begin';

  GameTable get _begun => GameTable(setup, seated, _deal(setup, seated.length), _deal);
  int? seatOf(String who) => switch (seated.indexOf(who)) { -1 => null, final i => i };
  bool get canBegin => round == null && seated.length >= Setup.fewest;
  bool canJoin(String who) => round == null && !seated.contains(who);

  /// Whose turn it is.
  String? get next => round == null || round!.end != null ? null : seated[round!.turn];

  /// Who the game waits for.
  List<String> get waitsFor => [if (round case final round?) for (final (i, who) in seated.indexed) if (round.canAct(i)) who];

  /// Null when it can't be done.
  GameTable? take(String who, String play) {
    final now = round;
    if (now == null) {
      if (play == join && canJoin(who)) {
        final more = GameTable(setup, [...seated, who], null, _deal);
        return more.seated.length == setup.seats ? more._begun : more;
      }
      return play == begin && canBegin && who == seated.first ? _begun : null;
    }
    final seat = seatOf(who), next = seat == null ? null : now.play(seat, play);
    return next == null ? null : GameTable(setup, seated, next, _deal);
  }

  /// Somebody gives up. Who is left then, if it is only one.
  (GameTable, {String? last}) leave(String who) {
    final now = round, seat = seatOf(who)!;
    if (now == null) return (GameTable(setup, [for (final s in seated) if (s != who) s], null, _deal), last: null);
    final left = [for (var i = 0; i < seated.length; i++) if (i != seat && !now.out.contains(i)) i];
    return left.length == 1 ? (this, last: seated[left.single]) : (GameTable(setup, seated, now.leave(seat), _deal), last: null);
  }
}
