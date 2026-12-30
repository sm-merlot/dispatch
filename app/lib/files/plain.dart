import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Decrypted files that a player or recorder needs on the disk are here, and
/// only for as long as it takes.
Future<Directory> _folder() async => Directory(p.join((await getTemporaryDirectory()).path, 'plain')).create(recursive: true);

Future<Directory>? _swept;

/// The first time, removes what an earlier run of the app that was killed left
/// there.
Future<Directory> plainFolder() => _swept ??= () async {
      try {
        await (await _folder()).delete(recursive: true);
        return await _folder();
      } on Object {
        _swept = null; // the next one tries again
        rethrow;
      }
    }();

/// [name] is only for its ending, which tells players what it is.
Future<File> plainFile(Uint8List bytes, String name) async => (await plainPath(name)).writeAsBytes(bytes, flush: true);

/// Where such a file can go.
Future<File> plainPath(String name) async {
  final end = RegExp(r'\.[A-Za-z0-9]{1,5}$').firstMatch(name)?[0]?.toLowerCase() ?? '';
  return File(p.join((await plainFolder()).path, '${DateTime.now().microsecondsSinceEpoch}$end'));
}
