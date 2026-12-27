import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../xmpp/relays.dart';
import 'media.dart';

/// One microphone, and a connection to each of several others, by some name.
abstract class TalkMedia {
  /// Both are set before anything else.
  late void Function(String who, MediaState state) onState;
  late Future<List<Relay>> relays;

  /// Throws [NoMicrophone].
  Future<void> open();
  Future<String> offer(String who);
  Future<String> answer(String who, String offer);
  Future<void> accept(String who, String answer);
  void mute(bool on);

  /// How loud each is right now, from nothing to one. This side is the empty name.
  Future<Map<String, double>> levels();
  Future<void> drop(String who);

  /// At any moment, also while one of the above is still busy.
  Future<void> close();
}

final talkMediaProvider = Provider<TalkMedia Function()>((_) => _Talk.new);

class _Talk extends TalkMedia {
  final _peers = <String, RTCPeerConnection>{};
  MediaStream? _mic;
  bool _closed = false;

  void _check() {
    if (_closed) throw StateError('Nobody talks any more');
  }

  @override
  Future<void> open() async {
    final mic = await openMicrophone();
    if (_closed) return _stop(mic);
    _mic = mic;
    await _loud();
  }

  /// The phone is held in both hands, not at the ear.
  Future<void> _loud() async {
    if (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) await Helper.setSpeakerphoneOnButPreferBluetooth();
  }

  Future<RTCPeerConnection> _connect(String who) async {
    await drop(who);
    final peer = await connectBy(await relays);
    final mic = _mic;
    if (_closed || mic == null) {
      await _end(peer);
      throw StateError('Nobody talks any more');
    }
    _peers[who] = peer;
    peer.onConnectionState = (state) {
      if (_closed || _peers[who] != peer) return;
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          unawaited(_loud());
          onState(who, MediaState.connected);
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          onState(who, MediaState.interrupted);
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          onState(who, MediaState.failed);
        default:
      }
    };
    for (final track in mic.getAudioTracks()) {
      await peer.addTrack(track, mic);
    }
    return peer;
  }

  Future<String> _describe(RTCPeerConnection peer, RTCSessionDescription description) async {
    await gather(peer, description);
    _check();
    return (await peer.getLocalDescription())!.sdp!;
  }

  @override
  Future<String> offer(String who) async {
    final peer = await _connect(who);
    return _describe(peer, await peer.createOffer());
  }

  @override
  Future<String> answer(String who, String offer) async {
    final peer = await _connect(who);
    await peer.setRemoteDescription(RTCSessionDescription(offer, 'offer'));
    return _describe(peer, await peer.createAnswer());
  }

  @override
  Future<void> accept(String who, String answer) async => _peers[who]?.setRemoteDescription(RTCSessionDescription(answer, 'answer'));

  @override
  void mute(bool on) {
    for (final track in _mic?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      track.enabled = !on;
    }
  }

  @override
  Future<Map<String, double>> levels() async {
    final all = <String, double>{};
    for (final MapEntry(key: who, value: peer) in {..._peers}.entries) {
      for (final said in await peer.getStats()) {
        final to = switch (said.type) { 'inbound-rtp' => who, 'media-source' => '', _ => null };
        if (to == null || said.values['kind'] != 'audio') continue;
        if (num.tryParse('${said.values['audioLevel']}') case final level?) all[to] = level.toDouble();
      }
    }
    return all;
  }

  Future<void> _end(RTCPeerConnection peer) async {
    await peer.close();
    await peer.dispose();
  }

  Future<void> _stop(MediaStream mic) async {
    for (final track in mic.getTracks()) {
      await track.stop();
    }
    await mic.dispose();
  }

  @override
  Future<void> drop(String who) async {
    if (_peers.remove(who) case final peer?) await _end(peer);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final mic = _mic;
    _mic = null;
    if (mic != null) await _stop(mic);
    for (final who in _peers.keys.toList()) {
      await drop(who);
    }
    await usualSound();
  }
}
