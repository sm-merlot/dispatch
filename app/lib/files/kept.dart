import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The files of encrypted chats stay on the device: the server deletes them
/// after a while. They are kept as they came, encrypted; the key is in the
/// message, and gone with it.
class KeptFiles {
  KeptFiles([Future<Directory> Function()? folder]) : _where = folder ?? _support;

  static Future<Directory> _support() async => Directory(p.join((await getApplicationSupportDirectory()).path, 'files'));

  final Future<Directory> Function() _where;
  Future<Directory?>? _folder;

  /// Null where there is no place for them.
  Future<Directory?> folder() => _folder ??= () async {
        try {
          return await (await _where()).create(recursive: true);
        } on MissingPluginException {
          return null;
        } on FileSystemException {
          _folder = null;
          return null;
        }
      }();

  /// What the file at [url] is called here. Without the key.
  static Future<String> nameOf(String url) async {
    final hash = await Sha256().hash(utf8.encode(url.split('#').first));
    return [for (final b in hash.bytes) b.toRadixString(16).padLeft(2, '0')].join();
  }

  /// Under this address is kept what a video looks like.
  static String frameOf(String url) => '${url.split('#').first}?frame';

  static final isName = RegExp(r'^[0-9a-f]{64}$');

  Future<Uint8List?> read(String url) async {
    final folder = await this.folder();
    if (folder == null) return null;
    try {
      return await File(p.join(folder.path, await nameOf(url))).readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  /// The file itself, still encrypted.
  Future<File?> find(String url) async {
    final folder = await this.folder();
    if (folder == null) return null;
    final file = File(p.join(folder.path, await nameOf(url)));
    return await file.exists() ? file : null;
  }

  Future<void> keep(String url, Uint8List sealed) async {
    final folder = await this.folder();
    if (folder == null) return;
    final to = p.join(folder.path, await nameOf(url));
    // Whole, or not at all.
    final part = File('$to.${DateTime.now().microsecondsSinceEpoch}');
    try {
      await part.writeAsBytes(sealed, flush: true);
      await part.rename(to);
    } on FileSystemException {
      part.delete().ignore(); // the disk is full, perhaps
    }
  }

  Future<void> forget(String url) async {
    final folder = await this.folder();
    if (folder == null) return;
    for (final what in [url, frameOf(url)]) {
      File(p.join(folder.path, await nameOf(what))).delete().ignore();
    }
  }

  Future<List<File>> all() async {
    final folder = await this.folder();
    if (folder == null) return const [];
    return [await for (final f in folder.list()) if (f is File && isName.hasMatch(p.basename(f.path))) f];
  }

  Future<int> size() async {
    var bytes = 0;
    for (final f in await all()) {
      bytes += await f.length();
    }
    return bytes;
  }

  Future<void> clear() async {
    final folder = await this.folder();
    if (folder == null) return;
    await for (final f in folder.list()) {
      if (f is File) await f.delete();
    }
  }
}

/// Tests put another one here: these are real files.
KeptFiles keptFiles = KeptFiles();

/// The limits of a file, in whole ones.
String megabytes(int bytes) => '${(bytes / (1024 * 1024)).ceil()} MB';

/// In words: 3.4 MB.
String sizeWords(int bytes) => bytes < 1000000
    ? '${(bytes / 1000).ceil()} kB'
    : bytes < 1000000000
        ? '${(bytes / 1000000).toStringAsFixed(1)} MB'
        : '${(bytes / 1000000000).toStringAsFixed(1)} GB';
