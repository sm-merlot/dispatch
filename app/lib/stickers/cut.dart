import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import '../words/tr.dart';
import 'model.dart';

/// The device's own way to find who is in a picture: Cutout.kt, Cutout.swift, and
/// cutout.cpp, which gives one mask for all of them.
const _channel = MethodChannel('dispatch/cutout');

/// Newer iPhones and Macs can, Androids with Google Play, and Windows since 2020.
final canCutProvider = FutureProvider<bool>((_) async {
  try {
    return await _channel.invokeMethod<bool>('can') ?? false;
  } on MissingPluginException {
    return false;
  }
});

class CutError implements Exception {
  const CutError(this.message);
  final String message;
}

/// A picture, and where each one in front is in it: a byte a pixel.
class Found {
  const Found(this.width, this.height, this.pixels, this.masks);
  final int width, height;
  final Uint8List pixels;
  final List<Uint8List> masks;

  /// Those in [chosen] as one sticker, a PNG with a side of [size] at most.
  Future<Uint8List> sticker(Set<int> chosen, {int size = 512}) {
    final (width, height, pixels) = (this.width, this.height, this.pixels);
    final some = [for (final i in chosen) masks[i]];
    return Isolate.run(() => makeSticker(width, height, pixels, some, size: size));
  }
}

/// Finds who is in a picture. Throws [CutError].
Future<Found> findIn(Uint8List picture) async {
  const most = 1024;
  final ui.Image small;
  try {
    final codec = await ui.instantiateImageCodecWithSize(await ui.ImmutableBuffer.fromUint8List(picture), getTargetSize: (w, h) {
      final by = min(1.0, most / max(w, h));
      return ui.TargetImageSize(width: max(1, (w * by).round()), height: max(1, (h * by).round()));
    });
    small = (await codec.getNextFrame()).image;
    codec.dispose();
  } on Exception {
    throw CutError(tr('This picture can\'t be opened.'));
  }
  final (width, height) = (small.width, small.height);
  final windows = defaultTargetPlatform == TargetPlatform.windows;
  final Uint8List pixels;
  final List<Uint8List> masks;
  try {
    pixels = (await small.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
    masks = windows ? await _onWindows(small) : await _byTheSystem(small);
  } on PlatformException catch (e) {
    throw CutError(e.code == 'later' ? tr('Your phone is still downloading what it needs for this. Try again in a minute.') : tr('This picture can\'t be cut out.'));
  } finally {
    small.dispose();
  }
  // The largest first. Crumbs are no one.
  final sizes = {for (final m in masks) if (m.length == width * height) m: m.where((a) => a > 127).length};
  final all = [for (final e in sizes.entries) if (e.value > width * height * 0.004) e.key]..sort((a, b) => sizes[b]!.compareTo(sizes[a]!));
  if (all.isEmpty) throw CutError(tr('Nothing to cut out in this picture. Try another one.'));
  return Found(width, height, pixels, all);
}

Future<List<Uint8List>> _byTheSystem(ui.Image picture) async {
  final png = (await picture.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  return await _channel.invokeListMethod<Uint8List>('cut', png) ?? const [];
}

/// The side of the square that the model on Windows sees.
const _side = 1024;

Future<List<Uint8List>> _onWindows(ui.Image picture) async {
  final File model;
  try {
    model = await cutoutModel(await getApplicationSupportDirectory());
  } on Exception {
    throw CutError(tr('What this needs could not be downloaded. Try again in a moment.'));
  }
  final (width, height) = (picture.width, picture.height);
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawImageRect(picture, ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Rect.fromLTWH(0, 0, _side.toDouble(), _side.toDouble()), ui.Paint()..filterQuality = ui.FilterQuality.medium);
  final drawing = recorder.endRecording();
  final square = await drawing.toImage(_side, _side);
  drawing.dispose();
  final seen = (await square.toByteData(format: ui.ImageByteFormat.rawStraightRgba))!.buffer.asUint8List();
  square.dispose();
  final mask = await _channel.invokeMethod<Uint8List>('mask', {'model': model.path, 'pixels': seen});
  if (mask == null || mask.length != _side * _side) return const [];
  return Isolate.run(() => eachOf(resized(mask, _side, _side, width, height), width, height));
}

/// A mask in another size.
Uint8List resized(Uint8List mask, int w, int h, int width, int height) {
  final out = Uint8List(width * height);
  for (var y = 0; y < height; y++) {
    final fy = ((y + 0.5) * h / height - 0.5).clamp(0, h - 1).toDouble(), y0 = fy.floor(), y1 = min(y0 + 1, h - 1);
    for (var x = 0; x < width; x++) {
      final fx = ((x + 0.5) * w / width - 0.5).clamp(0, w - 1).toDouble(), x0 = fx.floor(), x1 = min(x0 + 1, w - 1);
      final (dx, dy) = (fx - x0, fy - y0);
      final above = mask[y0 * w + x0] * (1 - dx) + mask[y0 * w + x1] * dx, below = mask[y1 * w + x0] * (1 - dx) + mask[y1 * w + x1] * dx;
      out[y * width + x] = (above * (1 - dy) + below * dy).round();
    }
  }
  return out;
}

/// Those in a mask of all of them that don't touch, one by one.
List<Uint8List> eachOf(Uint8List mask, int width, int height) {
  // The soft edge belongs to them, too.
  const least = 12;
  final found = <Uint8List>[];
  final seen = Uint8List(mask.length);
  for (var i = 0; i < mask.length; i++) {
    if (seen[i] != 0 || mask[i] <= 127) continue;
    final one = Uint8List(mask.length);
    final next = [i];
    seen[i] = 1;
    while (next.isNotEmpty) {
      final at = next.removeLast();
      one[at] = mask[at];
      final x = at % width;
      for (final to in [if (x > 0) at - 1, if (x < width - 1) at + 1, at - width, at + width]) {
        if (to < 0 || to >= mask.length || seen[to] != 0 || mask[to] < least) continue;
        seen[to] = 1;
        next.add(to);
      }
    }
    found.add(one);
  }
  return found;
}

/// Cuts out what [masks] show, with a white edge around it.
Uint8List makeSticker(int width, int height, Uint8List pixels, List<Uint8List> masks, {int size = 512}) {
  final cut = Uint8List(width * height);
  var (left, top, right, bottom) = (width, height, -1, -1);
  for (final m in masks) {
    for (var i = 0; i < cut.length; i++) {
      if (m[i] > cut[i]) cut[i] = m[i];
      if (m[i] > 127) {
        final x = i % width, y = i ~/ width;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
  }
  if (right < 0) throw ArgumentError('nothing to cut out');
  final edge = max(2, (size * 0.014).round()), room = edge + 2;
  var part = img.Image(width: right - left + 1, height: bottom - top + 1, numChannels: 4);
  for (var y = 0; y < part.height; y++) {
    for (var x = 0; x < part.width; x++) {
      final at = (y + top) * width + x + left;
      part.setPixelRgba(x, y, pixels[at * 4], pixels[at * 4 + 1], pixels[at * 4 + 2], cut[at]);
    }
  }
  final by = min(1.0, (size - 2 * room) / max(part.width, part.height));
  part = img.copyResize(part, width: max(1, (part.width * by).round()), height: max(1, (part.height * by).round()), interpolation: img.Interpolation.average);

  final done = img.Image(width: part.width + 2 * room, height: part.height + 2 * room, numChannels: 4);
  final (w, h) = (done.width, done.height);
  final alpha = Uint8List(w * h);
  for (final p in part) {
    alpha[(p.y + room) * w + p.x + room] = p.a.toInt();
  }
  final far = _distances(alpha, w, h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x, a = alpha[i] / 255;
      final white = (edge + 0.5 - far[i]).clamp(0.0, 1.0) * (1 - a);
      final all = a + white;
      if (all == 0) continue;
      num mix(num c) => ((a == 0 ? 0 : c * a) + 255 * white) / all;
      final p = a == 0 ? null : part.getPixel(x - room, y - room);
      done.setPixelRgba(x, y, mix(p?.r ?? 0), mix(p?.g ?? 0), mix(p?.b ?? 0), all * 255);
    }
  }
  return img.encodePng(done, level: 9);
}

/// How far each pixel is from what is cut out, near enough: along the sides and
/// the diagonals.
Float32List _distances(Uint8List alpha, int w, int h) {
  final far = Float32List(w * h);
  for (var i = 0; i < far.length; i++) {
    far[i] = alpha[i] > 0 ? 1 - alpha[i] / 255 : 1e9;
  }
  void look(int i, int x, int y, double by) {
    if (x < 0 || x >= w || y < 0 || y >= h) return;
    final d = far[y * w + x] + by;
    if (d < far[i]) far[i] = d;
  }

  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      look(i, x - 1, y, 1);
      look(i, x, y - 1, 1);
      look(i, x - 1, y - 1, sqrt2);
      look(i, x + 1, y - 1, sqrt2);
    }
  }
  for (var y = h - 1; y >= 0; y--) {
    for (var x = w - 1; x >= 0; x--) {
      final i = y * w + x;
      look(i, x + 1, y, 1);
      look(i, x, y + 1, 1);
      look(i, x + 1, y + 1, sqrt2);
      look(i, x - 1, y + 1, sqrt2);
    }
  }
  return far;
}
