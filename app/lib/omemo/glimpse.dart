import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show Mac, MacAlgorithm, SecretBox, SecretKeyData;
import 'package:cryptography/dart.dart' show DartAesCtr;
import 'package:http/http.dart' as http;

import '../files/kept.dart';
import 'files.dart';

/// Enough for the first second or two of a video.
const _head = 2 * 1024 * 1024;

/// The most that the index of a video, which says where its pictures are, can
/// take.
const _index = 8 * 1024 * 1024;

/// Writes as much of the video at [url] to [to] as it takes to see how it
/// starts: its first part, and its index if that comes last. The rest stays
/// empty. False when it can't be had.
///
/// Whether an encrypted one is as it was sent can't be told from a part, so
/// this is only for looking at.
Future<bool> glimpse(String url, File to, {http.Client? client}) async {
  final sealed = isSealedFile(url);
  final key = sealed ? Uri.parse(url).fragment : null;
  // Some apps have a longer start of the key, which counts in another way.
  if (key != null && !RegExp(r'^[0-9a-fA-F]{88}$').hasMatch(key)) return false;
  final web = client ?? http.Client();
  try {
    final kept = sealed ? await keptFiles.find(url) : null;
    Future<(Uint8List, int)?> read(int from, int most) => kept != null ? _readKept(kept, from, most) : _fetch(web, url, from, most);
    final start = await read(0, _head);
    if (start == null) return false;
    // The last 16 only prove that it is whole.
    final length = start.$2 - (sealed ? 16 : 0);
    if (length <= 0) return false;
    Future<Uint8List> open(Uint8List part, int from) async {
      final clear = Uint8List.sublistView(part, 0, min(part.length, length - from));
      return key == null ? clear : Isolate.run(() => unsealPart(clear, from, key));
    }

    final head = await open(start.$1, 0);
    final file = await to.open(mode: FileMode.write);
    try {
      await file.writeFrom(head);
      final index = indexAfter(head);
      if (index != null && index < length) {
        final from = index - index % 16;
        final rest = await read(from, _index);
        if (rest == null) return false;
        await file.setPosition(from);
        await file.writeFrom(await open(rest.$1, from));
      }
      await file.truncate(length);
    } finally {
      await file.close();
    }
    return true;
  } on FileSystemException {
    return false;
  } finally {
    if (client == null) web.close();
  }
}

/// Where the index of an MP4 or MOV starts, if it isn't all in [head]. Null
/// when it is, or when this is something else.
int? indexAfter(Uint8List head) {
  final data = ByteData.sublistView(head);
  var at = 0;
  while (at + 16 <= head.length) {
    final name = String.fromCharCodes(head, at + 4, at + 8);
    if (!RegExp(r'^[a-z]{4}$').hasMatch(name)) return null;
    var size = data.getUint32(at);
    if (size == 1) size = data.getUint32(at + 8) * 0x100000000 + data.getUint32(at + 12);
    if (size < 8) return null;
    if (name == 'moov') return at + size <= head.length ? null : at;
    at += size;
  }
  return at;
}

/// Decrypts what comes at [from], a multiple of 16, in a file with [key].
Future<Uint8List> unsealPart(Uint8List part, int from, String key) async {
  final all = [for (var i = 0; i < key.length; i += 2) int.parse(key.substring(i, i + 2), radix: 16)];
  final counter = Uint8List(16)..setAll(0, all.take(12));
  // The first block of all is for the proof.
  ByteData.sublistView(counter).setUint32(12, 2 + from ~/ 16);
  return Uint8List.fromList(await const DartAesCtr.with256bits(macAlgorithm: MacAlgorithm.empty)
      .decrypt(SecretBox(part, nonce: counter, mac: Mac.empty), secretKey: SecretKeyData(all.sublist(12))));
}

Future<(Uint8List, int)?> _readKept(File kept, int from, int most) async {
  final file = await kept.open();
  try {
    await file.setPosition(from);
    return (await file.read(most), await file.length());
  } finally {
    await file.close();
  }
}

/// With how long the whole file is.
Future<(Uint8List, int)?> _fetch(http.Client web, String url, int from, int most) async {
  try {
    final request = http.Request('GET', Uri.parse(url).replace(scheme: isSealedFile(url) ? 'https' : null).removeFragment());
    // Without an end: the chat server answers nothing else with a part. The
    // rest isn't read.
    if (from > 0) request.headers['range'] = 'bytes=$from-';
    final reply = await web.send(request).timeout(const Duration(seconds: 30));
    final long = reply.contentLength;
    final bytes = BytesBuilder(copy: false);
    if (reply.statusCode != (from > 0 ? 206 : 200) || long == null) {
      await reply.stream.listen(null).cancel();
      return null;
    }
    await for (final part in reply.stream.timeout(const Duration(seconds: 60))) {
      bytes.add(part);
      if (bytes.length >= most) break;
    }
    final got = bytes.takeBytes();
    return (Uint8List.sublistView(got, 0, min(got.length, most)), from + long);
  } on Exception {
    return null;
  }
}
