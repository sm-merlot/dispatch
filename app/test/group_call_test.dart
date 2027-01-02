import 'dart:async';

import 'package:client/calls/calls.dart';
import 'package:client/calls/media.dart';
import 'package:client/calls/note.dart';
import 'package:client/calls/system.dart';
import 'package:client/calls/webrtc.dart' show shares;
import 'package:client/chat/client.dart';
import 'package:client/chat/state.dart';
import 'package:client/chat/store.dart';
import 'package:client/ui/call_view.dart';
import 'package:client/ui/group_call_view.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'fake_call.dart';
import 'fake_link.dart';
import 'ui_test.dart' as ui;

const room = 'family@groups.example.org';

/// A group where everybody hears what one says, also the one who said it.
class Room {
  final all = <Member>[];
  final said = <(String, Map<String, Object?>, bool rings, bool over)>[];
  Member add(String name) {
    final m = Member(this, '$name@example.org');
    all.add(m);
    return m;
  }
}

class Member extends ChatClient {
  Member(this.room_, String address)
      : super(account: address, domain: '', link: FakeLink(), store: ChatStore(sqlite3.openInMemory())
            ..setGroup(Group(address: room, name: 'Family', accepted: true, members: {for (final n in ['ana', 'ben', 'cleo', 'dan', 'eva', 'finn']) '$n@example.org': 'member'}))) {
    calls = Calls(client: this, media: FakeSound.new, groupMedia: () => media = FakeGroup()..stuck = stuck, ringer: FakeRinger((on) => rings = on), system: system);
  }
  final Room room_;
  late final Calls calls;
  final system = FakeSystem();
  FakeGroup? media;
  bool rings = false, away = false, stuck = false;
  final wrote = <String>[];

  @override
  Future<bool> sendCall(String chat, Map<String, Object?> what, {bool rings = false, bool over = false}) async {
    if (away) return false;
    room_.said.add((account, what, rings, over));
    if (chat != room) {
      for (final m in [...room_.all]) {
        if (m.account == chat) Timer(const Duration(milliseconds: 1), () => m.onCall?.call(account, false, {...what, 'who': account}));
      }
      return true;
    }
    for (final m in [...room_.all]) {
      if (!m.away) Timer(const Duration(milliseconds: 1), () => m.onCall?.call(chat, m.account == account, {...what, 'who': account}));
    }
    return true;
  }

  @override
  String sendAside(String chat, String text, {String? id}) {
    wrote.add('${id!.split('-').take(2).where((p) => p.length < 8).join('-')} ${CallNote.parse(text)!.outcome.name}');
    return id;
  }

  Call? get call => calls.call;
  int get connected => call?.group?.people.values.where((f) => f.connected).length ?? -1;
}

void main() {
  void timed(String what, void Function(FakeAsync time, Room room) body) => test(what, () => fakeAsync((time) {
        final room = Room();
        body(time, room);
        for (final m in room.all) {
          m.calls.dispose();
        }
        time.elapse(const Duration(seconds: 1));
      }, initialTime: DateTime.now()));
  const soon = Duration(seconds: 1);

  timed('five ring, join one after the other, and each is connected with each', (time, r) {
    final [ana, ben, cleo, dan, eva, finn] = [for (final n in ['ana', 'ben', 'cleo', 'dan', 'eva', 'finn']) r.add(n)];
    unawaited(ana.calls.start(room, video: true));
    time.elapse(soon);
    expect((ana.call!.phase, ben.rings, ben.call!.phase, ben.call!.video), (CallPhase.calling, true, CallPhase.ringing, true));
    expect(r.said.where((s) => s.$3), hasLength(1), reason: 'one notification');
    for (final m in [ben, cleo, dan, eva]) {
      unawaited(m.calls.pickUp());
      time.elapse(soon);
      expect(m.rings, false);
    }
    for (final m in [ana, ben, cleo, dan, eva]) {
      expect((m.account, m.connected, m.call!.phase), (m.account, 4, CallPhase.talking));
    }
    final did = [for (final m in r.all) ...?m.media?.did];
    for (final what in ['offer', 'answer', 'accept']) {
      expect(did.where((d) => d == what), hasLength(10), reason: what);
    }
    // No more than five.
    unawaited(finn.calls.pickUp());
    time.elapse(soon);
    expect((finn.call!.phase, finn.call!.why, ana.connected), (CallPhase.over, 'The call is full: 5 people at most', 4));
    // What one shows small is sent small.
    final me = ben.call!.group!.people.values.firstWhere((f) => f.who == ana.account);
    expect((me.camera, ben.calls.going(room)), (true, null));
    ben.calls.sees({me.by: Shown.corner});
    time.elapse(soon);
    expect(ana.media!.by.values.where((v) => v.size == Shown.corner), hasLength(1));
    ben.calls.toggleMute();
    time.elapse(soon);
    expect(ana.call!.group!.people.values.where((f) => f.muted).single.who, ben.account);
    // Who speaks comes in front, and stays there.
    final cleoAt = ana.call!.group!.people.values.firstWhere((f) => f.who == cleo.account).by;
    ana.media!.levelsNow = {cleoAt: 0.4};
    time.elapse(soon);
    expect((ana.call!.group!.front!.who, ana.call!.group!.front!.loud), (cleo.account, true));
    ana.media!.levelsNow = const {};
    time.elapse(soon);
    expect((ana.call!.group!.front!.who, ana.call!.group!.front!.loud), (cleo.account, false));
    // It goes on without who began it, and ends with the last one.
    for (final m in [ana, cleo, dan]) {
      m.calls.end();
      time.elapse(soon);
    }
    expect((ana.call, ben.connected, ana.calls.going(room)!.people.length), (null, 1, 2));
    time.elapse(const Duration(minutes: 1));
    ben.calls.end();
    time.elapse(soon);
    expect((eva.call!.isOver, ana.calls.going(room)), (true, null));
    expect([for (final m in r.all) ...m.wrote], ['callend talked']);
  });

  timed('who declined, or came late, joins from the chat', (time, r) {
    final [ana, ben, cleo] = [for (final n in ['ana', 'ben', 'cleo']) r.add(n)];
    final ben2 = r.add('ben');
    cleo.away = true;
    unawaited(ana.calls.start(room));
    time.elapse(soon);
    expect((ben.rings, ben2.rings), (true, true));
    ben.calls.end();
    time.elapse(const Duration(seconds: 10));
    expect((ben.rings, ben2.rings, ben.call, ben2.call, ana.call!.phase), (false, false, null, null, CallPhase.calling));
    unawaited(ben.calls.start(room));
    time.elapse(const Duration(minutes: 2));
    expect((ben.connected, ana.connected, ben2.call), (1, 1, null));
    cleo.away = false;
    time.elapse(Calls.beat + soon);
    // Long after it began: it doesn't ring, and can be joined.
    expect((cleo.rings, cleo.calls.going(room)!.people.length), (false, 2));
    unawaited(cleo.calls.start(room));
    time.elapse(soon);
    expect((cleo.connected, ana.connected, r.said.where((s) => s.$3).length), (2, 2, 1));
  });

  timed('the other device of an account stops ringing', (time, r) {
    final ana = r.add('ana'), ben = r.add('ben'), ben2 = r.add('ben');
    unawaited(ana.calls.start(room));
    time.elapse(soon);
    unawaited(ben.calls.pickUp());
    time.elapse(soon);
    expect((ben.connected, ben2.rings, ben2.call!.why), (1, false, 'Answered on another device'));
    // The server takes the notification away.
    expect(r.said.where((s) => s.$4).single.$1, ben.account);
  });

  timed('two who call at the same moment end up in one call', (time, r) {
    final ana = r.add('ana'), ben = r.add('ben'), cleo = r.add('cleo');
    unawaited(ana.calls.start(room));
    unawaited(ben.calls.start(room));
    time.elapse(const Duration(seconds: 3));
    expect((ana.connected, ben.connected, ana.call!.id == ben.call!.id), (1, 1, true));
    expect((cleo.rings, cleo.call!.id), (true, ana.call!.id));
    expect([...ana.wrote, ...ben.wrote], isEmpty);
  });

  timed('those who talked in a game go on in a call, which rings for nobody', (time, r) {
    final [ana, ben, cleo, dan] = [for (final n in ['ana', 'ben', 'cleo', 'dan']) r.add(n)];
    unawaited(ana.calls.start(room, id: 'game'));
    // Ben hears of it before the call comes, and Cleo after that.
    ben.calls.follow(room, 'game');
    time.elapse(soon);
    cleo.calls.follow(room, 'game');
    time.elapse(soon);
    expect([ana.connected, ben.connected, cleo.connected], [2, 2, 2]);
    expect((dan.rings, dan.call, dan.calls.going(room)!.people.length, r.said.any((s) => s.$3)), (false, null, 3, false));
    // Who leaves isn't called back.
    ben.calls.end();
    time.elapse(const Duration(minutes: 1));
    expect((ben.call, ana.connected), (null, 1));
  });

  for (final late in [false, true]) {
    timed('of two, the other one answers by itself ${late ? 'once it knows' : 'at once'}', (time, r) {
      final ana = r.add('ana'), ben = r.add('ben');
      if (!late) ben.calls.follow(ana.account, 'game');
      unawaited(ana.calls.start(ben.account, id: 'game'));
      time.elapse(soon);
      if (late) ben.calls.follow(ana.account, 'game');
      time.elapse(soon);
      expect((ben.rings, ben.call!.phase, ben.call!.id), (false, CallPhase.connecting, 'game'));
      expect(r.said.map((s) => s.$2['what']), contains('answer'));
    });
  }

  timed('nobody picks up', (time, r) {
    final ana = r.add('ana'), ben = r.add('ben');
    unawaited(ana.calls.start(room));
    time.elapse(const Duration(seconds: 62));
    expect((ana.call!.why, ben.call, ben.rings, ana.wrote.single), ('No answer', null, false, 'callend-missed missed'));
    expect(ben.calls.going(room), null);
  });

  // Who makes the offer depends on random names.
  for (var i = 1; i <= 12; i++) {
    timed('who is cut off is gone after a while, and comes back ($i)', (time, r) {
      final ana = r.add('ana'), ben = r.add('ben'), cleo = r.add('cleo');
      unawaited(ana.calls.start(room));
      time.elapse(soon);
      unawaited(ben.calls.pickUp());
      unawaited(cleo.calls.pickUp());
      time.elapse(const Duration(seconds: 70));
      expect(ana.connected, 2);
      cleo.away = true;
      for (final m in [ana, ben]) {
        m.media!.stuck = true;
        m.media!.onState(m.call!.group!.people.values.firstWhere((f) => f.who == cleo.account).by, MediaState.failed);
      }
      time.elapse(const Duration(seconds: 50));
      expect((ana.call!.group!.people.length, ben.call!.group!.people.length, ana.connected), (1, 1, 1));
      cleo.away = ana.media!.stuck = ben.media!.stuck = false;
      time.elapse(const Duration(minutes: 1));
      expect((ana.connected, ben.connected), (2, 2));
    });
  }

  timed('opened from the notification, and answered there', (time, r) {
    final ana = r.add('ana'), ben = r.add('ben');
    ben.away = true;
    unawaited(ana.calls.start(room));
    time.elapse(const Duration(seconds: 8));
    ben
      ..away = false
      ..system.opened = (id: ana.call!.id, chat: room, account: '', answer: true, locked: true, declined: false)
      ..system.onOpened!();
    time.elapse(const Duration(seconds: 7));
    expect((ben.connected, ben.call!.locked, ana.connected), (1, true, 1));
  });

  test('all that is sent fits through a usual upload', () {
    int sum(List<Shown> sizes, {bool less = false}) => shares({for (final (i, s) in sizes.indexed) '$i': (size: s, less: less)}).values.fold(0, (a, b) => a + b.bitrate);
    expect(sum(List.filled(4, Shown.large)), 2400000);
    expect(sum(List.filled(4, Shown.grid)), 2000000);
    expect(sum(List.filled(4, Shown.grid), less: true), 1000000);
    expect(sum([Shown.hidden, Shown.corner]), 100000);
    expect([for (final n in [1, 2, 3, 4, 5]) GroupFaces.columns(n, 0.6)], [1, 1, 1, 2, 2]);
    expect([for (final n in [1, 2, 3, 4, 5]) GroupFaces.columns(n, 2)], [1, 2, 3, 2, 3]);
  });

  testWidgets('the screen: all alike, one large, small, and a bar in the chat', (t) async {
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final r = Room();
    final [ana, ben, cleo, dan, eva] = [for (final n in ['ana', 'ben', 'cleo', 'dan', 'eva']) r.add(n)];
    Future<void> show(Member m, Size size) async {
      t.view.physicalSize = size;
      await t.pumpWidget(RepaintBoundary(
        key: ValueKey(m),
        child: ProviderScope(
          overrides: [
            chatProvider.overrideWithValue(m),
            callsProvider.overrideWithValue(m.calls),
            callSystemProvider.overrideWithValue(m.system),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(const Style(), Brightness.light),
            builder: (_, child) => CallCover(child: child!),
            home: Scaffold(body: Column(children: [GoingCall(client: m, chat: room), const Expanded(child: Center(child: Text('the chat')))])),
          ),
        ),
      ));
      await t.pump(const Duration(milliseconds: 600));
    }

    const phone = Size(390, 844);
    await show(ana, phone);
    unawaited(ana.calls.start(room, video: true));
    await t.pump(const Duration(seconds: 1));
    await ui.picture(t, 'group-calling');
    await show(ben, phone);
    await t.pump(const Duration(seconds: 1));
    expect((find.text('Family').evaluate().length, find.text('Incoming video call').evaluate().length), (1, 1));
    await ui.picture(t, 'group-ringing');
    for (final m in [ben, cleo, dan, eva]) {
      unawaited(m.calls.pickUp(video: m == cleo));
      await t.pump(const Duration(seconds: 1));
    }
    ben.calls.toggleMute();
    await show(ana, phone);
    for (final name in ['You', 'ben', 'cleo', 'dan', 'eva']) {
      expect(find.text(name), findsOneWidget);
    }
    expect((find.text('their picture').evaluate().length, find.text('my picture').evaluate().length, find.byIcon(Icons.mic_off).evaluate().length), (1, 1, 1));
    await t.pump(const Duration(seconds: 1));
    String of(Member m) => ana.call!.group!.people.values.firstWhere((f) => f.who == m.account).by;
    Shown? seen(Member by) => by.media!.by.values.where((v) => v.size != Shown.grid).firstOrNull?.size;
    expect(seen(cleo), null);
    ana.media!.levelsNow = {of(dan): 0.5};
    await t.pump(const Duration(milliseconds: 500));
    await t.pump(const Duration(milliseconds: 200));
    await ui.picture(t, 'group-grid');
    await t.tap(find.text('cleo'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect((ana.call!.group!.front!.who, seen(cleo), seen(dan)), (cleo.account, Shown.large, Shown.corner));
    await ui.picture(t, 'group-large');
    for (final (size, name) in [(const Size(844, 390), 'side'), (const Size(1200, 800), 'computer'), (const Size(320, 568), 'small')]) {
      await show(ana, size);
      await ui.picture(t, 'group-large-$name');
    }
    await t.tap(find.bySemanticsLabel('Show everyone the same size'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    for (final (size, name) in [(const Size(844, 390), 'side'), (const Size(1200, 800), 'computer'), (const Size(320, 568), 'small')]) {
      await show(ana, size);
      await ui.picture(t, 'group-grid-$name');
    }
    // Made small nothing is seen of them.
    await t.tap(find.bySemanticsLabel('Back to chats'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect((seen(cleo), find.text('Join').evaluate().length), (Shown.hidden, 0));
    ana.calls.end();
    await t.pump(const Duration(seconds: 1));
    expect((find.text('Call in progress').evaluate().length, find.text('Join').evaluate().length), (1, 1));
    await ui.picture(t, 'group-join');
    await t.tap(find.text('Join'));
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(ana.connected, 4);
    for (final m in r.all) {
      m.calls.end();
    }
    await t.pump(const Duration(seconds: 10));
    await t.pumpWidget(const SizedBox());
    for (final m in r.all) {
      m.calls.dispose();
    }
    await t.pump(const Duration(seconds: 40));
  });
}
