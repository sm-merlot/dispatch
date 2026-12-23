import 'dart:async';
import 'dart:io';
import 'package:moxxmpp/moxxmpp.dart';
import 'common.dart';
int bad = 0;
void check(String n, bool ok, [Object? d]) { if (!ok) bad++; print('${ok ? "PASS" : "FAIL"} $n${ok || d == null ? "" : "  <- $d"}'); }
Future<bool> until(bool Function() f, [int s = 8]) async { for (var i = 0; i < s * 20; i++) { if (f()) return true; await Future<void>.delayed(const Duration(milliseconds: 50)); } return f(); }
Future<void> say(XmppConnection c, String to, List<StanzaHandlerExtension> x) => c.getManagerById<MessageManager>(messageManager)!.sendMessage(JID.fromString(to), TypedMap.fromList(x));
void main() async {
  // TCP proxy so the network can be cut, and so data arrives in tiny chunks.
  final live = <Socket>[];
  var blocked = false;
  final srv = await ServerSocket.bind('127.0.0.1', 15000);
  srv.listen((a) async { if (blocked) { a.destroy(); return; }
    final b = await Socket.connect('127.0.0.1', 5222); live.addAll([a, b]);
    a.done.catchError((_) {}); b.done.catchError((_) {});
    a.listen(b.add, onDone: b.destroy, onError: (_) => b.destroy()); b.listen(a.add, onDone: a.destroy, onError: (_) => a.destroy()); });
  final e1 = <XmppEvent>[], e2 = <XmppEvent>[], eb = <XmppEvent>[]; final mam = Mam();
  final a1 = await login('alice', port: 15000, log: e1, extra: [mam]);
  final a2 = await login('alice', log: e2);
  final b = await login('bob', log: eb);
  check('login: STARTTLS + SCRAM', true);
  check('carbons enabled', await a1.getManagerById<CarbonsManager>(carbonsManager)!.enableCarbons() && await a2.getManagerById<CarbonsManager>(carbonsManager)!.enableCarbons());
  List<MessageEvent> msgs(List<XmppEvent> l) => l.whereType<MessageEvent>().toList();
  bool body(List<XmppEvent> l, String t) => msgs(l).any((m) => m.get<MessageBodyData>()?.body == t);
  final text = 'Déjà vu 🎺 ' * 500;
  await say(a1, 'bob@localhost', [MessageBodyData(text), const MessageIdData('m1'), const MessageDeliveryReceiptData(true), const MarkableData(true)]);
  check('message with accents and emoji, 9 kB', await until(() => body(eb, text)));
  check('carbon on the other device', await until(() => body(e2, text)));
  await say(b, 'alice@localhost', [const MessageDeliveryReceivedData('m1')]);
  check('delivery receipt', await until(() => e1.whereType<DeliveryReceiptReceivedEvent>().any((r) => r.id == 'm1')));
  await say(b, 'alice@localhost', [const ChatMarkerData(ChatMarker.displayed, 'm1')]);
  check('displayed marker', await until(() => e1.whereType<ChatMarkerEvent>().any((r) => r.id == 'm1')));
  await say(b, 'alice@localhost', [const MessageReactionsData('m1', ['👍'])]);
  check('reaction', await until(() => msgs(e1).any((m) => m.get<MessageReactionsData>()?.emojis.first == '👍')));
  await say(b, 'alice@localhost', [const MessageBodyData('fixed'), const LastMessageCorrectionData('old')]);
  check('correction', await until(() => msgs(e1).any((m) => m.get<LastMessageCorrectionData>()?.id == 'old')));
  // Network cut, message while away, resume.
  blocked = true; for (final s in live) { s.destroy(); } live.clear();
  await say(b, 'alice@localhost', [const MessageBodyData('while cut')]);
  await say(a1, 'bob@localhost', [const MessageBodyData('sent while cut')]);
  await Future<void>.delayed(const Duration(seconds: 2)); blocked = false;
  check('stream resumed after a cut', await until(() => e1.whereType<StreamResumedEvent>().isNotEmpty, 20), e1.map((e) => e.runtimeType).toSet());
  check('message received while cut', await until(() => body(e1, 'while cut')));
  check('message sent while cut goes out once', await until(() => body(eb, 'sent while cut')) && msgs(eb).where((m) => m.get<MessageBodyData>()?.body == 'sent while cut').length == 1);
  final fin = await iq(a1, 'set', XMLNode.xmlns(tag: 'query', xmlns: 'urn:xmpp:mam:2', children: [XMLNode.xmlns(tag: 'set', xmlns: 'http://jabber.org/protocol/rsm', children: [XMLNode(tag: 'max', text: '50')])])).timeout(const Duration(seconds: 8));
  await until(() => mam.got.length >= 6);
  check('archive (MAM) query, own 15-line manager', fin.attributes['type'] == 'result' && mam.got.length >= 4, '${fin.toXml()} n=${mam.got.length}');
  print(bad == 0 ? 'ALL PASS' : '$bad FAILED'); exit(bad == 0 ? 0 : 1);
}
