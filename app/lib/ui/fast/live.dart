import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../chat/client.dart';
import '../../chat/state.dart';
import '../../games/invite.dart';
import '../../games/result.dart';
import '../../games/room.dart';
import '../../games/talk.dart';
import '../../sound/sounds.dart';
import '../../words/tr.dart';
import '../../xmpp/map_server.dart';
import '../games/call_games.dart' show appNavigator;
import 'nicknames.dart' show lastSeat;
import 'room_screen.dart';

/// The fast game with others that this device is in. It can be left open while
/// the user is in their chats: they stay in the room and in its voice chat.
class Live extends ChangeNotifier {
  LiveGame? _game;
  LiveGame? get game => _game;

  /// The room is gone: closed, or nothing happened in it for too long.
  bool _over = false;
  bool isIn(String room) => _game?.invite.room == room && !_over;

  /// The user is in their chats.
  bool get away => _game != null && _front == null;

  /// How it goes, in a line.
  String line = '';
  bool _playing = false;
  bool get playing => _playing;
  Talk? talk;

  /// Holds the game's place among the app's pages while it is in front, for the
  /// system's way back.
  Route<void>? _front;

  /// In a room, and one can't be in two.
  bool get active => _game != null && !_over;

  /// Who is in a room already is led back to it.
  void open(LiveGame game) {
    if (!active) {
      _forget();
      _game = game;
    }
    back();
  }

  void back() {
    final game = _game;
    if (game == null || _front != null) return;
    final front = _front = PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (gone, _) => gone ? null : unawaited(game.pages.currentState?.maybePop()),
        child: const SizedBox.expand(),
      ),
    );
    // Something else came in front, as a game with turns that was asked for.
    unawaited(front.popped.then((_) {
      if (_front != front) return;
      _front = null;
      notifyListeners();
    }));
    unawaited(appNavigator.currentState?.push(front));
    notifyListeners();
  }

  void goAway() {
    _step();
    notifyListeners();
  }

  void _step() {
    final front = _front;
    _front = null;
    if (front != null && front.isActive) front.navigator?.removeRoute(front);
  }

  void _forget() {
    _step();
    _game = talk = null;
    line = '';
    _playing = _over = false;
  }

  void leave() {
    _forget();
    notifyListeners();
  }

  /// The [room] says how it goes there.
  void says(String room, {required String line, required bool playing, bool over = false, Talk? talk}) {
    if (_game?.invite.room != room || (line, playing, over, talk) == (this.line, _playing, _over, this.talk)) return;
    if (away && playing && !_playing) sounds.play(Sfx.go);
    this.line = line;
    _playing = playing;
    _over = over;
    this.talk = talk;
    notifyListeners();
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }
}

class LiveGame {
  LiveGame(this.client, this.chat, this.invite, {this.make}) : opens = false;

  /// A new one: see [RoomScreen.opens].
  LiveGame.invites(this.client, this.chat, FastKind kind)
      : invite = newInvite(kind),
        opens = true,
        make = null;
  final ChatClient client;
  final String chat;
  final Invite invite;
  final bool opens;

  /// Only for tests.
  final Room Function(Guest)? make;

  /// Its own pages and dialogs.
  final pages = GlobalKey<NavigatorState>();
}

final liveGameProvider = Provider<Live>((ref) {
  final live = Live();
  ref.onDispose(live.dispose);
  return live;
});

/// Asks the play server.
final peekProvider = Provider<Future<Peek?> Function(MapServer server, String room)>((ref) {
  final by = http.Client();
  ref.onDispose(by.close);
  return (server, room) => Room.peek(server, room, by);
});

/// How many are in a room, asked again every few seconds while that is shown.
/// Null: not known, or nobody asks any more.
final peeksProvider = NotifierProvider.autoDispose.family<Peeks, Peek?, (ChatClient, String)>(Peeks.new);

class Peeks extends Notifier<Peek?> {
  Peeks(this._at);
  final (ChatClient, String) _at;

  @override
  Peek? build() {
    final again = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_ask()));
    ref.onDispose(again.cancel);
    unawaited(_ask());
    return null;
  }

  Future<void> _ask() async {
    if (WidgetsBinding.instance.lifecycleState case final now? when now != AppLifecycleState.resumed && now != AppLifecycleState.inactive) return;
    final now = await peekInto(ref.read(peekProvider), _at.$1, _at.$2);
    if (ref.mounted) state = now;
  }
}

Future<Peek?> peekInto(Future<Peek?> Function(MapServer server, String room) ask, ChatClient client, String room) async {
  final server = await client.mapServer();
  return server == null ? null : ask(server, room);
}

/// An evening of games is over by then.
bool mayBeOn(DateTime invited) => DateTime.now().difference(invited) < const Duration(hours: 12);

String _peopleWords(Peek now) => now.people == 0
    ? tr('Nobody in the room')
    : now.people == 1
        ? tr('1 person in the room')
        : tr('{0} people in the room', [now.people]);

/// Above a chat while people are in the room of its latest invitation. Who is in
/// it has the bar over the app instead.
class LiveDock extends ConsumerWidget {
  const LiveDock(this.client, this.chat, {super.key});
  final ChatClient client;
  final String chat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = client.lastInvite(chat);
    if (last == null || !mayBeOn(last.at)) return const SizedBox();
    final live = ref.watch(liveGameProvider), now = ref.watch(peeksProvider((client, last.invite.room))), room = last.invite.room;
    return ListenableBuilder(
      listenable: Listenable.merge([live, lastSeat]),
      builder: (context, _) {
        if (now == null || now.people == 0 || live.isIn(room)) return const SizedBox();
        final scheme = Theme.of(context).colorScheme;
        // Into the middle of a game comes back who has a seat. Others look on.
        final join = !now.playing || lastSeat.keyFor(room) != null, can = !live.active && (join || now.watch);
        return Semantics(
          liveRegion: true,
          child: Card(
            color: scheme.primaryContainer,
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
              child: Row(
                spacing: 12,
                children: [
                  ExcludeSemantics(child: Text(last.invite.kind.sign, style: const TextStyle(fontSize: 22))),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(last.invite.kind.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w600)),
                        Text(
                          [_peopleWords(now), if (now.playing) tr('playing now'), if (live.active) tr('you\'re in another game')].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: scheme.onPrimaryContainer),
                        ),
                      ],
                    ),
                  ),
                  if (can) FilledButton(onPressed: () => live.open(LiveGame(client, chat, last.invite)), child: Text(join ? tr('Join') : tr('Watch'))),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Below the latest invitation, while nobody is in its room.
class InviteFoot extends ConsumerWidget {
  const InviteFoot(this.client, this.chat, this.invite, {super.key, required this.at});
  final ChatClient client;
  final String chat;
  final Invite invite;
  final DateTime at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(liveGameProvider), now = mayBeOn(at) ? ref.watch(peeksProvider((client, invite.room))) : null;
    return ListenableBuilder(
      listenable: live,
      builder: (_, _) => live.active || (now?.people ?? 0) > 0
          ? const SizedBox()
          : TextButton(
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              onPressed: () => live.open(LiveGame(client, chat, invite)),
              child: Text(tr('Join')),
            ),
    );
  }
}

/// For what is shown inside of the game.
class LiveScope extends InheritedNotifier<Live> {
  const LiveScope(Live live, {super.key, required super.child}) : super(notifier: live);
  static Live? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<LiveScope>()?.notifier;
}

/// Shows the game over the app, or a bar above the app while the user is away
/// from it. This is outside of the app's navigator.
class LiveCover extends ConsumerWidget {
  const LiveCover({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(liveGameProvider);
    // Another account's games aren't this one's.
    ref.listen(chatProvider, (_, now) {
      if (live.game case final game? when game.client.account != now?.account) live.leave();
    });
    return ListenableBuilder(
      listenable: live,
      builder: (context, _) {
        final game = live.game, away = live.away, front = game != null && !away;
        return Stack(
          children: [
            Column(
              children: [
                if (away) _Bar(live, game!),
                // The app keeps its place in the tree, or it would start anew.
                Expanded(
                  key: const ValueKey('app'),
                  child: MediaQuery.removePadding(
                    context: context,
                    // The bar has taken it.
                    removeTop: away,
                    // Its pages hide what was painted before them from screen readers:
                    // not the bar.
                    child: Semantics(container: true, child: ExcludeSemantics(excluding: front, child: ExcludeFocus(excluding: front, child: child))),
                  ),
                ),
              ],
            ),
            if (game != null)
              Positioned.fill(
                key: ObjectKey(game),
                child: Offstage(
                  offstage: away,
                  child: ExcludeFocus(
                    excluding: away,
                    child: LiveScope(
                      live,
                      child: HeroControllerScope.none(
                        child: Navigator(
                          key: game.pages,
                          onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => RoomScreen(game.client, game.chat, game.invite, opens: game.opens, make: game.make)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar(this.live, this.game);
  final Live live;
  final LiveGame game;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Once it is on, it mustn't be missed.
    final (back, on) = live._playing ? (scheme.primary, scheme.onPrimary) : (scheme.primaryContainer, scheme.onPrimaryContainer);
    return Material(
      color: back,
      child: InkWell(
        onTap: live.active ? live.back : live.leave,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.only(left: 16, right: 4),
            child: Row(
              spacing: 8,
              children: [
                ExcludeSemantics(child: Text(game.invite.kind.sign, style: const TextStyle(fontSize: 20))),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    button: true,
                    hint: tr('Back to the game'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(game.invite.kind.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: on, fontWeight: FontWeight.w600)),
                        Text(live.line, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: on, fontSize: 13)),
                      ],
                    ),
                  ),
                ),
                if (live.talk case final talk?)
                  ListenableBuilder(
                    listenable: talk,
                    builder: (_, _) => talk.on
                        ? IconButton(onPressed: () => talk.mute(!talk.muted), color: on, icon: Icon(talk.muted ? Icons.mic_off : Icons.mic, semanticLabel: talk.muted ? tr('Unmute') : tr('Mute')))
                        : const SizedBox(),
                  ),
                if (live.active) TextButton(onPressed: live.back, style: TextButton.styleFrom(foregroundColor: on), child: Text(tr('Open'))),
                IconButton(onPressed: live.leave, color: on, icon: Icon(Icons.close, semanticLabel: tr('Leave'))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
