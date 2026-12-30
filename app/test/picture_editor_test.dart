import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:client/ui/own_picture.dart';
import 'package:client/ui/picture_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Left half red, right half blue.
Future<Uint8List> picture(int w, int h) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawRect(Rect.fromLTWH(0, 0, w / 2, h.toDouble()), Paint()..color = const Color(0xFFFF0000))
    ..drawRect(Rect.fromLTWH(w / 2, 0, w / 2, h.toDouble()), Paint()..color = const Color(0xFF0000FF));
  final image = await recorder.endRecording().toImage(w, h);
  return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

/// The size, and the colour at a place given in parts of it.
Future<(int, int, Color Function(double, double))> look(Uint8List bytes) async {
  final image = await decodePicture(bytes);
  final raw = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  return (
    image.width,
    image.height,
    (double x, double y) {
      final at = ((y * (image.height - 1)).round() * image.width + (x * (image.width - 1)).round()) * 4;
      return Color.fromARGB(255, raw.getUint8(at), raw.getUint8(at + 1), raw.getUint8(at + 2));
    },
  );
}

/// With `SHOTS=<folder>`, a picture to look at.
Future<void> shoot(WidgetTester t, String name) async {
  final to = Platform.environment['SHOTS'];
  if (to == null) return;
  final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).last);
  await t.runAsync(() async {
    final png = await (await box.toImage()).toByteData(format: ui.ImageByteFormat.png);
    await File('$to/$name.png').writeAsBytes(png!.buffer.asUint8List());
  });
}

bool red(Color c) => c.r > 0.9 && c.b < 0.2;
bool blue(Color c) => c.b > 0.9 && c.r < 0.2;

void main() {
  testWidgets('an edited picture is cut, drawn on and not too large', (t) async {
    await t.runAsync(() async {
      final image = await decodePicture(await picture(4000, 1000));
      for (final png in [true, false]) {
        final (w, h, at) = await look(await renderEdit(
            image, (crop: const Rect.fromLTRB(0, 0, 4000, 1000), marks: const [Line([Offset(0, 500), Offset(4000, 500)], Colors.white, 100)], turns: 0), png: png));
        expect((w, h), (2560, 640));
        expect(red(at(0.1, 0.1)), isTrue);
        expect(blue(at(0.9, 0.1)), isTrue);
        expect(at(0.5, 0.5).g, greaterThan(0.9));
      }
      final (w, h, at) = await look(await renderEdit(image, (crop: const Rect.fromLTRB(3000, 200, 3400, 500), marks: const [], turns: 0), png: true));
      expect((w, h), (400, 300));
      expect(blue(at(0, 0)), isTrue);
    });
  });

  testWidgets('a picture is turned to the left without the editor', (t) async {
    await t.runAsync(() async {
      final (w, h, at) = await look(await turnPicture(await picture(400, 200), png: true));
      expect((w, h), (200, 400));
      expect(blue(at(0.5, 0.05)), isTrue);
      expect(red(at(0.5, 0.95)), isTrue);
    });
  });

  testWidgets('a turned picture is turned as it is seen', (t) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late Uint8List bytes;
    await t.runAsync(() async => bytes = await picture(400, 200));
    late BuildContext context;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    })));
    late Future<Uint8List?> made;
    await t.runAsync(() async {
      made = editPicture(context, bytes, png: true);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    // To the left: red is at the bottom now, blue on top.
    await t.tap(find.text('Crop'));
    await t.pump();
    await t.tap(find.text('Rotate'));
    await t.pump();
    await t.tap(find.text('Pen'));
    await t.pump();
    final box = t.getRect(find.byKey(const ValueKey('picture'))).deflate(20);
    // A line across the upper part, as it is seen.
    await t.tap(find.byTooltip('White'));
    await t.pump();
    final high = box.height.clamp(0.0, box.width * 2);
    await t.dragFrom(box.center + Offset(-high / 5, -high / 4), Offset(high * 2 / 5, 0));
    await t.pump();
    // And the lowest quarter off.
    await t.tap(find.text('Crop'));
    await t.pump();
    await t.dragFrom(box.center + Offset(0, high / 2), Offset(0, -high / 4));
    await t.pump();
    await shoot(t, 'turned');
    await t.runAsync(() async {
      await t.tap(find.text('Done'));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      final (w, h, at) = await look((await made)!);
      expect(w, 200);
      expect(h, closeTo(300, 4));
      expect(blue(at(0.02, 0.1)), isTrue);
      expect(red(at(0.5, 0.95)), isTrue);
      expect(at(0.5, 1 / 3).g, greaterThan(0.9), reason: 'the line');
    });
    await t.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('a display picture is what is in the frame', (t) async {
    late Uint8List bytes;
    await t.runAsync(() async => bytes = await picture(400, 200));
    late BuildContext context;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    })));
    late Future<Rect?> chosen;
    await t.runAsync(() async {
      chosen = chooseSquare(context, bytes);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pumpAndSettle();
    // All the way to the right side of the picture, and past it.
    await t.dragFrom(const Offset(400, 250), const Offset(-2000, 0));
    await t.pumpAndSettle();
    await shoot(t, 'square');
    await t.pumpAndSettle();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    final part = (await t.runAsync(() => chosen))!;
    expect(part, const Rect.fromLTRB(200, 0, 400, 200));
    await t.runAsync(() async {
      final (w, h, at) = await look(await smallSquare(bytes, part: part));
      expect((w, h), (192, 192));
      expect(blue(at(0.05, 0.5)), isTrue);
    });
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('drawing, text, cropping and undo', (t) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late Uint8List bytes;
    await t.runAsync(() async => bytes = await picture(400, 400));
    late BuildContext context;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      context = c;
      return const SizedBox();
    })));
    late Future<Uint8List?> made;
    Future<void> open() async {
      await t.runAsync(() async {
        made = editPicture(context, bytes, png: true);
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await t.pumpAndSettle();
    }

    final canvas = find.byKey(const ValueKey('picture'));
    bool canUndo() => t.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo)).onPressed != null;

    await open();
    expect(canUndo(), isFalse);
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(await t.runAsync(() => made), isNull, reason: 'nothing changed');

    await open();
    await t.tap(find.byTooltip('White'));
    await t.pump();
    final box = t.getRect(canvas).deflate(20);
    final side = box.shortestSide;
    await t.dragFrom(box.center - Offset(side * 0.4, 0), Offset(side * 0.8, 0));
    await t.pump();
    expect(canUndo(), isTrue);
    await t.tap(find.byTooltip('Undo'));
    await t.pump();
    expect(canUndo(), isFalse);
    await t.dragFrom(box.center - Offset(side * 0.4, 0), Offset(side * 0.8, 0));
    await t.pump();

    await t.tap(find.text('Text'));
    await t.pump();
    await t.tapAt(box.center + Offset(0, side * 0.3));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Look!');
    await t.tap(find.text('Add'));
    await t.pumpAndSettle();
    // It can be moved.
    await t.dragFrom(box.center + Offset(0, side * 0.3), Offset(0, -side * 0.1));
    await t.pump();

    // The right half off.
    await t.tap(find.text('Crop'));
    await t.pump();
    await t.dragFrom(box.center + Offset(side / 2, 0), Offset(-side / 2, 0));
    await t.pump();
    await shoot(t, 'edit');
    await t.runAsync(() async {
      await t.tap(find.text('Done'));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      final (w, h, at) = await look((await made)!);
      expect(w, closeTo(200, 4));
      expect(h, 400);
      expect(red(at(0.02, 0.1)), isTrue);
      expect(red(at(0.9, 0.1)), isTrue, reason: 'the blue half is gone');
      expect(at(0.8, 0.5).g, greaterThan(0.9), reason: 'the white line');
    });
    await t.pumpAndSettle(const Duration(seconds: 2));
  });
}
