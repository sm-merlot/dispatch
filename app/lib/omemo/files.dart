import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show AesGcm, Mac, SecretBox, SecretKey;
import 'package:http/http.dart' as http;
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart' show generateRandomBytes;

import '../files/kept.dart';
import '../words/tr.dart';

/// Files in encrypted chats (XEP-0454): the server keeps the encrypted file,
/// and its address in the message carries the key.
const sealedScheme = 'aesgcm';

bool isSealedFile(String url) => url.startsWith('$sealedScheme://');

final _gcm = AesGcm.with256bits();

/// The file as it goes to the server, and what to add to its address.
Future<({Uint8List bytes, String key})> sealFile(Uint8List bytes) => Isolate.run(() async {
      final nonce = generateRandomBytes(12), key = generateRandomBytes(32);
      final box = await _gcm.encrypt(bytes, secretKey: SecretKey(key), nonce: nonce);
      final out = Uint8List(box.cipherText.length + 16)
        ..setAll(0, box.cipherText)
        ..setAll(box.cipherText.length, box.mac.bytes);
      return (bytes: out, key: _hex(nonce) + _hex(key));
    });

String sealedAddress(String url, String key) => '${url.replaceFirst(RegExp('^https'), sealedScheme)}#$key';

String _hex(List<int> bytes) => [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

class SealedFileError implements Exception {
  const SealedFileError(this.message);
  final String message;
}

/// Throws [SealedFileError].
Future<Uint8List> unsealFile(Uint8List bytes, String key) async {
  // The key is the last 32 bytes; before it come 12, from some apps 16.
  if (!RegExp(r'^([0-9a-fA-F]{88}|[0-9a-fA-F]{96})$').hasMatch(key) || bytes.length < 16) {
    throw SealedFileError(tr('This file can\'t be decrypted.'));
  }
  try {
    return await Isolate.run(() async {
      final all = [for (var i = 0; i < key.length; i += 2) int.parse(key.substring(i, i + 2), radix: 16)];
      final split = bytes.length - 16;
      final clear = await _gcm.decrypt(
        SecretBox(Uint8List.sublistView(bytes, 0, split),
            nonce: all.sublist(0, all.length - 32), mac: Mac(bytes.sublist(split))),
        secretKey: SecretKey(all.sublist(all.length - 32)),
      );
      return Uint8List.fromList(clear);
    });
  } on Exception {
    throw SealedFileError(tr('This file can\'t be decrypted.'));
  }
}

const _largest = 200 * 1024 * 1024;

/// Decrypts the file at an `aesgcm://` address. It is fetched only once, and
/// then [kept]. Throws [SealedFileError].
Future<Uint8List> fetchSealed(String url, {http.Client? client, KeptFiles? kept}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != sealedScheme) throw SealedFileError(tr('This isn\'t a file.'));
  final files = kept ?? keptFiles;
  if (await files.read(url) case final sealed?) {
    try {
      return await unsealFile(sealed, uri.fragment);
    } on SealedFileError {
      await files.forget(url); // damaged
    }
  }
  final web = client ?? http.Client();
  try {
    final reply = await web
        .send(http.Request('GET', uri.replace(scheme: 'https').removeFragment()))
        .timeout(const Duration(seconds: 30));
    if (reply.statusCode != 200) {
      throw SealedFileError(reply.statusCode == 404 ? tr('The server no longer has this file.') : tr('Couldn\'t download the file ({0}).', [reply.statusCode]));
    }
    final bytes = BytesBuilder(copy: false);
    await for (final part in reply.stream.timeout(const Duration(seconds: 60))) {
      bytes.add(part);
      if (bytes.length > _largest) throw SealedFileError(tr('This file is too big.'));
    }
    final sealed = bytes.takeBytes();
    final clear = await unsealFile(sealed, uri.fragment);
    await files.keep(url, sealed);
    return clear;
  } on SealedFileError {
    rethrow;
  } on Exception {
    throw SealedFileError(tr('Couldn\'t download the file.'));
  } finally {
    if (client == null) web.close();
  }
}
