import 'package:client/ui/games/game_panel.dart' show GameTile;
import 'package:client/games/game.dart';
import 'package:client/chat/client.dart' show ChatClient, quotable;
import 'package:client/chat/store.dart' show ChatStore, Group;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:client/calls/calls.dart';
import 'package:client/calls/media.dart' show MediaState, NoMicrophone;
import 'package:client/calls/talk_media.dart';
import 'package:client/games/talk.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:client/games/brawl.dart' show Fighter;
import 'package:client/games/fast.dart';
import 'package:client/games/invite.dart';
import 'package:client/games/result.dart';
import 'package:client/games/room.dart';
import 'package:client/ui/brawl/painter.dart' show BrawlPainter;
import 'package:client/ui/fast/controls.dart';
import 'package:client/ui/fast/room_screen.dart';
import 'package:client/ui/football/painter.dart' show PitchPainter;
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:client/xmpp/map_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxxmpp/moxxmpp.dart' hide Result;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

import 'package:client/ui/fast/nicknames.dart';
import 'fake_call.dart';
import 'fake_link.dart';
import 'ui_test.dart' as ui;

/// The play server, as one app sees it.
class FakeSocket extends Stream<Object?> implements WebSocket {
  final _in = StreamController<Object?>();
  final said = <Map<String, Object?>>[], pressed = <(int, int)>[];
  @override
  int? closeCode;
  @override
  String? closeReason;

  @override
  void add(Object? data) {
    if (data is String) {
      said.add(jsonDecode(data) as Map<String, Object?>);
    } else if (data is Uint8List) {
      final d = ByteData.sublistView(data);
      pressed.add((d.getUint32(0), d.getUint16(4)));
    }
  }

  void says(Object what) => _in.add(jsonEncode(what));
  void ticks(int from, List<List<int>> all) {
    final d = ByteData(4 + all.length * all.first.length * 2)..setUint32(0, from);
    var at = 4;
    for (final now in all) {
      for (final p in now) {
        d.setUint16(at, p);
        at += 2;
      }
    }
    _in.add(d.buffer.asUint8List());
  }

  @override
  StreamSubscription<Object?> listen(void Function(Object?)? onData, {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      _in.stream.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);
  @override
  Future<Object?> close([int? code, String? reason]) async {
    closeCode = code;
    closeReason = reason;
    unawaited(_in.close());
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// A room of which only what is told matters.
class _Wire extends ChangeNotifier implements Room {
  late void Function(String) to;
  @override
  void Function(String what)? onTold;
  @override
  void tells(String what) => to(what);
  @override
  Out? out;
  @override
  List<Guest> guests = const [];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Notes what is asked of it, and whether the voice chat had let go by then.
class _Calls extends Calls {
  _Calls(ChatClient client, this._talk) : super(client: client, media: FakeSound.new, ringer: FakeRinger((_) {}), system: FakeSystem());
  final FakeTalk _talk;
  final did = <String>[];
  bool free = false;
  @override
  Future<void> start(String chat, {bool video = false, String? id}) async {
    did.add('start $id');
    free = _talk.closed;
  }

  @override
  void follow(String chat, String id) {
    did.add('follow $id');
    free = _talk.closed;
  }
}

class FakeTalk extends TalkMedia {
  final did = <String>[], peers = <String>{};
  bool muted = false, closed = false, refused = false;
  Map<String, double> levelsNow = const {};
  @override
  Future<void> open() async => refused ? throw NoMicrophone() : null;
  @override
  Future<String> offer(String who) async {
    did.add('offer');
    peers.add(who);
    return 'offer';
  }

  @override
  Future<String> answer(String who, String offer) async {
    did.add('answer');
    peers.add(who);
    return 'answer';
  }

  @override
  Future<void> accept(String who, String answer) async => did.add('accept');
  @override
  void mute(bool on) => muted = on;
  @override
  Future<Map<String, double>> levels() async => levelsNow;
  @override
  Future<void> drop(String who) async => peers.remove(who);
  @override
  Future<void> close() async => closed = true;
}

/// Opens a room for [kind] with Ana in it too, who sits second.
Future<FakeSocket> meet(WidgetTester t, FastKind kind, {String? who, TalkMedia? talk, Map<String, Object?> ana = const {}, int others = 1, Object rules = 1, void Function(Result)? onResult, bool again = false, String chat = 'ana@example.net', Calls Function(ChatClient client)? calls}) async {
  if (!again) lastSeat.value = null;
  final link = FakeLink();
  await ui.open(t, store: ui.MemoryStore(), account: ui.MemoryAccount(ui.signedIn), link: link, size: const Size(844, 390));
  link.online();
  await t.pumpAndSettle();
  link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
  await t.pumpAndSettle();
  final socket = FakeSocket();
  final client = chat == 'ana@example.net'
      ? ui.clientOf(t)
      : ChatClient(account: 'me@example.org', domain: '', link: FakeLink(), store: ChatStore(sqlite3.openInMemory())..setGroup(Group(address: chat, name: 'Family', accepted: true, members: const {'me@example.org': 'owner', 'ana@example.net': 'member'})));
  await t.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [callsProvider.overrideWithValue(calls?.call(client)), if (talk != null) talkMediaProvider.overrideWithValue(() => talk)],
    child: RepaintBoundary(
    child: MaterialApp(
      theme: appTheme(const Style(), Brightness.light),
      debugShowCheckedModeBanner: false,
      home: RoomScreen(client, chat, Invite(kind, 'a' * 32, key: talk == null ? null : 'c' * 32), onResult: onResult,
          make: (about) => Room(const MapServer('https://map.example.org/v1/tiles/{z}/{x}/{y}', 'Basic x'), 'a' * 32, about, key: lastSeat.keyFor('a' * 32), connect: (at, _) async {
                expect('$at', 'wss://map.example.org/v1/play/${'a' * 32}');
                return socket;
              })),
    ),
    ),
  ));
  await t.pump();
  await t.pump();
  if (find.text('Next').evaluate().isNotEmpty) {
    if (who != null) await t.tap(find.bySemanticsLabel(who));
    await t.tap(find.text('Next'));
    await t.pump();
  }
  final me = socket.said.lastWhere((w) => w['about'] != null)['about']! as Map<String, Object?>;
  expect((me['who'], me['rules']), ('me@example.org', kind.rules));
  socket.says({'you': 0, if (talk != null) 'tells': true, 'players': [me, for (var i = 0; i < others; i++) {'who': i == 0 ? 'ana@example.net' : 'p$i@example.net', 'rules': rules == 1 ? kind.rules : rules, 'ready': true, ...ana}]});
  await t.pump();
  await t.pump();
  return socket;
}

Future<void> frames(WidgetTester t, int n) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(microseconds: 16667));
  }
}

void main() {
  setUp(() => favourite.value = Fighter.dot);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a nickname for a character: kept, told to the others, and above its head', (t) async {
    addTearDown(() => nicknames.value = const {});
    final s = await meet(t, FastKind.dustUp, ana: {'as': 'whirl', 'nick': '  Dizzy\nLizzy the Magnificent '});
    // There are pings in between.
    Map<String, Object?> about() => s.said.lastWhere((w) => w['about'] != null)['about']! as Map<String, Object?>;
    // Short, and on one line, whatever they send.
    expect((find.text('Ana').evaluate().length, find.text('“Dizzy Lizzy th”').evaluate().length), (1, 1));
    await t.tap(find.byTooltip('Change character'));
    await t.pump();
    await t.ensureVisible(find.text('Give Dot a nickname'));
    await t.tap(find.text('Give Dot a nickname'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), ' Knuckles ');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(about()['nick'], 'Knuckles');
    expect(find.text('“Knuckles”'), findsOneWidget);
    // Each has their own.
    await t.tap(find.bySemanticsLabel('Plank'));
    await t.pumpAndSettle();
    expect(about()['nick'], '');
    await t.tap(find.bySemanticsLabel('Dot'));
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    nicknames.value = const {};
    await nicknames.load();
    expect(nicknames.of(Fighter.dot), 'Knuckles');
    s.says({'you': 0, 'players': [about(), {'who': 'ana@example.net', 'rules': FastKind.dustUp.rules, 'ready': true, 'as': 'whirl', 'nick': 'Lizzy'}]});
    await t.pumpAndSettle();
    await ui.look(t, 'nickname-room');
    await t.tap(find.text('Go!'));
    s.says({'start': s.said.lastWhere((w) => w['start'] != null)['start'], 'seed': 5, 'seats': 2});
    await t.pump();
    await t.pump();
    s.ticks(0, List.filled(120, [0, 0]));
    await frames(t, 110);
    final painter = t.widgetList<CustomPaint>(find.byType(CustomPaint)).map((p) => p.painter).whereType<BrawlPainter>().single;
    expect(painter.names, ['Knuckles', 'Lizzy']);
    await ui.picture(t, 'nickname');
  });

  testWidgets('Dust-up against each other: the room, the fight, and back', (t) async {
    final results = <Result>[];
    final s = await meet(t, FastKind.dustUp, who: 'Plank', ana: {'as': 'whirl'}, onResult: results.add);
    expect(find.text('Ana'), findsOneWidget);
    expect((s.said.last['about']! as Map)['as'], 'plank');
    s.says({'you': 0, 'players': [s.said.last['about'], {'who': 'ana@example.net', 'rules': FastKind.dustUp.rules, 'ready': true, 'as': 'whirl'}]});
    await t.pumpAndSettle();
    await ui.look(t, 'room');
    await t.tap(find.text('Go!'));
    final how = s.said.last['start']!;
    s.says({'start': how, 'seed': 5, 'seats': 2});
    await t.pump();
    await t.pump();
    // Ana runs to the left, and this side to the right.
    s.ticks(0, List.filled(120, [0, 0]));
    await frames(t, 10);
    final thumb = await t.startGesture(const Offset(120, 280));
    await thumb.moveBy(const Offset(40, 0));
    // Not further ahead of the others than a press needs.
    s.ticks(120, List.filled(8, [0, 0]));
    await frames(t, 4);
    expect(s.pressed.single.$2, 2);
    s.ticks(128, List.filled(32, [2, 1]));
    await frames(t, 30);
    await ui.picture(t, 'together');
    await thumb.up();
    // She is away, and the computer stands in for her.
    s.ticks(160, List.filled(40, [0, Fast.gone]));
    await frames(t, 20);
    final painter = t.widgetList<CustomPaint>(find.byType(CustomPaint)).map((p) => p.painter).whereType<BrawlPainter>().single;
    expect((painter.away(0), painter.away(1)), (false, true));
    await ui.picture(t, 'together-away');
    // Back again, she runs over the edge until it is over.
    s.ticks(200, List.filled(6000, [0, 1]));
    await frames(t, 4);
    expect(find.textContaining('You won'), findsOneWidget);
    expect(s.said.lastWhere((w) => w['ping'] == null)['stop'], true);
    await ui.picture(t, 'together-won');
    // Seat 0 says it in the chat.
    final told = results.single;
    expect(told.text(), contains('play: dust-up, room: ${'a' * 32}, round: '));
    expect(told.text(), contains('who: me@example.org ana@example.net, won: 0,'));
    s.says({'you': 0, 'players': [s.said.lastWhere((w) => w['about'] != null)['about']]});
    await frames(t, 2);
    expect(find.textContaining('You won'), findsOneWidget);
    await t.tap(find.text('Back to the room'));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
    expect(find.text('Waiting for the others…'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('back into a game that goes on, as who one was', (t) async {
    final s = await meet(t, FastKind.dustUp, who: 'Plank', ana: {'as': 'whirl'});
    final key = s.said.first['key'];
    await t.tap(find.text('Go!'));
    final how = s.said.lastWhere((w) => w['start'] != null)['start']!, all = [s.said.lastWhere((w) => w['about'] != null)['about'], {'who': 'ana@example.net', 'rules': FastKind.dustUp.rules, 'as': 'whirl'}];
    s.says({'start': how, 'seed': 5, 'seats': 2});
    await t.pump();
    await t.pump();
    s.ticks(0, List.filled(200, [0, 0]));
    await frames(t, 20);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    // The others need not wait.
    expect(s.said.last, {'leave': true});
    // Not asked who one is, and with the same key.
    favourite.value = Fighter.dot;
    final b = await meet(t, FastKind.dustUp, again: true);
    expect((b.said.first['key'], b.said.first['from']), (key, 0));
    b.says({'you': 0, 'players': all});
    b.says({'start': how, 'seed': 5, 'seats': 2});
    await t.pump();
    await t.pump();
    b.ticks(0, [...List.filled(200, [0, 0]), ...List.filled(100, [Fast.gone, 0]), [0, 0]]);
    await frames(t, 4);
    final painter = t.widgetList<CustomPaint>(find.byType(CustomPaint)).map((p) => p.painter).whereType<BrawlPainter>().single;
    expect(painter.game.time, greaterThanOrEqualTo(181));
    expect((painter.game.bodies.first.fighter, painter.away(0)), (Fighter.plank, false));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('who has other rules can\'t play, and a full room says so', (t) async {
    await meet(t, FastKind.dustUp, rules: 99);
    // Hers are newer, and then older.
    expect(find.text('These players need to update the app: You'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    final s = await meet(t, FastKind.dustUp, rules: 2);
    expect(find.text('These players need to update the app: Ana'), findsOneWidget);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Go!')).onPressed, null);
    await s.close(WebSocketStatus.policyViolation, 'full');
    await t.pump();
    await t.pump();
    expect(find.text('This room is full.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  for (final kind in FastKind.values) {
    testWidgets('${kind.id}: who comes late watches, and plays along in the next one', (t) async {
      final s = await meet(t, kind, others: 2, ana: const {'as': 'whirl'});
      final me = s.said.lastWhere((w) => w['about'] != null)['about']! as Map<String, Object?>;
      expect(s.said.first['watch'], true);
      Map<String, Object?> who(String name) => {...me, 'who': '$name@example.net', 'as': 'whirl', 'ready': true};
      s.says({'you': 2, 'players': [who('ana'), who('bo'), me]});
      s.says({'start': Meeting.of(kind).rules, 'seed': 5, 'seats': 2});
      s.says({'watchers': [me]});
      // All that was pressed until now, at once.
      s.ticks(0, List.filled(400, [0, 0]));
      await t.pump();
      await t.pump();
      for (var at = 400; at < 440; at += 2) {
        s.ticks(at, List.filled(2, [0, 0]));
        await t.pump(const Duration(milliseconds: 33));
      }
      expect(t.takeException(), isNull);
      expect((find.byType(Stick).evaluate().length, find.byType(Buttons).evaluate().length), (0, 0));
      expect(find.text('Watching Ana'), findsOneWidget);
      for (final go in ['Fight!', 'Cook!', 'Kick-off!', 'Let\'s party!']) {
        expect(find.text(go), findsNothing);
      }
      await ui.picture(t, 'watch-${kind.id}');
      await t.tap(find.text('Watching Ana'));
      await t.pump();
      expect(find.textContaining('Watching bo'), findsOneWidget);
      // Nothing of it goes to the server.
      expect((s.pressed.length, s.said.where((w) => w['stop'] == true).length), (0, 0));
      // The others are done: with them in the room.
      s.says({'you': 1, 'players': [who('ana'), me]});
      await t.pump();
      await t.pump();
      expect((find.textContaining('Watching').evaluate().length, find.text('Ana').evaluate().isNotEmpty), (0, true));
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('talking: turned on in the room, heard in the game, and muted there', (t) async {
    final media = FakeTalk(), s = await meet(t, FastKind.dustUp, talk: media, ana: {'as': 'whirl'});
    await t.tap(find.text('Voice chat'));
    await t.pumpAndSettle();
    // Ana talks, too.
    final hers = FakeTalk(), room = _Wire(), ana = Talk(room, 'c' * 32, 'ana@example.net', media: () => hers, relays: () async => const []);
    room.to = (what) => s.says({'told': what});
    var passed = 0;
    Future<void> pass() async {
      for (var i = 0; i < 12; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        final all = s.said.where((w) => w['tell'] != null).toList();
        for (final w in all.skip(passed)) {
          room.onTold!(w['tell']! as String);
        }
        passed = all.length;
        await t.pump();
      }
    }

    await t.runAsync(ana.turnOn);
    await pass();
    expect({...media.did, ...hers.did}, {'offer', 'answer', 'accept'});
    media.levelsNow = {media.peers.single: 0.4};
    media.onState(media.peers.single, MediaState.connected);
    await t.pump(const Duration(milliseconds: 500));
    await t.pump();
    expect(find.byIcon(Icons.mic), findsNWidgets(3));
    await ui.look(t, 'talk-room');
    await t.tap(find.text('Go!'));
    s.says({'start': s.said.lastWhere((w) => w['start'] != null)['start'], 'seed': 5, 'seats': 2});
    await t.pump();
    await t.pump();
    s.ticks(0, List.filled(120, [0, 0]));
    await frames(t, 110);
    expect(find.text('Ana'), findsWidgets);
    await ui.picture(t, 'talk');
    // Also who says nothing is in the list, and who is muted.
    Color? name() => t.widgetList<Text>(find.text('Ana')).map((w) => w.style?.color).where((c) => c == const Color(0xff7dffa0)).firstOrNull;
    expect((name() != null, find.byIcon(Icons.mic).evaluate().length), (true, 2));
    media.levelsNow = {};
    ana.mute(true);
    await pass();
    await t.pump(const Duration(milliseconds: 500));
    await t.pump();
    expect((name() != null, find.byIcon(Icons.mic).evaluate().length, find.byIcon(Icons.mic_off).evaluate().length), (false, 1, 1));
    expect(find.text('Ana'), findsWidgets);
    // Somebody came too late, and looks on.
    s.says({'watchers': [{'who': 'bo@example.net'}]});
    await pass();
    expect((find.byIcon(Icons.visibility_outlined).evaluate().length, find.bySemanticsLabel('Watching: 1').evaluate().length), (1, 1));
    await ui.picture(t, 'talk-muted');
    ana.mute(false);
    await t.tap(find.byTooltip('Mute'));
    await pass();
    expect(media.muted, true);
    expect(ana.talkers.values.single.muted, true);
    await t.pumpWidget(const SizedBox());
    await pass();
    expect(media.closed, true);
    expect(ana.talkers, isEmpty);
    ana.dispose();
    await t.pump(const Duration(seconds: 1));
  });

  for (final mine in [true, false]) {
    testWidgets('talking goes on in a call, as ${mine ? 'I' : 'somebody else'} would like', (t) async {
      final media = FakeTalk();
      late _Calls calls;
      final s = await meet(t, FastKind.dustUp, talk: media, ana: {'as': 'whirl'}, chat: 'family@groups.example.org', calls: (client) => calls = _Calls(client, media));
      await t.tap(find.text('Voice chat'));
      await t.pumpAndSettle();
      expect(find.text('Turn into a call'), findsNothing);
      final room = _Wire(), heard = <String>[];
      final ana = Talk(room, 'c' * 32, 'ana@example.net', media: FakeTalk.new, relays: () async => const [])..onCall = heard.add;
      room.to = (what) => s.says({'told': what});
      var passed = 0;
      Future<void> pass() async {
        for (var i = 0; i < 12; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
          final all = s.said.where((w) => w['tell'] != null).toList();
          for (final w in all.skip(passed)) {
            room.onTold!(w['tell']! as String);
          }
          passed = all.length;
          await t.pump();
        }
      }

      await t.runAsync(ana.turnOn);
      await pass();
      expect(find.text('Turn into a call'), findsOneWidget);
      if (mine) await ui.look(t, 'talk-to-call');
      mine ? await t.tap(find.text('Turn into a call')) : ana.becomes('7');
      await pass();
      // The microphone was free by then.
      expect((media.closed, calls.did.single, calls.free), (true, mine ? 'start ${heard.single}' : 'follow 7', true));
      ana.dispose();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }

  testWidgets('the lobby: bots, who is ready, and nobody has to wait for ever', (t) async {
    final s = await meet(t, FastKind.football, ana: {'as': 'brick', 'team': 1, 'ready': false});
    Map<String, Object?> about() => s.said.lastWhere((w) => w['about'] != null)['about']! as Map<String, Object?>;
    List<Object?> bots() => about()['bots'] as List<Object?>? ?? const [];
    void go(bool ready) => s.says({'you': 0, 'alone': true, 'players': [about(), {'who': 'ana@example.net', 'rules': FastKind.football.rules, 'as': 'brick', 'team': 1, if (ready) 'ready': true}]});
    bool able() => t.widget<FilledButton>(find.byWidgetPredicate((w) => w is FilledButton && w.child is Text && (w.child! as Text).data!.startsWith('Go!'))).onPressed != null;
    expect((find.text('Waiting for everyone to be ready').evaluate().length, able()), (1, false));
    for (var i = 0; i < 3; i++) {
      await t.ensureVisible(find.text('Add a bot'));
      await t.tap(find.text('Add a bot'));
      await t.pumpAndSettle();
    }
    // To where somebody is missing, and nobody twice.
    expect([for (final b in bots()) (b! as Map)['team']], [0, 1, 0]);
    expect({for (final b in bots()) (b! as Map)['as'], 'dot', 'brick'}.length, 5);
    await ui.look(t, 'lobby');
    // Another character, a name, and the other team.
    await t.ensureVisible(find.textContaining('Bot · ').first);
    await t.tap(find.textContaining('Bot · ').first);
    await t.pumpAndSettle();
    // By chance it may be that one already.
    for (var i = 0; i < 2; i++) {
      await t.tap(find.bySemanticsLabel('Pretzel').first);
      await t.pumpAndSettle();
    }
    await t.ensureVisible(find.text('Give Pretzel a nickname'));
    await t.tap(find.text('Give Pretzel a nickname'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Salty');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Blues'));
    await t.tap(find.text('Blues'));
    await t.pumpAndSettle();
    await ui.look(t, 'lobby-bot');
    expect(bots().first, {'team': 1, 'as': 'pretzel', 'nick': 'Salty'});
    // Not who the user likes to be.
    expect(favourite.value, Fighter.dot);
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.textContaining('Bot · ').at(1));
    await t.tap(find.textContaining('Bot · ').at(1));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Remove'));
    await t.tap(find.text('Remove'));
    await t.pumpAndSettle();
    expect((bots().length, find.text('Salty').evaluate().length, able()), (2, 1, false));
    go(true);
    await t.pump();
    await t.pump();
    expect((find.text('Everyone\'s ready').evaluate().length, able()), (1, true));
    // The user is in the kitchen.
    await t.pump(const Duration(seconds: 25));
    expect(find.textContaining('Go! '), findsOneWidget);
    expect(s.said.where((w) => w['start'] != null), isEmpty);
    await t.pump(const Duration(seconds: 6));
    final how = s.said.lastWhere((w) => w['start'] != null)['start']! as Map<String, Object?>;
    expect(how['bots'], bots());
    s.says({'start': how, 'seed': 5, 'seats': 2});
    await t.pump();
    await t.pump();
    s.ticks(0, List.filled(300, [0, 0]));
    await frames(t, 200);
    final pitch = t.widgetList<CustomPaint>(find.byType(CustomPaint)).map((p) => p.painter).whereType<PitchPainter>().single;
    expect([...pitch.names.take(3), pitch.names.length], ['You', 'Ana', '🤖 Salty', 4]);
    await ui.picture(t, 'lobby-game');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('the lobby of somebody else: one says when one is ready, and may inherit it', (t) async {
    final s = await meet(t, FastKind.party, ana: {'as': 'brick'});
    Map<String, Object?> about() => s.said.lastWhere((w) => w['about'] != null)['about']! as Map<String, Object?>;
    final ana = {'who': 'ana@example.net', 'rules': FastKind.party.rules, 'as': 'brick', 'bots': [{'as': 'kiwi', 'nick': 'Kev'}, 'nonsense']};
    s.says({'you': 1, 'alone': true, 'players': [ana, about()]});
    await t.pumpAndSettle();
    expect((find.text('Kev').evaluate().length, find.text('Add a bot').evaluate().length, find.text('Go!').evaluate().length), (1, 0, 0));
    await t.tap(find.text('I\'m ready'));
    await t.pump();
    expect(about()['ready'], true);
    s.says({'you': 1, 'alone': true, 'players': [ana, about()]});
    await t.pumpAndSettle();
    expect(find.text('Waiting for Ana to start'), findsOneWidget);
    await ui.look(t, 'lobby-ready');
    // Ana leaves: the bots stay, and this one can go on alone with them.
    s.says({'you': 0, 'alone': true, 'players': [about()]});
    await t.pumpAndSettle();
    expect(about()['bots'], [{'as': 'kiwi', 'nick': 'Kev'}]);
    await ui.look(t, 'lobby-alone');
    await t.tap(find.text('Go!'));
    await t.pump();
    s.says({'start': s.said.lastWhere((w) => w['start'] != null)['start'], 'seed': 5, 'seats': 1});
    await t.pump();
    await t.pump();
    s.ticks(0, List.filled(200, [0]));
    await frames(t, 150);
    expect(find.textContaining('Game 1 of'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('invited in the chat', (t) async {
    final link = FakeLink();
    await ui.open(t, store: ui.MemoryStore(), account: ui.MemoryAccount(ui.signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    final invite = Invite(FastKind.dustUp, 'b' * 32);
    expect(Invite.parse(invite.text())!.room, 'b' * 32);
    expect(Invite.parse(invite.text())!.key, null);
    final talks = Invite.parse(Invite(FastKind.dustUp, 'b' * 32, key: 'c' * 32).text())!;
    expect((talks.room, talks.key), ('b' * 32, 'c' * 32));
    link.receive("<message from='ana@example.net/x' to='me@example.org' type='chat' id='i1'><body>${invite.text()}</body></message>");
    await t.pumpAndSettle();
    expect(find.text('Dust-up: Want to join?'), findsOneWidget);
    await ui.look(t, 'invite');
    expect(quotable(ui.clientOf(t).store.messages('ana@example.net').first), '👾 Dust-up, who dares?');

    // Three games later. Hers says so quietly, as a change of itself.
    const ana = 'ana@example.net', me = 'me@example.org';
    final client = ui.clientOf(t);
    Result round(int n, List<int> won, {List<String> who = const [ana, me]}) => Result(FastKind.dustUp, 'b' * 32, n, who: who, won: won, points: const []);
    void says(String id, Result r) => link.receive("<message from='$ana/x' to='$me' type='chat' id='$id'><body>${r.text()}</body><replace xmlns='urn:xmpp:message-correct:0' id='$id'/></message>");
    says('r1', round(1, [1]));
    says('r2', round(2, [0]));
    // Not hers to say, and one that was said already.
    says('r3', round(3, [0], who: ['bo@example.net', me]));
    client.sayResult(ana, round(2, [1]));
    final before = link.sent.length;
    client.sayResult(ana, round(4, [1]));
    await t.pumpAndSettle();
    final sent = link.sent.skip(before).firstWhere((s) => s.firstTag('body') != null);
    expect(sent.firstTag('replace')!.attributes['id'], sent.id);
    expect([for (final w in client.tallies(ana)['b' * 32]!.wins) (w.who, w.wins)], [(me, 2), (ana, 1)]);
    expect((find.text('Dust-up: You won').evaluate().length, find.text('Wins: You 2 · Ana 1').evaluate().length), (1, 1));
    expect(find.textContaining('the game is over'), findsNothing);
    await ui.look(t, 'scoreboard');
    // Another one joins the tile, and so does a game with turns.
    link.receive("<message from='$ana/x' to='$me' type='chat' id='i2'><body>${const GameMessage(kind: GameKind.ticTacToe, id: 'ttt').text()}</body></message>");
    link.receive("<message from='$ana/x' to='$me' type='chat' id='i3'><body>${Invite(FastKind.party, 'd' * 32).text()}</body></message>");
    says('r5', Result(FastKind.party, 'd' * 32, 5, who: const [ana, me], won: const [0], points: const [6, 2]));
    await t.pumpAndSettle();
    expect((find.byType(GameTile).evaluate().length, find.text('Party games: Ana won').evaluate().length, find.text('Ana 6 · You 2').evaluate().length, find.text('Wins: You 2 · Ana 2').evaluate().length), (1, 1, 1, 1));
    // How well it went in a kitchen: the best of each counts.
    link.receive("<message from='$ana/x' to='$me' type='chat' id='i4'><body>${Invite(FastKind.kitchen, 'e' * 32).text()}</body></message>");
    says('r6', Result(FastKind.kitchen, 'e' * 32, 6, who: const [ana, me], won: const [], points: const [13]));
    await t.pumpAndSettle();
    expect(find.text('Too many cooks: Best together: 13'), findsOneWidget);
    for (final (n, points) in const [[200, 0, 2], [90, 0, 1], [320, 3, 3], [20, 1, 0]].indexed) {
      says('k$n', Result(FastKind.kitchen, 'e' * 32, 10 + n, who: const [ana, me], won: const [], points: points));
    }
    await t.pumpAndSettle();
    expect('${client.kitchenStars(ana)}', '{0: 2, 3: 3, 1: 0}');
    expect((find.text('Too many cooks: Two rooms ☆☆☆').evaluate().length, find.text('Points: 20 · ⭐ 5/30').evaluate().length), (1, 1));
    await ui.look(t, 'tile-live');
    await t.tap(find.byIcon(Icons.expand_more));
    await t.pumpAndSettle();
    expect((find.text('Dust-up: You won').evaluate().length, find.textContaining('Tic-tac-toe').evaluate().isNotEmpty), (1, true));
    await ui.look(t, 'tile-live-open');
    await t.tap(find.text('Join'));
    await frames(t, 20);
    // This chat server knows of no play server.
    await t.pump(const Duration(seconds: 4));
    await t.pump();
    expect(find.text('The game server can\'t be reached.'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await ui.close(t);
  });
}
