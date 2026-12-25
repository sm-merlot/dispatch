import 'dart:io';

import 'package:client/files/shrink.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final messenger = TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  test('a video is taken smaller, or as it is', () async {
    final folder = Directory.systemTemp.createTempSync();
    addTearDown(() => folder.deleteSync(recursive: true));
    final video = File('${folder.path}/v.mov')..writeAsBytesSync(List.filled(100, 1));
    Object? Function(Map<Object?, Object?>) act = (_) => null;
    messenger.setMockMethodCallHandler(const MethodChannel('dispatch/video'), (call) async => act(call.arguments as Map));
    Future<Uint8List?> shrink() => shrinkVideo(video.path, folder: () async => folder);
    void writes(int n) => act = (paths) {
          File(paths['to']! as String).writeAsBytesSync(List.filled(n, 2));
          return true;
        };
    writes(40);
    expect(await shrink(), hasLength(40));
    writes(140);
    expect(await shrink(), isNull);
    writes(0);
    expect(await shrink(), isNull);
    act = (_) => false;
    expect(await shrink(), isNull);
    act = (_) => throw PlatformException(code: 'x');
    expect(await shrink(), isNull);
    messenger.setMockMethodCallHandler(const MethodChannel('dispatch/video'), null);
    expect(await shrink(), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(folder.listSync(), hasLength(1)); // nothing left behind
  });

  test('a video is cut, larger or not', () async {
    final folder = Directory.systemTemp.createTempSync();
    addTearDown(() => folder.deleteSync(recursive: true));
    final video = File('${folder.path}/v.mov')..writeAsBytesSync(List.filled(10, 1));
    Map<Object?, Object?>? asked;
    messenger.setMockMethodCallHandler(const MethodChannel('dispatch/video'), (call) async {
      asked = call.arguments as Map;
      File(asked!['to']! as String).writeAsBytesSync(List.filled(50, 2));
      return true;
    });
    final made = await cutVideo(video.path,
        start: const Duration(seconds: 1), end: const Duration(milliseconds: 2500), mute: true, folder: () async => folder);
    expect(made, hasLength(50));
    expect((asked!['from'], asked!['start'], asked!['end'], asked!['mute']), (video.path, 1000, 2500, true));
    messenger.setMockMethodCallHandler(const MethodChannel('dispatch/video'), null);
  });
}
