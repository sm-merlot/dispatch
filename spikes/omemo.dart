// Legacy OMEMO (eu.siacs.conversations.axolotl, what Conversations and Yapnest
// speak) with libsignal_protocol_dart, against python slixmpp-omemo.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart' show AesGcm, SecretBox, SecretKey, Mac;
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart';
import 'package:moxxmpp/moxxmpp.dart' hide SessionBuilder;
import 'common.dart';
const ns = 'eu.siacs.conversations.axolotl';
class Raw extends XmppManagerBase {
  Raw() : super('raw'); final got = StreamController<Stanza>.broadcast();
  @override Future<bool> isSupported() async => true;
  @override List<StanzaHandler> getIncomingPreStanzaHandlers() => [StanzaHandler(stanzaTag: 'message', tagName: 'encrypted', tagXmlns: ns, priority: 100, callback: (m, st) async { got.add(m); return st..done = true..skip = true; })];
}
void main() async {
  final raw = Raw(); final c = await login('alice', extra: [raw], sm: false);
  final idk = generateIdentityKeyPair(); final sid = Random.secure().nextInt(0x7ffffffe) + 1;
  final store = InMemorySignalProtocolStore(idk, sid);
  final spk = generateSignedPreKey(idk, 1); await store.storeSignedPreKey(1, spk);
  final pks = generatePreKeys(1, 100); for (final p in pks) { await store.storePreKey(p.id, p); }
  XMLNode b64(String t, List<int> d, [Map<String, String> a = const {}]) => XMLNode(tag: t, attributes: a, text: base64.encode(d));
  Future<void> pub(String node, XMLNode x) async {
    final r = await iq(c, 'set', XMLNode.xmlns(tag: 'pubsub', xmlns: 'http://jabber.org/protocol/pubsub', children: [
      XMLNode(tag: 'publish', attributes: {'node': node}, children: [XMLNode(tag: 'item', attributes: {'id': 'current'}, children: [x])]),
      XMLNode(tag: 'publish-options', children: [XMLNode.xmlns(tag: 'x', xmlns: 'jabber:x:data', attributes: {'type': 'submit'}, children: [
        XMLNode(tag: 'field', attributes: {'var': 'FORM_TYPE', 'type': 'hidden'}, children: [XMLNode(tag: 'value', text: 'http://jabber.org/protocol/pubsub#publish-options')]),
        XMLNode(tag: 'field', attributes: {'var': 'pubsub#access_model'}, children: [XMLNode(tag: 'value', text: 'open')])])])]));
    if (r.attributes['type'] != 'result') throw r.toXml();
  }
  await pub('$ns.bundles:$sid', XMLNode.xmlns(tag: 'bundle', xmlns: ns, children: [
    b64('signedPreKeyPublic', spk.getKeyPair().publicKey.serialize(), {'signedPreKeyId': '1'}), b64('signedPreKeySignature', spk.signature),
    b64('identityKey', idk.getPublicKey().serialize()), XMLNode(tag: 'prekeys', children: [for (final p in pks) b64('preKeyPublic', p.getKeyPair().publicKey.serialize(), {'preKeyId': '${p.id}'})])]));
  await pub('$ns.devicelist', XMLNode.xmlns(tag: 'list', xmlns: ns, children: [XMLNode(tag: 'device', attributes: {'id': '$sid'})]));
  print('PASS published device and bundle');
  XMLNode? find(XMLNode n, String t) { if (n.tag == t) return n; for (final k in n.children) { final r = find(k, t); if (r != null) return r; } return null; }
  Future<XMLNode> get(String node) => iq(c, 'get', XMLNode.xmlns(tag: 'pubsub', xmlns: 'http://jabber.org/protocol/pubsub', children: [XMLNode(tag: 'items', attributes: {'node': node})]), to: 'bob@localhost');
  XMLNode? list; for (var i = 0; i < 40 && list == null; i++) { list = find(await get('$ns.devicelist'), 'list'); if (list == null) await Future<void>.delayed(const Duration(milliseconds: 500)); }
  final rid = int.parse(list!.children.first.attributes['id']! as String);
  final bn = find(await get('$ns.bundles:$rid'), 'bundle')!;
  Uint8List d(XMLNode n) => base64.decode(n.innerText().replaceAll(RegExp(r'\s'), ''));
  final pk = find(bn, 'prekeys')!.children.first, sp = find(bn, 'signedPreKeyPublic')!;
  final addr = SignalProtocolAddress('bob@localhost', rid);
  await SessionBuilder.fromSignalStore(store, addr).processPreKeyBundle(PreKeyBundle(rid, rid, int.parse(pk.attributes['preKeyId']! as String), Curve.decodePoint(d(pk), 0),
    int.parse(sp.attributes['signedPreKeyId']! as String), Curve.decodePoint(d(sp), 0), d(find(bn, 'signedPreKeySignature')!), IdentityKey(Curve.decodePoint(d(find(bn, 'identityKey')!), 0))));
  print('PASS python bundle accepted, signature verified');
  final cipher = SessionCipher.fromStore(store, addr); final gcm = AesGcm.with128bits(nonceLength: 12); var ok = true;
  for (var i = 0; i < 5; i++) {
    final text = 'Bonjour Mélanie 🎄 $i'; final key = await gcm.newSecretKey(), iv = gcm.newNonce();
    final box = await gcm.encrypt(utf8.encode(text), secretKey: key, nonce: iv);
    final k = await cipher.encrypt(Uint8List.fromList([...await key.extractBytes(), ...box.mac.bytes]));
    final reply = raw.got.stream.first.timeout(const Duration(seconds: 10));
    await c.sendStanza(StanzaDetails(Stanza.message(to: 'bob@localhost', type: 'chat', id: 'o$i', children: [XMLNode.xmlns(tag: 'encrypted', xmlns: ns, children: [
      XMLNode(tag: 'header', attributes: {'sid': '$sid'}, children: [b64('key', k.serialize(), {'rid': '$rid', if (k.getType() == CiphertextMessage.prekeyType) 'prekey': 'true'}), b64('iv', iv)]), b64('payload', box.cipherText)]),
      XMLNode.xmlns(tag: 'store', xmlns: 'urn:xmpp:hints')]), awaitable: false));
    var m0 = await reply;
    while (m0.firstTag('encrypted', xmlns: ns)!.firstTag('payload') == null) {
      final next = raw.got.stream.first.timeout(const Duration(seconds: 10));
      final n = m0.firstTag('encrypted', xmlns: ns)!.firstTag('header')!.findTags('key').firstWhere((n) => n.attributes['rid'] == '$sid');
      final p = n.attributes['prekey'] == 'true' || n.attributes['prekey'] == '1';
      p ? await cipher.decrypt(PreKeySignalMessage(d(n))) : await cipher.decryptFromSignal(SignalMessage.fromSerialized(d(n)));
      print('PASS key-only message handled'); m0 = await next;
    }
    final h = m0.firstTag('encrypted', xmlns: ns)!; final hd = h.firstTag('header')!;
    final mine = hd.findTags('key').firstWhere((n) => n.attributes['rid'] == '$sid');
    final pre = mine.attributes['prekey'] == 'true' || mine.attributes['prekey'] == '1';
    final km = pre ? await cipher.decrypt(PreKeySignalMessage(d(mine))) : await cipher.decryptFromSignal(SignalMessage.fromSerialized(d(mine)));
    final out = utf8.decode(await gcm.decrypt(SecretBox(d(h.firstTag('payload')!), nonce: d(hd.firstTag('iv')!), mac: Mac(km.sublist(16))), secretKey: SecretKey(km.sublist(0, 16))));
    ok &= out == text; print('${out == text ? "PASS" : "FAIL"} round trip $i ${pre ? "(prekey)" : "(ratchet)"}: $out');
  }
  exit(ok ? 0 : 1);
}
