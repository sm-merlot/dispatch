import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'battleships.dart';
import 'chess.dart';
import 'dots.dart';
import 'for_bots.dart';
import 'gin.dart';
import 'guessing.dart';
import 'know.dart';
import 'last_card.dart';
import 'position.dart';
import 'rows.dart';
import 'rent.dart';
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
  hangman('hangman', 'Hangman'),
  drawing('draw', 'Draw and guess'),
  know('know', 'How well do you know me?'),
  words('words', 'Word by word'),
  gin('gin', 'Gin rummy'),
  lastCard('last', 'Last card'),
  dots('dots', 'Connect the dots'),
  duel('duel', 'Word duel'),
  signs('signs', 'Rock, paper, scissors'),
  rent('rent', 'Rent day');

  const GameKind(this.id, this.english);
  final String id, english;
  String get title => tr(english);

  /// Another number whenever the same moves lead to something else, or there are
  /// new ones: only apps with the same can play together. Goes along with who
  /// asks for a game, unless it is 1.
  int get rules => 1;

  /// After its name, which can be a question.
  String get colon => english.endsWith('?') ? ' ' : ': ';

  /// Everyone guesses, and nobody has to wait for a turn.
  bool get guessing => this == hangman || this == drawing;

  /// Whether an agent can play it: it has no eyes for a drawing, and could read
  /// a word or an answer.
  bool get forBots => !guessing && this != know && this != rent;

  static const quick = [ticTacToe, fourInARow, dots, signs];
  static const boards = [rent, chess, battleships];
  static const cardsAndWords = [words, duel, gin, lastCard];
  static const guesses = [hangman, drawing, know];

  /// Not offered any more, or not yet: those that go on can be played to the end.
  /// Most need everybody to stay, turn after turn, and don't suit a chat. The
  /// questions of [know] are being written again.
  bool get offered => showAll || !const {hangman, gin, lastCard, rent, know}.contains(this);
  @visibleForTesting
  static bool showAll = false;

  /// For two or more, with rules that are chosen at the start.
  bool get atTable => mostSeats > 0;
  int get mostSeats => switch (this) { words || dots => 4, gin => 2, lastCard || duel || signs || rent => 6, _ => 0 };

  Round _deal(Setup setup, int players) => switch (this) {
        words => WordByWord.deal(setup, players),
        gin => GinRummy.deal(setup, players),
        dots => Dots.deal(setup, players),
        duel => WordDuel.deal(setup, players),
        signs => Signs.deal(setup, players),
        rent => RentDay.deal(setup, players),
        _ => LastCard.deal(setup, players),
      };

  /// How one on a board begins. Null for the others.
  Position? start(GameMessage first) => switch (this) {
        ticTacToe => TicTacToe(),
        fourInARow => FourInARow(),
        chess => Chess(),
        battleships => Battleships(Fleet.read(first.word!)!),
        hangman || drawing || know || words || gin || lastCard || dots || duel || signs || rent => null,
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
  const GameMessage({required this.kind, required this.id, this.move, this.play, this.over = false, this.after, this.word, this.sketch, this.rules = 1, this.level, this.computerBegins = false, this.byComputer = false});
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
  final String? sketch;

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
        if (sketch != null) 'sketch: $sketch',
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
    return GameMessage(kind: kind, id: id, move: move, play: said['play'], over: said['over'] == 'yes', after: said['after'], word: said['word'], sketch: said['sketch'], rules: int.tryParse(said['rules'] ?? '') ?? 1,
        level: Level.values.where((l) => l.name == said['computer']).firstOrNull, computerBegins: said['begins'] == 'computer', byComputer: said['by'] == 'computer');
  }
}

/// How a game ended: [winner] is an address, null when nobody won.
typedef Ending = ({String? winner, String how});

/// A game as it is now, from all that was said about it.
class Game {
  Game._(this.first, this.by, this.other, this.at)
      : position = first.kind.start(first),
        hangman = first.kind == GameKind.hangman ? Hangman(showWord(first.word!)!) : null,
        drawing = first.kind == GameKind.drawing ? Drawing(showWord(first.word!)!, Sketch.parse(first.sketch!)!) : null,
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

  /// What was said beside the moves: see [Round.aside].
  int asides = 0;

  /// For two on a board.
  Position? position;
  Hangman? hangman;
  Drawing? drawing;
  Know? know;
  GameTable? table;

  /// Who made each guess.
  final guessers = <String>[];

  /// Who asked for a draw, until the next move.
  String? offers;
  Ending? ending;

  bool get over => ending != null;

  /// Begun by an app with other rules, so what is done in it can't be followed:
  /// this one has to be updated, or the game is from before it was.
  bool get tooNew => first.rules > kind.rules;
  bool get tooOld => first.rules < kind.rules;

  /// What is to be guessed.
  String? get word => hangman?.word ?? drawing?.word;

  /// 0 for who begins, or their seat at a table.
  int? sideOf(String who) => table != null ? table!.seatOf(who) : who == other ? 0 : who == by ? 1 : null;
  String? playerOf(int side) => table != null ? table!.seated.elementAtOrNull(side) : side == 0 ? other : by;

  /// Whether [who] can do something now.
  bool turnOf(String who) {
    if (over || tooNew || tooOld) return false;
    if (kind.guessing) return who != by;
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
        GameKind.hangman => switch (showWord(m.word ?? '')) { final w? => Hangman.fits(w), null => false },
        GameKind.battleships => Fleet.read(m.word ?? '') != null,
        GameKind.drawing => (showWord(m.word ?? '')?.trim() ?? '').isNotEmpty && Sketch.parse(m.sketch ?? '') != null,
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
    if (kind.guessing) {
      // Who set it can only give the answer away.
      if (who == by) {
        if (play != GameMessage.resign) return false;
        ending = (winner: null, how: '');
        moves++;
        return true;
      }
      final said = showWord(play);
      if (said == null) return false;
      if (hangman case final now?) {
        final next = now.guess(said);
        if (next == null) return false;
        hangman = next;
        if (next.found) ending = (winner: who, how: '');
        if (next.lost) ending = (winner: by, how: '');
      } else {
        final next = drawing!.guess(said);
        if (next == null) return false;
        drawing = next;
        if (next.found) ending = (winner: who, how: '');
      }
      guessers.add(who);
      moves++;
      return true;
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
      final aside = now.round?.aside(m.play!) ?? false;
      if (now.round case final round? when !aside && !round.together && m.move != moves + 1) return false;
      final next = now.take(who, m.play!);
      if (next == null) return false;
      table = next;
      if (aside) {
        asides++;
        return true;
      }
      if (next.round?.end case final end?) ending = (winner: end.winner == null ? null : playerOf(end.winner!), how: '');
    }
    moves++;
    return true;
  }
}
