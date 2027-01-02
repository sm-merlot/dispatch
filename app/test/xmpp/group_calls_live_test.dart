// What a group's call says, against a private Prosody (dev/prosody/up.sh):
// XMPP_TEST=<its certificate>.
import 'package:client/chat/client.dart';
import 'package:client/chat/store.dart';
import 'package:client/files/kept.dart';
import 'package:client/xmpp/link.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'client_live_test.dart' show cert, trust, until;

void main() {
  setUp(() => keptFiles = KeptFiles(() => throw MissingPluginException()));

  test('reaches all in the group, also who is no contact, and is not kept', () async {
    final heard = <String, List<(String, bool, Object?, Object?)>>{};
    (ChatClient, XmppLink) user(String name) {
      final link = XmppLink(ChatAccount(address: '$name@localhost', password: 'pw-$name'), trust: trust());
      final client = ChatClient(account: '$name@localhost', domain: 'agents.localhost', store: ChatStore(sqlite3.openInMemory()), link: link)
        ..onCall = (chat, mine, said) => (heard[name] ??= []).add((chat, mine, said['who'], said['what']));
      addTearDown(client.close);
      return (client, link);
    }

    final (a, link) = user('alice');
    final b = user('bob').$1, c = user('carol').$1;
    for (final x in [a, b, c]) {
      await until(() => x.groups.host == 'groups.localhost', '${x.account} finds the rooms');
      await until(() => x.store.keys.published, '${x.account} has keys');
    }
    for (final x in [b, c]) {
      await a.addPerson(x.account);
      await x.addPerson(a.account);
      await until(() => a.person(x.account)?.accepted ?? false, 'accepted');
      await until(() => x.person(a.account)?.accepted ?? false, 'accepted');
    }
    final room = await a.groups.create('Family', [b.account, c.account]);
    for (final x in [b, c]) {
      await until(() => x.groups[room]?.members.length == 3, '${x.account} is in it');
    }
    expect(b.canCall(room), true);
    expect(await b.sendCall(room, {'what': 'here', 'id': '7', 'who': 'alice@localhost'}, rings: true), true);
    await until(() => heard['alice'] != null && heard['carol'] != null, 'both hear it');
    expect((heard['alice']!.single, heard['carol']!.single), ((room, false, b.account, 'here'), (room, false, b.account, 'here')));
    expect(await c.declineCall(room, '7'), true);
    await until(() => heard['bob'] != null, 'bob hears it');
    expect(heard['bob']!.last, (room, false, c.account, 'no'));
    expect(await b.sendCall(room, {'what': 'bye', 'id': '7', 'last': 'true'}, over: true), true);
    await until(() => heard['alice']!.length == 3, 'over');
    expect((await link.archive(room: room)).messages.where((m) => m.message.firstTag('call') != null), isEmpty);
    expect([for (final x in [a, b, c]) x.store.messages(room).length], [0, 0, 0]);
  }, skip: cert == null, timeout: const Timeout(Duration(minutes: 1)));
}
