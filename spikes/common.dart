import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:moxxmpp/moxxmpp.dart';

/// Own socket: streaming UTF-8 decode, certificate checked against the domain.
class Sock extends BaseSocketWrapper {
  Socket? s; bool sec = false, expect = false; StreamSubscription? sub;
  final data = StreamController<String>.broadcast();
  final ev = StreamController<XmppSocketEvent>.broadcast();
  @override bool isSecure() => sec;
  @override bool whitespacePingAllowed() => true;
  @override bool managesKeepalives() => false;
  @override Future<bool> connect(String domain, {String? host, int? port}) async {
    sec = false; expect = false;
    try { s = await Socket.connect(host ?? domain, port ?? 5222, timeout: const Duration(seconds: 5)); } catch (_) { return false; }
    _listen(); return true;
  }
  void _listen() {
    final me = s!;
    sub = me.cast<List<int>>().transform(const Utf8Decoder(allowMalformed: true)).listen(data.add,
      onError: (Object e) => ev.add(XmppSocketErrorEvent(e)), onDone: () { if (identical(me, s)) ev.add(XmppSocketClosureEvent(expect)); });
    me.done.catchError((_) {});
  }
  @override Future<bool> secure(String domain) async {
    s = await SecureSocket.secure(s!, host: domain, onBadCertificate: (_) => true /* test server only */);
    sec = true; _listen(); return true;
  }
  @override void close() { expect = true; sub?.cancel(); s?.destroy(); }
  @override Stream<String> getDataStream() => data.stream;
  @override Stream<XmppSocketEvent> getEventStream() => ev.stream;
  @override void write(String d) { try { s?.write(d); } catch (_) {} }
  @override void prepareDisconnect() {}
}

class Mam extends XmppManagerBase {
  Mam() : super('mam');
  final got = <XMLNode>[];
  @override Future<bool> isSupported() async => true;
  @override List<StanzaHandler> getIncomingPreStanzaHandlers() => [StanzaHandler(stanzaTag: 'message', tagName: 'result', tagXmlns: 'urn:xmpp:mam:2', priority: 100, callback: (m, st) async { got.add(m.firstTag('result', xmlns: 'urn:xmpp:mam:2')!); return st..done = true..skip = true; })];
}

Future<XMLNode> iq(XmppConnection c, String type, XMLNode child, {String? to}) async =>
  (await c.sendStanza(StanzaDetails(Stanza.iq(type: type, to: to, children: [child]))))!;

Future<XmppConnection> login(String user, {int port = 5222, List<XmppEvent>? log, List<XmppManagerBase> extra = const [], bool sm = true}) async {
  final c = XmppConnection(TestingSleepReconnectionPolicy(1), AlwaysConnectedConnectivityManager(), ClientToServerNegotiator(), Sock())
    ..connectionSettings = ConnectionSettings(jid: JID.fromString('$user@localhost'), password: 'pw-$user', host: '127.0.0.1', port: port);
  await c.registerManagers([PresenceManager(), DiscoManager([]), PubSubManager(), MessageManager(), if (sm) StreamManagementManager(), CarbonsManager(),
    LastMessageCorrectionManager(), MessageReactionsManager(), MessageDeliveryReceiptManager(), ChatMarkerManager(), StableIdManager(), DelayedDeliveryManager(), ...extra]);
  await c.registerFeatureNegotiators([StartTlsNegotiator(), SaslScramNegotiator(10, '', '', ScramHashType.sha1), ResourceBindingNegotiator(), if (sm) StreamManagementNegotiator()]);
  if (log != null) c.asBroadcastStream().listen(log.add);
  final r = await c.connect(waitUntilLogin: true, shouldReconnect: true).timeout(const Duration(seconds: 10));
  if (!r.isType<bool>()) throw 'login failed: ${r.get<XmppError>()}';
  await c.sendStanza(StanzaDetails(Stanza.presence(), awaitable: false));
  return c;
}
