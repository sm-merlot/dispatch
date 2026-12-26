import 'dart:convert';
import 'dart:io';

import 'package:client/xmpp/lookup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  Map<String, Object?> srv(List<String> data) => {
        'Status': 0,
        'Answer': [
          for (final d in data) {'name': '_xmpp-client._tcp.example.org', 'type': 33, 'TTL': 300, 'data': d},
        ],
      };

  test('the places a domain names, the preferred one first', () {
    expect(ServerLookup.read(srv(['20 0 5222 c.example.org.', '5 10 5222 b.example.org.', '5 90 443 a.example.org'])),
        [(host: 'a.example.org', port: 443), (host: 'b.example.org', port: 5222), (host: 'c.example.org', port: 5222)]);
    expect(ServerLookup.read(srv(['0 0 0 .'])), isEmpty);
    expect(ServerLookup.read(srv(['nonsense', '1 2 x y'])), isEmpty);
    expect(ServerLookup.read({'Status': 3}), isEmpty);
    expect(ServerLookup.read('?'), isEmpty);
  });

  group('connecting', () {
    late ServerSocket server;
    late List<String> tried;
    late List<Uri> asked;
    late Set<String> up;
    var now = DateTime(2026);
    late ServerLookup lookup;
    setUp(() async {
      server = await ServerSocket.bind('127.0.0.1', 0);
      server.listen((_) {});
      tried = [];
      asked = [];
      up = {};
      lookup = ServerLookup(
        connect: (host, port) {
          tried.add('$host:$port');
          if (!up.contains(host)) throw const SocketException('No');
          return Socket.connect('127.0.0.1', server.port);
        },
        web: () => MockClient((r) async {
          asked.add(r.url);
          return http.Response(jsonEncode(srv(['5 0 5269 b.example.org.', '1 0 5223 a.example.org.'])), 200);
        }),
        now: () => now,
      );
    });
    tearDown(() => server.close());

    test('at the domain itself, nobody is asked', () async {
      up.add('example.org');
      (await lookup.connect('example.org')).destroy();
      expect(tried, ['example.org:5222']);
      expect(asked, isEmpty);
    });

    test('elsewhere, and there first the next time', () async {
      up.add('b.example.org');
      (await lookup.connect('example.org')).destroy();
      expect(tried, ['example.org:5222', 'a.example.org:5223', 'b.example.org:5269']);
      expect(asked.single.queryParameters, {'name': '_xmpp-client._tcp.example.org', 'type': 'SRV'});
      tried.clear();
      (await lookup.connect('example.org')).destroy();
      expect(tried, ['b.example.org:5269']);
      expect(asked, hasLength(1));
      // Moved to the domain itself.
      up = {'example.org'};
      tried.clear();
      (await lookup.connect('example.org')).destroy();
      expect(tried, ['b.example.org:5269', 'example.org:5222']);
    });

    test('nowhere: asked once an hour, and it fails as before', () async {
      for (var i = 0; i < 3; i++) {
        await expectLater(lookup.connect('example.org'), throwsA(isA<SocketException>()));
      }
      expect(asked, hasLength(1));
      now = now.add(const Duration(minutes: 61));
      await expectLater(lookup.connect('example.org'), throwsA(isA<SocketException>()));
      expect(asked, hasLength(2));
    });
  });
}
