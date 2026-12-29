import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'plain.dart';

/// Videos larger than this are made smaller before they go to a person: what
/// a phone films is soon more than the server takes.
const shrinkFrom = 8 * 1024 * 1024;

/// Video.kt, Video.swift and video.cpp.
const _channel = MethodChannel('dispatch/video');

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

/// The part of the video at [path] from [start] to [end], in 720p, without its
/// sound when [mute]. Null when it can't be done.
Future<Uint8List?> cutVideo(String path, {required Duration start, required Duration end, required bool mute, Future<Directory> Function() folder = plainFolder}) =>
    _export(path, {'start': start.inMilliseconds, 'end': end.inMilliseconds, 'mute': mute}, folder);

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
