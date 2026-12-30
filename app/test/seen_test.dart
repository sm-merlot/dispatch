import 'package:client/chat/client.dart';
import 'package:client/chat/store.dart';
import 'package:client/files/kept.dart';
import 'package:client/xmpp/message.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxxmpp/moxxmpp.dart' show XMLNode;
import 'package:sqlite3/sqlite3.dart';

import 'fake_link.dart';

const room = 'r@groups.example.org', ana = 'ana@example.net', bo = 'bo@example.net';
DateTime at(int minute) => DateTime.utc(2026, 12, 30, 12, minute);

void main() {
  Incoming? parse(String inside, {String from = ana}) => Incoming.parse(
      XMLNode.fromString("<message type='groupchat' from='$room/x' id='s1'>$inside<x xmlns='http://jabber.org/protocol/muc#user'><item jid='$from'/></x></message>"),
      account: 'me@example.org', archiveId: 'a1', archivedAt: at(1), room: room);

  test('who read something is only known from those who let it be shown', () {
    const marker = "<displayed xmlns='urn:xmpp:chat-markers:0' id='m1'/>";
    expect(parse(marker)!.displayed, isNull);
    final shown = parse("$marker<shown xmlns='$seenNs'/>")!;
    expect((shown.displayed, shown.sender), ('m1', ana));
    // One's own other devices always count.
    expect(parse(marker, from: 'me@example.org')!.displayed, 'm1');
    expect(parse("<got xmlns='$seenNs' id='m1'/>")!.got, 'm1');
    expect(parse("<got xmlns='$seenNs' id='m1'/>", from: 'me@example.org')!.got, isNull);
  });

  test('the group is told once what arrived, and what may be shown', () async {
    keptFiles = KeptFiles(() => throw MissingPluginException());
    String said(String from, String id, String inside) =>
        "<message type='groupchat' from='$room/x' id='$id'>$inside<x xmlns='http://jabber.org/protocol/muc#user'><item jid='$from'/></x></message>";
    const text = "<body>hi</body><request xmlns='urn:xmpp:receipts'/>";
    final link = FakeLink()
      ..rooms = {room: (name: 'Family', members: {'me@example.org': 'member', ana: 'owner', bo: 'member'})}
      ..roomMessages = [
        (said(ana, 'm1', text), 'a1'),
        (said(bo, 'm2', text), 'a2'),
        (said('me@example.org', 'm3', text), 'a3'),
        // Nobody answers an answer.
        (said(bo, 'm4', "<got xmlns='$seenNs' id='m3'/>"), 'a4'),
      ];
    final client = ChatClient(account: 'me@example.org', domain: 'agents.example.org', link: link, store: ChatStore(sqlite3.openInMemory()));
    link.online();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final got = [for (final s in link.sent) if (s.firstTag('got', xmlns: seenNs) case final g?) (s.to, s.type, g.attributes['id'])];
    expect(got, [(room, 'groupchat', 'm2')]);
    expect(client.othersIn(room), unorderedEquals([ana, bo]));
    expect(client.store.whoSaw(room, DateTime.utc(2026)).keys, [bo]);
    client.setHidesRead(true);
    client.markRead(room);
    final marker = link.sent.lastWhere((s) => s.firstTag('displayed', xmlns: markersNs) != null);
    expect((marker.to, marker.firstTag('shown', xmlns: seenNs)), (room, null), reason: 'receipts are off');
    client.dispose();
  });

  test("one's own message takes the server's time when it comes back", () {
    final store = ChatStore(sqlite3.openInMemory());
    store.addAll([
      Incoming(chat: room, mine: true, at: at(3), id: 'q', body: 'Eight?'), // this clock is ahead
      Incoming(chat: room, mine: false, sender: ana, at: at(2), id: 'a', archiveId: 'a2', body: 'Yes'),
    ]);
    List<String> bodies() => [for (final m in store.messages(room)) m.body];
    expect(bodies(), ['Eight?', 'Yes']);
    final back = Incoming(chat: room, mine: true, at: at(1), id: 'q', archiveId: 'a1');
    store
      ..timed(back)
      ..timed(Incoming(chat: room, mine: false, sender: ana, at: at(0), id: 'a', archiveId: 'a9'));
    expect(bodies(), ['Yes', 'Eight?']);
    expect(store.messages(room).last.at, at(1));
  });

  test('a marker is for all messages before it, with the first time of each', () {
    final store = ChatStore(sqlite3.openInMemory());
    store.addAll([
      for (final n in [1, 5]) Incoming(chat: room, mine: true, at: at(n), id: 'm$n', body: 'hi'),
      Incoming(chat: room, mine: false, sender: ana, at: at(2), got: 'm1'),
      Incoming(chat: room, mine: false, sender: ana, at: at(3), displayed: 'm1'),
      Incoming(chat: room, mine: false, sender: ana, at: at(9), displayed: 'm5'),
      Incoming(chat: room, mine: false, sender: bo, at: at(6), got: 'm5'),
      // Again, from another device.
      Incoming(chat: room, mine: false, sender: bo, at: at(8), got: 'm5'),
    ]);
    expect(store.whoSaw(room, at(1)), {ana: (got: at(2), read: at(3)), bo: (got: at(6), read: null)});
    expect(store.whoSaw(room, at(5)), {ana: (got: at(9), read: at(9)), bo: (got: at(6), read: null)});
    List<Delivery> ticks(List<String> others) => [for (final m in store.messages(room, others: others)) m.delivery];
    expect(ticks([ana, bo]), [Delivery.delivered, Delivery.delivered]);
    expect(ticks([ana]), [Delivery.read, Delivery.read]);
    // One with an older version says nothing.
    expect(ticks([ana, bo, 'cleo@example.net']), [Delivery.sent, Delivery.sent]);
    expect(ticks([]), [Delivery.sent, Delivery.sent]);
    // Who hides it doesn't see it either.
    store.hidesRead = true;
    expect(store.whoSaw(room, at(1))[ana]!.read, isNull);
    expect(ticks([ana]), [Delivery.delivered, Delivery.delivered]);
  });
}
