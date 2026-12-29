import 'package:client/stickers/model.dart';
import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'dart:async';
import 'dart:io';

import 'package:client/stickers/cut.dart';
import 'package:client/stickers/own.dart';
import 'package:client/ui/stickers.dart';
import 'package:client/voice/voice.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'picture_editor_test.dart' show shoot;

const w = 200, h = 100;

/// Red everywhere, and two discs to cut out.
Found found() {
  Uint8List disc(int cx, int cy, int r) => Uint8List.fromList([
        for (var i = 0; i < w * h; i++) (i % w - cx) * (i % w - cx) + (i ~/ w - cy) * (i ~/ w - cy) <= r * r ? 255 : 0,
      ]);
  return Found(w, h, Uint8List.fromList([for (var i = 0; i < w * h; i++) ...[220, 30, 30, 255]]), [disc(50, 50, 40), disc(150, 50, 20)]);
}

void main() {
  test('those that do not touch are apart, with their soft edges', () {
    const w = 60, h = 20;
    final mask = Uint8List(w * h);
    for (var y = 5; y < 15; y++) {
      for (var x = 5; x < 15; x++) {
        mask[y * w + x] = 255;
        mask[y * w + x + 30] = 200;
      }
      mask[y * w + 15] = 60;
    }
    mask[3] = 90; // never sure enough
    final all = eachOf(mask, w, h);
    expect(all, hasLength(2));
    expect((all[0][5 * w + 5], all[0][5 * w + 15], all[0][5 * w + 35]), (255, 60, 0));
    expect((all[1][5 * w + 35], all[1][5 * w + 5]), (200, 0));
    final large = resized(mask, w, h, w * 2, h * 3);
    expect(large.length, w * h * 6);
    expect((large[30 * w * 2 + 20], large[30 * w * 2 + 50]), (255, 0));
    expect(resized(mask, w, h, w, h), mask);
  });

  test('the model is downloaded once, and only the right one is kept', () async {
    final folder = Directory.systemTemp.createTempSync();
    addTearDown(() => folder.deleteSync(recursive: true));
    var asked = 0;
    http.Client web() => MockClient((_) async => http.Response.bytes([1, 2, ++asked], 200));
    // Of 1, 2, 2.
    final sum = [for (final b in (await Sha256().hash([1, 2, 2])).bytes) b.toRadixString(16).padLeft(2, '0')].join();
    await expectLater(cutoutModel(folder, web: web, sum: sum), throwsException);
    expect(folder.listSync(), isEmpty);
    final both = await Future.wait([cutoutModel(folder, web: web, sum: sum), cutoutModel(folder, web: web, sum: sum)]);
    expect(both.first.readAsBytesSync(), [1, 2, 2]);
    await cutoutModel(folder, web: web, sum: sum);
    expect((asked, folder.listSync().length), (2, 1));
  });

  test('is cut out, with a white edge and nothing around it', () {
    final f = found();
    final one = img.decodePng(makeSticker(w, h, f.pixels, [f.masks[0]]))!;
    expect((one.width, one.height), (81 + 18, 81 + 18));
    List<num> at(int x, int y) => [for (final c in one.getPixel(x, y)) c.toInt()];
    final middle = one.width ~/ 2;
    expect(at(middle, middle), [220, 30, 30, 255]);
    expect(at(middle, 5), [255, 255, 255, 255]);
    expect([at(middle, 0)[3], at(0, 0)[3], at(12, 12)[3]], [0, 0, 0]);
    // Both, and the longer side as asked.
    final both = img.decodePng(makeSticker(w, h, f.pixels, f.masks, size: 100))!;
    expect((both.width, both.height < 60), (100, true));
  });

  test('is known by its name', () {
    expect([for (final u in ['https://x/1$stickerEnd', 'aesgcm://x/1$stickerEnd#ab', 'https://x/1.png', 'http://x/1$stickerEnd']) isSticker(u)], [true, true, false, false]);
  });

  testWidgets('one is left out, and it is kept', (t) async {
    final folder = (await t.runAsync(() => Directory.systemTemp.createTemp('stickers')))!;
    addTearDown(() => folder.deleteSync(recursive: true));
    t.view
      ..physicalSize = const Size(390, 700)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final scope = ProviderContainer(overrides: [stickerFolderProvider.overrideWithValue(() async => folder)]);
    addTearDown(scope.dispose);
    // Files and pictures take real time, on a busy machine more of it.
    Future<void> settle([bool Function()? done]) async {
      for (var i = 0; i < (done == null || done() ? 25 : 500); i++) {
        if (i >= 25 && done!()) break;
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    await t.pumpWidget(RepaintBoundary(
      child: UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData.dark(), home: StickerPage(Uint8List(0), sends: true, find: (_) async => found())),
      ),
    ));
    await settle(() => find.text('Tap to add or remove').evaluate().isNotEmpty);
    expect(find.text('Tap to add or remove'), findsOneWidget);
    await shoot(t, 'sticker-make');
    Uint8List shown() => ((t.widget<Image>(find.byWidgetPredicate((w) => w is Image && w.semanticLabel == 'The sticker')).image) as MemoryImage).bytes;
    final both = shown();
    await t.tap(find.bySemanticsLabel('Number 2'));
    await settle(() => !listEquals(shown(), both));
    expect(shown(), isNot(both));
    await t.tap(find.text('Save'));
    await settle(() => scope.read(ownStickersProvider).value?.length == 1);
    final own = scope.read(ownStickersProvider).value!;
    expect(own, hasLength(1));
    final bytes = own.single.readAsBytesSync();
    final stickers = scope.read(ownStickersProvider.notifier);
    unawaited(stickers.use(bytes)); // not there twice
    await settle();
    expect(scope.read(ownStickersProvider).value, hasLength(1));
    unawaited(stickers.remove(own.single));
    await settle(() => scope.read(ownStickersProvider).value!.isEmpty);
    expect(scope.read(ownStickersProvider).value, isEmpty);
  });
}
