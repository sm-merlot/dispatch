import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final stickerFolderProvider = Provider<Future<Directory> Function()>(
    (_) => () async => Directory(p.join((await getApplicationSupportDirectory()).path, 'stickers')).create(recursive: true));

/// The stickers on this device, the last used first.
class OwnStickers extends AsyncNotifier<List<File>> {
  @override
  Future<List<File>> build() => _list();

  Future<List<File>> _list() async {
    final folder = await ref.read(stickerFolderProvider)();
    final all = [await for (final f in folder.list()) if (f is File && f.path.endsWith('.png')) (f, (await f.stat()).modified)];
    all.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final (f, _) in all) f];
  }

  /// By what is in it, so that none is there twice.
  Future<File> _file(Uint8List bytes) async {
    final hash = await Sha256().hash(bytes);
    final name = [for (final b in hash.bytes.take(16)) b.toRadixString(16).padLeft(2, '0')].join();
    return File(p.join((await ref.read(stickerFolderProvider)()).path, '$name.png'));
  }

  Future<bool> has(Uint8List bytes) async => (await _file(bytes)).exists();

  /// Keeps it, or notes that it was used again.
  Future<void> use(Uint8List bytes) async {
    await future; // or the first list, still being read, would replace the new one
    final file = await _file(bytes);
    await file.exists() ? await file.setLastModified(DateTime.now()) : await file.writeAsBytes(bytes, flush: true);
    state = AsyncData(await _list());
  }

  Future<void> remove(File sticker) async {
    await future;
    await sticker.delete();
    state = AsyncData(await _list());
  }
}

final ownStickersProvider = AsyncNotifierProvider<OwnStickers, List<File>>(OwnStickers.new);
