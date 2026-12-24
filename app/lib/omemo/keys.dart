import 'dart:typed_data';

import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart';
import 'package:sqlite3/sqlite3.dart';

/// One of someone's devices, as far as encryption goes.
class Device {
  const Device({required this.address, required this.id, this.key, this.verified = false, this.listed = false});
  final String address;
  final int id;

  /// Its public key. Null until something was exchanged with it.
  final Uint8List? key;

  /// The user compared the key with the device's owner.
  final bool verified;

  /// Its owner says it is in use.
  final bool listed;

  /// The key in the form other apps show it, in groups of eight.
  String get fingerprint => key == null ? '' : fingerprintOf(key!);
}

String fingerprintOf(Uint8List key) {
  // The first byte only tells the kind of key.
  final hex = [for (final b in key.skip(1)) b.toRadixString(16).padLeft(2, '0')].join();
  return [for (var i = 0; i < hex.length; i += 8) hex.substring(i, i + 8)].join(' ');
}

/// The keys of this device and of those it talks to, in the chats' database.
///
/// The library changes them while it reads a message, and a message can be
/// read only once. So changes stay in memory until [commit], which goes in one
/// transaction with the message.
class KeyStore implements SignalProtocolStore {
  KeyStore(this._db);
  final Database _db;

  static const tables = ['omemo_me', 'omemo_prekeys', 'omemo_sessions', 'omemo_devices'];
  static const schema = '''
    CREATE TABLE omemo_me(
      id INTEGER NOT NULL, identity BLOB NOT NULL, signed_prekey BLOB NOT NULL,
      next_prekey INTEGER NOT NULL, published INTEGER NOT NULL DEFAULT 0
    );
    CREATE TABLE omemo_prekeys(id INTEGER PRIMARY KEY, record BLOB NOT NULL);
    CREATE TABLE omemo_sessions(
      address TEXT NOT NULL, device INTEGER NOT NULL, record BLOB NOT NULL, PRIMARY KEY(address, device)
    );
    CREATE TABLE omemo_devices(
      address TEXT NOT NULL, device INTEGER NOT NULL, identity BLOB,
      verified INTEGER NOT NULL DEFAULT 0, listed INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(address, device)
    );
  ''';

  var _sessions = <(String, int), Uint8List?>{};
  var _identities = <(String, int), Uint8List>{};
  var _used = <int>{};

  void commit() {
    for (final MapEntry(key: (address, device), :value) in _sessions.entries) {
      if (value == null) {
        _db.execute('DELETE FROM omemo_sessions WHERE address = ? AND device = ?', [address, device]);
      } else {
        _db.execute('INSERT INTO omemo_sessions VALUES(?, ?, ?) ON CONFLICT DO UPDATE SET record = excluded.record',
            [address, device, value]);
      }
    }
    for (final MapEntry(key: (address, device), :value) in _identities.entries) {
      // Another key under the same number is another device: not the one that
      // was verified.
      _db.execute(
          'INSERT INTO omemo_devices(address, device, identity) VALUES(?, ?, ?) ON CONFLICT DO UPDATE SET '
          'verified = CASE WHEN identity IS excluded.identity THEN verified ELSE 0 END, identity = excluded.identity',
          [address, device, value]);
    }
    for (final id in _used) {
      _db.execute('UPDATE omemo_prekeys SET used_at = ? WHERE id = ? AND used_at IS NULL', [DateTime.now().millisecondsSinceEpoch, id]);
    }
    discard();
  }

  void discard() {
    _sessions = {};
    _identities = {};
    _used = {};
  }

  /// Runs [work], and forgets what it changed when it fails.
  Future<T> attempt<T>(Future<T> Function() work) async {
    final before = ({..._sessions}, {..._identities}, {..._used});
    try {
      return await work();
    } catch (_) {
      _sessions = before.$1;
      _identities = before.$2;
      _used = before.$3;
      rethrow;
    }
  }

  Row? get _me => _db.select('SELECT * FROM omemo_me').firstOrNull;

  /// This device's number. Null before [create].
  int? get id => _me?['id'] as int?;
  Uint8List? get ownKey {
    final me = _me;
    return me == null ? null : IdentityKeyPair.fromSerialized(me['identity'] as Uint8List).getPublicKey().serialize();
  }

  void create(NewKeys keys) {
    _db.execute('INSERT INTO omemo_me(id, identity, signed_prekey, next_prekey) VALUES(?, ?, ?, 1)',
        [keys.id, keys.identity, keys.signedPreKey]);
    addPreKeys(keys.preKeys);
  }

  /// The server has the current keys.
  bool get published => _me?['published'] == 1 && preKeys().length >= preKeyCount;
  set published(bool yes) => _db.execute('UPDATE omemo_me SET published = ?', [yes ? 1 : 0]);

  static const preKeyCount = 100;
  int get nextPreKey => _me!['next_prekey'] as int;

  void addPreKeys(List<Uint8List> records) {
    for (final record in records) {
      _db.execute('INSERT INTO omemo_prekeys(id, record) VALUES(?, ?)', [nextPreKey, record]);
      _db.execute('UPDATE omemo_me SET next_prekey = next_prekey + 1, published = 0');
    }
  }

  /// How long a used key can still be read with. Two devices may have taken the
  /// same one, and what the second wrote is lost without it.
  static const usedFor = Duration(days: 7);

  void forgetUsed(DateTime now) =>
      _db.execute('DELETE FROM omemo_prekeys WHERE used_at < ?', [now.subtract(usedFor).millisecondsSinceEpoch]);

  /// Those that nobody has used, for others to take.
  List<PreKeyRecord> preKeys() =>
      [for (final r in _db.select('SELECT record FROM omemo_prekeys WHERE used_at IS NULL ORDER BY id')) PreKeyRecord.fromBuffer(r['record'] as Uint8List)];

  SignedPreKeyRecord get signedPreKey => SignedPreKeyRecord.fromSerialized(_me!['signed_prekey'] as Uint8List);

  List<Device> devices(String address) => [
        for (final r in _db.select('SELECT * FROM omemo_devices WHERE address = ? ORDER BY listed DESC, device', [address]))
          Device(
            address: address,
            id: r['device'] as int,
            key: _identities[(address, r['device'] as int)] ?? r['identity'] as Uint8List?,
            verified: r['verified'] == 1,
            listed: r['listed'] == 1,
          ),
      ];

  /// Takes over the list of devices that [address] says are in use.
  void setListed(String address, Iterable<int> ids) {
    _db.execute('UPDATE omemo_devices SET listed = 0 WHERE address = ?', [address]);
    for (final id in ids) {
      _db.execute('INSERT INTO omemo_devices(address, device, listed) VALUES(?, ?, 1) ON CONFLICT DO UPDATE SET listed = 1',
          [address, id]);
    }
  }

  void setVerified(String address, int device, {required bool verified}) => _db.execute(
      'UPDATE omemo_devices SET verified = ? WHERE address = ? AND device = ? AND identity IS NOT NULL',
      [verified ? 1 : 0, address, device]);

  /// Every device is trusted until the user verifies one of [address]. From
  /// then on only verified ones are.
  bool trusts(String address, int device) {
    final verified = devices(address).where((d) => d.verified);
    if (verified.isEmpty) return true;
    final kept = verified.where((d) => d.id == device).firstOrNull;
    final now = _identities[(address, device)];
    if (kept == null) return false;
    final was = _db.select('SELECT identity FROM omemo_devices WHERE address = ? AND device = ?', [address, device]).first;
    return now == null || _same(now, was['identity'] as Uint8List);
  }

  /// When this device got its keys. Nothing from before was encrypted for it.
  DateTime? get since => id == null ? null : DateTime.fromMillisecondsSinceEpoch(signedPreKey.timestamp.toInt(), isUtc: true);

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // ---------------------------------------------- what the library asks for

  @override
  Future<IdentityKeyPair> getIdentityKeyPair() async => IdentityKeyPair.fromSerialized(_me!['identity'] as Uint8List);

  @override
  Future<int> getLocalRegistrationId() async => id!;

  @override
  Future<bool> saveIdentity(SignalProtocolAddress address, IdentityKey? identityKey) async {
    if (identityKey == null) return false;
    final at = (address.getName(), address.getDeviceId());
    final before = await getIdentity(address);
    _identities[at] = identityKey.serialize();
    return before != null && !_same(before.serialize(), identityKey.serialize());
  }

  /// The library is to read everything. Whether to believe it or to write to
  /// it is for [trusts].
  @override
  Future<bool> isTrustedIdentity(SignalProtocolAddress address, IdentityKey? identityKey, Direction direction) async => true;

  @override
  Future<IdentityKey?> getIdentity(SignalProtocolAddress address) async {
    final key = _identities[(address.getName(), address.getDeviceId())] ??
        _db.select('SELECT identity FROM omemo_devices WHERE address = ? AND device = ?',
            [address.getName(), address.getDeviceId()]).firstOrNull?['identity'] as Uint8List?;
    return key == null ? null : IdentityKey.fromBytes(key, 0);
  }

  Uint8List? _preKey(int id) =>
      _db.select('SELECT record FROM omemo_prekeys WHERE id = ?', [id]).firstOrNull?['record'] as Uint8List?;

  @override
  Future<PreKeyRecord> loadPreKey(int preKeyId) async => switch (_preKey(preKeyId)) {
        null => throw InvalidKeyIdException('No such key: $preKeyId'),
        final record => PreKeyRecord.fromBuffer(record),
      };
  @override
  Future<bool> containsPreKey(int preKeyId) async => _preKey(preKeyId) != null;
  @override
  Future<void> removePreKey(int preKeyId) async => _used.add(preKeyId);
  @override
  Future<void> storePreKey(int preKeyId, PreKeyRecord record) => throw UnsupportedError('see addPreKeys');

  @override
  Future<SignedPreKeyRecord> loadSignedPreKey(int signedPreKeyId) async =>
      signedPreKey.id == signedPreKeyId ? signedPreKey : throw InvalidKeyIdException('No such key: $signedPreKeyId');
  @override
  Future<List<SignedPreKeyRecord>> loadSignedPreKeys() async => [signedPreKey];
  @override
  Future<bool> containsSignedPreKey(int signedPreKeyId) async => signedPreKey.id == signedPreKeyId;
  @override
  Future<void> storeSignedPreKey(int signedPreKeyId, SignedPreKeyRecord record) => throw UnsupportedError('see create');
  @override
  Future<void> removeSignedPreKey(int signedPreKeyId) => throw UnsupportedError('there is only one');

  Uint8List? _session(SignalProtocolAddress a) {
    final at = (a.getName(), a.getDeviceId());
    if (_sessions.containsKey(at)) return _sessions[at];
    return _db.select('SELECT record FROM omemo_sessions WHERE address = ? AND device = ?', [at.$1, at.$2]).firstOrNull?['record']
        as Uint8List?;
  }

  @override
  Future<SessionRecord> loadSession(SignalProtocolAddress address) async => switch (_session(address)) {
        null => SessionRecord(),
        final record => SessionRecord.fromSerialized(record),
      };
  @override
  Future<bool> containsSession(SignalProtocolAddress address) async => _session(address) != null;
  @override
  Future<void> storeSession(SignalProtocolAddress address, SessionRecord record) async =>
      _sessions[(address.getName(), address.getDeviceId())] = record.serialize();
  @override
  Future<void> deleteSession(SignalProtocolAddress address) async => _sessions[(address.getName(), address.getDeviceId())] = null;
  @override
  Future<void> deleteAllSessions(String name) => throw UnsupportedError('not used');
  @override
  Future<List<int>> getSubDeviceSessions(String name) => throw UnsupportedError('not used');
}

/// A new device's keys, ready to be stored. Made away from the screen's
/// thread: it takes a moment.
class NewKeys {
  const NewKeys({required this.id, required this.identity, required this.signedPreKey, required this.preKeys});
  final int id;
  final Uint8List identity;
  final Uint8List signedPreKey;
  final List<Uint8List> preKeys;

  static NewKeys make() {
    final identity = generateIdentityKeyPair();
    return NewKeys(
      id: generateRegistrationId(true),
      identity: identity.serialize(),
      signedPreKey: generateSignedPreKey(identity, 1).serialize(),
      preKeys: makePreKeys(1, KeyStore.preKeyCount),
    );
  }

  static List<Uint8List> makePreKeys(int from, int count) =>
      [for (final k in generatePreKeys(from, count)) k.serialize()];
}
