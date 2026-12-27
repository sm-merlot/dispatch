import 'package:shared_preferences/shared_preferences.dart';

import '../chat/client.dart';
import '../words/tr.dart';
import 'game.dart';
import 'guessing.dart';
import 'invite.dart';
import 'kitchen.dart';
import 'play.dart';
import 'result.dart';
import 'secret.dart';
import 'session.dart';

/// Something to be proud of. Once it is there, it stays.
enum Trophy {
  first('🥇', 'First win', 'Win a game against someone'),
  streak('🔥', 'On a roll', 'Win 3 games in a row against the same person'),
  sweep('🧹', 'Clean sweep', 'Win a match without losing a round'),
  mindReader('🔮', 'Mind reader', 'Guess a drawing on the first try'),
  artist('🎨', 'Artist', 'Draw a hard word that someone guesses'),
  chef('👑', 'Star chef', 'Get 3 stars in a kitchen'),
  tour('🍽️', 'Kitchen tour', 'Get a star in every kitchen'),
  mate('♟️', 'Checkmate', 'Win a chess game by checkmate'),
  rounder('🎲', 'All-rounder', 'Win 5 different games against others'),
  champion('🏆', 'Champion', 'Win 50 games against others'),
  machine('🤖', 'Smarter than the machine', 'Beat the computer on Hard'),
  tile('🔢', 'Two to the eleventh', 'Reach the 2048 tile'),
  peace('🕊️', 'Peace', 'Agree on a draw', secret: true),
  owl('🦉', 'Night owl', 'Finish a game between 2 and 5 in the morning', secret: true),
  code('🕹️', 'Old school', 'Find the hidden games', secret: true);

  const Trophy(this.sign, this.english, this.how, {this.secret = false});
  final String sign, english, how;

  /// How to get it is only told to who has it.
  final bool secret;
  String get title => tr(english);
  String get about => tr(how);
}

/// How often one won against somebody, and lost.
typedef Tallied = ({int won, int lost});

/// All that the user reached in the games: from the chats, so what is deleted
/// there is gone here too, and from what is kept on this device of those for one.
class Cabinet {
  Cabinet._(this.solo, this.stars, this.wins, this._earned);

  /// The best of the games for one, by the names they are kept under.
  final Map<String, int> solo;

  /// The most in each kitchen, with whomever.
  final Map<int, int> stars;

  /// By address, then by [GameKind] or [FastKind].
  final Map<String, Map<Object, Tallied>> wins;
  final Set<Trophy> _earned;

  static Tallied sum(Iterable<Tallied> all) => all.fold((won: 0, lost: 0), (a, b) => (won: a.won + b.won, lost: a.lost + b.lost));

  static final soloKeys = ['snake', '2048', tileKey, 'solitaire', 'sudoku daily', for (final kind in ['sudoku', 'mines']) for (final level in ['easy', 'medium', 'hard']) '$kind $level'];
  static const tileKey = '2048 tile';

  factory Cabinet.of(ChatClient client, Map<String, int> solo) {
    final me = client.account, earned = <Trophy>{}, stars = <int, int>{}, wins = <String, Map<Object, Tallied>>{};
    for (final chat in {for (final p in client.people) p.address, me}) {
      client.kitchenStars(chat).forEach((level, n) => stars[level] = n > (stars[level] ?? 0) ? n : stars[level] ?? 0);
      final inRow = <String, int>{};
      for (final g in client.wonIn(chat)) {
        final others = {...g.who}..remove(me);
        if (!g.who.contains(me) || others.isEmpty) continue;
        final won = g.won.contains(me);
        for (final who in others) {
          // Two others among themselves are no matter here.
          if (!won && !g.won.contains(who)) continue;
          if (won && g.won.contains(who)) continue;
          final kinds = wins[who] ??= {}, before = kinds[g.kind] ?? (won: 0, lost: 0);
          kinds[g.kind] = (won: before.won + (won ? 1 : 0), lost: before.lost + (won ? 0 : 1));
        }
        if (others.length == 1 && others.single != Game.computer) {
          final row = inRow[others.single] = won ? (inRow[others.single] ?? 0) + 1 : 0;
          if (row >= 3) earned.add(Trophy.streak);
        }
      }
      final games = client.games(chat);
      for (final g in games.values) {
        if (g.table?.round case final Drawings round when g.sideOf(me) != null) {
          final seat = g.sideOf(me)!;
          for (final d in round.past) {
            if (d.by == seat && d.level == Level.hard && d.found) earned.add(Trophy.artist);
            if (d.by != seat && d.tried[seat].length == 1 && d.foundBy(seat)) earned.add(Trophy.mindReader);
          }
        }
        if (g.ending case final end? when g.sideOf(me) != null && g.players.length > 1) {
          if (end.how == 'agreed') earned.add(Trophy.peace);
          if (const [2, 3, 4].contains(g.at.toLocal().hour)) earned.add(Trophy.owl);
          if (end.winner != me) continue;
          if (end.how == 'checkmate') earned.add(Trophy.mate);
          if (g.level == Level.hard) earned.add(Trophy.machine);
          if (Match.around(games, g) case final match? when match.winner == me && match.wins.every((w) => w.who == me || w.wins == 0)) earned.add(Trophy.sweep);
        }
      }
    }
    final people = [for (final MapEntry(:key, :value) in wins.entries) if (key != Game.computer) value];
    // Against several at once it is still one game.
    final won = {for (final kinds in people) for (final MapEntry(:key, :value) in kinds.entries) if (value.won > 0) key};
    final all = [
      for (final chat in {for (final p in client.people) p.address, me}) ...client.wonIn(chat).where((g) => g.won.contains(me) && g.who.any((w) => w != me && w != Game.computer)),
    ].length;
    if (all > 0) earned.add(Trophy.first);
    if (all >= 50) earned.add(Trophy.champion);
    if (won.length >= 5) earned.add(Trophy.rounder);
    if (stars.values.contains(Kitchen.mostStars)) earned.add(Trophy.chef);
    if ([for (var i = 0; i < Kitchen.levels; i++) stars[i] ?? 0].every((n) => n > 0)) earned.add(Trophy.tour);
    // So many points can't be had without it: from before it was kept.
    if ((solo[tileKey] ?? 0) >= 2048 || (solo['2048'] ?? 0) >= 20480) earned.add(Trophy.tile);
    if (secret.value) earned.add(Trophy.code);
    return Cabinet._(solo, stars, wins, earned);
  }

  /// How it stands now, all trophies there ever were, and those that were not
  /// known before.
  static Future<({Cabinet cabinet, Set<Trophy> trophies, Set<Trophy> fresh})?> open(ChatClient client) async {
    final prefs = await SharedPreferences.getInstance(), key = 'trophies ${client.account}';
    // Signed out in the middle of it.
    if (client.closed) return null;
    final cabinet = Cabinet.of(client, {for (final k in soloKeys) k: ?prefs.getInt('solo best $k')});
    final names = prefs.getStringList(key) ?? const [], before = {for (final t in Trophy.values) if (names.contains(t.name)) t};
    final fresh = cabinet._earned.difference(before), all = {...before, ...fresh};
    // Those that only a newer version knows stay as well.
    if (fresh.isNotEmpty) await prefs.setStringList(key, [...names, for (final t in fresh) t.name]);
    return (cabinet: cabinet, trophies: all, fresh: fresh);
  }
}
