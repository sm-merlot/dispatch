import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../xmpp/relays.dart';
import 'media.dart';

/// The microphone, and the camera or the screen, for all that listen.
abstract class _Studio implements CallMedia {
  MediaStream? _mic;
  bool _closed = false, _gone = false;
  MediaStream? _camera;

  /// It is the screen, not the camera.
  bool _shows = false;
  bool _front = true;
  final _mine = RTCVideoRenderer();

  /// One change of the camera after the other.
  Future<void> _turning = Future.value();

  @override
  void Function()? onDevices, onShown;

  /// Those that the picture goes to.
  Iterable<_Way> get _ways;

  Future<void> _openMicrophone() async {
    _mic = await openMicrophone();
    await _check();
    await _useKept();
    await _check();
  }

  /// Closed in the meantime: lets go of what was opened since.
  Future<void> _check() async {
    if (!_closed) return;
    await _release();
    throw StateError('The call is over');
  }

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
    if (_mic == null) throw NoCamera();
    final MediaStream camera;
    try {
      camera = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {...cameraBy(chosen[DeviceKind.camera]), 'facingMode': _front ? 'user' : 'environment', 'width': 1280, 'height': 720, 'frameRate': 30},
      });
    } catch (_) {
      throw NoCamera();
    }
    await _send(camera);
  }

  Future<void> _send(MediaStream picture) async {
    _camera = picture;
    if (_closed) return _stopFilming();
    await _mine.initialize();
    if (_closed) return _stopFilming();
    await _mine.setSrcObject(stream: picture);
    for (final way in [..._ways]) {
      await way.sends(_picture);
    }
    await _limit();
  }

  MediaStreamTrack? get _picture => _camera?.getVideoTracks().firstOrNull;

  bool _saves = false;

  @override
  Future<void> save(bool on) {
    if (_saves == on) return _turning;
    _saves = on;
    return _turning = _turning.then((_) => _limit());
  }

  /// How much each of them is sent.
  Future<void> _limit();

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
      if (_closed || _mic == null) throw NoScreen();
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
      await _send(screen);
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
      for (final way in [..._ways]) {
        await way.sends(null);
      }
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
  Widget ownPicture() => _view(_mine, mirror: () => _front, cover: true);

  /// An upright picture fills an upright screen. Else none of it is cut off,
  /// unless it may [cover].
  Widget _view(RTCVideoRenderer from, {bool Function()? mirror, bool cover = false, bool whole = false}) => ListenableBuilder(
        listenable: Listenable.merge([from, _flipped]),
        builder: (context, _) => LayoutBuilder(builder: (context, box) {
          final alike = (from.value.aspectRatio < 1) == (box.maxWidth < box.maxHeight);
          return RTCVideoView(
            from,
            mirror: mirror?.call() ?? false,
            objectFit: !whole && (cover || alike) ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
          );
        }),
      );

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    onDevices = null;
    onShown = null;
    await _release();
  }

  Future<void> _release() async {
    final mic = _mic;
    _mic = null;
    if (mic != null) {
      for (final track in mic.getTracks()) {
        await track.stop();
      }
      await mic.dispose();
    }
    await _turning;
    await _stopFilming();
    for (final way in [..._ways]) {
      await way.close();
    }
    // A call that ends while it opens comes here twice.
    if (_gone) return;
    _gone = true;
    await _mine.dispose();
    await usualSound();
  }
}

/// The connection with one other device.
class _Way {
  _Way(this._studio, this._onState);
  final _Studio _studio;
  final void Function(MediaState state) _onState;
  RTCPeerConnection? peer;
  final theirs = RTCVideoRenderer();
  bool _closed = false;
  Future<void>? _ready;

  /// Sends the picture. It is there in every call, without one: so the camera
  /// can be turned on later without a new offer.
  RTCRtpSender? _sender;

  /// The place for pictures in the other side's offer.
  final _offered = Completer<RTCRtpTransceiver?>();

  Future<void> _check() async {
    await _studio._check();
    if (_closed) throw StateError('They left');
  }

  Future<RTCPeerConnection> _open() async {
    // Without any, only addresses of the device itself are found: enough within
    // one network, and where both have an address of their own.
    final relays = await _studio.relays;
    await _check();
    final peer = await connectBy(relays);
    if (_closed || _studio._closed) {
      await peer.close();
      await peer.dispose();
      await _check();
    }
    this.peer = peer;
    peer.onConnectionState = (state) {
      if (_closed || _studio._closed) return;
      switch (state) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _onState(MediaState.connected);
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          _onState(MediaState.interrupted);
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          _onState(MediaState.failed);
        default:
      }
    };
    peer.onTrack = (event) async {
      if (event.track.kind != 'video') return;
      if (!_offered.isCompleted) _offered.complete(event.transceiver);
      if (event.streams.isEmpty || _closed) return;
      await (_ready = theirs.initialize());
      if (!_closed) await theirs.setSrcObject(stream: event.streams.first);
    };
    final mic = _studio._mic!;
    for (final track in mic.getAudioTracks()) {
      await peer.addTrack(track, mic);
    }
    return peer;
  }

  Future<String> _describe(RTCPeerConnection peer, RTCSessionDescription description) async {
    await gather(peer, description);
    await _check();
    return (await peer.getLocalDescription())!.sdp!;
  }

  Future<String> offer() async {
    final peer = await _open();
    final pictures = await peer.addTransceiver(
      kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv, streams: [_studio._mic!]),
    );
    _sender = pictures.sender;
    await sends(_studio._picture);
    return _describe(peer, await peer.createOffer());
  }

  Future<String> answer(String offer) async {
    final peer = await _open();
    await peer.setRemoteDescription(RTCSessionDescription(offer, 'offer'));
    // An app before 0.42 offers none.
    if (offer.contains('m=video')) {
      final pictures = await _offered.future.timeout(const Duration(seconds: 2), onTimeout: () => null);
      await _check();
      if (pictures != null) {
        await pictures.setDirection(TransceiverDirection.SendRecv);
        await pictures.sender.setStreams([_studio._mic!]);
        _sender = pictures.sender;
        await sends(_studio._picture);
      }
    }
    return _describe(peer, await peer.createAnswer());
  }

  Future<void> accept(String answer) async => peer?.setRemoteDescription(RTCSessionDescription(answer, 'answer'));

  Future<void> sends(MediaStreamTrack? picture) async {
    if (!_closed) await _sender?.replaceTrack(picture);
  }

  Future<void> limit({required int bitrate, double scale = 1, bool active = true}) async {
    try {
      // A limit can be changed, but not taken away.
      if (!_closed) {
        await _sender?.setParameters(RTCRtpParameters(encodings: [RTCRtpEncoding(active: active, maxBitrate: bitrate, scaleResolutionDownBy: scale, numTemporalLayers: null)]));
      }
    } catch (_) {
      // Then it stays as it is.
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final peer = this.peer;
    this.peer = null;
    await peer?.close();
    await peer?.dispose();
    await _ready;
    await theirs.dispose();
  }
}

class PairOnWebRtc extends _Studio implements PairMedia {
  @override
  late Future<List<Relay>> relays;
  @override
  late void Function(MediaState state) onState;

  late final _way = _Way(this, (state) => onState(state));
  @override
  Iterable<_Way> get _ways => [_way];

  @override
  Future<String> offer() async {
    await _openMicrophone();
    return _way.offer();
  }

  @override
  Future<String> answer(String offer) async {
    await _openMicrophone();
    return _way.answer(offer);
  }

  @override
  Future<void> accept(String answer) => _way.accept(answer);

  /// By itself WebRTC goes up to about 2.5 Mbit/s for a picture of this size. A
  /// screen stays as sharp as it is, and comes slower instead.
  @override
  Future<void> _limit() async {
    if (!_limited && !(_limited = _saves)) return;
    await _way.limit(bitrate: _saves ? 800000 : 2500000, scale: _saves && !_shows ? 1.5 : 1);
  }

  bool _limited = false;

  @override
  Widget theirPicture({bool whole = false}) => _view(_way.theirs, whole: whole);
}

/// What to send of a picture, in bits a second and by how much smaller, to each
/// of those who show it. All of them together have to fit through a home's or a
/// phone's upload: who shows it large shares that with the others who do.
Map<String, ({int bitrate, double scale})> shares(Map<String, ({Shown size, bool less})> by, {bool less = false, bool screen = false}) {
  final large = by.values.where((v) => v.size == Shown.large).length;
  return {
    for (final MapEntry(key: who, value: v) in by.entries)
      who: () {
        final saves = less || v.less;
        final (bitrate, scale) = switch (v.size) {
          Shown.hidden => (0, 4.0),
          Shown.corner => (100000, 4.0),
          Shown.grid => (saves ? 250000 : 500000, 2.0),
          Shown.large => ((saves ? 800000 : 2400000) ~/ (large < 2 ? 1 : large), saves || large > 2 ? 1.5 : 1.0),
        };
        // Small print has to stay sharp.
        return (bitrate: bitrate, scale: screen && v.size != Shown.corner ? 1.0 : scale);
      }(),
  };
}

class GroupOnWebRtc extends _Studio implements GroupMedia {
  @override
  late Future<List<Relay>> relays;
  @override
  late void Function(String who, MediaState state) onState;

  final _all = <String, _Way>{};
  @override
  Iterable<_Way> get _ways => _all.values;
  Map<String, ({Shown size, bool less})> _shownBy = const {};

  @override
  Future<void> open() => _openMicrophone();

  Future<_Way> _to(String who) async {
    await drop(who);
    await _check();
    return _all[who] = _Way(this, (state) {
      onState(who, state);
      if (state == MediaState.connected) unawaited(_turning = _turning.then((_) => _limit()));
    });
  }

  @override
  Future<String> offer(String who) async => (await _to(who)).offer();
  @override
  Future<String> answer(String who, String offer) async => (await _to(who)).answer(offer);
  @override
  Future<void> accept(String who, String answer) async => _all[who]?.accept(answer);
  @override
  Future<void> drop(String who) async => _all.remove(who)?.close();

  @override
  Future<void> shown(Map<String, ({Shown size, bool less})> by) {
    _shownBy = by;
    return _turning = _turning.then((_) => _limit());
  }

  @override
  Future<void> _limit() async {
    if (_closed || _camera == null) return;
    for (final MapEntry(key: who, value: share) in shares(_shownBy, less: _saves, screen: _shows).entries) {
      await _all[who]?.limit(bitrate: share.bitrate, scale: share.scale, active: share.bitrate > 0);
    }
  }

  @override
  Future<Map<String, double>> levels() async {
    final all = <String, double>{};
    for (final MapEntry(key: who, value: way) in {..._all}.entries) {
      for (final said in await way.peer?.getStats() ?? const <StatsReport>[]) {
        final to = switch (said.type) { 'inbound-rtp' => who, 'media-source' => '', _ => null };
        if (to == null || said.values['kind'] != 'audio') continue;
        if (num.tryParse('${said.values['audioLevel']}') case final level?) all[to] = level.toDouble();
      }
    }
    return all;
  }

  /// How wide the picture from [who] arrives.
  @visibleForTesting
  Future<int> widthFrom(String who) async => [
        for (final said in await _all[who]?.peer?.getStats() ?? const <StatsReport>[])
          if (said.type == 'inbound-rtp' && said.values['kind'] == 'video') ?num.tryParse('${said.values['frameWidth']}')?.toInt(),
      ].firstOrNull ?? 0;

  @override
  Widget pictureOf(String who, {bool whole = false}) => switch (_all[who]) { null => const SizedBox(), final way => _view(way.theirs, whole: whole) };
}
