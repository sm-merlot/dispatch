import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'battleships.dart';
import 'chess.dart';
import 'dots.dart';
import 'for_bots.dart';
import 'guessing.dart';
import 'know.dart';
import 'position.dart';
import 'rows.dart';
import 'signs.dart';
import 'table.dart';
import 'word_by_word.dart';
import 'word_duel.dart';
import '../words/tr.dart';

enum GameKind {
  ticTacToe('ttt', 'Tic-tac-toe'),
  fourInARow('four', 'Four in a row'),
  chess('chess', 'Chess'),
  battleships('ships', 'Battleships'),
  drawing('draw', 'Draw and guess'),
  know('know', 'How well do you know me?'),
  words('words', 'Word by word'),
  dots('dots', 'Connect the dots'),
  duel('duel', 'Word duel'),
  signs('signs', 'Rock, paper, scissors');

  const GameKind(this.id, this.english);
  final String id, english;
  String get title => tr(english);

  /// Another number whenever the same moves lead to something else, or there are
  /// new ones: only apps with the same can play together. Goes along with who
  /// asks for a game, unless it is 1.
  int get rules => this == drawing || this == signs ? 2 : 1;

  /// After its name, which can be a question.
  String get colon => english.endsWith('?') ? ' ' : ': ';

  /// Whether an agent can play it: it has no eyes for a drawing, and could read
  /// an answer.
  bool get forBots => this != drawing && this != know;

  static const quick = [ticTacToe, fourInARow, dots, signs];
  static const boards = [chess, battleships];
  static const ofWords = [words, duel];
  static const guesses = [drawing, know];

  /// The questions of [know] are being written again. Those that go on can be
  /// played to the end.
  bool get offered => showAll || this != know;
  @visibleForTesting
  static bool showAll = false;

  /// For two or more, with rules that are chosen at the start.
  bool get atTable => mostSeats > 0;
  int get mostSeats => switch (this) { words || dots => 4, duel || drawing => 6, signs => Setup.most, _ => 0 };

  /// Short enough for a match of several. The others have rounds of their own,
  /// or take long.
  bool get inMatches => const [ticTacToe, fourInARow, chess, battleships, dots, duel].contains(this);

  Round _deal(Setup setup, int players) => switch (this) {
        words => WordByWord.deal(setup, players),
        dots => Dots.deal(setup, players),
        duel => WordDuel.deal(setup, players),
        drawing => Drawings.deal(setup, players),
        _ => Signs.deal(setup, players),
      };

  /// How one on a board begins. Null for the others.
  Position? start(GameMessage first) => switch (this) {
        ticTacToe => TicTacToe(),
        fourInARow => FourInARow(),
        chess => Chess(),
        battleships => Battleships(Fleet.read(first.word!)!),
        drawing || know || words || dots || duel || signs => null,
      };
}

/// How well the computer plays.
enum Level {
  easy('Easy'),
  medium('Medium'),
  hard('Hard');

  const Level(this.english);
  final String english;
  String get title => tr(english);
}

/// Something about a game, in an ordinary message, so it is encrypted and kept
/// like all others. The first line is for people, the second for the app:
///
///     🎮 Four in a row, who dares?
///     game: four, id: 1f3a9c02
///
/// What one does in it has another sign, and isn't shown in the chat but on the
/// board:
///
///     🕹 Four in a row: move 5
///     game: four, id: 1f3a9c02, move: 5, play: d
///
/// The one that ends it is shown again, with `over`. An agent gets more lines,
/// with how to answer: see [Game.howTo]. Which of them count is up
/// to [Game.all].
class GameMessage {
  const GameMessage({required this.kind, required this.id, this.move, this.play, this.over = false, this.after, this.word, this.match = 1, this.rules = 1, this.level, this.computerBegins = false, this.byComputer = false});
  final GameKind kind;

  /// Of the game, not the message.
  final String id;

  /// The first is 1. Null in the message that starts a game.
  final int? move;
  final String? play;
  final bool over;

  /// The game that this one follows: it is a rematch.
  final String? after;

  /// To be guessed, or the ships of who asks, or the questions, hidden from a
  /// quick look.
  final String? word;

  /// It is the first of a match of so many: see [Match].
  final int match;

  /// Of the app that asks: see [GameKind.rules].
  final int rules;

  /// It is against the computer, and who has the first move on a board. The
  /// computer's moves are sent by the user's own app.
  final Level? level;
  final bool computerBegins, byComputer;

  static const shown = '🎮 ', hidden = '🕹 ';

  /// Gives up, and asks for a draw or agrees to it.
  static const resign = 'resign', draw = 'draw';

  /// Not a move in any game: reminds an agent that it is on.
  static const remind = 'go';

  static final _random = Random.secure();
  static String newId() => [for (var i = 0; i < 4; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();

  /// [words]: how it ended, for the one that ends it.
  String text([String words = '']) => '${move == null || over ? shown : hidden}${kind.english}'
      '${words.isNotEmpty ? '${kind.colon}$words' : move == null ? kind == GameKind.know ? '' : ', who dares?' : '${kind.colon}move $move'}\n'
      '${[
        'game: ${kind.id}', 'id: $id', //
        if (move != null) 'move: $move',
        if (play != null) 'play: $play',
        if (over) 'over: yes',
        if (after != null) 'after: $after',
        if (word != null) 'word: $word',
        if (match != 1) 'match: $match',
        if (rules != 1) 'rules: $rules',
        if (level != null) 'computer: ${level!.name}',
        if (computerBegins) 'begins: computer',
        if (byComputer) 'by: computer',
      ].join(', ')}';

  /// The first line of a message, in the user's language. Null when it is not
  /// about a game.
  static String? saidIn(String line) {
    if (!line.startsWith(shown) && !line.startsWith(hidden)) return null;
    final said = line.substring(shown.length);
    final kind = GameKind.values.where((k) => said.startsWith(k.english)).firstOrNull;
    if (kind == null) return null;
    final rest = said.substring(kind.english.length);
    if (rest == ', who dares?') return '$shown${tr('{0}, who\'s in?', [kind.title])}';
    if (rest.isEmpty || !rest.startsWith(kind.colon)) return '$shown${kind.title}$rest';
    final how = rest.substring(kind.colon.length);
    for (final known in const ['I got it, it\'s {0}! 🎉', 'it was {0}', 'move {0}']) {
      final [before, after] = known.split('{0}');
      if (how.length > before.length + after.length && how.startsWith(before) && how.endsWith(after)) {
        return '$shown${kind.title}${kind.colon}${tr(known, [how.substring(before.length, how.length - after.length)])}';
      }
    }
    return '$shown${kind.title}${kind.colon}${trKnown(how)}';
  }

  /// The line for people, of a game that this app doesn't have: no longer, or
  /// not yet.
  static String? ofUnknown(String body) {
    final lines = body.split('\n');
    return body.startsWith(shown) && lines.length > 1 && lines[1].startsWith('game: ') && parse(body) == null ? lines.first : null;
  }

  static final _part = RegExp(r'^(\w+): ([^\s,]+)$');

  static GameMessage? parse(String body) {
    if (!body.startsWith(shown) && !body.startsWith(hidden)) return null;
    final lines = body.trimRight().split('\n');
    if (lines.length < 2) return null;
    final said = <String, String>{};
    for (final part in lines[1].split(', ')) {
      final m = _part.firstMatch(part);
      if (m == null) return null;
      said[m[1]!] = m[2]!;
    }
    final kind = GameKind.values.where((k) => k.id == said['game']).firstOrNull;
    final id = said['id'], move = int.tryParse(said['move'] ?? '');
    if (kind == null || id == null || said.containsKey('move') != said.containsKey('play') || said.containsKey('move') && move == null) return null;
    return GameMessage(kind: kind, id: id, move: move, play: said['play'], over: said['over'] == 'yes', after: said['after'], word: said['word'], match: (int.tryParse(said['match'] ?? '') ?? 1).clamp(1, Match.most), rules: int.tryParse(said['rules'] ?? '') ?? 1,
        level: Level.values.where((l) => l.name == said['computer']).firstOrNull, computerBegins: said['begins'] == 'computer', byComputer: said['by'] == 'computer');
  }
}

/// How a game ended: [winner] is an address, null when nobody won.
typedef Ending = ({String? winner, String how});

/// A game as it is now, from all that was said about it.
class Game {
  Game._(this.first, this.by, this.other, this.at)
      : position = first.kind.start(first),
        know = first.kind == GameKind.know ? Know.start(first.word) : null,
        table = first.kind.atTable ? GameTable.lay(Setup.read(showWord(first.word!)!)!, [by, if (other != null && other != by) other], first.kind._deal) : null;

  /// In place of an address.
  static const computer = 'computer';

  final GameMessage first;
  Level? get level => first.level;
  GameKind get kind => first.kind;
  String get id => first.id;

  /// Who asked for it. The other one begins. In a group that is who plays
  /// first; until then it is null.
  final String by;
  String? other;

  /// When something last happened.
  DateTime at;
  int moves = 0;

  /// For two on a board.
  Position? position;
  Know? know;
  GameTable? table;

  /// Who asked for a draw, until the next move.
  String? offers;
  Ending? ending;

  bool get over => ending != null;

  /// Begun by an app with other rules, so what is done in it can't be followed:
  /// this one has to be updated, or the game is from before it was.
  bool get tooNew => first.rules > kind.rules;
  bool get tooOld => first.rules < kind.rules;

  /// 0 for who begins, or their seat at a table.
  int? sideOf(String who) => table != null ? table!.seatOf(who) : who == other ? 0 : who == by ? 1 : null;
  String? playerOf(int side) => table != null ? table!.seated.elementAtOrNull(side) : side == 0 ? other : by;

  /// The addresses of all who play.
  List<String> get players => table?.seated ?? [by, if (other != null && other != by) other!];

  /// Whether [who] can do something now.
  bool turnOf(String who) {
    if (over || tooNew || tooOld) return false;
    if (table case final now?) return now.round == null ? now.canJoin(who) : now.waitsFor.contains(who);
    if (know case final now?) return (sideOf(who) != null || other == null) && !now.said.containsKey(sideOf(who) ?? 0);
    return position!.turn == 0 ? who == other || other == null && who != by : who == by;
  }

  /// For an agent, which has no board to look at: how it stands, and how to
  /// play. Its answer is a message like any other of a game.
  String get howTo {
    // An agent never asks for a game, so it sits at the second seat.
    if (table != null) return tableHowTo(this, 1);
    final now = position!;
    if (over) return '\n(The game is over. There is nothing to answer.)';
    // Only who doesn't read this can have asked for a draw, also out of turn.
    final offered = offers != null, turn = !offered || !turnOf(offers!);
    final board = switch (now) {
      final Chess c => [
          for (var y = 0; y < 8; y++) '${8 - y} ${[for (final p in c.board.skip(y * 8).take(8)) p.isEmpty ? '.' : p].join(' ')}',
          '  a b c d e f g h',
          'White has the capitals. You are ${now.turn == 0 ? 'white' : 'black'}.',
        ],
      final Rows r => [
          for (var y = 0; y < r.height; y++) [for (var x = 0; x < r.width; x++) const {0: 'x', 1: 'o'}[r.at(x, y)] ?? '.'].join(' '),
          r is FourInARow ? 'a b c d e f g' : 'The cells go from 1 to 9, as you read them.',
          'You are ${now.turn == 0 ? 'x' : 'o'}.',
        ],
      final Battleships b when !b.ready => [
          'First place your ships, on a board with columns a to j and rows 1 to 10.',
          'Below is a fleet you can use. Or make your own: ${[for (final k in ShipKind.values) '${k.english} (${k.size} cells)'].join(', ')}, in this order, each as its first cell and h (to the right) or v (down), with dots between.',
          'The word above is my fleet, hidden. Do not read it: that would be cheating.',
        ],
      final Battleships b => [
          'Your shots at my ships (X hit, # sunk, o missed):',
          ...b.lines(1 - b.turn, own: false),
          'Your own ships (S), with my shots:',
          ...b.lines(b.turn, own: true),
        ],
      _ => const <String>[],
    };
    // In chess with what comes of them, as with the games at a table.
    final moves = now is Chess && turn
        ? [
            'Your moves, choose one of them:',
            if (offered) '${GameMessage.draw} (agrees to a draw)',
            for (final (move, about) in chessOptions(now)) '$move ($about)',
          ].join('\n')
        : 'Allowed: ${[if (offered) GameMessage.draw, if (turn) ...now.allowed].join(' ')}';
    return '''

(A game in Dispatch, just for fun: play to win, but don't take long. ${turn ? 'It is your move.' : 'It is my move.'}
${board.join('\n')}${offered ? '\nI would like a draw. To agree, the move is ${GameMessage.draw}.' : ''}
$moves
$howToAnswer''';
  }

  String get howToAnswer => '''Answer with the notify skill, with a message of exactly these two lines, your move in place of MOVE:
${GameMessage(kind: kind, id: id, move: moves + 1, play: 'MOVE').text()}
To talk about it, send another message. To give up, the move is ${GameMessage.resign}.)''';

  static bool _sound(GameMessage m) => switch (m.kind) {
        GameKind.battleships => Fleet.read(m.word ?? '') != null,
        GameKind.know => Know.start(m.word) != null,
        final kind when kind.atTable => switch (Setup.read(showWord(m.word ?? '') ?? '')) { final s? => s.seats <= kind.mostSeats, null => false },
        _ => true,
      };

  /// The games in these messages, which come oldest first with who sent them.
  /// Moves that are not allowed, or not that player's, don't count. [other]: the
  /// only one there is to play with, in a chat of two.
  static Map<String, Game> all(Iterable<({String who, DateTime at, String body})> messages, {String Function(String by)? other}) {
    final games = <String, Game>{};
    for (final (:who, :at, :body) in messages) {
      final m = GameMessage.parse(body);
      if (m == null) continue;
      if (m.move == null) {
        if (!_sound(m)) continue;
        // Who begins is the one who didn't ask for it.
        final (by, second) = m.level == null ? (who, other?.call(who)) : m.computerBegins ? (who, computer) : (computer, who);
        games.putIfAbsent(m.id, () => Game._(m, by, second, at));
      } else if (games[m.id] case final game? when game.kind == m.kind && game._take(m.byComputer && game.level != null ? computer : who, m)) {
        game.at = at;
      }
    }
    return games;
  }

  bool _take(String who, GameMessage m) {
    final play = m.play!;
    if (over) return false;
    if (tooNew || tooOld) {
      // Only that it is over can be said for sure.
      if (m.over) ending = (winner: null, how: '');
      return m.over;
    }
    if (table case final now?) return _atTable(now, who, m);
    // With oneself, one plays both sides.
    final alone = other == by;
    if (sideOf(who) != null && play == GameMessage.resign) {
      ending = (winner: alone ? null : who == by ? other : by, how: 'gave up');
      return true;
    }
    if (sideOf(who) != null && play == GameMessage.draw) {
      if (offers == who && !alone) return false;
      if (offers == null && !alone) {
        offers = who;
      } else {
        ending = (winner: null, how: 'agreed');
      }
      return true;
    }
    // Both at the same time, so without counting.
    if (know case final now?) {
      if (!turnOf(who)) return false;
      final next = now.answer(sideOf(who) ?? 0, play);
      if (next == null) return false;
      if (who != by) other ??= who;
      know = next;
      moves++;
      if (next.done) ending = (winner: switch (next.winner) { null => null, final side => playerOf(side) }, how: '');
      return true;
    }
    if (m.move != moves + 1 || !turnOf(who)) return false;
    final next = position!.play(play);
    if (next == null) return false;
    other ??= who;
    position = next;
    offers = null;
    moves++;
    if (next.end case final end?) ending = (winner: end.winner == null ? null : playerOf(end.winner!), how: end.how);
    return true;
  }

  bool _atTable(GameTable now, String who, GameMessage m) {
    final seat = now.seatOf(who);
    if (m.play == GameMessage.resign) {
      if (seat == null || (now.round?.out.contains(seat) ?? false)) return false;
      final (left, :last) = now.leave(who);
      table = left;
      // Without who asked for it, one that hasn't begun is off.
      if (last != null || now.round == null && who == by) ending = (winner: last, how: 'gave up');
    } else {
      // Several can sit down at the same time, so that goes without counting.
      if (now.round case final round? when !round.together && m.move != moves + 1) return false;
      final next = now.take(who, m.play!);
      if (next == null) return false;
      table = next;
      if (next.round?.end case final end?) ending = (winner: end.winner == null ? null : playerOf(end.winner!), how: '');
    }
    moves++;
    return true;
  }
}

/// Several games of one kind in a row, each the rematch of the one before. The
/// first says of how many. Who wins the most of them wins the match, and it is
/// over as soon as nobody can catch up.
class Match {
  Match._(this.of, this.games);

  /// The one that [game] is in, as it was then. Null when it is in none.
  static Match? around(Map<String, Game> games, Game game) {
    final row = [game];
    while (row.first.first.match == 1) {
      final before = games[row.first.first.after];
      if (before == null || row.contains(before) || before.kind != game.kind) return null;
      row.insert(0, before);
    }
    final match = Match._(row.first.first.match, row);
    // What comes after the end is not in it.
    return row.length > 1 && Match._(match.of, row.sublist(0, row.length - 1)).over ? null : match;
  }

  static const choices = [1, 3, 5, 9], most = 9;

  final int of;

  /// The last one is that which it was asked for.
  final List<Game> games;

  int get round => games.length;
  int get played => games.where((g) => g.over).length;

  /// How often each won, the most first.
  late final List<({String who, int wins})> wins = [
    for (final who in {for (final g in games) ...g.players}) (who: who, wins: games.where((g) => g.ending?.winner == who).length),
  ]..sort((a, b) => b.wins.compareTo(a.wins));

  int get _ahead => switch (wins) { [final a, final b, ...] => a.wins - b.wins, [final a] => a.wins, _ => 0 };
  bool get over => played >= of || _ahead > of - played;

  /// Null for a draw, or while it goes on.
  String? get winner => over && _ahead > 0 ? wins.first.who : null;
}
