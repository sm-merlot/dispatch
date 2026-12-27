import 'questions_told.dart';
import '../chat/client.dart';
import '../chat/store.dart';
import 'battleships.dart';
import 'chess.dart';
import 'game.dart';
import 'guessing.dart';
import '../usage/usage.dart';
import '../words/tr.dart';

final _kept = Expando<Map<String, ({int version, bool group, Map<String, Game> games})>>();

/// The games in the chats of an account.
extension Games on ChatClient {
  /// In [chat], by their id, the oldest first. Kept until something is written:
  /// the list of chats asks for those of all, each time it is drawn.
  Map<String, Game> games(String chat) {
    final kept = _kept[this] ??= {}, version = store.version, group = groups.has(chat);
    final known = kept[chat];
    if (known != null && known.version == version && known.group == group) return known.games;
    final games = _fold(chat, _said(chat));
    kept[chat] = (version: version, group: group, games: games);
    return games;
  }

  Iterable<({String who, DateTime at, String body})> _said(String chat) =>
      [for (final m in store.aboutGames(chat)) (who: m.mine ? account : m.sender ?? chat, at: m.at, body: m.body)];

  Map<String, Game> _fold(String chat, Iterable<({String who, DateTime at, String body})> said) =>
      Game.all(said, other: groups.has(chat) ? null : (by) => by == account ? chat : account);

  /// What the user did in a game that could not be sent.
  List<String> unsentIn(String chat, Game game) =>
      [for (final m in store.aboutGames(chat)) if (m.delivery == Delivery.failed && GameMessage.parse(m.body)?.id == game.id) m.id];

  /// Asks the chat for a game. Returns its id.
  String startGame(String chat, GameKind kind, {String? word, Sketch? sketch, String? after, Level? level, bool computerBegins = false}) {
    usedGame(kind, finished: false);
    final id = GameMessage.newId();
    final text = GameMessage(kind: kind, id: id, after: after, word: word == null ? null : hideWord(word), sketch: sketch?.text, rules: kind.rules, level: level, computerBegins: computerBegins).text();
    sendAside(chat, isModel(chat) ? '$text${_fold(chat, [(who: account, at: DateTime.now(), body: text)])[id]!.howTo}' : text);
    return id;
  }

  /// Does something in a game, if the rules allow it.
  void playGame(String chat, Game game, String play, {bool computer = false}) {
    GameMessage message(bool over) => GameMessage(kind: game.kind, id: game.id, move: game.moves + 1, play: play, over: over, byComputer: computer);
    String key(Game g) => '${g.moves} ${g.asides} ${g.offers} ${g.over}';
    final said = _said(chat);
    final before = _fold(chat, said)[game.id];
    final now = _fold(chat, [...said, (who: account, at: DateTime.now(), body: message(false).text())])[game.id];
    if (before == null || now == null || key(before) == key(now)) return;
    if (now.over) usedGame(game.kind, finished: true);
    sendAside(chat, '${message(now.over).text(now.over ? _ended(now, play) : '')}${isModel(chat) ? now.howTo : ''}');
  }

  /// An agent does one thing for each message. When it is on again after that,
  /// or what it said doesn't count, it has to be told. Three times at the most.
  void remind(String chat) {
    if (!isModel(chat)) return;
    final last = store.messages(chat).firstOrNull;
    if (last == null || last.mine || DateTime.now().difference(last.at) > const Duration(days: 1)) return;
    final game = games(chat).values.where((g) => last.body.contains('id: ${g.id}')).lastOrNull;
    if (game == null || !game.turnOf(chat)) return;
    final reminder = GameMessage(kind: game.kind, id: game.id, move: game.moves + 1, play: GameMessage.remind).text();
    if (store.aboutGames(chat).where((m) => m.mine && m.body.startsWith(reminder)).length >= 3) return;
    sendAside(chat, '$reminder${game.howTo}');
  }

  /// Guesses a letter, a word or what it is.
  void guess(String chat, Game game, String what) => playGame(chat, game, hideWord(what.trim()));

  /// As the one says it who made the last move.
  /// In English, as all that is sent: see [GameMessage.saidIn].
  String _ended(Game game, String play) {
    if (game.word case final word?) return play != GameMessage.resign && game.ending!.winner == account ? 'I got it, it\'s $word! 🎉' : 'it was $word';
    if (play == GameMessage.resign) return 'I give up';
    if (game.know != null) return 'the answers are in! 🎉';
    return switch (game.ending!.winner) { null => 'it\'s a draw', final who when who != account => 'the game is over', _ => 'I won! 🎉' };
  }
}

/// How it stands, for [me].
String gameWords(Game game, String me, String Function(String address) nameOf) {
  String name(String? who) => who == null ? tr('Someone') : who == me ? tr('You') : nameOf(who);
  if (game.tooNew) return tr('Update the app to play this game');
  if (game.tooOld) return game.over ? tr('the game is over') : tr('Started in an older version of the app. Start a new game');
  final position = game.position;
  if (game.ending case (:final winner, :final how)) {
    if (game.word case final word?) {
      return winner == null || winner == game.by ? tr('Nobody got it: it was {0}', [word]) : winner == me ? tr('You got it: {0}', [word]) : tr('{0} got it: {1}', [name(winner), word]);
    }
    if (how.isEmpty && game.know != null) return tr('The answers are in');
    if (how == 'gave up' && game.table != null) {
      return winner == null ? tr('Called off') : winner == me ? tr('The others gave up, so you won') : tr('{0} won', [name(winner)]);
    }
    if (winner == null) return how == 'agreed' || how == 'gave up' ? tr('A draw') : tr('A draw: {0}', [tr(how)]);
    if (how == 'gave up') return winner == me ? tr('{0} gave up, so you won', [name(winner == game.by ? game.other : game.by)]) : tr('You gave up');
    final won = winner == me ? tr('You won') : tr('{0} won', [name(winner)]);
    return how.isEmpty ? won : '$won ${tr('by {0}', [tr(how)])}';
  }
  if (game.kind.guessing) return game.by == me ? tr('The others are guessing') : game.kind == GameKind.hangman ? tr('Guess the word') : tr('What is it?');
  if (game.know case final know?) {
    if (game.turnOf(me)) return tr('{0}: your turn', [trQuestion(know.set.title)]);
    return game.other == null || game.sideOf(me) == null ? tr('Waiting for the answers') : tr('Waiting for {0}', [nameOf(game.by == me ? game.other! : game.by)]);
  }
  if (game.table case final table?) {
    if (table.round == null) return table.canJoin(me) ? tr('Want to join?') : tr('Waiting for others to join');
    final waits = table.waitsFor;
    return waits.contains(me) ? tr('Your turn') : waits.length > 1 ? tr('Waiting for the others') : tr('{0}\'s turn', [nameOf(waits.single)]);
  }
  if (game.offers case final who? when who != me) return tr('{0} offers a draw', [name(who)]);
  final check = position is Chess && position.check ? tr(', check') : '';
  if (position is Battleships) {
    final mine = game.turnOf(me), who = game.playerOf(position.turn);
    if (!position.ready) return mine ? tr('Place your ships') : who == null ? tr('Waiting for someone to join') : tr('{0} is placing their ships', [nameOf(who)]);
    final did = switch (position.last) { null => '', (sunk: final kind?, hit: _) => tr('The {0} sank! ', [kind.title]), (hit: true, sunk: _) => tr('Hit! '), _ => tr('Missed. ') };
    return '$did${mine ? tr('Your turn') : tr('{0}\'s turn', [name(who)])}';
  }
  if (game.other == game.by) return '${tr('Player {0}', [position!.turn + 1])}$check';
  if (game.turnOf(me)) return '${tr('Your turn')}$check';
  final who = game.playerOf(position!.turn);
  return who == null ? tr('Waiting for someone to join') : who == me ? '${tr('Your turn')}$check' : '${tr('{0}\'s turn', [nameOf(who)])}$check';
}

/// One line for a message about a game: in the list of chats, or a
/// notification.
String gameLine(GameMessage game, ChatMessage m) {
  if (game.move == null || game.over) return GameMessage.saidIn(m.body.split('\n').first)!;
  if (game.byComputer) return '🕹 ${game.kind.title}: ${tr('your turn')}';
  if (game.play == GameMessage.draw) return '🕹 ${game.kind.title}: ${tr('a draw?')}';
  if (game.kind.guessing) return '🕹 ${game.kind.title}: ${tr('a guess')}';
  if (game.kind == GameKind.know) return '🕹 ${game.kind.title} ${m.mine ? tr('You have answered') : m.sender == null ? tr('They have answered') : tr('Somebody has answered')}';
  // Then the turn doesn't go from one to the other with each.
  if (m.sender != null || const [GameKind.duel, GameKind.signs, GameKind.rent].contains(game.kind)) return '🕹 ${game.kind.title}: ${tr('a move')}';
  return '🕹 ${game.kind.title}: ${m.mine ? tr('their turn') : tr('your turn')}';
}
