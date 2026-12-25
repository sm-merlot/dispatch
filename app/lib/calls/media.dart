import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'system.dart';

enum MediaState { connected, interrupted, failed }

/// The microphone can't be used.
class NoMicrophone implements Exception {}

/// The sound of one call, straight between two devices.
abstract class CallMedia {
  /// Set before anything else.
  late void Function(MediaState state) onState;

  /// What the other side needs to know to connect. Throws [NoMicrophone].
  Future<String> offer();

  /// The answer to the other side's [offer]. Throws [NoMicrophone].
  Future<String> answer(String offer);

  /// The other side's answer to ours.
  Future<void> accept(String answer);

  void mute(bool on);
  Future<void> speaker(bool on);

  /// At any moment, also while one of the above is still busy.
  Future<void> close();
}

final callMediaProvider = Provider<CallMedia Function()>((_) => _WebRtc.new);

class _WebRtc extends CallMedia {
  RTCPeerConnection? _peer;
  MediaStream? _mic;
  bool _closed = false;

  Future<RTCPeerConnection> _open() async {
    // Without a server to ask, only addresses of the device itself are found:
    // enough within one network.
    final peer = await createPeerConnection({'sdpSemantics': 'unified-plan', 'iceServers': <Object>[]});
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
    await gathered.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    await _check();
    return (await peer.getLocalDescription())!.sdp!;
  }

  @override
  Future<String> offer() async {
    final peer = await _open();
    return _describe(peer, await peer.createOffer());
  }

  @override
  Future<String> answer(String offer) async {
    final peer = await _open();
    await peer.setRemoteDescription(RTCSessionDescription(offer, 'offer'));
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
  Future<void> speaker(bool on) => Helper.setSpeakerphoneOn(on);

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
    await peer?.close();
    await peer?.dispose();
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
