import 'dart:io';
import 'dart:math';

import 'package:client/files/kept.dart';
import 'package:client/omemo/files.dart';
import 'package:client/omemo/glimpse.dart';
import 'package:client/ui/video_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Uint8List box(String name, int size) => Uint8List(size)
  ..setAll(0, [for (var i = 3; i >= 0; i--) size >> 8 * i & 255])
  ..setAll(4, name.codeUnits);

void main() {
  final random = Random(1);
  Uint8List film({required bool indexLast}) {
    final data = box('mdat', 5000001);
    for (var i = 8; i < data.length; i++) {
      data[i] = random.nextInt(256);
    }
    final index = box('moov', 3000)..fillRange(8, 3000, 7);
    return Uint8List.fromList([...box('ftyp', 24), if (!indexLast) ...index, ...data, if (indexLast) ...index]);
  }

  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync());
  tearDown(() {
    folder.deleteSync(recursive: true);
    keptFiles = KeptFiles();
  });

  for (final sealing in [true, false]) {
    for (final last in [true, false]) {
      test('a part of a video is enough: ${sealing ? 'sealed' : 'open'}, index ${last ? 'last' : 'first'}', () async {
        keptFiles = KeptFiles(() => throw MissingPluginException());
        final whole = film(indexLast: last);
        final sealed = sealing ? await sealFile(whole) : null;
        final there = sealed?.bytes ?? whole;
        final url = sealed == null ? 'https://f.example.org/v.mp4' : sealedAddress('https://f.example.org/v.mp4', sealed.key);
        final asked = <String?>[];
        final web = MockClient.streaming((request, _) async {
          expect(request.url.toString(), 'https://f.example.org/v.mp4', reason: 'the key stays here');
          final range = request.headers['range'];
          asked.add(range);
          final from = range == null ? 0 : int.parse(RegExp(r'^bytes=(\d+)-$').firstMatch(range)![1]!);
          final part = there.sublist(from);
          return http.StreamedResponse(
              Stream.fromIterable([for (var i = 0; i < part.length; i += 65536) part.sublist(i, min(part.length, i + 65536))]), range == null ? 200 : 206,
              contentLength: part.length);
        });
        final to = File('${folder.path}/v.mp4');
        expect(await glimpse(url, to, client: web), isTrue);
        final got = to.readAsBytesSync();
        expect(got.length, whole.length);
        expect(got.sublist(0, 2 << 20), whole.sublist(0, 2 << 20));
        expect(got.sublist(3 << 20, 4 << 20).every((b) => b == 0), isTrue, reason: 'the middle is not fetched');
        expect(got.sublist(got.length - 3000), last ? whole.sublist(whole.length - 3000) : everyElement(0));
        expect(asked, [null, if (last) startsWith('bytes=5000')]);
      });
    }
  }

  test('a frame is kept encrypted, and goes with its video', () async {
    keptFiles = KeptFiles(() async => folder);
    final sealed = await sealFile(Uint8List(40));
    final url = sealedAddress('https://f.example.org/v.mp4', sealed.key);
    await keptFiles.keep(url, sealed.bytes);
    await keepFrame(url, Uint8List.fromList(List.filled(50, 9)));
    expect(await keptFrame(url), List.filled(50, 9));
    expect(folder.listSync(), hasLength(2));
    for (final f in folder.listSync()) {
      expect((f as File).readAsBytesSync().where((b) => b == 9).length, lessThan(20));
    }
    // What is here already isn't fetched again.
    final to = File('${folder.path}/v');
    expect(await glimpse(url, to, client: MockClient((_) async => throw StateError('fetched'))), isTrue);
    expect(to.readAsBytesSync(), Uint8List(40));
    to.deleteSync();
    await keptFiles.forget(url);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(folder.listSync(), isEmpty);
  });

  testWidgets('a video in the chat shows its frame, or only the button', (t) async {
    final icon = File('../design/icon/icon-192.png').readAsBytesSync();
    Future<void> show(Uint8List? frame) => t.pumpWidget(ProviderScope(
          key: UniqueKey(),
          overrides: [videoFrameProvider.overrideWith((_, _) async => frame)],
          child: const MaterialApp(home: Center(child: VideoTile('https://f.example.org/v.mp4'))),
        ));
    await show(icon);
    await t.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.play_circle_outline), findsOneWidget);
    await show(null);
    await t.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.play_circle_outline), findsOneWidget);
  });
}
