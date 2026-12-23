import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:client/xmpp/socket.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxxmpp/moxxmpp.dart';

void main() {
  late ServerSocket server;
  late StreamIterator<Socket> peers;
  setUp(() async {
    server = await ServerSocket.bind('127.0.0.1', 0);
    peers = StreamIterator(server);
  });
  tearDown(() => server.close());

  Future<(XmppSocket, Socket)> pair() async {
    final s = XmppSocket();
    expect(await s.connect('example.org', host: '127.0.0.1', port: server.port), isTrue);
    await peers.moveNext();
    return (s, peers.current);
  }

  test('an emoji cut in two arrives whole', () async {
    final (s, peer) = await pair();
    final got = StringBuffer();
    s.getDataStream().listen(got.write);
    for (final b in utf8.encode('é🎺')) {
      peer.add([b]);
      await peer.flush();
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(got.toString(), 'é🎺');
    s.close();
  });

  test('a dropped connection is reported once, a closed one as expected', () async {
    final (s, peer) = await pair();
    final events = <XmppSocketEvent>[];
    s.getEventStream().listen(events.add);
    peer.destroy();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(events.cast<XmppSocketClosureEvent>().map((e) => e.expected), [false]);
    s.write('too late'); // no crash
    await s.connect('example.org', host: '127.0.0.1', port: server.port);
    s.close();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(events.cast<XmppSocketClosureEvent>().map((e) => e.expected), [false, true]);
  });

  test('no server', () async {
    final port = server.port;
    await server.close();
    expect(await XmppSocket().connect('example.org', host: '127.0.0.1', port: port), isFalse);
  });
}
