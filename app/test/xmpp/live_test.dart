// Against a private Prosody (dev/prosody/up.sh): XMPP_TEST=<its certificate>.
import 'dart:io';

import 'package:client/xmpp/archive.dart';
import 'package:client/xmpp/socket.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxxmpp/moxxmpp.dart';

final cert = Platform.environment['XMPP_TEST'];

Future<(XmppConnection, ArchiveManager)> login(String user, {SecurityContext? trust}) async {
  final archive = ArchiveManager();
  final c = XmppConnection(
    TestingReconnectionPolicy(),
    AlwaysConnectedConnectivityManager(),
    ClientToServerNegotiator(),
    XmppSocket(context: trust ?? (SecurityContext()..setTrustedCertificates(cert!))),
  )..connectionSettings = ConnectionSettings(
      jid: JID.fromString('$user@localhost'), password: 'pw-$user', host: '127.0.0.1', port: 5222);
  await c.registerManagers([PresenceManager(), DiscoManager([]), MessageManager(), archive]);
  await c.registerFeatureNegotiators([
    StartTlsNegotiator(),
    SaslScramNegotiator(10, '', '', ScramHashType.sha1),
    ResourceBindingNegotiator(),
  ]);
  final r = await c.connect(waitUntilLogin: true, shouldReconnect: false).timeout(const Duration(seconds: 10));
  if (!r.isType<bool>()) throw StateError('login: ${r.get<XmppError>()}');
  return (c, archive);
}

void main() {
  test('archive pages', () async {
    final (alice, archive) = await login('alice');
    expect(await archive.isSupported(), isTrue);
    final run = DateTime.now().microsecondsSinceEpoch;
    for (var i = 0; i < 7; i++) {
      await alice.getManagerById<MessageManager>(messageManager)!.sendMessage(
          JID.fromString('bob@localhost'), TypedMap.fromList([MessageBodyData('é🎺 $run $i')]));
    }
    List<String> bodies(ArchivePage p) => [for (final m in p.messages) m.message.firstTag('body')!.innerText()];
    List<String> want(Iterable<int> n) => [for (final i in n) 'é🎺 $run $i'];
    final newest = await archive.page(jid: 'bob@localhost', max: 3);
    expect(bodies(newest), want([4, 5, 6]));
    expect(newest.complete, isFalse);
    final older = await archive.page(jid: 'bob@localhost', before: newest.messages.first.id, max: 4);
    expect(bodies(older), want([0, 1, 2, 3]));
    final since = await archive.page(after: older.messages[1].id);
    expect(bodies(since), want([2, 3, 4, 5, 6]));
    expect(since.complete, isTrue);
    expect(await archive.page(after: since.messages.last.id).then((p) => p.messages), isEmpty);
    expect((await archive.page(jid: 'nobody@localhost')).messages, isEmpty);
    await expectLater(archive.page(after: 'no-such-id'), throwsA(isA<ArchiveError>()));
    await alice.disconnect();
  }, skip: cert == null);

  test('a certificate nobody vouches for is refused', () async {
    await expectLater(login('alice', trust: SecurityContext()), throwsA(anything));
  }, skip: cert == null);
}
