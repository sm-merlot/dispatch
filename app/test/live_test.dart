
import 'dart:async' show unawaited;

import 'package:client/calls/calls.dart';
import 'package:client/calls/talk_media.dart';
import 'package:client/chat/client.dart';
import 'package:client/chat/state.dart';
import 'package:client/chat/store.dart';
import 'package:client/games/invite.dart';
import 'package:client/games/result.dart';
import 'package:client/games/room.dart';
import 'package:client/ui/fast/live.dart';
import 'package:client/ui/fast/nicknames.dart';
import 'package:client/ui/fast/room_screen.dart';
import 'package:client/ui/games/call_games.dart' show appNavigator;
import 'package:client/ui/games/game_panel.dart' show GameTile;
import 'package:client/ui/games/new_game.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:client/xmpp/map_server.dart';
import 'package:client/xmpp/message.dart' show Incoming;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'fake_link.dart';
import 'room_test.dart' show FakeSocket, FakeTalk;
import 'ui_test.dart' as ui;

class _Client extends ChatClient {
  @override
  Future<MapServer?> mapServer() async => const MapServer('https://map.example.org/v1/tiles/{z}/{x}/{y}', 'Basic x');
  _Client(String account) : super(account: account, domain: '', link: FakeLink(), store: ChatStore(sqlite3.openInMemory()));
}

class _Who extends Notifier<ChatClient?> {
  _Who(this._first);
  final ChatClient _first;
  @override
  ChatClient? build() => _first;
  void now(ChatClient client) => state = client;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('back leads to the chats, and the game goes on without moving', (t) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    lastSeat.value = null;
    final socket = FakeSocket(), last = FakeSocket(), media = FakeTalk();
    final client = _Client('me@example.org'), other = _Client('other@example.org');
    final who = NotifierProvider<_Who, ChatClient?>(() => _Who(client));
    LiveGame game(Invite invite) => LiveGame(client, 'ana@example.net', invite, make: (about) => Room(const MapServer('https://map.example.org/v1/tiles/{z}/{x}/{y}', 'Basic x'), invite.room, about, key: lastSeat.keyFor(invite.room), connect: (_, _) async => socket));
    client.store.addAll([Incoming(chat: 'ana@example.net', mine: true, at: DateTime.now().toUtc(), body: Invite(FastKind.dustUp, 'd' * 32).text(), id: 'i1')]);
    await t.pumpWidget(RepaintBoundary(
      child: ProviderScope(
        overrides: [
          chatProvider.overrideWith((ref) => ref.watch(who)),
          callsProvider.overrideWithValue(null),
          talkMediaProvider.overrideWithValue(() => media),
        ],
        child: MaterialApp(
          navigatorKey: appNavigator,
          debugShowCheckedModeBanner: false,
          theme: appTheme(const Style(), Brightness.light),
          builder: (_, child) => LiveCover(child: child!),
          home: const Scaffold(body: Center(child: TextField(decoration: InputDecoration(labelText: 'the chat')))),
        ),
      ),
    ));
    final container = ProviderScope.containerOf(t.element(find.text('the chat'))), live = container.read(liveGameProvider);
    final invite = Invite(FastKind.dustUp, 'a' * 32, key: 'c' * 32);
    Future<void> frames(int n) async {
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
    }

    Map<String, Object?> about() => socket.said.lastWhere((w) => w['about'] != null)['about']! as Map<String, Object?>;
    void players({bool away = false}) => socket.says({
          'you': 0,
          'tells': true,
          'players': [about(), {'who': 'ana@example.net', 'rules': FastKind.dustUp.rules, 'ready': true, 'as': 'whirl', if (away) 'away': true}],
        });
    live.open(game(invite));
    await frames(5);
    await t.tap(find.text('Next'));
    await frames(5);
    players();
    await frames(5);
    await t.tap(find.text('Voice chat'));
    await frames(5);
    expect((find.text('Everyone\'s ready').evaluate().length, about()['away']), (1, null));

    // In the chats: the room is kept, and the others know.
    await t.binding.handlePopRoute();
    await frames(5);
    expect((find.textContaining('2 people in the room · Everyone\'s ready').evaluate().length, find.byType(RoomScreen).evaluate().length, about()['away'], media.closed), (1, 0, true, false));
    players();
    await t.enterText(find.byType(TextField), 'back in a moment');
    await ui.picture(t, 'live-away');
    await t.tap(find.bySemanticsLabel('Mute'));
    await frames(2);
    expect(media.muted, true);
    // The same invitation leads back into the same room.
    final rooms = socket.said.where((w) => w['key'] != null).length;
    live.open(game(invite));
    await frames(5);
    expect((find.byType(RoomScreen).evaluate().length, about()['away'], socket.said.where((w) => w['key'] != null).length), (1, null, rooms));
    players(away: true);
    await frames(3);
    expect(find.byIcon(Icons.forum_outlined), findsOneWidget);
    t.view.physicalSize = const Size(844, 390);
    await frames(3);
    await ui.picture(t, 'live-room');
    t.view.physicalSize = const Size(390, 844);

    // It begins while they are in their chats.
    await t.tap(find.text('Go!'));
    await t.binding.handlePopRoute();
    await frames(5);
    socket.says({'start': socket.said.lastWhere((w) => w['start'] != null)['start'], 'seed': 5, 'seats': 2});
    await frames(3);
    expect(find.text('The game is on'), findsOneWidget);
    await frames(20);
    await ui.picture(t, 'live-on');
    await t.tap(find.text('The game is on'));
    await frames(3);
    socket.ticks(0, List.filled(150, [0, 0]));
    await frames(30);
    expect((live.away, find.text('The game is on').evaluate().length), (false, 0));
    // What is pressed when they go is let go.
    socket.ticks(150, List.filled(30, [0, 0]));
    await frames(2);
    final pressed = socket.pressed.length, stick = await t.startGesture(const Offset(80, 700));
    await stick.moveBy(const Offset(60, 0));
    await frames(4);
    expect(socket.pressed.length, greaterThan(pressed));
    expect(socket.pressed.last.$2, isNot(0));
    await t.binding.handlePopRoute();
    socket.ticks(180, List.filled(30, [0, 0]));
    await frames(6);
    expect((live.away, socket.pressed.last.$2), (true, 0));
    final sent = socket.pressed.length;
    await stick.moveBy(const Offset(-60, 30));
    await frames(10);
    expect(socket.pressed.length, sent);
    await stick.up();
    await t.tap(find.text('The game is on'));
    await frames(5);
    expect(live.away, false);

    // Leaving is its own button, and ends the voice chat.
    await t.binding.handlePopRoute();
    await frames(3);
    await t.tap(find.bySemanticsLabel('Leave'));
    await frames(5);
    await t.pump(const Duration(seconds: 1));
    expect((live.game, media.closed, socket.said.last['leave'], find.text('Dust-up').evaluate().length), (null, true, true, 0));

    // Whoever invited can close the room for all.
    container.read(liveGameProvider).open(LiveGame(client, 'ana@example.net', const Invite(FastKind.dustUp, 'dddddddddddddddddddddddddddddddd'), make: (about) => Room(const MapServer('https://map.example.org/v1/tiles/{z}/{x}/{y}', 'Basic x'), 'd' * 32, about, connect: (_, _) async => last)));
    await frames(5);
    if (find.text('Next').evaluate().isNotEmpty) await t.tap(find.text('Next'));
    await frames(5);
    last.says({'you': 0, 'players': [last.said.lastWhere((w) => w['about'] != null)['about']]});
    await frames(5);
    await t.ensureVisible(find.text('Close the room for everyone'));
    await frames(20);
    await ui.picture(t, 'live-close');
    await t.tap(find.text('Close the room for everyone'));
    await frames(5);
    expect((live.game, last.said.any((w) => w['close'] == true)), (null, true));
    final asked = client.store.aboutGames('ana@example.net').firstWhere((m) => Invite.parse(m.body) != null);
    expect(client.hasClosed('ana@example.net', Invite.parse(asked.body)!, asked), true);
    expect(client.tallies('ana@example.net'), isEmpty);

    // Another account is not in this one's game.
    live.open(game(Invite(FastKind.dustUp, 'b' * 32)));
    await frames(5);
    container.read(who.notifier).now(other);
    await frames(5);
    expect(live.game, null);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });

  testWidgets('the invitation tells who is there, and leads in, back and out', (t) async {
    t.view
      ..physicalSize = const Size(390, 300)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    lastSeat.value = null;
    final client = _Client('me@example.org'), asked = <String>[];
    Peek? now = (people: 2, playing: false, watch: false);
    final invite = Invite(FastKind.kitchen, 'e' * 32);
    void says(String id, bool mine, String body) => client.store.addAll([Incoming(chat: 'ana@example.net', mine: mine, at: DateTime.now().toUtc(), body: body, id: id)]);
    says('i1', false, invite.text());
    await t.pumpWidget(RepaintBoundary(
      child: ProviderScope(
        overrides: [
          chatProvider.overrideWithValue(client),
          callsProvider.overrideWithValue(null),
          peekProvider.overrideWithValue((server, room) async {
            asked.add(room);
            return now;
          }),
        ],
        child: MaterialApp(
          navigatorKey: appNavigator,
          debugShowCheckedModeBanner: false,
          theme: appTheme(const Style(), Brightness.light),
          builder: (_, child) => LiveCover(child: child!),
          home: Scaffold(body: Consumer(builder: (_, ref, _) => Column(children: [LiveDock(client, 'ana@example.net'), GameTile([for (final m in client.store.messages('ana@example.net')) if (Invite.parse(m.body) != null) m], client: client, chat: 'ana@example.net', newest: true, onDelete: () {})]))),
        ),
      ),
    ));
    Future<void> settle([int seconds = 0]) async {
      await t.pump(Duration(seconds: seconds));
      await t.pump();
      await t.pump();
    }

    List<bool> there(List<String> all) => [for (final text in all) find.textContaining(text).evaluate().isNotEmpty];
    await settle();
    expect((there(['2 people in the room', 'Open']).join(' '), find.text('Join').evaluate().length), ('true false', 1));
    await ui.picture(t, 'invite-join');
    // It began without this one.
    now = (people: 3, playing: true, watch: false);
    await settle(5);
    expect(there(['3 people in the room · playing now', 'Join']), [true, false]);
    now = (people: 0, playing: false, watch: false);
    await settle(5);
    expect(there(['in the room', 'Join']), [false, true]);

    final live = ProviderScope.containerOf(t.element(find.byType(GameTile))).read(liveGameProvider);
    live.open(LiveGame(client, 'ana@example.net', invite, make: (about) => Room(const MapServer('https://map.example.org/v1/tiles/{z}/{x}/{y}', 'Basic x'), invite.room, about, connect: (_, _) async => FakeSocket())));
    live.goAway();
    now = (people: 1, playing: false, watch: false);
    await settle(5);
    expect(there(['You\'re in the room', '1 person in the room', 'Open', 'Join']), [true, false, true, false]);
    await ui.picture(t, 'invite-in');
    live.says(invite.room, line: 'x', playing: true);
    await settle();
    expect(there(['The game is on', 'Open']), [true, true]);
    // Nor can a new one be started, in any chat.
    t.view.physicalSize = const Size(390, 2400);
    unawaited(newGame(t.element(find.byType(GameTile)), client, 'ben@example.net'));
    await settle();
    await settle(1);
    expect(there(['One live game at a time: Too many cooks is still open']), [true]);
    await t.tap(find.text('Party games'), warnIfMissed: false);
    await settle(1);
    expect((live.game!.invite.room, live.away), (invite.room, true));
    appNavigator.currentState!.pop();
    await settle(1);
    t.view.physicalSize = const Size(390, 300);
    await settle();
    // One game at a time: another invitation leads back to this one.
    live.open(LiveGame(client, 'ben@example.net', Invite(FastKind.party, 'f' * 32)));
    expect((live.away, live.game!.invite.room), (false, invite.room));
    live.goAway();
    await settle();
    await t.tap(find.text('Open'));
    await settle();
    expect(live.away, false);
    live.goAway();
    await settle();
    await t.tap(find.bySemanticsLabel('Leave'));
    await settle();
    expect((live.game, find.text('Join').evaluate().length), (null, 1));

    // A room that nothing happened in for too long is gone, also for who was
    // still in it.
    final socket = FakeSocket();
    live.open(LiveGame(client, 'ana@example.net', invite, make: (about) => Room(const MapServer('https://map.example.org/v1/tiles/{z}/{x}/{y}', 'Basic x'), invite.room, about, connect: (_, _) async => socket)));
    await settle();
    live.goAway();
    await settle();
    expect(there(['Open']), [true]);
    unawaited(socket.close(1008, 'closed'));
    await settle(1);
    expect(there(['This room was closed.', 'Open', 'Join']), [true, false, true]);
    await t.tap(find.bySemanticsLabel('Leave'));
    await settle();

    // Closed by who sent it, not by somebody else.
    says('c1', true, Result.closes(FastKind.kitchen, invite.room, 'me@example.org').text());
    (t.element(find.byType(Consumer).last)).markNeedsBuild();
    await settle();
    expect(there(['Join']), [true]);
    says('c2', false, Result.closes(FastKind.kitchen, invite.room, 'ana@example.net').text());
    t.element(find.byType(Consumer).last).markNeedsBuild();
    await settle();
    expect(there(['The room is closed', 'Join']), [true, false]);
    // Nobody asks any more.
    final before = asked.length;
    await settle(20);
    expect(asked.length, before);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
