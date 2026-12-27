import 'dart:math';

import 'cards.dart';
import 'chess.dart';
import 'chess_engine.dart';
import 'dots.dart';
import 'duel_words.dart';
import 'game.dart';
import 'gin.dart';
import 'last_card.dart';
import 'signs.dart';
import 'table.dart';
import 'word_by_word.dart';
import 'word_duel.dart';
import 'word_list.dart';

/// What an agent can do, and what is to be known about it.
typedef Option = (String move, String about);

/// A game at a table for an agent, which has no board to look at. It sits at
/// [seat], and is told how it stands and some good things to do, as language
/// models are bad at counting squares and letters.
({List<String> now, List<Option> options}) forBot(Round round, int seat, {Random? random}) {
  final chance = random ?? Random();
  final scores = 'You have ${round.scores[seat]} points, I have ${round.scores[1 - seat]}.';
  return switch (round) {
    final Signs r => (
        now: [
          scores,
          if (r.last case (:final signs, won: _)?) 'Before that you threw ${signs[seat]!.english}, and I threw ${signs[1 - seat]!.english}.',
          if (r.thrown[1 - seat] != null) 'I have thrown already, hidden in the line above. Do not read it: that would be cheating.',
        ],
        options: [for (final s in r.signs) ('${r.count}-${s.name}', 'beats ${[for (final o in r.signs) if (s.beats(o)) o.english].join(' and ')}')],
      ),
    final Dots r => (
        now: ['We connect dots, on ${r.side} by ${r.side} boxes. Whoever draws the last line of a box gets it.', scores],
        options: _lines(r, chance),
      ),
    final WordDuel r => (
        now: [
          'We both guess the same word of five letters, each for ourselves, in ${r.letters == Letters.french ? 'French' : 'English'}. The fewer tries the better, six at the most.',
          scores,
          for (final guess in r.guesses[seat])
            'You guessed $guess: ${[for (final (i, m) in WordDuel.marks(r.word, guess).indexed) '${guess[i]} ${const {Mark.right: 'is right there', Mark.near: 'is elsewhere', Mark.none: 'is not in it'}[m]}'].join(', ')}.',
        ],
        options: _guesses(r, seat, chance),
      ),
    final WordByWord r => (
        now: [
          'We lay ${r.letters == Letters.french ? 'French' : 'English'} words that cross.',
          scores,
          'Your tiles: ${r.racks[seat].join(' ')}',
          if (r.last case final last? when last.words.isNotEmpty) 'Last came ${last.words.join(', ')}, for ${last.points} points.',
        ],
        options: _words(r, seat, chance),
      ),
    final GinRummy r => (
        now: [
          'Gin rummy. A is the ace, T a ten; s, h, d and c are spades, hearts, diamonds and clubs.',
          scores,
          'Your cards: ${_cards(r.hands[seat])}',
          'Those that don\'t go together yet: ${_cards(GinRummy.sorted(r.hands[seat]).rest)}',
          if (r.drew == null) 'On the pile lies ${Cards.nameOf(r.pile.last)}.',
        ],
        options: _gin(r, seat),
      ),
    final LastCard r => (
        now: [
          'Get rid of all cards: the colour or the sign has to match. A card is its colour (c, t, a or v) and its sign: a number, S to skip, R to turn around, D to draw two. wW is any colour, and wF makes me draw four as well.',
          'On top lies ${r.pile.last}, and the colour is ${r.color}. Your cards: ${r.hands[seat].join(' ')}. I have ${r.hands[1 - seat].length}.',
        ],
        options: _lastCard(r, seat, chance),
      ),
    _ => throw UnsupportedError('$round is not for agents'),
  };
}

/// The sensible moves in chess, and what comes of them: language models are bad
/// at seeing that. It is quick, as the app waits for it.
List<Option> chessOptions(Chess chess, {Random? random}) {
  final engine = ChessEngine(), all = engine.rate(chess, depth: 2, random: random);
  const names = {'p': 'pawn', 'n': 'knight', 'b': 'bishop', 'r': 'rook', 'q': 'queen', 'k': 'king'};
  String about(String move) {
    final from = Chess.squareOf(move.substring(0, 2)), to = Chess.squareOf(move.substring(2, 4)), next = chess.play(move)!;
    if (next.end case final end?) return end.winner == null ? 'ends in a draw' : 'checkmate, you win';
    final piece = chess.board[from].toLowerCase(), taken = chess.board[to].toLowerCase(), threat = engine.threat(next);
    return [
      'moves your ${names[piece]}',
      if (taken.isNotEmpty) 'takes my ${names[taken]}',
      if (move.length > 4) 'becomes a ${names[move[4]]}',
      if (next.check) 'gives check',
      if (threat >= 100) 'then I can win ${threat >= 800 ? 'a queen' : threat >= 450 ? 'a rook' : threat >= 250 ? 'a piece' : 'a pawn'}' else 'is safe',
    ].join(', ');
  }

  return [for (final m in all.where((m) => m.score > all.first.score - 80).take(6)) (m.move, about(m.move))];
}

String _cards(List<int> cards) => ([...cards]..sort()).map(Cards.nameOf).join(' ');

List<T> _some<T>(Iterable<T> all, int most, Random chance) => ([...all]..shuffle(chance)).take(most).toList();

List<Option> _lines(Dots r, Random chance) {
  final closing = <int>[], safe = <int>[], giving = <int>[];
  for (final (line, by) in r.lines.indexed) {
    if (by != null) continue;
    final open = [
      for (var b = 0; b < r.boxes.length; b++)
        if (r.around(b) case final around when around.contains(line)) around.where((l) => r.lines[l] == null).length,
    ];
    (open.contains(1) ? closing : open.contains(2) ? giving : safe).add(line);
  }
  return [
    for (final l in _some(closing, 6, chance)) (Dots.nameOf(l), 'closes a box for you'),
    for (final l in _some(safe, 4, chance)) (Dots.nameOf(l), 'closes nothing, and gives me nothing'),
    if (safe.isEmpty || closing.isNotEmpty) for (final l in _some(giving, 4, chance)) (Dots.nameOf(l), 'lets me close a box'),
  ];
}

List<Option> _guesses(WordDuel r, int seat, Random chance) {
  final before = r.guesses[seat];
  bool can(String word) => !before.contains(word) && before.every((g) => '${WordDuel.marks(word, g)}' == '${WordDuel.marks(r.word, g)}');
  return [for (final w in _some(duelWords(r.letters).where(can), 6, chance)) ('${r.past.length + 1}-$w', 'could be it')];
}

List<Option> _gin(GinRummy r, int seat) {
  final hand = r.hands[seat], drew = r.drew;
  int left(Iterable<int> cards) => GinRummy.sum(GinRummy.sorted([...cards]).rest);
  if (drew == null) {
    final up = r.pile.last, all = [...hand, up];
    final best = [for (final c in hand) left(all.where((o) => o != c))].reduce(min);
    return [
      (GinRummy.take, 'takes ${Cards.nameOf(up)}: then $best points would not go together, now it is ${left(hand)}'),
      r.offered > 0 ? (GinRummy.pass, 'leaves it to me') : (GinRummy.draw, 'draws a card that nobody has seen'),
    ];
  }
  final drops = [for (final c in hand) if (c != drew.taken) (c, left(hand.where((o) => o != c)))]..sort((a, b) => a.$2.compareTo(b.$2));
  return [
    for (final (c, n) in drops.take(5)) ...[
      if (r.canKnock(c)) (GinRummy.knock(c), 'ends the hand, with $n points that don\'t go together'),
      (GinRummy.drop(c), 'puts it down and goes on: $n points don\'t go together'),
    ],
  ];
}

List<Option> _lastCard(LastCard r, int seat, Random chance) {
  final hand = r.hands[seat];
  // Now and then it forgets to say it.
  final calls = r.asksToCall && hand.length == 2 && chance.nextInt(3) > 0;
  String most() {
    int count(String color) => hand.where((c) => c[0] == color).length;
    return LastCard.colors.reduce((a, b) => count(b) > count(a) ? b : a);
  }

  return [
    if (r.catchable case final who? when who != seat && !r.said) (LastCard.catchOut(who), 'I forgot to say that I have one card left: makes me draw two. You are still on then'),
    for (final c in {...hand})
      if (r.fits(c)) (LastCard.put(c, color: LastCard.wild(c) ? most() : null, call: calls), LastCard.wild(c) ? 'and the colour is ${most()} then' : 'puts it down'),
    if (r.due > 0) (LastCard.take, 'draws ${r.due} cards') else if (r.drawn != null) (LastCard.keep, 'keeps the card you drew') else (LastCard.draw, 'draws a card'),
  ];
}

/// Some words that can be laid, long ones and short ones.
List<Option> _words(WordByWord r, int seat, Random chance) {
  final rack = r.racks[seat], found = wordsToLay(r, seat, chance, list: WordList.known[r.letters]);
  return [
    for (final f in _some(found, 8, chance)) (f.move, 'lays ${f.words.join(' and ')}, for ${f.points} points'),
    if (found.isEmpty && r.bag.length >= rack.length) (WordByWord.swap(rack), 'swaps all your tiles'),
    (WordByWord.pass, 'does nothing this time'),
  ];
}

/// Up to [most] words that can be laid, each once, from [list] or else the
/// short one.
List<({String move, List<String> words, int points})> wordsToLay(WordByWord r, int seat, Random chance, {int most = 40, WordList? list}) {
  final rack = r.racks[seat], blanks = rack.where((t) => t == Letters.blank).length;
  final has = <int, int>{};
  for (final t in rack) {
    if (t != Letters.blank) has.update(t.codeUnitAt(0), (n) => n + 1, ifAbsent: () => 1);
  }
  final all = list?.words ?? duelWords(r.letters);
  bool real(String word) => list?.has(word) ?? duelWords(r.letters).contains(word);
  // At most two letters may come from the board.
  final from = r.board.isEmpty ? 0 : 2;
  final fitting = <String>[];
  for (final word in all) {
    if (word.length > 8) continue;
    final used = <int, int>{};
    var missing = 0;
    for (final c in word.codeUnits) {
      final n = used[c] = (used[c] ?? 0) + 1;
      if (n > (has[c] ?? 0)) missing++;
    }
    if (missing <= blanks + from) fitting.add(word);
  }
  fitting.shuffle(chance);

  const side = WordByWord.side;
  final found = <({String move, List<String> words, int points})>[], seen = <String>{};
  final starts = [
    for (final across in [true, false])
      for (var c = 0; c < side * side; c++)
        if (r.board.isNotEmpty || (across ? c ~/ side == 7 : c % side == 7)) (c, across),
  ];
  for (final word in fitting) {
    if (found.length >= most) break;
    for (final (start, across) in starts) {
      if ((across ? start % side : start ~/ side) + word.length > side) continue;
      final step = across ? 1 : side, left = [...rack], tiles = <int, Tile>{};
      var fits = true;
      for (var i = 0; i < word.length && fits; i++) {
        final cell = start + i * step, letter = word[i];
        if (r.board[cell] case final tile?) {
          fits = tile.letter == letter;
        } else if (left.remove(letter)) {
          tiles[cell] = (letter: letter, blank: false);
        } else if (left.remove(Letters.blank)) {
          tiles[cell] = (letter: letter, blank: true);
        } else {
          fits = false;
        }
      }
      if (!fits || tiles.isEmpty) continue;
      final laid = r.tryOut(tiles);
      if (laid.problem != null || !laid.words.contains(word) || !laid.words.every(real) || !seen.add(word)) continue;
      found.add((move: WordByWord.lay(tiles), words: laid.words, points: laid.points));
      break;
    }
  }
  return found;
}

/// The message about [game] for the agent that sits at [seat].
/// Quinn's program reads it: the line before the moves, a move and what it does
/// on each line, and that there is nothing to answer have to stay as they are.
String tableHowTo(Game game, int seat) {
  if (game.over) return '\n(The game is over. There is nothing to answer.)';
  final round = game.table!.round!;
  if (!round.canAct(seat)) return '\n(It is not your move yet. There is nothing to answer.)';
  final (:now, :options) = forBot(round, seat);
  return '''

(A game in Dispatch, just for fun: play to win, but don't take long. It is your move.
${now.join('\n')}
Your moves, choose one of them:
${[for (final (move, about) in options) '$move ($about)'].join('\n')}
${game.howToAnswer}''';
}
