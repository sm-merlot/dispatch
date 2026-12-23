import 'dart:typed_data';

import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart';

import 'keys.dart';

/// Decrypts a message of the device [at], and has [keys] note what changed.
///
/// Two devices that write to each other at the same moment have two
/// conversations, and a message fits one of them. The library's own search for
/// it (0.8.2) spoils those it tries first: its copy of a conversation shares
/// the contents with the original. So here each gets a copy of its own.
Future<Uint8List> readKey(KeyStore keys, SignalProtocolAddress at, Uint8List sealed, {required bool starts}) async {
  SignalMessage message;
  if (starts) {
    final first = PreKeySignalMessage(sealed);
    final known = (await keys.loadSession(at)).hasSessionState(first.getMessageVersion(), first.getBaseKey().serialize());
    if (!known) return SessionCipher.fromStore(keys, at).decrypt(first);
    message = first.getWhisperMessage();
  } else {
    if (!await keys.containsSession(at)) throw NoSessionException('No session for: $at');
    message = SignalMessage.fromSerialized(sealed);
  }
  final kept = (await keys.loadSession(at)).serialize();
  List<SessionState> states() {
    final record = SessionRecord.fromSerialized(kept);
    final before = [...record.previousSessionStates];
    record.removePreviousSessionStates(); // each is to go into another record
    return [record.sessionState, ...before];
  }

  for (var i = 0; i < states().length; i++) {
    final one = _One(keys, SessionRecord.fromSessionState(states()[i]));
    try {
      final clear = await SessionCipher(one, keys, keys, keys, at).decryptFromSignal(message);
      final now = SessionRecord.fromSessionState(one.record.sessionState);
      now.previousSessionStates.addAll(states()..removeAt(i));
      await keys.storeSession(at, now);
      return clear;
    } on DuplicateMessageException {
      rethrow; // the right one, and it was read before
    } on Exception {
      // It belongs to another one.
    }
  }
  throw NoSessionException('It fits none of the conversations');
}

/// Holds one conversation, apart from the others.
class _One implements SessionStore {
  _One(this._keys, this.record);
  final KeyStore _keys;
  SessionRecord record;

  @override
  Future<SessionRecord> loadSession(SignalProtocolAddress address) async => record;
  @override
  Future<void> storeSession(SignalProtocolAddress address, SessionRecord record) async => this.record = record;
  @override
  Future<bool> containsSession(SignalProtocolAddress address) async => true;
  @override
  Future<void> deleteSession(SignalProtocolAddress address) => _keys.deleteSession(address);
  @override
  Future<void> deleteAllSessions(String name) => _keys.deleteAllSessions(name);
  @override
  Future<List<int>> getSubDeviceSessions(String name) => _keys.getSubDeviceSessions(name);
}
