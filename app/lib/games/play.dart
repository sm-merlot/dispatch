import '../chat/client.dart';
import '../chat/store.dart';
import 'battleships.dart';
import 'chess.dart';
import 'game.dart';
import 'guessing.dart';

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
    if (game.word case final word?) return play != GameMessage.resign && game.ending!.winner == account ? 'I got it, it\'s $word! 🎉' : 'it was $word';
    if (play == GameMessage.resign) return 'I give up';
    if (game.know != null) return 'the answers are in! 🎉';
    return game.ending!.winner == null ? 'it\'s a draw' : 'I won! 🎉';
  }
}

/// How it stands, for [me].
String gameWords(Game game, String me, String Function(String address) nameOf) {
  String name(String? who) => who == null ? 'Someone' : who == me ? 'You' : nameOf(who);
  final position = game.position;
  if (game.ending case (:final winner, :final how)) {
    if (game.word case final word?) {
      return winner == null || winner == game.by ? 'Nobody got it: it was $word' : '${name(winner)} got it: $word';
    }
    if (how.isEmpty && game.know != null) return 'The answers are in';
    if (winner == null) return how == 'agreed' || how == 'gave up' ? 'A draw' : 'A draw: $how';
    if (how == 'gave up') return winner == me ? '${name(winner == game.by ? game.other : game.by)} gave up, so you won' : 'You gave up';
    return '${name(winner)} won${how.isEmpty ? '' : ' by $how'}';
  }
  if (game.kind.guessing) return game.by == me ? 'The others are guessing' : game.kind == GameKind.hangman ? 'Guess the word' : 'What is it?';
  if (game.know case final know?) {
    if (game.turnOf(me)) return '${know.set.title}: your turn';
    return game.other == null || game.sideOf(me) == null ? 'Waiting for the answers' : 'Waiting for ${nameOf(game.by == me ? game.other! : game.by)}';
  }
  if (game.offers case final who? when who != me) return '${name(who)} would like a draw';
  final check = position is Chess && position.check ? ', check' : '';
  if (position is Battleships) {
    final mine = game.turnOf(me), who = game.playerOf(position.turn);
    if (!position.ready) return mine ? 'Place your ships' : who == null ? 'Waiting for someone to play' : '${nameOf(who)} places the ships';
    final did = switch (position.last) { null => '', (sunk: final kind?, hit: _) => 'The ${kind.title} sank! ', (hit: true, sunk: _) => 'Hit! ', _ => 'Missed. ' };
    return '$did${mine ? 'Your turn' : '${name(who)}\'s turn'}';
  }
  if (game.other == game.by) return 'Player ${position!.turn + 1}$check';
  if (game.turnOf(me)) return 'Your turn$check';
  final who = game.playerOf(position!.turn);
  return who == null ? 'Waiting for someone to play' : who == me ? 'Your turn$check' : '${nameOf(who)}\'s turn$check';
}

/// One line for a message about a game: in the list of chats, or a
/// notification.
String gameLine(GameMessage game, ChatMessage m) {
  final first = m.body.split('\n').first;
  if (game.move == null || game.over) return first;
  if (game.play == GameMessage.draw) return '🕹 ${game.kind.title}: a draw?';
  if (game.kind.guessing) return '🕹 ${game.kind.title}: a guess';
  if (game.kind == GameKind.know) return '🕹 ${game.kind.title} ${m.mine ? 'You have' : m.sender == null ? 'They have' : 'Somebody has'} answered';
  if (m.sender != null) return '🕹 ${game.kind.title}: a move';
  return '🕹 ${game.kind.title}: ${m.mine ? 'their' : 'your'} turn';
}
