import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show AesGcm, Mac, SecretBox, SecretBoxAuthenticationError, SecretKey, SecretKeyData;
import 'package:cryptography/dart.dart' show DartAesGcm, DartHmac, DartSha256;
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

/// What an encrypted file is called on the server: its real name, encrypted
/// too. Of its [end] the server and other apps can read what it is.
///
/// The name has a key of its own, made from the file's, and is always equally
/// long, so that its length says nothing.
String sealName(String name, String key, String end) {
  assert(name.toLowerCase().endsWith(end));
  final tail = name.substring(name.length - end.length);
  final clear = Uint8List(_nameLength);
  var at = 0;
  for (final rune in name.substring(0, name.length - end.length).runes) {
    final letter = utf8.encode(String.fromCharCode(rune));
    if (at + letter.length + tail.length > _nameLength) break;
    clear.setAll(at, letter);
    at += letter.length;
  }
  clear.setAll(at, utf8.encode(tail));
  final (:secret, :nonce) = _nameKey(key);
  final box = _nameGcm.encryptSync(clear, secretKeyData: secret, nonce: nonce);
  return '${base64Url.encode([...box.cipherText, ...box.mac.bytes]).replaceAll('=', '')}$end';
}

/// The name of the file at [url]. In an `aesgcm://` address that Dispatch made
/// it is encrypted; what can't be decrypted is shown as it is.
String fileName(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.pathSegments.isEmpty) return url;
  return givenName(url) ?? uri.pathSegments.last;
}

/// The name its sender gave the file, or null when that can't be known: other
/// apps put a random one in an `aesgcm://` address.
String? givenName(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.pathSegments.isEmpty) return null;
  final there = uri.pathSegments.last;
  return isSealedFile(url) ? _unsealName(there, uri.fragment) : there;
}

String? _unsealName(String there, String key) {
  final parts = _sealedName.firstMatch(there);
  if (parts == null || !_fileKey.hasMatch(key)) return null;
  try {
    final all = base64Url.decode(base64Url.normalize(parts[1]!));
    final (:secret, :nonce) = _nameKey(key);
    final clear = _nameGcm.decryptSync(
      SecretBox(all.sublist(0, _nameLength), nonce: nonce, mac: Mac(all.sublist(_nameLength))),
      secretKeyData: secret,
    );
    // Whoever sent it picked the name: nothing in it may hide how it ends.
    final name = utf8.decode(clear).replaceAll(_unseen, '').replaceAll(RegExp(r'[/\\]'), '_').trim();
    return name.isEmpty || !name.toLowerCase().endsWith(parts[2]!) ? null : name;
  } on SecretBoxAuthenticationError {
    return null;
  } on FormatException {
    return null;
  }
}

/// In bytes. With the 16 that prove it is whole, 150 letters in the address.
const _nameLength = 96;
final _sealedName = RegExp(r'^([A-Za-z0-9_-]{150})((?:\.[A-Za-z0-9]+)*)$');

/// Control characters, and those that turn the direction of writing.
final _unseen = RegExp('[\u0000-\u001f\u007f-\u009f\u061c\u200b\u200e\u200f\u2028-\u202e\u2060-\u2069\ufeff]');

final _nameGcm = DartAesGcm.with256bits();

/// Each file has its own key, so this pair is never used for two names.
({SecretKeyData secret, List<int> nonce}) _nameKey(String key) {
  final file = SecretKeyData(_bytes(key.substring(key.length - 64)));
  List<int> make(String what) =>
      const DartHmac(DartSha256()).calculateMacSync(utf8.encode('dispatch file name $what'), secretKeyData: file, nonce: const []).bytes;
  return (secret: SecretKeyData(make('key')), nonce: make('nonce').sublist(0, 12));
}

/// The key is the last 32 bytes; before it come 12, from some apps 16.
final _fileKey = RegExp(r'^([0-9a-fA-F]{88}|[0-9a-fA-F]{96})$');

List<int> _bytes(String hex) => [for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];

String _hex(List<int> bytes) => [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

class SealedFileError implements Exception {
  const SealedFileError(this.message, {this.gone = false});
  final String message;

  /// The server has deleted it.
  final bool gone;
}

/// Throws [SealedFileError].
Future<Uint8List> unsealFile(Uint8List bytes, String key) async {
  if (!_fileKey.hasMatch(key) || bytes.length < 16) {
    throw SealedFileError(tr('This file can\'t be decrypted.'));
  }
  try {
    return await Isolate.run(() async {
      final all = _bytes(key);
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

/// Keeps a frame of the video at [url], with the video's own key.
Future<void> keepFrame(String url, Uint8List frame) async {
  final key = Uri.parse(url).fragment;
  if (!_fileKey.hasMatch(key)) return;
  final nonce = generateRandomBytes(12);
  final box = await _gcm.encrypt(frame, secretKey: SecretKey(_bytes(key.substring(key.length - 64))), nonce: nonce);
  await keptFiles.keep(KeptFiles.frameOf(url), Uint8List.fromList([...nonce, ...box.cipherText, ...box.mac.bytes]));
}

Future<Uint8List?> keptFrame(String url) async {
  final key = Uri.parse(url).fragment;
  final sealed = _fileKey.hasMatch(key) ? await keptFiles.read(KeptFiles.frameOf(url)) : null;
  if (sealed == null || sealed.length < 28) return null;
  try {
    return await unsealFile(Uint8List.sublistView(sealed, 12), _hex(sealed.sublist(0, 12)) + key.substring(key.length - 64));
  } on SealedFileError {
    return null;
  }
}

/// Decrypts the file at an `aesgcm://` address. It is fetched only once, and
/// then [kept], unless it is not to be: [keep]. Throws [SealedFileError].
Future<Uint8List> fetchSealed(String url, {http.Client? client, KeptFiles? kept, bool keep = true}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != sealedScheme) throw SealedFileError(tr('This isn\'t a file.'));
  final files = kept ?? keptFiles;
  if (keep ? await files.read(url) : null case final sealed?) {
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
      throw SealedFileError(reply.statusCode == 404 ? tr('The server no longer has this file.') : tr('Couldn\'t download the file ({0}).', [reply.statusCode]), gone: reply.statusCode == 404);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final part in reply.stream.timeout(const Duration(seconds: 60))) {
      bytes.add(part);
      if (bytes.length > _largest) throw SealedFileError(tr('This file is too big.'));
    }
    final sealed = bytes.takeBytes();
    final clear = await unsealFile(sealed, uri.fragment);
    if (keep) await files.keep(url, sealed);
    return clear;
  } on SealedFileError {
    rethrow;
  } on Exception {
    throw SealedFileError(tr('Couldn\'t download the file.'));
  } finally {
    if (client == null) web.close();
  }
}
