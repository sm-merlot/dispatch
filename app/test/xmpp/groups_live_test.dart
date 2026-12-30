// Groups against a private Prosody (dev/prosody/up.sh):
// XMPP_TEST=<its certificate>.
import 'dart:io';

import 'package:client/chat/client.dart';
import 'package:client/chat/store.dart';
import 'package:client/files/kept.dart';
import 'package:client/xmpp/link.dart';
import 'package:client/xmpp/message.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'client_live_test.dart' show cert, trust, until;

void main() {
  setUp(() => keptFiles = KeptFiles(() => throw MissingPluginException()));

  ChatClient user(String name, Database db) => ChatClient(
        account: '$name@localhost',
        domain: 'agents.localhost',
        store: ChatStore(db),
        link: XmppLink(ChatAccount(address: '$name@localhost', password: 'pw-$name'), trust: trust()),
      );

  test('a group: made, joined later, written in, changed and left', () async {
    final folder = Directory.systemTemp.createTempSync();
    Database file(String name) => sqlite3.open('${folder.path}/$name.db');
    final a = user('alice', file('a')), b = user('bob', file('b'));
    var c = user('carol', file('c'));
    for (final x in [a, b, c]) {
      await until(() => x.groups.host == 'groups.localhost', '${x.account} finds the rooms');
      await until(() => x.store.keys.published, '${x.account} has keys');
    }
    // Bob and carol know alice, but not each other.
    for (final x in [b, c]) {
      await a.addPerson(x.account);
      await x.addPerson(a.account);
      await until(() => a.person(x.account)?.accepted ?? false, 'accepted');
      await until(() => x.person(a.account)?.accepted ?? false, 'accepted');
    }
    // Carol's app is closed while the group is made and written in.
    await c.close();
    final room = await a.groups.create('Family', [b.account, 'carol@localhost']);
    await until(() => b.person(room)?.title == 'Family' && b.groups[room]!.members.length == 3, 'bob is in it');
    expect(b.groups[room]!.members, {'alice@localhost': 'owner', 'bob@localhost': 'member', 'carol@localhost': 'member'});
    List<String> bodies(ChatClient x) => [for (final m in x.store.messages(room).reversed) m.body];
    a.send(room, 'Dinner at eight?');
    await until(() => bodies(b).contains('Dinner at eight?'), 'bob reads it');
    b.answerTo(room, b.store.messages(room).first);
    b.send(room, 'Yes!');
    await until(() => bodies(a).contains('Yes!'), 'alice reads it');
    final yes = a.store.messages(room).first;
    expect((yes.sender, yes.mine, yes.secrecy), ('bob@localhost', false, Secrecy.encrypted));
    expect((yes.quote!.mine, yes.quote!.text), (true, 'Dinner at eight?'));
    expect(a.unread(), {room: 1});
    expect(a.store.messages(room).last.at, b.store.messages(room).last.at, reason: "the server's time, not that of alice's device");

    c = user('carol', file('c'));
    await until(() => bodies(c).length == 2, 'carol reads what was written meanwhile');
    expect(bodies(c), ['Dinner at eight?', 'Yes!']);
    expect(c.store.messages(room).first.quote!.sender, 'alice@localhost');

    // Two reactions to one message, an edit and a deletion.
    final target = c.store.messages(room).last.id;
    b.react(room, target, '👍');
    c.react(room, target, '❤️');
    await until(() => a.store.messages(room).last.reactions.length == 2, 'both reactions');
    b.startEdit(room, b.store.messages(room).first);
    b.endEdit(room, 'Yes, nine!');
    await until(() => bodies(c).last == 'Yes, nine!' && bodies(a).last == 'Yes, nine!', 'edited');
    c.send(room, 'Oops');
    await until(() => bodies(b).contains('Oops'), 'carol writes to bob, whom she does not know');
    c.delete(room, c.store.messages(room).firstWhere((m) => m.body == 'Oops'));
    await until(() => b.store.messages(room).any((m) => m.retracted), 'deleted');

    // Read on one device, read on all.
    a.markRead(room);
    expect(a.unread(), isEmpty);

    // Who has it, and who read it: the archive keeps both.
    final asked = b.store.messages(room).last;
    expect(asked.body, 'Dinner at eight?');
    Set<String> saw(bool read) => {for (final MapEntry(:key, :value) in a.store.whoSaw(room, a.store.messages(room).last.at).entries) if (!read || value.read != null) key};
    await until(() => saw(false).containsAll({b.account, c.account}), 'alice knows that both have it');
    b.markRead(room);
    await until(() => saw(true).contains(b.account), 'alice knows that bob read it');
    c
      ..setHidesRead(true)
      ..markRead(room);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(saw(true), {b.account}, reason: 'carol does not let it be shown');

    await a.groups.rename(room, 'The family');
    await until(() => c.person(room)?.title == 'The family', 'renamed');

    // Bob is taken out: he gets nothing more.
    await a.groups.remove(room, b.account);
    await until(() => !b.groups[room]!.accepted, 'bob knows');
    a.send(room, 'Bob is out');
    await until(() => bodies(c).contains('Bob is out'), 'carol reads it'); // in the same second as others
    expect(bodies(b), isNot(contains('Bob is out')));
    b.send(room, 'Still here?');
    await until(() => b.store.messages(room).any((m) => m.delivery == Delivery.failed), 'bob can not write');

    // Alice leaves: carol looks after it.
    await a.groups.leave(room);
    expect(a.person(room), isNull);
    await until(() => c.groups[room]!.manages(c.account) && c.groups[room]!.members.length == 1, 'carol is in charge, alone');
    await c.groups.leave(room);
    expect(c.person(room), isNull);
    for (final x in [a, b, c]) {
      await x.close();
    }
  }, skip: cert == null, timeout: const Timeout(Duration(minutes: 1)));
}
