import '../chat/client.dart';
import '../chat/store.dart';
import 'battleships.dart';
import 'chess.dart';
import 'game.dart';
import 'guessing.dart';
import '../words/tr.dart';

/// The games in the chats of an account.
extension Games on ChatClient {
  /// In [chat], by their id, the oldest first.
  Map<String, Game> games(String chat) => _fold(chat, _said(chat));

  Iterable<({String who, DateTime at, String body})> _said(String chat) =>
      [for (final m in store.aboutGames(chat)) (who: m.mine ? account : m.sender ?? chat, at: m.at, body: m.body)];

  Map<String, Game> _fold(String chat, Iterable<({String who, DateTime at, String body})> said) =>
      Game.all(said, other: groups.has(chat) ? null : (by) => by == account ? chat : account);

  /// What the user did in a game that could not be sent.
  List<String> unsentIn(String chat, Game game) =>
      [for (final m in store.aboutGames(chat)) if (m.delivery == Delivery.failed && GameMessage.parse(m.body)?.id == game.id) m.id];

  /// Asks the chat for a game. Returns its id.
  String startGame(String chat, GameKind kind, {String? word, Sketch? sketch, String? after}) {
    final id = GameMessage.newId();
    final text = GameMessage(kind: kind, id: id, after: after, word: word == null ? null : hideWord(word), sketch: sketch?.text).text();
    sendAside(chat, isModel(chat) ? '$text${_fold(chat, [(who: account, at: DateTime.now(), body: text)])[id]!.howTo}' : text);
    return id;
  }

  /// Does something in a game, if the rules allow it.
  void playGame(String chat, Game game, String play) {
    GameMessage message(bool over) => GameMessage(kind: game.kind, id: game.id, move: game.moves + 1, play: play, over: over);
    String key(Game g) => '${g.moves} ${g.offers} ${g.over}';
    final said = _said(chat);
    final before = _fold(chat, said)[game.id];
    final now = _fold(chat, [...said, (who: account, at: DateTime.now(), body: message(false).text())])[game.id];
    if (before == null || now == null || key(before) == key(now)) return;
    sendAside(chat, '${message(now.over).text(now.over ? _ended(now, play) : '')}${isModel(chat) ? now.howTo : ''}');
  }

  /// Guesses a letter, a word or what it is.
  void guess(String chat, Game game, String what) => playGame(chat, game, hideWord(what.trim()));

  /// As the one says it who made the last move.
  String _ended(Game game, String play) {
    if (game.word case final word?) return play != GameMessage.resign && game.ending!.winner == account ? tr('I got it, it\'s {0}! 🎉', [word]) : tr('it was {0}', [word]);
    if (play == GameMessage.resign) return tr('I give up');
    if (game.know != null) return tr('the answers are in! 🎉');
    return game.ending!.winner == null ? tr('it\'s a draw') : tr('I won! 🎉');
  }
}

/// How it stands, for [me].
String gameWords(Game game, String me, String Function(String address) nameOf) {
  String name(String? who) => who == null ? tr('Someone') : who == me ? tr('You') : nameOf(who);
  final position = game.position;
  if (game.ending case (:final winner, :final how)) {
    if (game.word case final word?) {
      return winner == null || winner == game.by ? tr('Nobody got it: it was {0}', [word]) : tr('{0} got it: {1}', [name(winner), word]);
    }
    if (how.isEmpty && game.know != null) return tr('The answers are in');
    if (winner == null) return how == 'agreed' || how == 'gave up' ? tr('A draw') : tr('A draw: {0}', [how]);
    if (how == 'gave up') return winner == me ? tr('{0} gave up, so you won', [name(winner == game.by ? game.other : game.by)]) : tr('You gave up');
    return tr('{0} won{1}', [name(winner), how.isEmpty ? '' : tr(' by {0}', [how])]);
  }
  if (game.kind.guessing) return game.by == me ? tr('The others are guessing') : game.kind == GameKind.hangman ? tr('Guess the word') : tr('What is it?');
  if (game.know case final know?) {
    if (game.turnOf(me)) return tr('{0}: your turn', [know.set.title]);
    return game.other == null || game.sideOf(me) == null ? tr('Waiting for the answers') : tr('Waiting for {0}', [nameOf(game.by == me ? game.other! : game.by)]);
  }
  if (game.offers case final who? when who != me) return tr('{0} would like a draw', [name(who)]);
  final check = position is Chess && position.check ? tr(', check') : '';
  if (position is Battleships) {
    final mine = game.turnOf(me), who = game.playerOf(position.turn);
    if (!position.ready) return mine ? tr('Place your ships') : who == null ? tr('Waiting for someone to play') : tr('{0} places the ships', [nameOf(who)]);
    final did = switch (position.last) { null => '', (sunk: final kind?, hit: _) => tr('The {0} sank! ', [kind.title]), (hit: true, sunk: _) => tr('Hit! '), _ => tr('Missed. ') };
    return '$did${mine ? tr('Your turn') : tr('{0}\'s turn', [name(who)])}';
  }
  if (game.other == game.by) return tr('Player {0}{1}', [position!.turn + 1, check]);
  if (game.turnOf(me)) return tr('Your turn{0}', [check]);
  final who = game.playerOf(position!.turn);
  return who == null ? tr('Waiting for someone to play') : who == me ? tr('Your turn{0}', [check]) : tr('{0}\'s turn{1}', [nameOf(who), check]);
}

/// One line for a message about a game: in the list of chats, or a
/// notification.
String gameLine(GameMessage game, ChatMessage m) {
  final first = m.body.split('\n').first;
  if (game.move == null || game.over) return first;
  if (game.play == GameMessage.draw) return tr('🕹 {0}: a draw?', [game.kind.title]);
  if (game.kind.guessing) return tr('🕹 {0}: a guess', [game.kind.title]);
  if (game.kind == GameKind.know) return tr('🕹 {0} {1} answered', [game.kind.title, m.mine ? tr('You have') : m.sender == null ? tr('They have') : tr('Somebody has')]);
  if (m.sender != null) return tr('🕹 {0}: a move', [game.kind.title]);
  return tr('🕹 {0}: {1} turn', [game.kind.title, m.mine ? 'their' : 'your']);
}
