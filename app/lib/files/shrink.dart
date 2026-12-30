import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:path/path.dart' as p;

import 'plain.dart';

/// Videos larger than this are made smaller before they go to a person: what
/// a phone films is soon more than the server takes.
const shrinkFrom = 8 * 1024 * 1024;

/// Video.kt, Video.swift and video.cpp.
const _channel = MethodChannel('dispatch/video');

/// A video that waits to be sent, as a file of our own. What is chosen here is
/// done to it only as it goes.
class WaitingVideo {
  WaitingVideo(this.file, this.size);

  /// Copies [from], which may be gone before it is sent.
  static Future<WaitingVideo> keep(XFile from, String name) async {
    final to = await plainPath(name);
    await from.saveTo(to.path);
    return WaitingVideo(to, await to.length());
  }

  final File file;

  /// In bytes.
  final int size;

  /// The part to send. Null: all of it.
  ({Duration start, Duration end})? part;
  bool mute = false;

  /// To choose the part on.
  late final Future<List<Uint8List>> frames = videoFrames(file.path, 10);

  /// What goes: cut, or in 720p when [smaller] and it is large. As it is where
  /// that can't be done, but null when a part or no sound was asked for.
  Future<({Uint8List bytes, bool made})?> ready({required bool smaller}) async {
    if (part != null || mute) {
      final made = await cutVideo(file.path, start: part?.start, end: part?.end, mute: mute);
      return made == null ? null : (bytes: made, made: true);
    }
    final made = smaller && size > shrinkFrom ? await shrinkVideo(file.path) : null;
    return (bytes: made ?? await file.readAsBytes(), made: made != null);
  }

  void delete() => file.delete().ignore();
}

/// [count] small pictures from the video at [path], as JPEGs, evenly spread. A
/// single one is of its first second. None when that can't be done.
Future<List<Uint8List>> videoFrames(String path, int count, {int side = 240}) async {
  try {
    return await _channel.invokeListMethod<Uint8List>('frames', {'from': path, 'count': count, 'side': side}) ?? const [];
  } on MissingPluginException {
    return const [];
  } on PlatformException {
    return const [];
  }
}

/// The video at [path] in 720p. Null when that isn't smaller, or can't be
/// done: then it goes as it is.
Future<Uint8List?> shrinkVideo(String path, {Future<Directory> Function() folder = plainFolder}) async {
  final small = await _export(path, const {}, folder);
  try {
    return small == null || small.length >= await File(path).length() ? null : small;
  } on FileSystemException {
    return null;
  }
}

/// The part of the video at [path] from [start] to [end], or all of it, in
/// 720p, without its sound when [mute]. Null when it can't be done.
Future<Uint8List?> cutVideo(String path, {Duration? start, Duration? end, required bool mute, Future<Directory> Function() folder = plainFolder}) =>
    _export(path, {if (start != null && end != null) ...{'start': start.inMilliseconds, 'end': end.inMilliseconds}, 'mute': mute}, folder);

Future<Uint8List?> _export(String path, Map<String, Object> how, Future<Directory> Function() folder) async {
  File? to;
  try {
    to = File(p.join((await folder()).path, 'small-${DateTime.now().microsecondsSinceEpoch}.mp4'));
    if (await _channel.invokeMethod<bool>('shrink', {'from': path, 'to': to.path, ...how}) != true) return null;
    final made = await to.readAsBytes();
    return made.isEmpty ? null : made;
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  } on FileSystemException {
    return null;
  } finally {
    to?.delete().ignore();
  }
}
