import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'media.dart';
import '../words/tr.dart';

/// What a computer has to hear, speak and film with, while there is no call.
abstract class CallDevices {
  Future<List<CallDevice>> all();

  /// Called when one comes or goes.
  void onChange(void Function()? changed);

  /// A picture from the camera, until it is taken off the screen.
  Widget preview(String? camera);

  /// Rings on it, or on the usual one. False when that is not possible.
  Future<bool> ring(CallDevice? output);

  /// How loud it is around it, from 0 to 1, until nobody listens any more. An
  /// error when it can't be used.
  Stream<double> level(CallDevice? microphone);
}

final callDevicesProvider = Provider<CallDevices>((_) => _Devices());

class _Devices implements CallDevices {
  @override
  Future<List<CallDevice>> all() async {
    final all = await listDevices();
    if (all.any((d) => d.kind == DeviceKind.microphone)) return all;
    // It may know of them only once one was opened.
    try {
      final mic = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
      try {
        return await listDevices();
      } finally {
        for (final track in mic.getTracks()) {
          await track.stop();
        }
        await mic.dispose();
      }
    } catch (_) {
      return all;
    }
  }

  @override
  void onChange(void Function()? changed) => navigator.mediaDevices.ondevicechange = changed == null ? null : (_) => changed();

  /// CallTest.swift and call_test.cpp.
  static const _test = MethodChannel('dispatch/call_test');
  static Map<String, String> _of(CallDevice? device) => {'id': ?device?.id, 'name': ?device?.label};

  @override
  Future<bool> ring(CallDevice? output) async {
    try {
      final file = File('${(await getTemporaryDirectory()).path}/ring.wav');
      await file.parent.create(recursive: true);
      await file.writeAsBytes((await rootBundle.load('assets/ring.wav')).buffer.asUint8List());
      return await _test.invokeMethod<bool>('play', {'path': file.path, ..._of(output)}) ?? false;
    } on Exception {
      return false;
    }
  }

  @override
  Stream<double> level(CallDevice? microphone) async* {
    if (await _test.invokeMethod<bool>('listen', _of(microphone)) != true) throw NoMicrophone();
    try {
      while (true) {
        yield await _test.invokeMethod<double>('level') ?? 0;
        await Future<void>.delayed(const Duration(milliseconds: 80));
      }
    } finally {
      await _test.invokeMethod<void>('stop');
    }
  }

  @override
  Widget preview(String? camera) => _Preview(camera, key: ValueKey(camera));
}

/// The devices for the next call, by their ids.
final keptDevicesProvider = NotifierProvider.autoDispose<KeptDevices, Map<DeviceKind, String>>(KeptDevices.new);

class KeptDevices extends Notifier<Map<DeviceKind, String>> {
  @override
  Map<DeviceKind, String> build() {
    unawaited(SharedPreferences.getInstance().then((prefs) {
      if (ref.mounted) state = {...keptDevices(prefs), ...state};
    }));
    return const {};
  }

  Future<void> keep(CallDevice device) async {
    state = {...state, device.kind: device.id};
    await keepDevice(device);
  }
}

class _Preview extends StatefulWidget {
  const _Preview(this.camera, {super.key});
  final String? camera;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  final _picture = RTCVideoRenderer();
  MediaStream? _stream;
  bool _refused = false;
  late final Future<void> _opened = _open();

  @override
  void initState() {
    super.initState();
    unawaited(_opened);
  }

  Future<void> _open() async {
    try {
      await _picture.initialize();
      if (!mounted) return;
      final stream = _stream = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {...cameraBy(widget.camera), 'width': 1280, 'height': 720},
      });
      if (!mounted) return;
      await _picture.setSrcObject(stream: stream);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _refused = true);
    }
  }

  Future<void> _close() async {
    // It may still be opening, and would stay on.
    await _opened;
    for (final track in _stream?.getTracks() ?? const <MediaStreamTrack>[]) {
      await track.stop();
    }
    await _stream?.dispose();
    await _picture.dispose();
  }

  @override
  void dispose() {
    unawaited(_close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _refused
      ? Center(child: Text(tr('Couldn\'t use the camera.')))
      : RTCVideoView(_picture, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover);
}
