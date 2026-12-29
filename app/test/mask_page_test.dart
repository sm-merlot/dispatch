import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:client/ui/mask_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// Opens the page for a picture of 400 x 200, and gives what comes back.
  Future<Uint8List?> Function() open(WidgetTester t) {
    Uint8List? made;
    return () async {
      await t.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 400, 200), Paint()..color = Colors.blue);
        final image = await recorder.endRecording().toImage(400, 200);
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        await t.pumpWidget(MaterialApp(
          home: Builder(builder: (context) => TextButton(onPressed: () async => made = await markArea(context, png), child: const Text('open'))),
        ));
        await t.tap(find.text('open'));
        // A busy machine needs a while for the picture.
        for (var i = 0; i < 200 && find.byType(RawImage).evaluate().isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await t.pump();
        }
      });
      await t.pumpAndSettle();
      return made;
    };
  }

  Future<(int, int, int Function(double, double))> read(WidgetTester t, Uint8List png) async => (await t.runAsync(() async {
        final image = (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;
        final data = (await image.toByteData())!;
        return (image.width, image.height, (double x, double y) => data.getUint8(((y * image.height).floor() * image.width + (x * image.width).floor()) * 4));
      }))!;

  Future<Uint8List> done(WidgetTester t) async {
    final button = t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'));
    final page = Navigator.of(t.element(find.byType(MaskPage)));
    Object? made;
    (ModalRoute.of(t.element(find.byType(MaskPage)))! as Route<Uint8List>).popped.then((v) => made = v);
    await t.runAsync(() async {
      button.onPressed!();
      for (var i = 0; i < 200 && made == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await t.pumpAndSettle();
    expect(page.canPop(), isFalse);
    await t.pump(const Duration(seconds: 2));
    return made! as Uint8List;
  }

  testWidgets('what is painted is white, the rest black', (t) async {
    await open(t)();
    final area = t.getRect(find.byType(RawImage));
    expect(area.width / area.height, closeTo(2, 0.01));
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Done')).onPressed, isNull);
    Offset at(double x, double y) => area.topLeft + Offset(area.width * x, area.height * y);
    await t.dragFrom(at(0.2, 0.5), Offset(area.width * 0.3, 0));
    await t.pump();
    // Taken back again.
    await t.tapAt(at(0.9, 0.2));
    await t.pump();
    await t.tap(find.byTooltip('Undo'));
    await t.pump();
    // The middle of it is rubbed out.
    await t.tap(find.byTooltip('Eraser'));
    await t.pump();
    await t.tapAt(at(0.35, 0.5));
    await t.pump();
    final (w, h, pixel) = await read(t, await done(t));
    expect((w, h), (1024, 512));
    expect([pixel(0.21, 0.5), pixel(0.49, 0.5), pixel(0.35, 0.5), pixel(0.9, 0.2), pixel(0.2, 0.05)], [255, 255, 0, 0, 0]);
  });

  testWidgets('turned around, all but what is painted changes', (t) async {
    await open(t)();
    final area = t.getRect(find.byType(RawImage));
    await t.tapAt(area.center);
    await t.pump();
    await t.tap(find.byTooltip('Swap marked and unmarked'));
    await t.pump();
    final (_, _, pixel) = await read(t, await done(t));
    expect([pixel(0.5, 0.5), pixel(0.1, 0.1)], [0, 255]);
  });
}
