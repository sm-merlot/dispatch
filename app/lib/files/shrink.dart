import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'plain.dart';

/// Videos larger than this are made smaller before they go to a person: what
/// a phone films is soon more than the server takes.
const shrinkFrom = 8 * 1024 * 1024;

const _channel = MethodChannel('dispatch/video');

/// The video at [path] in 720p. Null when that isn't smaller, or can't be
/// done: then it goes as it is.
Future<Uint8List?> shrinkVideo(String path, {Future<Directory> Function() folder = plainFolder}) async {
  File? to;
  try {
    to = File(p.join((await folder()).path, 'small-${DateTime.now().microsecondsSinceEpoch}.mp4'));
    if (await _channel.invokeMethod<bool>('shrink', {'from': path, 'to': to.path}) != true) return null;
    final small = await to.length();
    return small == 0 || small >= await File(path).length() ? null : await to.readAsBytes();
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
