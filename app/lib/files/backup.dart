import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart' show generateRandomBytes;
import 'package:path/path.dart' as p;

import '../chat/store.dart';
import 'kept.dart';
import '../words/tr.dart';

/// A backup is one file:
///
///     DISPATCH BACKUP 1\n
///     salt (16 bytes), nonce (12)
///     length (8), the messages: JSON, gzip, AES-256-GCM, its key from the
///       password with Argon2id
///     for each kept file: its name (64), length (8), and the file
///
/// The files are encrypted already, with keys that are in the messages. The
/// device's own encryption keys are not in it: two devices must never share
/// them, so a new phone makes its own.
const _magic = 'DISPATCH BACKUP 1\n';

class BackupError implements Exception {
  const BackupError(this.message);
  final String message;
}

// What OWASP asks for at least. Slow on purpose: it slows guessing.
Future<SecretKey> _key(String password, List<int> salt) =>
    Argon2id(parallelism: 1, memory: 19456, iterations: 2, hashLength: 32).deriveKeyFromPassword(password: password, nonce: salt);

final _gcm = AesGcm.with256bits();

// On their own: what runs in an isolate takes everything around it along.
Future<Uint8List> _seal(String what, String password, Uint8List salt, Uint8List nonce) => Isolate.run(() async {
      final box = await _gcm.encrypt(gzip.encode(utf8.encode(what)), secretKey: await _key(password, salt), nonce: nonce);
      return Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
    });

Future<Map<String, Object?>> _unseal(Uint8List sealed, String password, Uint8List salt, Uint8List nonce) => Isolate.run(() async {
      final split = sealed.length - 16;
      final clear = await _gcm.decrypt(
        SecretBox(Uint8List.sublistView(sealed, 0, split), nonce: nonce, mac: Mac(sealed.sublist(split))),
        secretKey: await _key(password, salt),
      );
      return jsonDecode(utf8.decode(gzip.decode(clear))) as Map<String, Object?>;
    });

Uint8List _length(int n) => (ByteData(8)..setUint64(0, n)).buffer.asUint8List();

/// Writes the account's messages and files to [to].
Future<void> writeBackup(File to, {required ChatStore store, required String account, required String password, required KeptFiles files}) async {
  final what = jsonEncode({'account': account, ...store.export()});
  final salt = generateRandomBytes(16), nonce = generateRandomBytes(12);
  final sealed = await _seal(what, password, salt, nonce);
  final out = to.openWrite();
  try {
    out
      ..add(ascii.encode(_magic))
      ..add(salt)
      ..add(nonce)
      ..add(_length(sealed.length))
      ..add(sealed);
    for (final f in await files.all()) {
      final bytes = await f.readAsBytes();
      out
        ..add(ascii.encode(p.basename(f.path)))
        ..add(_length(bytes.length))
        ..add(bytes);
      await out.flush(); // one in memory at a time
    }
  } finally {
    await out.close();
  }
}

/// Adds what is in a backup to what is here. Returns how many messages were
/// new. Throws [BackupError].
Future<int> readBackup(File from, {required ChatStore store, required String account, required String password, required KeptFiles files}) async {
  final broken = BackupError(tr('This file is not a backup, or it is damaged.'));
  final file = await from.open();
  try {
    final total = await file.length();
    Future<Uint8List> take(int n) async {
      if (n < 0 || n > total - await file.position()) throw broken;
      return file.read(n);
    }

    Future<int> length() async => ByteData.sublistView(await take(8)).getUint64(0);
    if (!_same(await take(_magic.length), ascii.encode(_magic))) throw broken;
    final salt = await take(16), nonce = await take(12);
    final sealed = await take(await length());
    if (sealed.length < 16) throw broken;
    final Map<String, Object?> what;
    try {
      what = await _unseal(sealed, password, salt, nonce);
    } on SecretBoxAuthenticationError {
      throw BackupError(tr('The password is wrong, or the file is damaged.'));
    }
    if (what['account'] != account) throw BackupError(tr('This backup is of another account: {0}.', [what['account']]));
    final added = store.import(what);
    final folder = await files.folder();
    while (folder != null && await file.position() < total) {
      final name = ascii.decode(await take(64), allowInvalid: true);
      if (!KeptFiles.isName.hasMatch(name)) throw broken;
      final bytes = await take(await length());
      final to = File(p.join(folder.path, name));
      if (!await to.exists()) await to.writeAsBytes(bytes, flush: true);
    }
    return added;
  } on FormatException {
    throw broken;
  } finally {
    await file.close();
  }
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
