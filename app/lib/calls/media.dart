import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../xmpp/relays.dart';
import 'system.dart';
import 'webrtc.dart';

enum MediaState { connected, interrupted, failed }

/// The microphone can't be used.
class NoMicrophone implements Exception {}

/// The camera can't be used.
class NoCamera implements Exception {}

/// The screen can't be shown to the other side.
class NoScreen implements Exception {}

/// A screen, or a [window], that can be shown in a call.
class Screen {
  const Screen(this.id, this.name, {this.window = false, this.image});
  final String id, name;
  final bool window;

  /// What it looks like now, in small.
  final Uint8List? image;
}

enum DeviceKind { output, microphone, camera }

/// Where sound comes out, on a phone.
enum SoundPlace { phone, speaker, headset }

/// Something to hear, speak or film with.
class CallDevice {
  const CallDevice(this.kind, this.id, this.label, {this.place});
  final DeviceKind kind;
  final String id, label;

  /// Only for the outputs of a phone.
  final SoundPlace? place;
}

/// Those to choose from, of what WebRTC lists. Phones have no microphones of
/// their own in it: the one of a headset goes along with that. They have a
/// button for the other camera, and list each lens as one.
List<CallDevice> devicesToChoose(List<({String? kind, String id, String label, String? group})> all, TargetPlatform system) {
  final found = <String, CallDevice>{};
  void add(CallDevice device) => found.putIfAbsent('${device.kind} ${device.id}', () => device);
  for (final d in all) {
    switch ((system, d.kind)) {
      case (TargetPlatform.android, 'audiooutput'):
        add(switch (d.id) {
          'earpiece' => CallDevice(DeviceKind.output, d.id, 'Phone', place: SoundPlace.phone),
          'speaker' => CallDevice(DeviceKind.output, d.id, 'Speaker', place: SoundPlace.speaker),
          'wired-headset' => CallDevice(DeviceKind.output, d.id, 'Headset', place: SoundPlace.headset),
          _ => CallDevice(DeviceKind.output, d.id, d.label, place: SoundPlace.headset),
        });
      // An iPhone tells only the output in use. But sound can go wherever it
      // can come from.
      case (TargetPlatform.iOS, 'audioinput'):
        if (d.group != 'MicrophoneBuiltIn') {
          add(CallDevice(DeviceKind.output, d.id, d.label, place: SoundPlace.headset));
        } else if (!d.label.startsWith('iPad')) {
          add(CallDevice(DeviceKind.output, d.id, 'Phone', place: SoundPlace.phone));
        }
      case (TargetPlatform.android || TargetPlatform.iOS, _):
        break;
      case (_, 'audiooutput'):
        add(CallDevice(DeviceKind.output, d.id, d.label));
      case (_, 'audioinput'):
        add(CallDevice(DeviceKind.microphone, d.id, d.label));
      case (_, 'videoinput'):
        add(CallDevice(DeviceKind.camera, d.id, d.label));
    }
  }
  if (system == TargetPlatform.iOS) add(const CallDevice(DeviceKind.output, 'Speaker', 'Speaker', place: SoundPlace.speaker));
  return found.values.toList();
}

Future<List<CallDevice>> listDevices() async => devicesToChoose([
      for (final d in await navigator.mediaDevices.enumerateDevices()) (kind: d.kind, id: d.deviceId, label: d.label, group: d.groupId),
    ], defaultTargetPlatform);

/// How WebRTC is told which camera: on Windows in another way.
Map<String, Object> cameraBy(String? id) => {
      if (id != null)
        if (defaultTargetPlatform == TargetPlatform.windows)
          'optional': [
            {'sourceId': id},
          ]
        else
          'deviceId': id,
    };

/// What a computer uses for calls, by the ids.
Map<DeviceKind, String> keptDevices(SharedPreferences prefs) => {for (final kind in DeviceKind.values) kind: ?prefs.getString('call_${kind.name}')};
Future<void> keepDevice(CallDevice device) async =>
    (await SharedPreferences.getInstance()).setString('call_${device.kind.name}', device.id);

/// What one device gives to a call: its microphone, and its camera or screen.
abstract class CallMedia {
  /// What helps to connect. Set before anything else, and never fails.
  late Future<List<Relay>> relays;

  void mute(bool on);

  /// With [unlessHeadset] a headset stays in use.
  Future<void> speaker(bool on, {bool unlessHeadset = false});

  /// Called when a device comes or goes.
  void Function()? onDevices;

  /// What there is to choose from, once the microphone is open.
  Future<List<CallDevice>> devices();

  /// What was chosen, by its id. A computer keeps that for the next call.
  Map<DeviceKind, String> get chosen;
  Future<void> use(CallDevice device);

  /// Once the microphone is open. Throws [NoCamera].
  Future<void> camera(bool on);

  /// To the other camera of this device.
  Future<void> flip();

  /// Whether the user lets the app show the screen. Android asks each time.
  Future<bool> askForScreen();

  /// What there is to show, on a computer.
  Future<List<Screen>> screens();

  /// Shows a screen in place of the camera, until that goes on or off. A phone
  /// has only one: null. Throws [NoScreen].
  Future<void> show(Screen? what);

  /// Sends pictures that take less data, or the usual ones again.
  Future<void> save(bool on);

  /// Called when the system stopped showing it.
  void Function()? onShown;

  Widget ownPicture();

  /// At any moment, also while one of the above is still busy.
  Future<void> close();
}

/// The sound and pictures of one call, straight between two devices.
abstract class PairMedia extends CallMedia {
  /// Set before anything else.
  late void Function(MediaState state) onState;

  /// What the other side needs to know to connect. Throws [NoMicrophone].
  Future<String> offer();

  /// The answer to the other side's [offer]. Throws [NoMicrophone].
  Future<String> answer(String offer);

  /// The other side's answer to ours.
  Future<void> accept(String answer);

  /// [whole]: none of it may be cut off.
  Widget theirPicture({bool whole = false});
}

/// How large somebody's picture is on another one's screen.
enum Shown { hidden, corner, grid, large }

/// The same between several, each connected with each other one. They go by the
/// names of their devices.
abstract class GroupMedia extends CallMedia {
  /// Set before anything else.
  late void Function(String who, MediaState state) onState;

  /// Throws [NoMicrophone].
  Future<void> open();
  Future<String> offer(String who);
  Future<String> answer(String who, String offer);
  Future<void> accept(String who, String answer);
  Future<void> drop(String who);

  /// How large each of them shows our picture, and who wants less data.
  Future<void> shown(Map<String, ({Shown size, bool less})> by);

  /// How loud each is right now, from nothing to one. This side is the empty name.
  Future<Map<String, double>> levels();

  Widget pictureOf(String who, {bool whole = false});
}

final callMediaProvider = Provider<PairMedia Function()>((_) => PairOnWebRtc.new);
final groupMediaProvider = Provider<GroupMedia Function()>((_) => GroupOnWebRtc.new);

/// A connection that is helped by [relays].
Future<RTCPeerConnection> connectBy(List<Relay> relays) async {
  Future<RTCPeerConnection> connect(List<Relay> relays) => createPeerConnection({
        'sdpSemantics': 'unified-plan',
        'iceServers': [
          for (final r in relays) {'urls': r.url, 'username': ?r.username, 'credential': ?r.password},
        ],
      });
  try {
    return await connect(relays);
  } catch (_) {
    if (relays.isEmpty) rethrow;
    // One that WebRTC doesn't take must not stop the call.
    return connect(const []);
  }
}

/// Throws [NoMicrophone].
Future<MediaStream> openMicrophone() async {
  try {
    return await navigator.mediaDevices.getUserMedia({
      'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
      'video': false,
    });
  } catch (_) {
    // The plugin throws plain texts.
    throw NoMicrophone();
  }
}

/// Waits until the device's addresses are in [description], so that one message
/// will do.
Future<void> gather(RTCPeerConnection peer, RTCSessionDescription description) async {
  final gathered = Completer<void>();
  peer.onIceGatheringState = (state) {
    if (state == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
  };
  await peer.setLocalDescription(description);
  await gathered.future.timeout(const Duration(seconds: 3), onTimeout: () {});
}

/// After a call or ringing an iPhone would go on playing voice messages as it
/// played that.
Future<void> usualSound() async {
  if (defaultTargetPlatform == TargetPlatform.iOS) await AudioPlayer.global.setAudioContext(AudioContext());
}

/// Tells that someone calls.
abstract class Ringer {
  Future<void> start();
  Future<void> stop();
}

final ringerProvider = Provider<Ringer>((ref) {
  final ringer = _Ringer(ref.watch(callSystemProvider));
  ref.onDispose(ringer.close);
  return ringer;
});

class _Ringer implements Ringer {
  _Ringer(this._system);
  final CallSystem _system;
  AudioPlayer? _player;
  Timer? _buzz;
  bool _wanted = false;

  /// Android rings by itself while the app isn't in front, and the app takes
  /// over when it comes there.
  late final _life = AppLifecycleListener(onResume: () {
    if (_wanted && _buzz == null) unawaited(_play());
  });

  void close() {
    _wanted = false;
    _buzz?.cancel();
    _life.dispose();
    unawaited(_player?.dispose());
  }

  @override
  Future<void> start() async {
    _wanted = true;
    _life;
    final front = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (front || defaultTargetPlatform != TargetPlatform.android) await _play();
  }

  Future<void> _play() async {
    _buzz?.cancel();
    _buzz = Timer.periodic(const Duration(seconds: 3), (_) => unawaited(HapticFeedback.vibrate()));
    unawaited(_system.ringing());
    final player = _player ??= AudioPlayer();
    // As loud as the phone rings, or not at all when that is off.
    await player.setAudioContext(AudioContextConfig(respectSilence: true).build());
    await player.setReleaseMode(ReleaseMode.loop);
    // It may have been stopped by now.
    if (_wanted) await player.play(AssetSource('ring.wav'));
    if (!_wanted) await player.stop();
  }

  @override
  Future<void> stop() async {
    if (!_wanted) return;
    _wanted = false;
    unawaited(_system.ringing());
    if (_buzz == null) return;
    _buzz!.cancel();
    _buzz = null;
    await _player?.stop();
    await usualSound();
  }
}

/// The tone after which a message is recorded. Over when it is.
final beepProvider = Provider<Future<void> Function()>((_) => () async {
      final player = AudioPlayer();
      try {
        await player.play(AssetSource('beep.wav'));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      } finally {
        await player.dispose();
      }
    });
