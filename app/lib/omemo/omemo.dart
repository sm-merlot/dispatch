import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show AesGcm, Mac, SecretBox, SecretKey;
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart';
import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;

import '../xmpp/link.dart';
import '../xmpp/message.dart';
import 'keys.dart';
import 'reading.dart';
import '../words/tr.dart';

const _pubsub = 'http://jabber.org/protocol/pubsub';
const _bundles = '$omemoNs.bundles:';

/// What is in the text of an encrypted message, for apps that can't read it.
const omemoFallback = 'This message is encrypted with OMEMO, which your app doesn\'t support.';

/// Why a message can't be encrypted.
class SealError implements Exception {
  const SealError(this.message);

  /// To show as it is.
  final String message;
}

/// End-to-end encryption between devices: OMEMO (XEP-0384) in its older
/// version, which is the one Conversations and others speak.
///
/// It covers a message's text. What else a message carries, such as which one
/// it answers, and reactions and receipts, stays readable for the servers.
class Omemo {
  Omemo({required this.account, required this._keys, required this._link, required this._changed});
  final String account;
  final KeyStore _keys;

  /// Throws [SealError] after [close]: the database is gone then, and what was
  /// under way ends there.
  KeyStore get keys => _closed ? throw SealError(tr('Signed out')) : _keys;
  final ChatLink _link;
  final void Function() _changed;

  bool _closed = false;
  void close() => _closed = true;

  /// Changes with each new stream.
  int _stream = 0;

  /// Whose list of devices was heard on this stream.
  final _known = <String>{};
  final _bundlesGot = <(String, int), PreKeyBundle?>{};
  final _healed = <(String, int)>{};
  int _relisted = 0;

  Future<void> _last = Future.value();

  /// One thing at a time: the keys change with each message.
  Future<T> inTurn<T>(Future<T> Function() work) {
    final done = Completer<T>();
    _last = _last.then((_) async {
      try {
        if (_closed) throw SealError(tr('Signed out'));
        done.complete(await work());
      } catch (e, trace) {
        if (!_closed) keys.discard();
        done.completeError(e, trace);
      }
    });
    return done.future;
  }

  // -------------------------------------------------------------- devices

  /// Logged in: makes this device known, so that others encrypt for it.
  Future<void> online() async {
    final stream = ++_stream;
    _known.clear();
    _bundlesGot.clear();
    _healed.clear();
    _relisted = 0;
    try {
      await _announce(await _ids(account), stream);
    } on LinkError {
      // The connection is slow or gone. The next one tries again.
    } on SealError {
      // Signed out.
    }
  }

  Future<void>? _making;
  Future<void> _haveKeys() => _making ??= () async {
        if (keys.id != null) return;
        final made = await Isolate.run(NewKeys.make);
        if (!_closed) keys.create(made);
      }();

  Future<void> _announce(List<int> listed, int stream) async {
    await _haveKeys();
    if (_closed || stream != _stream) return;
    // Whoever took it off the list also removed its keys.
    if (!keys.published || !listed.contains(keys.id)) await _publishKeys();
    if (_closed || stream != _stream || listed.contains(keys.id)) return;
    await _publishList([...listed, keys.id!]);
  }

  /// Counts the news about the account's own list.
  int _news = 0;

  Future<void> _publishList(List<int> ids) async {
    final news = _news;
    await _publish(devicesNode, XMLNode.xmlns(tag: 'list', xmlns: omemoNs, children: [
      for (final id in ids) XMLNode(tag: 'device', attributes: {'id': '$id'}),
    ]));
    if (_closed) return;
    // Another device may have changed it since.
    if (_news == news) keys.setListed(account, ids);
    _known.add(account);
    _changed();
  }

  /// Each of the prekeys starts one conversation; used ones are replaced.
  Future<void> _publishKeys() async {
    final missing = KeyStore.preKeyCount - keys.preKeys().length;
    if (missing > 0) {
      final from = keys.nextPreKey;
      final more = await Isolate.run(() => NewKeys.makePreKeys(from, missing));
      if (_closed) return;
      keys.addPreKeys(more);
    }
    final signed = keys.signedPreKey;
    await _publish('$_bundles${keys.id}', XMLNode.xmlns(tag: 'bundle', xmlns: omemoNs, children: [
      _base64('signedPreKeyPublic', signed.getKeyPair().publicKey.serialize(), {'signedPreKeyId': '${signed.id}'}),
      _base64('signedPreKeySignature', signed.signature),
      _base64('identityKey', keys.ownKey!),
      XMLNode(tag: 'prekeys', children: [
        for (final k in keys.preKeys()) _base64('preKeyPublic', k.getKeyPair().publicKey.serialize(), {'preKeyId': '${k.id}'}),
      ]),
    ]));
    if (!_closed) keys.published = true;
  }

  Future<void> _publish(String node, XMLNode content) {
    XMLNode field(String name, String value, [String? type]) =>
        XMLNode(tag: 'field', attributes: {'var': name, 'type': ?type}, children: [XMLNode(tag: 'value', text: value)]);
    XMLNode form(String kind) => XMLNode.xmlns(tag: 'x', xmlns: 'jabber:x:data', attributes: {'type': 'submit'}, children: [
          field('FORM_TYPE', '$_pubsub#$kind', 'hidden'),
          // Whoever writes to us needs it, on our contact list or not yet.
          field('pubsub#access_model', 'open'),
        ]);
    Stanza publish() => Stanza.iq(type: 'set', children: [
          XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [
            XMLNode(tag: 'publish', attributes: {'node': node}, children: [
              XMLNode(tag: 'item', attributes: {'id': 'current'}, children: [content]),
            ]),
            XMLNode(tag: 'publish-options', children: [form('publish-options')]),
          ]),
        ]);
    return () async {
      try {
        await _link.request(publish());
      } on LinkError catch (e) {
        if (e.message != 'conflict' && e.message != 'precondition-not-met') rethrow;
        // Another app made it, for contacts only.
        await _link.request(Stanza.iq(type: 'set', children: [
          XMLNode.xmlns(tag: 'pubsub', xmlns: '$_pubsub#owner', children: [
            XMLNode(tag: 'configure', attributes: {'node': node}, children: [form('node_config')]),
          ]),
        ]));
        await _link.request(publish());
      }
    }();
  }

  /// The devices [address] has in use: as heard on this stream, else as the
  /// server says. None when it has no such list. Throws [LinkError] when that
  /// can't be found out.
  Future<List<int>> _ids(String address) async {
    if (!_known.contains(address)) {
      final stream = _stream;
      List<int> ids;
      try {
        ids = _parseList((await _item(address, devicesNode))?.firstTag('list', xmlns: omemoNs));
      } on LinkError catch (e) {
        if (!_none.contains(e.message)) rethrow;
        ids = const [];
      }
      if (_closed || stream != _stream) throw LinkError(tr('No connection'));
      // It may have been heard in the meantime.
      if (_known.add(address)) keys.setListed(address, ids);
      _changed();
    }
    return [for (final d in keys.devices(address)) if (d.listed) d.id];
  }

  /// The account's own, with this one. Throws [LinkError].
  Future<List<int>> ownDevices() => _ids(account);

  /// What a server answers for someone who has no keys.
  static const _none = {
    'item-not-found', 'service-unavailable', 'feature-not-implemented', 'forbidden', 'not-authorized', 'not-allowed', //
  };

  static List<int> _parseList(XMLNode? list) => {
        for (final d in list?.findTags('device') ?? const <XMLNode>[])
          if (int.tryParse('${d.attributes['id']}') case final id? when id > 0 && id <= 0x7fffffff) id,
      }.take(100).toList();

  Future<XMLNode?> _item(String address, String node) async {
    final reply = await _link.request(Stanza.iq(to: address == account ? null : address, type: 'get', children: [
      XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [XMLNode(tag: 'items', attributes: {'node': node})]),
    ]));
    // The newest is the first, where an app has kept several.
    return reply.firstTag('pubsub')?.firstTag('items')?.firstTag('item');
  }

  /// True when [message] is news about someone's devices.
  bool heard(XMLNode message) {
    final items = message.firstTag('event', xmlns: '$_pubsub#event')?.firstTag('items');
    if (items == null) return false;
    final list = items.firstTag('item')?.firstTag('list', xmlns: omemoNs);
    if (items.attributes['node'] != devicesNode || list == null) return true;
    final address = bare(message.attributes['from'] as String? ?? account).toLowerCase();
    final ids = _parseList(list);
    keys.setListed(address, ids);
    _known.add(address);
    if (address == account) _news++;
    // An app that doesn't know us took us off.
    if (address == account && keys.published && !ids.contains(keys.id) && _relisted++ < 3) {
      unawaited(_quietly(() async {
        await _publishKeys(); // removed as well
        if (!_closed) await _publishList([...ids, keys.id!]);
      }));
    }
    _changed();
    return true;
  }

  Future<void> _quietly(Future<void> Function() work) async {
    try {
      await work();
    } on LinkError {
      // The next stream does it.
    } on SealError {
      // Nothing to be done, or signed out.
    }
  }

  /// Asks for someone's devices, to know before writing whether it will be
  /// encrypted.
  Future<void> look(String address) => _quietly(() => _ids(address));

  /// True when messages to [address] get encrypted. Once they are, they
  /// always are: a list that is suddenly gone must not open the chat.
  bool encryptsTo(String address) => keys.devices(address).isNotEmpty;

  /// Devices that get none of what is written to [address]: the user switched
  /// them off.
  List<Device> leftOut(String address) =>
      [for (final d in keys.devices(address)) if (d.listed && !keys.trusts(address, d.id)) d];

  /// Whether these devices are to get what is written.
  void allow(Iterable<Device> devices, bool yes) {
    for (final d in devices) {
      keys.setBlocked(d.address, d.id, blocked: !yes);
    }
    _changed();
  }

  /// Gets the keys that are missing, to show them.
  Future<void> fetchKeys(String address) => _quietly(() async {
        await _haveKeys();
        await _fetchBundles(address, [for (final id in await _ids(address)) if (address != account || id != keys.id) id]);
        await inTurn(() async {
          for (final d in keys.devices(address)) {
            final key = d.key == null ? _bundlesGot[(address, d.id)]?.getIdentityKey() : null;
            if (key != null) await keys.saveIdentity(SignalProtocolAddress(address, d.id), key);
          }
          keys.commit();
        });
        _changed();
      });

  /// Takes devices of the account off its list. Throws [LinkError].
  Future<void> removeOwn(Set<int> devices) async {
    _known.remove(account);
    final ids = await _ids(account);
    // Before the list: one still in use publishes its keys again when it sees
    // that it is off.
    await Future.wait([
      for (final id in devices)
        () async {
          try {
            await _link.request(Stanza.iq(type: 'set', children: [
              XMLNode.xmlns(tag: 'pubsub', xmlns: '$_pubsub#owner', children: [
                XMLNode(tag: 'delete', attributes: {'node': '$_bundles$id'}),
              ]),
            ]));
          } on LinkError {
            // Nobody asks for it once it is off the list.
          }
        }(),
    ]);
    await _publishList([for (final id in ids) if (!devices.contains(id)) id]);
  }

  /// Signing out: nobody is to encrypt for this device any more.
  Future<void> leave() => _quietly(() async {
        final me = keys.id;
        if (me == null) return;
        keys.published = false; // or it puts itself back on
        await removeOwn({me});
      });

  // -------------------------------------------------------------- writing

  static final _gcm = AesGcm.with128bits();

  Future<void> _fetchBundles(String address, Iterable<int> ids) => Future.wait([
        for (final id in ids)
          if (!_bundlesGot.containsKey((address, id)) && keys.devices(address).any((d) => d.id == id))
            () async {
              PreKeyBundle? bundle;
              try {
                bundle = _parseBundle(id, (await _item(address, '$_bundles$id'))?.firstTag('bundle', xmlns: omemoNs));
              } on LinkError catch (e) {
                if (!_none.contains(e.message)) return; // to be asked again
              }
              _bundlesGot[(address, id)] = bundle;
            }(),
      ]);

  static PreKeyBundle? _parseBundle(int device, XMLNode? node) {
    try {
      final pre = node!.firstTag('prekeys')!.findTags('preKeyPublic');
      // Any, so that two who write at the same time don't take the same.
      final one = pre[DateTime.now().microsecondsSinceEpoch % pre.length];
      final signed = node.firstTag('signedPreKeyPublic')!;
      return PreKeyBundle(
        device,
        device,
        int.parse(one.attributes['preKeyId']! as String),
        Curve.decodePoint(_bytes(one), 0),
        int.parse(signed.attributes['signedPreKeyId']! as String),
        Curve.decodePoint(_bytes(signed), 0),
        _bytes(node.firstTag('signedPreKeySignature')!),
        IdentityKey.fromBytes(_bytes(node.firstTag('identityKey')!), 0),
      );
    } catch (_) {
      return null; // whatever is wrong with it, that device can't be written to
    }
  }

  /// Encrypts [text] for the trusted devices of [chat] and for the account's
  /// own others. Null when [chat] has none and never had: they use no
  /// encryption. Throws [SealError], and [LinkError] without a connection.
  /// For a group, [members] are the others in it. Of [strangers] among them
  /// the server doesn't tell when they get another device, so it is asked.
  /// What the account writes to itself is for its other devices, if any.
  Future<XMLNode?> seal(String chat, String text, {List<String>? members, Iterable<String> strangers = const []}) async {
    _known.removeAll(strangers);
    final toSelf = members == null && chat == account;
    final theirs = [
      if (!toSelf) for (final (address, ids) in await Future.wait([for (final a in members ?? [chat]) _ids(a).then((ids) => (a, ids))]))
        for (final id in ids) (address, id),
    ];
    if (theirs.isEmpty && !toSelf) {
      if (members != null) throw SealError(tr('No one else here can receive encrypted messages yet'));
      if (!encryptsTo(chat)) return null;
      throw SealError(tr('None of their devices can receive encrypted messages now'));
    }
    await _haveKeys();
    final mine = [for (final id in await _ids(account)) if (id != keys.id) id];
    final all = [...theirs, for (final id in mine) (account, id)];
    await _bundlesFor(all);
    return inTurn(() async {
      final (:secret, :box) = await _locked(text);
      final sealed = <XMLNode>[];
      var reached = 0, untrusted = 0;
      for (final (address, id) in all) {
        final node = await _sealKey(address, id, secret);
        if (node != null) sealed.add(node);
        if (address == account) continue;
        if (node != null) reached++;
        if (!keys.trusts(address, id)) untrusted++;
      }
      if (reached == 0 && !toSelf) {
        throw SealError(untrusted > 0
            ? tr('You switched off all of their devices')
            : tr('Couldn\'t get their encryption keys'));
      }
      keys.commit();
      return _encrypted(sealed, box.nonce, box.cipherText);
    });
  }

  /// Encrypts [text] for one of the account's own devices alone. Throws
  /// [SealError], and [LinkError] without a connection.
  Future<XMLNode> sealFor(int device, String text) async {
    await _haveKeys();
    await _ids(account);
    await _bundlesFor([(account, device)]);
    return inTurn(() async {
      final (:secret, :box) = await _locked(text);
      final node = await _sealKey(account, device, secret);
      if (node == null) throw SealError(tr('Couldn\'t get their encryption keys'));
      keys.commit();
      return _encrypted([node], box.nonce, box.cipherText);
    });
  }

  Future<({Uint8List secret, SecretBox box})> _locked(String text) async {
    final key = await _gcm.newSecretKey();
    final box = await _gcm.encrypt(utf8.encode(text), secretKey: key, nonce: _gcm.newNonce());
    return (secret: Uint8List.fromList([...await key.extractBytes(), ...box.mac.bytes]), box: box);
  }

  Future<void> _bundlesFor(List<(String, int)> devices) async {
    final missing = [
      for (final (address, id) in devices)
        if (keys.trusts(address, id) && !await keys.containsSession(SignalProtocolAddress(address, id))) (address, id),
    ];
    await Future.wait([for (final (address, id) in missing) _fetchBundles(address, [id])]);
  }

  /// Null when that device can't be reached, or isn't trusted.
  Future<XMLNode?> _sealKey(String address, int id, Uint8List secret, {bool anew = false}) async {
    final at = SignalProtocolAddress(address, id);
    try {
      return await keys.attempt(() async {
        if (anew || !await keys.containsSession(at)) {
          // It is good for one start only.
          final bundle = _bundlesGot[(address, id)];
          if (bundle == null) return null;
          _bundlesGot.remove((address, id));
          await SessionBuilder.fromSignalStore(keys, at).processPreKeyBundle(bundle);
        }
        if (!keys.trusts(address, id)) return null;
        final message = await SessionCipher.fromStore(keys, at).encrypt(secret);
        return _base64('key', message.serialize(),
            {'rid': '$id', if (message.getType() == CiphertextMessage.prekeyType) 'prekey': 'true'});
      });
    } catch (_) {
      return null; // a bundle with a wrong signature, or a broken session
    }
  }

  XMLNode _encrypted(List<XMLNode> sealed, List<int> nonce, [List<int>? payload]) =>
      XMLNode.xmlns(tag: 'encrypted', xmlns: omemoNs, children: [
        XMLNode(tag: 'header', attributes: {'sid': '${keys.id}'}, children: [...sealed, _base64('iv', nonce)]),
        if (payload != null) _base64('payload', payload),
      ]);

  // -------------------------------------------------------------- reading

  /// Those that started a conversation with us, and those we can't follow any
  /// more. Both get a message without text, see [settle].
  final _started = <(String, int)>{};
  final _lost = <(String, int)>{};

  /// Reads what [sender]'s device wrote. Null when there is nothing to show: it
  /// only brought keys, or was read before. To be called [inTurn], and
  /// followed by a commit of the [keys] together with the message.
  Future<({String text, Secrecy secrecy})?> open(XMLNode encrypted, String sender, {bool old = false}) async {
    const unreadable = (text: '', secrecy: Secrecy.unreadable);
    final payload = encrypted.firstTag('payload');
    final header = encrypted.firstTag('header');
    final from = int.tryParse('${header?.attributes['sid']}');
    if (from == null || header == null) return payload == null ? null : unreadable;
    final me = keys.id;
    // Our own, from the archive.
    if (sender == account && from == me) return null;
    final mine = me == null ? null : header.findTags('key').where((k) => k.attributes['rid'] == '$me').firstOrNull;
    if (mine == null) return payload == null ? null : unreadable;
    final at = SignalProtocolAddress(sender, from);
    final starts = {'true', '1'}.contains(mine.attributes['prekey']);
    try {
      final secret = await keys.attempt(() => readKey(keys, at, _bytes(mine), starts: starts));
      if (starts) _started.add((sender, from));
      if (payload == null) return null;
      final body = _bytes(payload);
      // Older apps leave the check value at the end of the text.
      final split = secret.length >= 32 ? null : body.length - 16;
      final clear = await _gcm.decrypt(
        SecretBox(
          split == null ? body : body.sublist(0, split),
          nonce: _bytes(header.firstTag('iv')!),
          mac: Mac(split == null ? secret.sublist(16, 32) : body.sublist(split)),
        ),
        secretKey: SecretKey(secret.sublist(0, 16)),
      );
      return (text: utf8.decode(clear), secrecy: keys.trusts(sender, from) ? Secrecy.encrypted : Secrecy.unverified);
    } on DuplicateMessageException {
      return null;
    } catch (_) {
      // Whatever was wrong with it: the library throws all kinds of things.
      if (!old) _lost.add((sender, from));
      return payload == null ? null : unreadable;
    }
  }

  /// Starts anew with all devices of [address], whose messages were not read
  /// for a while: after too many, the next could not be read either.
  Future<void> renew(String address, bool Function(String address) known) {
    final devices = {for (final d in keys.devices(address)) if (d.listed && !d.blocked) (address, d.id)};
    _healed.removeAll(devices);
    _lost.addAll(devices);
    return settle(known);
  }

  /// After reading: replaces the keys that were used, and answers those who
  /// wait for a sign that theirs arrived. Only [known] people hear from us.
  Future<void> settle(bool Function(String address) known) => _quietly(() async {
        final anew = {..._lost.where((d) => known(d.$1) && _healed.add(d))};
        final all = {..._started.where((d) => known(d.$1)), ...anew};
        _started.clear();
        _lost.clear();
        if (all.isEmpty && (keys.id == null || keys.published)) return;
        for (final (address, id) in anew) {
          await _fetchBundles(address, [id]);
        }
        for (final (address, id) in all) {
          final node = await inTurn(() async {
            final node = await _sealKey(address, id, Uint8List.fromList([...generateRandomBytes(16), ...Uint8List(16)]),
                anew: anew.contains((address, id)));
            keys.commit();
            return node;
          });
          if (node == null) continue;
          await _link.send(keyMessage(address, _encrypted([node], _gcm.newNonce())));
        }
        if (!keys.published) await _publishKeys();
      });

  static XMLNode _base64(String tag, List<int> bytes, [Map<String, String> attributes = const {}]) =>
      XMLNode(tag: tag, attributes: {...attributes}, text: base64.encode(bytes));
  static Uint8List _bytes(XMLNode node) => base64.decode(node.innerText().replaceAll(RegExp(r'\s'), ''));
}
