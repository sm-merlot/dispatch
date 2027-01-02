import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:client/calls/calls.dart';
import 'package:client/calls/media.dart';
import 'package:client/calls/preview.dart';
import 'package:client/calls/system.dart';
import 'package:client/chat/client.dart';
import 'package:client/chat/state.dart';
import 'package:client/chat/store.dart';
import 'package:client/ui/call_devices_screen.dart';
import 'package:client/ui/call_view.dart';
import 'package:client/games/game.dart';
import 'package:client/games/invite.dart';
import 'package:client/ui/fast/live.dart';
import 'package:client/ui/fast/room_screen.dart';
import 'package:client/ui/games/call_games.dart';
import 'package:client/ui/games/game_panel.dart' show openGameProvider;
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:client/ui/voice_view.dart';
import 'package:client/voice/voice.dart';
import 'package:client/xmpp/message.dart' show Incoming;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'fake_call.dart';
import 'fake_link.dart';
import 'ui_test.dart' as ui_test;

const _ana = 'ana@example.org';

void main() {
  test('devices to choose from, as each system lists them', () {
    List<String> chosen(TargetPlatform system, List<(String, String, String, String?)> all) => [
          for (final d in devicesToChoose([for (final (kind, id, label, group) in all) (kind: kind, id: id, label: label, group: group)], system))
            '${d.kind.name} ${d.id} ${d.label} ${d.place?.name ?? ''}'.trim(),
        ];
    expect(
        chosen(TargetPlatform.android, [
          ('videoinput', '0', 'Camera 0', null),
          ('audioinput', 'x', 'Pixel', null),
          ('audiooutput', 'bluetooth', 'My buds', 'bluetooth'),
          ('audiooutput', 'earpiece', 'Earpiece', 'earpiece'),
          ('audiooutput', 'speaker', 'Speakerphone', 'speaker'),
        ]),
        ['output bluetooth My buds headset', 'output earpiece Phone phone', 'output speaker Speaker speaker']);
    expect(
        chosen(TargetPlatform.iOS, [
          ('audioinput', 'm', 'iPhone Microphone', 'MicrophoneBuiltIn'),
          ('audioinput', 'b', 'My buds', 'BluetoothHFP'),
          ('audiooutput', 'Speaker', 'Speaker', 'Speaker'),
        ]),
        ['output m Phone phone', 'output b My buds headset', 'output Speaker Speaker speaker']);
    // An iPad has nothing for the ear.
    expect(chosen(TargetPlatform.iOS, [('audioinput', 'm', 'iPad Microphone', 'MicrophoneBuiltIn')]), ['output Speaker Speaker speaker']);
    expect(
        chosen(TargetPlatform.macOS, [('audiooutput', 'a', 'Screen', null), ('audioinput', 'a', 'Desk', null), ('audioinput', 'a', 'Desk', null), ('videoinput', 'c', 'Camera', null)]),
        ['output a Screen', 'microphone a Desk', 'camera c Camera']);
  });

  testWidgets('the devices for the next call are chosen in the settings', (t) async {
    SharedPreferences.setMockInitialValues({'call_camera': 'gone'});
    final devices = _Devices();
    await t.pumpWidget(ProviderScope(
      overrides: [callDevicesProvider.overrideWithValue(devices)],
      child: const MaterialApp(home: CallDevicesScreen()),
    ));
    await t.pumpAndSettle();
    String? marked(String label) => t.widget<RadioGroup<String>>(find.ancestor(of: find.text(label), matching: find.byType(RadioGroup<String>))).groupValue;
    expect((marked('Desk microphone'), marked('Built-in camera')), ('a', 'd'));
    await t.tap(find.text('Desk microphone'));
    await t.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(keptDevices(prefs), {DeviceKind.microphone: 'c', DeviceKind.camera: 'gone'}); // not forgotten
    expect(marked('Desk microphone'), 'c');
    await t.tap(find.text('Play test sound'));
    await t.tap(find.text('Screen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Play test sound'));
    await t.pumpAndSettle();
    expect((devices.rung.join(' '), find.text('Couldn\'t use Screen.').evaluate().length), ('a b', 1));
    await t.pumpAndSettle(const Duration(seconds: 5));
    // Only when it is asked for.
    expect(devices.loud, isEmpty);
    await t.scrollUntilVisible(find.text('Test microphone'), 100);
    await t.tap(find.text('Test microphone'));
    await t.pump();
    double bar() => t.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value!;
    expect((devices.loud.keys.single, bar()), ('c', 0));
    devices.loud['c']!.add(0.09);
    await t.pump();
    await t.pump();
    expect(bar(), closeTo(0.6, 0.001));
    expect(find.textContaining('filming'), findsNothing);
    await t.scrollUntilVisible(find.text('Test camera'), 100);
    await t.tap(find.text('Test camera'));
    await t.pumpAndSettle();
    expect(find.text('filming d'), findsOneWidget);
    // Taken off, and back.
    devices.there.removeWhere((d) => d.id == 'c');
    devices.changed!();
    await t.pumpAndSettle();
    expect(find.text('Desk microphone', skipOffstage: false), findsNothing);
    expect(keptDevices(prefs)[DeviceKind.microphone], 'c');
    await t.pumpWidget(const SizedBox());
    expect((devices.changed, devices.loud.length), (null, 0));
  });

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
        theme: appTheme(const Style(), Brightness.light),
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
    expect((rings, find.text('Ana').evaluate().length, find.text('Incoming call').evaluate().length), (true, 1, 1));
    await picture('call-ringing');

    // Declined, and it is as if nothing happened.
    await t.tap(find.byIcon(Icons.call_end));
    await t.pump();
    expect((rings, find.text('Incoming call').evaluate().length), (false, 0));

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
    expect(find.text('Reconnecting…'), findsOneWidget);
    sound.onState(MediaState.failed);
    await t.pump();
    expect((find.text('Connection lost').evaluate().length, sound.closed), (1, true));
    await t.pump(const Duration(seconds: 7));
    expect(find.text('Connection lost'), findsNothing);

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
      ..opened = (id: '7', chat: _ana, account: '', answer: false, locked: true, declined: false)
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
      ..opened = (id: '8', chat: _ana, account: '', answer: true, locked: false, declined: false)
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
      ..opened = (id: '20', chat: _ana, account: '', answer: true, locked: false, declined: false)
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
      ..opened = (id: '21', chat: _ana, account: '', answer: false, locked: false, declined: false)
      ..onOpened!();
    await t.pump();
    await t.pump();
    system
      ..opened = (id: '21', chat: _ana, account: '', answer: true, locked: false, declined: false)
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
      ..opened = (id: '23', chat: _ana, account: '', answer: false, locked: false, declined: true)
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
      ..opened = (id: '9', chat: _ana, account: '', answer: false, locked: false, declined: false)
      ..onOpened!();
    await t.pump();
    await t.pump(const Duration(seconds: 41));
    expect(find.text('Call ended'), findsOneWidget);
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
    // The screen in place of the camera: also with another app in front.
    await t.tap(find.byIcon(Icons.screen_share));
    await t.pump();
    expect((sound.shows, sound.screen, sent.last['on'], sent.last['screen'], system.did.contains('shows true')), (true, null, 'true', 'true', true));
    expect((seen('my picture'), seen('You\'re sharing your screen')), (0, 1));
    await t.pump(const Duration(milliseconds: 400));
    await picture('screen-shows');
    t.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await t.pump();
    expect((sound.shows, sent.last['on']), (true, 'true'));
    t.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    // Ended by the system: the camera was on before, and is again.
    sound.onShown!();
    await t.pump();
    expect((sound.shows, sound.films, sent.last['on'], sent.last['screen'], system.did.last), (false, true, 'true', null, 'near false'));
    expect(seen('my picture'), 1);
    // Not wanting to after all changes nothing.
    sound.allows = false;
    await t.tap(find.byIcon(Icons.screen_share));
    await t.pump();
    expect((sound.films, seen('Couldn\'t share the screen.')), (true, 0));
    sound.allows = true;
    // Theirs can be enlarged.
    expect(find.byType(InteractiveViewer), findsNothing);
    answer('camera', {'on': 'true', 'screen': 'true'});
    await t.pump();
    expect((find.byType(InteractiveViewer).evaluate().length, seen('their picture')), (1, 1));
    answer('camera', {'on': 'true'});
    await t.pump();
    // A computer has more than one thing to show.
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await t.tap(find.byIcon(Icons.screen_share));
    await t.pump();
    await t.pump();
    await picture('screen-choose');
    expect(find.text('Windows'), findsOneWidget);
    await t.tap(find.text('Holiday plans'));
    await t.pump();
    expect((sound.screen?.id, seen('Windows')), ('2', 0));
    await t.tap(find.byIcon(Icons.videocam));
    await t.pump();
    expect((sound.shows, sound.films), (false, true));
    debugDefaultTargetPlatformOverride = null;
    await t.pump();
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
    expect((find.textContaining('Couldn\'t use the camera').evaluate().length, sent.last['on']), (1, 'false'));
    sound.blind = false;
    system.onHangUp!();
    await t.pump();

    // With a headset there is something to choose.
    sent.clear();
    sound.there = const [
      CallDevice(DeviceKind.output, 'bluetooth', 'My buds', place: SoundPlace.headset),
      CallDevice(DeviceKind.output, 'speaker', 'Speaker', place: SoundPlace.speaker),
      CallDevice(DeviceKind.output, 'earpiece', 'Phone', place: SoundPlace.phone),
    ];
    await calls.start(_ana);
    answer('answer', {'sdp': 'their answer', 'sees': 'true'});
    sound.onState(MediaState.connected);
    await t.pump();
    await t.pump();
    expect(find.byIcon(Icons.headset), findsOneWidget);
    await t.tap(find.byIcon(Icons.headset));
    await t.pump();
    expect(calls.inUse(DeviceKind.output)!.label, 'My buds');
    await picture('call-devices');
    await t.tap(find.text('Speaker'));
    await t.pump();
    await t.pump();
    expect((sound.chosen[DeviceKind.output], calls.call!.speaker, find.text('My buds').evaluate().length), ('speaker', true, 0));
    expect(system.did.last, 'near false');
    // Taken off: only the button for the speaker again.
    sound.there = sound.there.sublist(1);
    sound.onDevices!();
    await t.pump();
    await t.pump();
    expect((find.text('Sound').evaluate().length, find.text('Speaker').evaluate().length), (0, 1));
    sound.chosen.clear();
    system.onHangUp!();
    await t.pump();

    // A computer has microphones and cameras too.
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    sound.there = const [
      CallDevice(DeviceKind.output, 'a', 'Built-in speakers'),
      CallDevice(DeviceKind.output, 'b', 'Screen'),
      CallDevice(DeviceKind.microphone, 'a', 'Built-in microphone'),
      CallDevice(DeviceKind.microphone, 'c', 'Desk microphone'),
      CallDevice(DeviceKind.camera, 'd', 'Built-in camera'),
    ];
    sent.clear();
    await calls.start(_ana);
    answer('answer', {'sdp': 'their answer', 'sees': 'true'});
    sound.onState(MediaState.connected);
    await t.pump();
    await t.pump();
    await t.tap(find.byIcon(Icons.settings_voice));
    await t.pump();
    await picture('call-devices-mac');
    await t.tap(find.text('Desk microphone'));
    await t.pump();
    await t.pump();
    expect((sound.chosen[DeviceKind.microphone], calls.inUse(DeviceKind.output)!.label), ('c', 'Built-in speakers'));
    // It stays open for the next choice, until it is tapped beside.
    expect(find.text('Built-in camera'), findsOneWidget);
    await t.tapAt(const Offset(200, 60));
    await t.pump();
    expect(find.text('Built-in camera'), findsNothing);
    system.onHangUp!();
    await t.pump();
    debugDefaultTargetPlatformOverride = null;
    sound.there = const [];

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
      expect(find.text('Incoming video call'), findsOneWidget);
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
    expect(find.textContaining('to use the microphone'), findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    expect(starts, 1, reason: 'the app under it keeps its state');
    await t.pumpWidget(const SizedBox());
    await client.close();
  });

  testWidgets('a game in a call: asked there, joined with one tap, and the call goes on', (t) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final store = ChatStore(sqlite3.openInMemory())..setContact(const Contact(address: _ana, name: 'Ana', accepted: true));
    final sent = <Map<String, Object?>>[];
    final client = _Client(sent, store), sound = FakeSound(), system = FakeSystem(), all = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: all,
      child: ProviderScope(
        overrides: [
          chatProvider.overrideWithValue(client),
          callMediaProvider.overrideWithValue(() => sound),
          ringerProvider.overrideWithValue(FakeRinger((_) {})),
          callSystemProvider.overrideWithValue(system),
        ],
        child: MaterialApp(
          navigatorKey: appNavigator,
          debugShowCheckedModeBanner: false,
          theme: appTheme(const Style(), Brightness.light),
          builder: (_, child) => CallCover(child: LiveCover(child: child!)),
          home: _Home(() {}),
        ),
      ),
    ));
    Future<void> picture(String name) async {
      final folder = Platform.environment['SHOTS'];
      if (folder == null) return;
      await ui_test.fonts(t);
      await t.pump();
      await t.runAsync(() async {
        final image = await (all.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    // Asked before the call: not its business.
    void asks(String id, String body) {
      store.addAll([Incoming(chat: _ana, mine: false, at: DateTime.now().toUtc(), body: body, id: id)]);
      client.notifyListeners();
    }

    asks('m0', Invite(FastKind.party, 'a' * 32).text());
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    final container = ProviderScope.containerOf(t.element(find.text('the app'))), calls = container.read(callsProvider)!;
    await calls.start(_ana);
    client.onCall!(_ana, false, {'id': '${sent.first['id']}', 'what': 'answer', 'by': 'phone', 'at': DateTime.now().toUtc().toIso8601String(), 'sdp': 'x', 'sees': 'true'});
    await t.pump();
    expect(find.text('Play a game'), findsNothing);
    sound.onState(MediaState.connected);
    await t.pump();
    expect((find.text('Play a game').evaluate().length, sound.loud, system.did.last), (1, false, 'near true'));
    await picture('call-play');

    // Nothing chosen: back in the call.
    await t.tap(find.text('Play a game'));
    await t.pump();
    await t.pump(const Duration(seconds: 4));
    await t.pump(const Duration(seconds: 1));
    expect((find.text('Hang up').evaluate().length, find.text('Turn based').evaluate().length), (0, 1));
    await picture('call-choose-game');
    appNavigator.currentState!.pop();
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Hang up'), findsOneWidget);

    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    asks('m1', Invite(FastKind.party, 'b' * 32).text());
    await t.pump();
    expect((find.text('Play Party games?').evaluate().length, find.text('Play a game').evaluate().length), (1, 0));
    await picture('call-asked');
    await t.tap(find.text('Not now'));
    await t.pump();
    expect(find.text('Play Party games?'), findsNothing);

    // Also where the call is small.
    await t.tap(find.byIcon(Icons.keyboard_arrow_down));
    asks('m2', Invite(FastKind.kitchen, 'c' * 32).text());
    await t.pump();
    expect(find.bySemanticsLabel(RegExp('^Ana')), findsOneWidget);
    await picture('call-asked-small');
    t.view.physicalSize = const Size(844, 390);
    await t.tap(find.text('Join'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect((find.byType(RoomScreen).evaluate().length, calls.inGame, sound.loud, system.did.last), (1, true, true, 'near false'));
    expect(find.text('Play Too many cooks?'), findsNothing);
    client.onCall!(_ana, false, {'id': '${sent.first['id']}', 'what': 'camera', 'by': 'phone', 'at': DateTime.now().toUtc().toIso8601String(), 'on': 'true'});
    await t.pump();
    expect(find.text('their picture'), findsOneWidget);
    final before = t.getCenter(find.text('their picture'));
    await t.drag(find.text('their picture'), const Offset(300, 80));
    await t.pump();
    expect(t.getCenter(find.text('their picture')).dx, greaterThan(before.dx + 200));
    await picture('call-game');
    // On its side all of the call fits too.
    await t.tap(find.text('their picture'));
    await t.pump();
    expect(find.text('Hang up'), findsOneWidget);
    client.onCall!(_ana, false, {'id': '${sent.first['id']}', 'what': 'camera', 'by': 'phone', 'at': DateTime.now().toUtc().toIso8601String(), 'on': 'false'});
    await t.pump();
    await picture('call-sideways');
    await t.tap(find.text('Back to the game'));
    await t.pump();
    expect((find.text('Hang up').evaluate().length, find.byType(RoomScreen).evaluate().length), (0, 1));
    container.read(liveGameProvider).leave();
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect((calls.inGame, sound.loud, system.did.last), (false, false, 'near true'));
    t.view.physicalSize = const Size(390, 844);

    // One with turns opens beside the chat, until it is closed.
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    asks('m3', const GameMessage(kind: GameKind.ticTacToe, id: 'ttt').text());
    await t.pump();
    await t.tap(find.text('Join'));
    await t.pump();
    expect((container.read(openGameProvider)?.id, container.read(openChatProvider)?.key, calls.inGame, sound.loud), ('ttt', _ana, true, true));
    container.read(openGameProvider.notifier).open(_ana, 'again');
    await t.pump();
    expect(calls.inGame, true);
    container.read(openGameProvider.notifier).close();
    await t.pump();
    expect((calls.inGame, sound.loud, find.text('Join').evaluate().length), (false, false, 0));
    calls.end();
    await t.pump();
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

class _Devices implements CallDevices {
  final there = [
    const CallDevice(DeviceKind.output, 'a', 'Built-in speakers'),
    const CallDevice(DeviceKind.output, 'b', 'Screen'),
    const CallDevice(DeviceKind.microphone, 'a', 'Built-in microphone'),
    const CallDevice(DeviceKind.microphone, 'c', 'Desk microphone'),
    const CallDevice(DeviceKind.camera, 'd', 'Built-in camera'),
  ];
  void Function()? changed;
  @override
  Future<List<CallDevice>> all() async => [...there];
  @override
  void onChange(void Function()? changed) => this.changed = changed;
  @override
  Widget preview(String? camera) => Text('filming $camera');
  final rung = <String?>[];
  final loud = <String, StreamController<double>>{};
  @override
  Future<bool> ring(CallDevice? output) async {
    rung.add(output?.id);
    return output?.id != 'b';
  }

  @override
  Stream<double> level(CallDevice? microphone) =>
      (loud[microphone!.id] = StreamController(onCancel: () => loud.remove(microphone.id))).stream;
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
  Future<bool> sendCall(String chat, Map<String, Object?> what, {bool rings = false, bool over = false}) async {
    _sent.add(what);
    return true;
  }
}
