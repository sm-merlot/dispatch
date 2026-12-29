import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:client/report/log.dart';
import 'package:client/xmpp/link.dart';
import 'package:flutter_test/flutter_test.dart';

/// A server without a certificate: it only gets as far as STARTTLS.
class _Server {
  _Server(this._socket);
  final ServerSocket _socket;
  int connections = 0;

  /// What it does with each connection that asks for STARTTLS.
  final asked = StreamController<Socket>.broadcast();
  int get port => _socket.port;

  static Future<_Server> start({String Function(int connection)? features}) async {
    final server = _Server(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));
    server._socket.listen((client) {
      final n = ++server.connections;
      unawaited(client.done.then((_) {}, onError: (_) {}));
      client.listen((bytes) {
        final text = utf8.decode(bytes, allowMalformed: true);
        if (text.contains('<stream:stream')) {
          client.write("<?xml version='1.0'?><stream:stream xmlns='jabber:client' xmlns:stream='http://etherx.jabber.org/streams' id='$n' from='example.org' version='1.0'>"
              '${features?.call(n) ?? _tls}');
        }
        if (text.contains('<starttls')) server.asked.add(client);
      }, onError: (_) {});
    });
    return server;
  }

  static const _tls = "<stream:features><starttls xmlns='urn:ietf:params:xml:ns:xmpp-tls'><required/></starttls></stream:features>";
}

class _Listener implements LinkListener {
  @override
  void onState(LinkState state) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  const proceed = "<proceed xmlns='urn:ietf:params:xml:ns:xmpp-tls'/>";

  Future<XmppLink> link(_Server server) async {
    final link = XmppLink(const ChatAccount(address: 'me@example.org', password: 'pw'),
        connect: (_, _) => Socket.connect(InternetAddress.loopbackIPv4, server.port), patience: const Duration(seconds: 2));
    addTearDown(link.stop);
    link.start(_Listener());
    return link;
  }

  test('a server that falls silent during the handshake does not block the next connection', () async {
    final server = await _Server.start();
    final asked = StreamIterator(server.asked.stream);
    await link(server);
    expect(await asked.moveNext(), true);
    asked.current.write(proceed); // and then nothing
    expect(await asked.moveNext().timeout(const Duration(seconds: 12)), true);
    expect(server.connections, 2);
    final log = await appLog.text();
    expect(log, allOf(contains('the connection went during the handshake'), contains('connects, try 2'), isNot(contains('example.org'))));
  });

  test('nor does nonsense from the server', () async {
    final server = await _Server.start(features: (n) => n == 1 ? '<stream:features><broken</stream:features>' : _Server._tls);
    final asked = StreamIterator(server.asked.stream);
    await link(server);
    expect(await asked.moveNext().timeout(const Duration(seconds: 12)), true);
    expect(server.connections, 2);
  });
}
