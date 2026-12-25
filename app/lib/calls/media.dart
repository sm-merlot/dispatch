import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../xmpp/relays.dart';
import 'system.dart';

enum MediaState { connected, interrupted, failed }

/// The microphone can't be used.
class NoMicrophone implements Exception {}

/// The camera can't be used.
class NoCamera implements Exception {}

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

  /// Once there is an offer or an answer. Throws [NoCamera].
  Future<void> camera(bool on);

  /// To the other camera of this device.
  Future<void> flip();

  /// Our picture, or theirs.
  Widget picture({required bool mine});

  /// At any moment, also while one of the above is still busy.
  Future<void> close();
}

final callMediaProvider = Provider<CallMedia Function()>((_) => _WebRtc.new);

class _WebRtc extends CallMedia {
  RTCPeerConnection? _peer;
  MediaStream? _mic;
  bool _closed = false, _gone = false;

  /// Sends the picture. It is there in every call, without one: so the camera
  /// can be turned on later without a new offer.
  RTCRtpSender? _sender;
  MediaStream? _camera;
  bool _front = true;
  final _mine = RTCVideoRenderer(), _theirs = RTCVideoRenderer();

  /// One change of the camera after the other.
  Future<void> _turning = Future.value();

  Future<RTCPeerConnection> _open() async {
    // Without any, only addresses of the device itself are found: enough within
    // one network, and where both have an address of their own.
    final relays = await this.relays;
    await _check();
    Future<RTCPeerConnection> connect(List<Relay> relays) => createPeerConnection({
          'sdpSemantics': 'unified-plan',
          'iceServers': [
            for (final r in relays) {'urls': r.url, 'username': ?r.username, 'credential': ?r.password},
          ],
        });
    RTCPeerConnection peer;
    try {
      peer = await connect(relays);
    } catch (_) {
      if (relays.isEmpty) rethrow;
      // One that WebRTC doesn't take must not stop the call.
      peer = await connect(const []);
    }
    _peer = peer;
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
    final MediaStream mic;
    try {
      mic = await navigator.mediaDevices.getUserMedia({
        'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
        'video': false,
      });
    } catch (_) {
      // The plugin throws plain texts.
      throw NoMicrophone();
    }
    _mic = mic;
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

  /// Waits until the device's addresses are in it, so that one message will do.
  Future<String> _describe(RTCPeerConnection peer, RTCSessionDescription description) async {
    final gathered = Completer<void>();
    peer.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
    };
    await peer.setLocalDescription(description);
    await gathered.future.timeout(const Duration(seconds: 3), onTimeout: () {});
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
    if (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS) return;
    await (on && unlessHeadset ? Helper.setSpeakerphoneOnButPreferBluetooth() : Helper.setSpeakerphoneOn(on));
  }

  @override
  Future<void> camera(bool on) {
    final done = _turning.then((_) => on ? _film() : _stopFilming());
    _turning = done.catchError((_) {});
    return done;
  }

  Future<void> _film() async {
    if (_closed || _camera != null) return;
    final sender = _sender;
    if (sender == null) throw NoCamera();
    final MediaStream camera;
    try {
      camera = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {'facingMode': _front ? 'user' : 'environment', 'width': 1280, 'height': 720, 'frameRate': 30},
      });
    } catch (_) {
      throw NoCamera();
    }
    _camera = camera;
    if (_closed) return _stopFilming();
    await _mine.initialize();
    if (_closed) return _stopFilming();
    await _mine.setSrcObject(stream: camera);
    await sender.replaceTrack(camera.getVideoTracks().first);
  }

  Future<void> _stopFilming() async {
    final camera = _camera;
    if (camera == null) return;
    _camera = null;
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
        if (track == null || _closed) return;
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
  Widget picture({required bool mine}) {
    final from = mine ? _mine : _theirs;
    return ListenableBuilder(
      listenable: Listenable.merge([from, _flipped]),
      builder: (context, _) => LayoutBuilder(builder: (context, box) {
        // An upright picture fills an upright screen. Else none of it is cut off.
        final alike = (from.value.aspectRatio < 1) == (box.maxWidth < box.maxHeight);
        return RTCVideoView(
          from,
          mirror: mine && _front,
          objectFit: mine || alike ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
        );
      }),
    );
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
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
    await _usualSound();
  }
}

/// After a call or ringing an iPhone would go on playing voice messages as it
/// played that.
Future<void> _usualSound() async {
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
    await _usualSound();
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
