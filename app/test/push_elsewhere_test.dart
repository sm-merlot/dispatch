import 'package:client/chat/client.dart';
import 'package:client/chat/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'fake_link.dart';

void main() {
  const wants = {'platform': 'apple', 'token': 'ab12', 'voip': 'cd', 'system': 'ios', 'version': '1', 'people': true};
  late FakeLink link;
  late ChatClient client;
  setUp(() {
    link = FakeLink();
    client = ChatClient(account: 'me@example.org', domain: 'agents.example.org', link: link, store: ChatStore(sqlite3.openInMemory()));
  });
  tearDown(() => client.dispose());

  test('a server that knows Dispatch is asked itself', () async {
    expect(await client.notify('d1', wants), isTrue);
    expect(link.notified.single['token'], 'ab12');
    expect(link.gated, isEmpty);
    expect((client.canNotify, client.notifiesNewOnly), (null, false));
  });

  for (final who in ['me@example.org', 'example.org']) {
    test('another one is told where to send, when $who can', () async {
      link
        ..knowsDispatch = false
        ..pushes = who;
      expect(await client.notify('d1', wants), isTrue);
      // Nothing for calls: they don't ring this way.
      expect(link.gated.single, {'id': 'd1', 'platform': 'apple', 'token': 'ab12', 'system': 'ios', 'version': '1'});
      expect(link.pushesTo, ['enable ${ChatClient.pushGate} p-1']);
      expect((client.canNotify, client.notifiesNewOnly), (true, true));
      expect(await client.notify('d1', null), isTrue);
      expect(link.gated.last, {'id': 'd1'});
      expect(link.pushesTo.last, 'disable ${ChatClient.pushGate} p-1');
      expect(client.notifiesNewOnly, isFalse);
    });
  }

  test('a passing problem is tried again', () async {
    link.refusesDevices = true;
    expect(await client.notify('d1', wants), isFalse);
    expect((client.canNotify, link.gated.length), (null, 0));
  });

  test('one that can\'t is not asked over and over', () async {
    link.knowsDispatch = false;
    expect(await client.notify('d1', wants), isTrue);
    expect((client.canNotify, link.gated.length, link.pushesTo.length), (false, 0, 0));
  });
}
