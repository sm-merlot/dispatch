import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:client/calls/calls.dart';
import 'package:client/calls/media.dart';
import 'package:client/calls/system.dart';
import 'package:client/chat/client.dart';
import 'package:client/chat/state.dart';
import 'package:client/chat/store.dart';
import 'package:client/ui/call_view.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:client/ui/voice_view.dart';
import 'package:client/voice/voice.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'fake_call.dart';
import 'fake_link.dart';

const _ana = 'ana@example.org';

void main() {
  testWidgets('a call covers the app, can be made small, and ends', (t) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = ChatStore(sqlite3.openInMemory())..setContact(const Contact(address: _ana, name: 'Ana', accepted: true));
    final sent = <Map<String, Object?>>[];
    final client = _Client(sent, store);
    final sound = FakeSound();
    final system = FakeSystem();
    var rings = false;
    var starts = 0;
    final all = GlobalKey();
    await t.pumpWidget(RepaintBoundary(key: all, child: ProviderScope(
      overrides: [
        chatProvider.overrideWithValue(client),
        callMediaProvider.overrideWithValue(() => sound),
        ringerProvider.overrideWithValue(FakeRinger((on) => rings = on)),
        callSystemProvider.overrideWithValue(system),
        beepProvider.overrideWithValue(() => Future<void>.delayed(const Duration(milliseconds: 600))),
        voiceRecorderProvider.overrideWithValue(_Mic()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme(Look.classic, Brightness.light),
        builder: (_, child) => CallCover(child: child!),
        home: _Home(() => starts++),
      ),
    )));
    Future<void> picture(String name) async {
      final folder = Platform.environment['SHOTS'];
      if (folder == null) return;
      await t.runAsync(() async {
        final image = await (all.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    void say(String what, [Map<String, String> more = const {}]) => client.onCall!(
        _ana, false, {'id': '1', 'what': what, 'by': 'phone', 'at': DateTime.now().toUtc().toIso8601String(), ...more});

    say('call', {'sdp': 'their offer'});
    await t.pump();
    await t.pump(const Duration(milliseconds: 700));
    expect((rings, find.text('Ana').evaluate().length, find.text('Calls you').evaluate().length), (true, 1, 1));
    await picture('call-ringing');

    // Declined, and it is as if nothing happened.
    await t.tap(find.byIcon(Icons.call_end));
    await t.pump();
    expect((rings, find.text('Calls you').evaluate().length), (false, 0));

    final calls = ProviderScope.containerOf(t.element(find.text('the app'))).read(callsProvider)!;
    sent.clear();
    await calls.start(_ana);
    await t.pump();
    expect(sent.single['sdp'], 'offer');
    void answer(String what, [Map<String, String> more = const {}]) => say(what, {'id': '${sent.first['id']}', ...more});
    expect(find.text('Calling…'), findsOneWidget);
    answer('ring');
    await t.pump();
    expect(find.text('Ringing…'), findsOneWidget);
    answer('answer', {'sdp': 'their answer'});
    await t.pump();
    expect((sound.heard, find.text('Connecting…').evaluate().length), ('their answer', 1));
    sound.onState(MediaState.connected);
    await t.pump();
    expect(find.text('0:00'), findsOneWidget);
    await t.tap(find.byIcon(Icons.mic));
    await t.tap(find.byIcon(Icons.volume_up));
    await t.pump();
    expect((sound.muted, sound.loud), (true, true));
    await t.pump(const Duration(milliseconds: 400));
    await picture('call-talking');

    // Small, with the app usable below it.
    await t.tap(find.byIcon(Icons.keyboard_arrow_down));
    await t.pump();
    expect((find.text('Hang up').evaluate().length, find.text('Ana').evaluate().length), (0, 1));
    await t.tap(find.text('the app'));
    await picture('call-small');
    await t.tap(find.text('Ana'));
    await t.pump();

    sound.onState(MediaState.interrupted);
    await t.pump();
    expect(find.text('Connecting again…'), findsOneWidget);
    sound.onState(MediaState.failed);
    await t.pump();
    expect((find.text('The connection was lost').evaluate().length, sound.closed), (1, true));
    await t.pump(const Duration(seconds: 7));
    expect(find.text('The connection was lost'), findsNothing);

    // Nobody picks up: a message instead.
    sent.clear();
    await calls.start(_ana);
    answer('ring');
    await t.pump(const Duration(seconds: 61));
    expect([for (final s in sent) s['what']], [...List.filled(12, 'call'), 'end'], reason: 'said again for who opens the app late');
    expect(find.text('No answer'), findsOneWidget);
    await picture('call-leave');
    await t.tap(find.byIcon(Icons.voicemail));
    await t.pump();
    expect(find.textContaining('after the tone'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(RecordingBar), findsOneWidget);
    await picture('call-recording');
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 800)));
    await t.tap(find.byIcon(Icons.arrow_upward));
    await t.pump();
    await t.pump();
    expect(client.voices, [(_ana, 3)]);
    expect(find.byType(RecordingBar), findsNothing);

    // The locked phone opened the app for a call: nothing else is to be seen.
    system
      ..did.clear()
      ..opened = (id: '7', chat: _ana, answer: false, locked: true, declined: false)
      ..onOpened!();
    await t.pump();
    await t.pump();
    await t.pump();
    expect(find.text('Connecting…'), findsOneWidget);
    expect(system.did, ['awake true', 'covered']);
    say('call', {'id': '7', 'sdp': 'their offer'});
    await t.pump();
    expect((rings, find.byIcon(Icons.keyboard_arrow_down).evaluate().length), (true, 0));
    say('call', {'id': '7', 'sdp': 'their offer'}); // said again
    await t.pump();
    await t.tap(find.byIcon(Icons.call));
    await t.pump();
    await t.pump();
    sound.onState(MediaState.connected);
    await t.pump();
    expect(find.byIcon(Icons.keyboard_arrow_down), findsNothing);
    expect(system.did, containsAllInOrder(['talking Ana', 'awake false', 'near true']));
    await t.tap(find.byIcon(Icons.call_end));
    await t.pump();
    await t.pump();
    expect((system.did.last, find.text('Ana').evaluate().length), ('over', 0));

    // Picked up on the notification: at once when it comes in.
    system
      ..opened = (id: '8', chat: _ana, answer: true, locked: false, declined: false)
      ..onOpened!();
    await t.pump();
    await t.pump();
    sent.clear();
    say('call', {'id': '8', 'sdp': 'their offer'});
    await t.pump();
    await t.pump();
    expect([for (final s in sent) s['what']], ['ring', 'answer']);
    say('end', {'id': '8', 'why': 'over'});
    await t.pump(const Duration(seconds: 7));

    // The system rings, not the app, and says what was done on its screen.
    system
      ..did.clear()
      ..rung = [];
    say('call', {'id': '20', 'sdp': 'their offer', 'video': 'true'});
    await t.pump();
    await t.pump();
    expect((system.rung!.single, rings), ('20 Ana true', false));
    system
      ..opened = (id: '20', chat: _ana, answer: true, locked: false, declined: false)
      ..onOpened!();
    await t.pump();
    await t.pump();
    expect((sent.last['what'], system.did.contains('answering 20')), ('answer', true));
    system.onMute!(true);
    expect((sound.muted, system.did.last), (true, 'muted true'));
    system.onHangUp!();
    await t.pump();
    expect((sent.last['what'], system.did.contains('ended 20'), find.text('Ana').evaluate().length), ('end', true, 0));

    // Picked up there before their side is heard, then declined there.
    system
      ..opened = (id: '21', chat: _ana, answer: false, locked: false, declined: false)
      ..onOpened!();
    await t.pump();
    await t.pump();
    system
      ..opened = (id: '21', chat: _ana, answer: true, locked: false, declined: false)
      ..onOpened!();
    await t.pump();
    sent.clear();
    say('call', {'id': '21', 'sdp': 'their offer'});
    await t.pump();
    await t.pump();
    expect([for (final s in sent) s['what']], ['ring', 'answer']);
    // A second one meanwhile.
    say('call', {'id': '22', 'sdp': 'their offer'});
    await t.pump();
    expect((sent.last['why'], system.did.last), ('busy', 'ended 22'));
    say('end', {'id': '21', 'why': 'over'});
    await t.pump(const Duration(seconds: 7));
    system
      ..opened = (id: '23', chat: _ana, answer: false, locked: false, declined: true)
      ..onOpened!();
    await t.pump();
    await t.pump();
    expect(client.declined, ['23']);
    say('call', {'id': '23', 'sdp': 'their offer'});
    await t.pump();
    expect(find.text('Ana'), findsNothing);
    system.rung = null;

    // It was over before the app was there.
    system
      ..opened = (id: '9', chat: _ana, answer: false, locked: false, declined: false)
      ..onOpened!();
    await t.pump();
    await t.pump(const Duration(seconds: 41));
    expect(find.text('The call is over'), findsOneWidget);
    await t.pump(const Duration(seconds: 7));

    // With video: one's own picture first, then theirs with one's own in it.
    int seen(String what) => find.text(what).evaluate().length;
    sent.clear();
    system.did.clear();
    await calls.start(_ana, video: true);
    await t.pump();
    expect((sent.single['video'], sent.single['sees'], sound.films), ('true', 'true', true));
    expect((seen('my picture'), seen('their picture')), (1, 0));
    await picture('video-calling');
    answer('answer', {'sdp': 'their answer', 'sees': 'true'});
    sound.onState(MediaState.connected);
    await t.pump();
    expect((sent.last['what'], sent.last['on'], sent.last['for']), ('camera', 'true', 'phone'));
    expect((sound.loud, system.did.contains('awake false'), system.did.last), (true, false, 'near false'));
    answer('camera', {'on': 'true', 'for': 'another device'});
    await t.pump();
    expect(seen('their picture'), 0);
    answer('camera', {'on': 'true'});
    await t.pump();
    expect((seen('my picture'), seen('their picture')), (1, 1));
    await t.tap(find.byIcon(Icons.cameraswitch));
    expect(sound.flips, 1);
    await t.pump(const Duration(milliseconds: 400));
    await picture('video-talking');
    // Without the buttons, and with them again.
    double shown() => t.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
    await t.tap(find.text('their picture'));
    await t.pump(const Duration(milliseconds: 300));
    expect(shown(), 0);
    await t.tap(find.text('their picture'));
    await t.pump(const Duration(milliseconds: 300));
    expect(shown(), 1);
    // Another app in front: no filming, and they know.
    t.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await t.pump();
    expect((sound.films, sent.last['on']), (false, 'false'));
    t.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect((sound.films, sent.last['on']), (true, 'true'));
    // In a small window over another app: only their picture, and filming goes on.
    expect(system.floatsNow, isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.view.physicalSize = const Size(180, 320);
    system.floating.value = true;
    await t.pump();
    expect((seen('my picture'), seen('their picture'), sound.films, find.byIcon(Icons.call_end).evaluate().length), (0, 1, true, 0));
    answer('camera', {'on': 'false'});
    await t.pump();
    expect((seen('my picture'), seen('their picture')), (1, 0));
    t.view.physicalSize = const Size(390, 844);
    system.floating.value = false;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // Both off: a call like any other.
    await t.pump();
    await picture('video-only-mine');
    await t.tap(find.byIcon(Icons.videocam));
    await t.pump();
    expect((sound.films, sound.loud, seen('my picture'), system.did.last), (false, false, 0, 'near true'));
    expect(system.floatsNow, isFalse);
    t.view.physicalSize = const Size(180, 320);
    system.floating.value = true;
    await t.pump();
    expect(find.text('Ana'), findsOneWidget);
    await picture('video-floating');
    t.view.physicalSize = const Size(390, 844);
    system.floating.value = false;
    await t.pump();
    // The camera may not be used.
    sound.blind = true;
    await t.tap(find.byIcon(Icons.videocam));
    await t.pump();
    await t.pump();
    expect((find.textContaining('camera can\'t be used').evaluate().length, sent.last['on']), (1, 'false'));
    sound.blind = false;
    system.onHangUp!();
    await t.pump();

    // A forgotten one ends by itself.
    sent.clear();
    await calls.start(_ana);
    answer('answer', {'sdp': 'their answer', 'sees': 'true'});
    sound.onState(MediaState.connected);
    await t.pump(const Duration(hours: 11));
    sound.onState(MediaState.connected); // again, after an interruption
    expect(calls.call!.isOver, isFalse);
    await t.pump(const Duration(hours: 1, seconds: 1));
    expect((find.textContaining('end after 12 hours').evaluate().length, sent.last['why'], sound.closed), (1, 'over', true));
    await t.pump(const Duration(seconds: 7));

    // Their app is older: only sound.
    sent.clear();
    await calls.start(_ana, video: true);
    answer('answer', {'sdp': 'their answer'});
    sound.onState(MediaState.connected);
    await t.pump();
    await t.pump();
    expect((sound.films, find.byIcon(Icons.videocam).evaluate().length, [for (final s in sent) s['what']].contains('camera')), (false, 0, false));
    await t.tap(find.byIcon(Icons.call_end));
    await t.pump();

    // They call with video: picked up with or without the own camera.
    for (final mine in [true, false]) {
      final id = 'v$mine';
      say('call', {'id': id, 'sdp': 'their offer', 'sees': 'true', 'video': 'true'});
      await t.pump();
      expect(find.text('Calls you with video'), findsOneWidget);
      if (mine) await picture('video-ringing');
      await t.tap(find.byIcon(mine ? Icons.videocam : Icons.call));
      await t.pump();
      await t.pump();
      sound.onState(MediaState.connected);
      await t.pump();
      expect((sound.films, seen('my picture'), seen('their picture')), (mine, mine ? 1 : 0, 1));
      say('end', {'id': id, 'why': 'over'});
      await t.pump();
      expect((seen('their picture'), find.text('Call ended').evaluate().length), (0, 1));
      await t.pump(const Duration(seconds: 7));
      sound.films = false;
    }

    // Without the microphone there is no call.
    sound.refused = true;
    await calls.start(_ana);
    await t.pump();
    expect(find.textContaining('may not use the microphone'), findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    expect(starts, 1, reason: 'the app under it keeps its state');
    await t.pumpWidget(const SizedBox());
    await client.close();
  });
}

class _Home extends StatefulWidget {
  const _Home(this.onStart);
  final VoidCallback onStart;
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  @override
  void initState() {
    super.initState();
    widget.onStart();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: Text('the app')));
}

class _Mic implements VoiceRecorder {
  @override
  Future<bool> start() async => true;
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<Uint8List?> stop() async => Uint8List(3);
  @override
  Future<void> cancel() async {}
}

/// What is said about calls, without the encryption: omemo_test.dart has that.
class _Client extends ChatClient {
  _Client(this._sent, ChatStore store) : super(account: 'me@example.org', domain: '', store: store, link: FakeLink());
  final List<Map<String, Object?>> _sent;
  final voices = <(String, int)>[];
  @override
  Future<bool> sendVoice(String chat, Uint8List bytes) async {
    voices.add((chat, bytes.length));
    return true;
  }

  final declined = <String>[];
  @override
  Future<bool> declineCall(String chat, String id) async {
    declined.add(id);
    return true;
  }

  @override
  Future<bool> sendCall(String chat, Map<String, Object?> what, {bool rings = false}) async {
    _sent.add(what);
    return true;
  }
}
