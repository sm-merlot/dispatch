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

/// The sound and pictures of one call, straight between two devices.
abstract class CallMedia {
  /// Set before anything else.
  late void Function(MediaState state) onState;

  /// What helps to connect. Set before anything else too, and never fails.
  late Future<List<Relay>> relays;

  /// What the other side needs to know to connect. Throws [NoMicrophone].
  Future<String> offer();

  /// The answer to the other side's [offer]. Throws [NoMicrophone].
  Future<String> answer(String offer);

  /// The other side's answer to ours.
  Future<void> accept(String answer);

  void mute(bool on);

  /// With [unlessHeadset] a headset stays in use.
  Future<void> speaker(bool on, {bool unlessHeadset = false});

  /// Called when a device comes or goes.
  void Function()? onDevices;

  /// What there is to choose from, once there is an offer or an answer.
  Future<List<CallDevice>> devices();

  /// What was chosen, by its id. A computer keeps that for the next call.
  Map<DeviceKind, String> get chosen;
  Future<void> use(CallDevice device);

  /// Once there is an offer or an answer. Throws [NoCamera].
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

  /// Our picture, or theirs. [whole]: none of it may be cut off.
  Widget picture({required bool mine, bool whole = false});

  /// At any moment, also while one of the above is still busy.
  Future<void> close();
}

final callMediaProvider = Provider<CallMedia Function()>((_) => _WebRtc.new);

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

class _WebRtc extends CallMedia {
  RTCPeerConnection? _peer;
  MediaStream? _mic;
  bool _closed = false, _gone = false;

  /// Sends the picture. It is there in every call, without one: so the camera
  /// can be turned on later without a new offer.
  RTCRtpSender? _sender;
  MediaStream? _camera;

  /// It is the screen, not the camera.
  bool _shows = false;
  bool _front = true;
  final _mine = RTCVideoRenderer(), _theirs = RTCVideoRenderer();

  /// One change of the camera after the other.
  Future<void> _turning = Future.value();

  Future<RTCPeerConnection> _open() async {
    // Without any, only addresses of the device itself are found: enough within
    // one network, and where both have an address of their own.
    final relays = await this.relays;
    await _check();
    final peer = _peer = await connectBy(relays);
    await _check();
    peer.onConnectionState = (state) {
      if (_closed) return;
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          onState(MediaState.connected);
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          onState(MediaState.interrupted);
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          onState(MediaState.failed);
        default:
      }
    };
    peer.onTrack = (event) async {
      if (event.track.kind != 'video') return;
      if (!_offered.isCompleted) _offered.complete(event.transceiver);
      if (event.streams.isEmpty) return;
      await _theirs.initialize();
      if (!_closed) await _theirs.setSrcObject(stream: event.streams.first);
    };
    final mic = _mic = await openMicrophone();
    await _check();
    await _useKept();
    await _check();
    for (final track in mic.getAudioTracks()) {
      await peer.addTrack(track, mic);
    }
    return peer;
  }

  /// The place for pictures in the other side's offer.
  final _offered = Completer<RTCRtpTransceiver?>();

  /// Closed in the meantime: lets go of what was opened since.
  Future<void> _check() async {
    if (!_closed) return;
    await _release();
    throw StateError('The call is over');
  }

  Future<String> _describe(RTCPeerConnection peer, RTCSessionDescription description) async {
    await gather(peer, description);
    await _check();
    return (await peer.getLocalDescription())!.sdp!;
  }

  @override
  Future<String> offer() async {
    final peer = await _open();
    final pictures = await peer.addTransceiver(
      kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv, streams: [_mic!]),
    );
    _sender = pictures.sender;
    return _describe(peer, await peer.createOffer());
  }

  @override
  Future<String> answer(String offer) async {
    final peer = await _open();
    await peer.setRemoteDescription(RTCSessionDescription(offer, 'offer'));
    // An app before 0.42 offers none.
    if (offer.contains('m=video')) {
      final pictures = await _offered.future.timeout(const Duration(seconds: 2), onTimeout: () => null);
      await _check();
      if (pictures != null) {
        await pictures.setDirection(TransceiverDirection.SendRecv);
        await pictures.sender.setStreams([_mic!]);
        _sender = pictures.sender;
      }
    }
    return _describe(peer, await peer.createAnswer());
  }

  @override
  Future<void> accept(String answer) async => _peer?.setRemoteDescription(RTCSessionDescription(answer, 'answer'));

  @override
  void mute(bool on) {
    for (final track in _mic?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      track.enabled = !on;
    }
  }

  @override
  Future<void> speaker(bool on, {bool unlessHeadset = false}) async {
    if (!_phone) return;
    chosen.remove(DeviceKind.output);
    await (on && unlessHeadset ? Helper.setSpeakerphoneOnButPreferBluetooth() : Helper.setSpeakerphoneOn(on));
  }

  static bool get _phone => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  @override
  final chosen = <DeviceKind, String>{};

  @override
  Future<List<CallDevice>> devices() => listDevices();

  /// What was chosen in an earlier call. One that isn't there now is kept too:
  /// it may come back.
  Future<void> _useKept() async {
    navigator.mediaDevices.ondevicechange = (_) {
      if (!_closed) onDevices?.call();
    };
    if (_phone) return;
    try {
      chosen.addAll(keptDevices(await SharedPreferences.getInstance()));
      if (chosen.isEmpty) return;
      for (final device in await devices()) {
        if (chosen[device.kind] == device.id) await _switchTo(device);
      }
    } catch (_) {
      // The usual ones, then.
    }
  }

  /// A camera is used when it is turned on.
  Future<void> _switchTo(CallDevice device) async => switch (device.kind) {
        DeviceKind.output => await Helper.selectAudioOutput(device.id),
        DeviceKind.microphone => await Helper.selectAudioInput(device.id),
        DeviceKind.camera => null,
      };

  @override
  Future<void> use(CallDevice device) async {
    if (_phone) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await Helper.selectAudioOutput(device.id);
      } else {
        await Helper.setSpeakerphoneOn(device.place == SoundPlace.speaker);
        if (device.place != SoundPlace.speaker) await Helper.selectAudioInput(device.id);
      }
      chosen[device.kind] = device.id;
      return;
    }
    await _switchTo(device);
    chosen[device.kind] = device.id;
    await keepDevice(device);
    if (device.kind == DeviceKind.camera && _camera != null && !_shows) {
      await camera(false);
      await camera(true);
    }
  }

  @override
  Future<void> camera(bool on) {
    final done = _turning.then((_) => on ? _film() : _stopFilming());
    _turning = done.catchError((_) {});
    return done;
  }

  Future<void> _film() async {
    if (_shows) await _stopFilming();
    if (_closed || _camera != null) return;
    final sender = _sender;
    if (sender == null) throw NoCamera();
    final MediaStream camera;
    try {
      camera = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {...cameraBy(chosen[DeviceKind.camera]), 'facingMode': _front ? 'user' : 'environment', 'width': 1280, 'height': 720, 'frameRate': 30},
      });
    } catch (_) {
      throw NoCamera();
    }
    await _send(camera, sender);
  }

  Future<void> _send(MediaStream picture, RTCRtpSender sender) async {
    _camera = picture;
    if (_closed) return _stopFilming();
    await _mine.initialize();
    if (_closed) return _stopFilming();
    await _mine.setSrcObject(stream: picture);
    await sender.replaceTrack(picture.getVideoTracks().first);
    if (_saves) await _limit();
  }

  bool _saves = false;

  @override
  Future<void> save(bool on) {
    if (_saves == on) return _turning;
    _saves = on;
    return _turning = _turning.then((_) => _limit());
  }

  /// By itself WebRTC goes up to about 2.5 Mbit/s for a picture of this size. A
  /// screen stays as sharp as it is, and comes slower instead.
  Future<void> _limit() async {
    try {
      // A limit can be changed, but not taken away.
      await _sender?.setParameters(RTCRtpParameters(encodings: [
        RTCRtpEncoding(
          maxBitrate: _saves ? 800000 : 2500000,
          scaleResolutionDownBy: _saves && !_shows ? 1.5 : 1.0,
          numTemporalLayers: null,
        ),
      ]));
    } catch (_) {
      // Then it stays as it is.
    }
  }

  @override
  Future<bool> askForScreen() async {
    if (defaultTargetPlatform == TargetPlatform.windows) return true; // no such permission
    try {
      return await Helper.requestCapturePermission();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<Screen>> screens() async => [
        for (final s in await desktopCapturer.getSources(types: [SourceType.Screen, SourceType.Window], thumbnailSize: ThumbnailSize(320, 180)))
          Screen(s.id, s.name, window: s.type == SourceType.Window, image: s.thumbnail),
      ];

  @override
  Future<void> show(Screen? what) {
    final done = _turning.then((_) async {
      final sender = _sender;
      if (_closed || sender == null) throw NoScreen();
      final MediaStream screen;
      try {
        screen = await navigator.mediaDevices.getDisplayMedia({
          'audio': false,
          // Sharp counts for more than smooth.
          'video': what == null
              ? true
              : {
                  'deviceId': {'exact': what.id},
                  'mandatory': {'frameRate': 15.0},
                },
        });
      } catch (_) {
        throw NoScreen();
      }
      await _stopFilming();
      _shows = true;
      screen.getVideoTracks().first.onEnded = () {
        if (!_closed && _camera == screen) onShown?.call();
      };
      await _send(screen, sender);
    });
    _turning = done.catchError((_) {});
    return done;
  }

  Future<void> _stopFilming() async {
    final camera = _camera;
    if (camera == null) return;
    _camera = null;
    _shows = false;
    if (!_closed) {
      await _sender?.replaceTrack(null);
      await _mine.setSrcObject();
    }
    for (final track in camera.getTracks()) {
      await track.stop();
    }
    await camera.dispose();
  }

  @override
  Future<void> flip() => _turning = _turning.then((_) async {
        final track = _camera?.getVideoTracks().firstOrNull;
        if (track == null || _closed || _shows) return;
        try {
          await Helper.switchCamera(track);
          _front = !_front;
          _flipped.value++;
        } catch (_) {
          // It has only one.
        }
      });

  final _flipped = ValueNotifier(0);

  @override
  Widget picture({required bool mine, bool whole = false}) {
    final from = mine ? _mine : _theirs;
    return ListenableBuilder(
      listenable: Listenable.merge([from, _flipped]),
      builder: (context, _) => LayoutBuilder(builder: (context, box) {
        // An upright picture fills an upright screen. Else none of it is cut off.
        final alike = (from.value.aspectRatio < 1) == (box.maxWidth < box.maxHeight);
        return RTCVideoView(
          from,
          mirror: mine && _front,
          objectFit: !whole && (mine || alike) ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
        );
      }),
    );
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    onDevices = null;
    onShown = null;
    await _release();
  }

  Future<void> _release() async {
    final mic = _mic, peer = _peer;
    _mic = null;
    _peer = null;
    if (mic != null) {
      for (final track in mic.getTracks()) {
        await track.stop();
      }
      await mic.dispose();
    }
    await _turning;
    await _stopFilming();
    await peer?.close();
    await peer?.dispose();
    // A call that ends while it opens comes here twice.
    if (_gone) return;
    _gone = true;
    await _mine.dispose();
    await _theirs.dispose();
    await usualSound();
  }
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
