import 'dart:io';
import 'dart:typed_data';

import 'package:client/stickers/cut.dart';
import 'package:client/stickers/own.dart';
import 'package:client/ui/stickers.dart';
import 'package:client/voice/voice.dart';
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
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    await t.pumpWidget(RepaintBoundary(
      child: UncontrolledProviderScope(
        container: scope,
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData.dark(), home: StickerPage(Uint8List(0), sends: true, find: (_) async => found())),
      ),
    ));
    await settle();
    expect(find.text('Tap to add or leave out'), findsOneWidget);
    await shoot(t, 'sticker-make');
    Uint8List shown() => ((t.widget<Image>(find.byWidgetPredicate((w) => w is Image && w.semanticLabel == 'The sticker')).image) as MemoryImage).bytes;
    final both = shown();
    await t.tap(find.bySemanticsLabel('Number 2'));
    await settle();
    expect(shown(), isNot(both));
    await t.tap(find.text('Keep'));
    await settle();
    final own = scope.read(ownStickersProvider).value!;
    expect(own, hasLength(1));
    await t.runAsync(() async {
      final bytes = await own.single.readAsBytes();
      final stickers = scope.read(ownStickersProvider.notifier);
      expect(await stickers.has(bytes), isTrue);
      await stickers.use(bytes); // not there twice
      expect(scope.read(ownStickersProvider).value, hasLength(1));
      await stickers.remove(scope.read(ownStickersProvider).value!.single);
      expect(scope.read(ownStickersProvider).value, isEmpty);
    });
  });
}
