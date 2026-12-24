import 'dart:async';

import 'package:client/chat/client.dart';
import 'package:client/chat/store.dart';
import 'package:client/files/kept.dart';
import 'package:client/xmpp/archive.dart';
import 'package:client/xmpp/link.dart';
import 'package:client/xmpp/message.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_test/flutter_test.dart';
import 'package:moxxmpp/moxxmpp.dart' show XMLNode;
import 'package:sqlite3/sqlite3.dart';

import 'fake_link.dart';

const me = 'me@example.org';
const home = 'home@agents.example.org';
final t0 = DateTime.utc(2026, 12, 1, 12);

Incoming? parse(String xml) => Incoming.parse(XMLNode.fromString(xml), account: me);

Incoming msg(String id, {bool mine = false, int at = 0, String? archive, String body = ''}) => Incoming(
    chat: home, mine: mine, id: id, archiveId: archive, at: t0.add(Duration(minutes: at)), body: body.isEmpty ? id : body);

void main() {
  test('a message that arrives late keeps its place, and the time the server got it', () {
    const general = 'general@agents.example.org', asked = '01a2a8a1-87af-73b0-915e-15408552da65', answered = '01a2a8a1-d0e6-73b0-915e-15408552da65';
    expect(Incoming.timeOfId(asked), DateTime.utc(2026, 12, 24, 15, 18, 8, 47));
    for (final id in [null, 'real', '7', '01a2a8a1-87af-43b0-915e-15408552da65', 'ffffffff-ffff-7fff-8fff-ffffffffffff']) {
      expect(Incoming.timeOfId(id), isNull, reason: '$id');
    }
    final store = ChatStore(sqlite3.openInMemory());
    addTearDown(store.close);
    store.addAll([Incoming(chat: general, mine: false, id: 'a', archiveId: answered, at: Incoming.timeOfId(answered)!, body: 'Yes')]);
    // Written on another device; the copy comes when this one wakes up.
    store.addAll([
      Incoming.parse(
          XMLNode.fromString("<message from='$me'><sent xmlns='urn:xmpp:carbons:2'><forwarded xmlns='urn:xmpp:forward:0'>"
              "<message from='$me/mac' to='$general' type='chat' id='q'><body>Is it working?</body>"
              "<stanza-id xmlns='urn:xmpp:sid:0' by='$me' id='$asked'/></message></forwarded></sent></message>"),
          account: me)!
    ]);
    expect(store.messages(general).map((m) => m.id), ['a', 'q']);

    // Written here, with a clock that is a minute ahead.
    final server = DateTime.utc(2026, 12, 24, 16);
    store
      ..addWaiting(general, 'mine', 'And now?', server.add(const Duration(minutes: 1)))
      ..confirm('mine')
      ..addAll([
        Incoming(chat: general, mine: false, at: server.add(const Duration(seconds: 1)), received: 'mine'),
        Incoming(chat: general, mine: false, at: server.add(const Duration(seconds: 5)), id: 'b', body: 'Still'),
      ]);
    expect(store.messages(general).map((m) => m.id), ['b', 'mine', 'a', 'q']);
  });

  group('reading', () {
    test('how long a message stays', () {
      int? timer(String x) => parse("<message from='$home/x' to='$me' type='chat' id='1'><body>hi</body>$x</message>")!.timer;
      expect(timer(''), isNull);
      for (final (written, read) in [('60', 60), ('0', 0), ('-1', null), ('x', null), ('99999999999999', null)]) {
        expect(timer("<ephemeral xmlns='urn:xmpp:ephemeral:0' timer='$written'/>"), read, reason: written);
      }
      final sent = textMessage(home, '2', 'x', timer: 60).toXml().replaceFirst('<message ', "<message from='$me/a' ");
      expect(parse(sent)!.timer, 60);
    });

    test('a copy only from our own server', () {
      String copy(String from) => "<message from='$from' to='$me'><sent xmlns='urn:xmpp:carbons:2'>"
          "<forwarded xmlns='urn:xmpp:forward:0'><message from='$me/phone' to='$home' type='chat' id='1'>"
          '<body>hi</body></message></forwarded></sent></message>';
      final m = parse(copy(me))!;
      expect((m.chat, m.mine, m.body), (home, true, 'hi'));
      expect(parse(copy('$home/x')), isNull);
      expect(parse(copy('$me/phone')), isNull);
    });

    test('an archive id only from our own server', () {
      final m = parse("<message from='$home/x' to='$me' type='chat' id='1'><body>hi</body>"
          "<stanza-id xmlns='urn:xmpp:sid:0' by='$home' id='forged'/>"
          "<stanza-id xmlns='urn:xmpp:sid:0' by='$me' id='real'/></message>")!;
      expect(m.archiveId, 'real');
    });

    test('the text next to a retraction is not a message', () {
      final m = parse("<message from='$home' to='$me' type='chat' id='2'><body>(retracted a message)</body>"
          "<retract xmlns='urn:xmpp:message-retract:1' id='1'/></message>")!;
      expect((m.body, m.retracts), ('', '1'));
    });

    test('a reply: the quote is told apart from the text, also with emoji', () {
      const quote = Quote(id: 'q1', mine: false, text: 'Merge it? 🎉\nOr wait');
      final sent = textMessage('home@agents', 'r1', 'Merge', quote: quote, account: 'me@x');
      expect(sent.firstTag('body')!.innerText(), '> Merge it? 🎉\n> Or wait\nMerge');
      final xml = sent.toXml().replaceFirst('<message ', "<message from='me@x/a' ");
      final got = Incoming.parse(XMLNode.fromString(xml), account: 'me@x')!;
      expect(got.body, 'Merge');
      expect((got.quote!.id, got.quote!.mine, got.quote!.text), ('q1', false, quote.text));
      // The address of a picture is for the bot, not to look at.
      const photo = Quote(id: 'q1', mine: false, text: '📷 Photo', picture: 'aesgcm://x/a.png#k');
      expect(quotedText('Hat', photo), '> 📷 Photo\n> aesgcm://x/a.png#k\nHat');
      final shown = Incoming.parse(
          XMLNode.fromString(textMessage('b@x', 'r2', 'Hat', quote: photo, account: 'me@x').toXml().replaceFirst('<message ', "<message from='me@x/a' ")),
          account: 'me@x')!;
      expect((shown.body, shown.quote!.text), ('Hat', '📷 Photo'));
      // A range that can't be right leaves the text alone.
      final odd = Incoming.parse(XMLNode.fromString("<message from='home@agents' to='me@x' id='1'><body>Hi</body>"
          "<reply xmlns='urn:xmpp:reply:0' to='me@x/a' id='q2'/><fallback xmlns='urn:xmpp:fallback:0' for='urn:xmpp:reply:0'>"
          "<body start='0' end='99'/></fallback></message>"), account: 'me@x')!;
      expect((odd.body, odd.quote!.mine, odd.quote!.text), ('Hi', true, ''));
    });

    test('addresses', () {
      expect(ChatAccount.parseAddress(' Me@Example.org '), 'me@example.org');
      for (final bad in ['me', 'me@', '@x', 'me@x/phone', 'a b@x', 'a@b@c']) {
        expect(ChatAccount.parseAddress(bad), isNull, reason: bad);
      }
    });
  });

  group('store', () {
    late ChatStore store;
    setUp(() => store = ChatStore(sqlite3.openInMemory()));
    tearDown(() => store.close());
    List<String> bodies() => [for (final m in store.messages(home).reversed) m.body];

    test('the same message twice is one, and the archive has the time', () {
      store.addWaiting(home, 'a', 'mine', t0.add(const Duration(hours: 5)));
      store.addAll([msg('b', at: 2, archive: 'B'), msg('a', mine: true, at: 1, archive: 'A', body: 'mine')], caughtUpTo: 'B');
      store.addAll([msg('b', at: 2, archive: 'B'), msg('b', at: 2)]);
      expect(bodies(), ['mine', 'b']);
      expect(store.messages(home).last.delivery, Delivery.sent);
      expect(store.waiting(), isEmpty);
      expect(store.caughtUpTo, 'B');
    });

    test('edits, retractions and reactions, only by who wrote it', () {
      Incoming edit(bool mine, String body) =>
          Incoming(chat: home, mine: mine, at: t0, id: 'x$body', replaces: 'a', body: body);
      store.addAll([msg('a')]);
      store.addAll([edit(false, 'better')]);
      expect(bodies(), ['better']);
      // Mine has no message 'a': it becomes one, theirs stays.
      store.addAll([edit(true, 'forged')]);
      expect(store.messages(home).where((m) => !m.mine).single.body, 'better');
      store.addAll([Incoming(chat: home, mine: true, at: t0, reactsTo: 'a', reactions: const ['👍'])]);
      expect(store.messages(home).firstWhere((m) => !m.mine).myReaction, '👍');
      store.addAll([Incoming(chat: home, mine: false, at: t0, retracts: 'a')]);
      store.addAll([edit(false, 'back')]);
      final gone = store.messages(home).firstWhere((m) => !m.mine);
      expect((gone.retracted, gone.body), (true, ''));
    });

    test('messages that disappear: when, for whom, and never while they wait', () {
      Incoming timed(String id, int? timer, {int at = 0, bool mine = false}) =>
          Incoming(chat: home, mine: mine, id: id, at: t0.add(Duration(minutes: at)), body: id, timer: timer);
      int agreed() => store.settings()[home]?.vanishAfter.inSeconds ?? 0;
      store.addWaiting(home, 'before', 'before', t0);
      expect(store.waiting().single.timer, isNull); // never chosen: nothing is said
      store.addAll([timed('a', 60), timed('b', 300, at: 2, mine: true)]);
      expect(agreed(), 300);
      store.addAll([timed('old', 60, at: 1)]); // read later, but older
      expect(agreed(), 300);
      store.addWaiting(home, 'w', 'w', t0.add(const Duration(minutes: 3)));
      expect(store.waiting().last.timer, 300);
      expect(store.nextVanishes, t0.add(const Duration(minutes: 1)));
      store.sweep(t0.add(const Duration(minutes: 5)));
      expect(bodies(), ['before', 'b', 'w']);
      expect(store.nextVanishes, t0.add(const Duration(minutes: 7)));
      store.sweep(t0.add(const Duration(hours: 1)));
      expect(bodies(), ['before', 'w']);
      expect(store.nextVanishes, isNull);
      store.confirm('w');
      expect(store.nextVanishes, t0.add(const Duration(minutes: 8)));
      expect((store.export()['messages']! as List), isEmpty);
      store.addAll([timed('off', 0, at: 9), timed('plain', null, at: 10)]);
      expect(agreed(), 0);
      store.addWaiting(home, 'last', 'last', t0.add(const Duration(minutes: 11)));
      expect(store.waiting().last.timer, 0); // said, so that the others hear of it
    });

    test('a cleared chat: from the account itself only, and what is waiting stays', () {
      String cleared(String from, {String to = me}) => "<message from='$from' to='$to' type='chat' id='c'>"
          "<cleared xmlns='urn:merlot:clear-chat:0' with='$home' stamp='2026-12-01T12:05:00.500Z'/></message>";
      expect(parse(cleared(home))!.cleared, isNull);
      expect(parse(cleared('$me/phone', to: home))!.cleared, isNull);
      final live = parse(cleared(me))!;
      expect((live.chat, live.cleared!.chat, live.cleared!.live), (me, home, true));
      final late = Incoming.parse(XMLNode.fromString(cleared(me)), account: me, archiveId: 'x', archivedAt: t0)!;
      expect(late.cleared!.live, isFalse);

      ChatStore filled() => ChatStore(sqlite3.openInMemory())
        ..addAll([
          Incoming(chat: home, mine: false, id: 'old', at: t0, body: 'f', urls: const ['https://f/1/a']),
          Incoming(chat: home, mine: false, at: t0, reactsTo: 'old', reactions: const ['👍']),
          msg('new', at: 6),
          Incoming(chat: 'mel@example.org', mine: false, id: 'other', at: t0, body: 'f', urls: const ['https://f/1/a']),
        ])
        ..addWaiting(home, 'waits', 'waits', t0);
      final a = filled();
      final files = a.filesOf(home);
      expect(files.all, {'https://f/1/a'});
      expect(files.shared, {'https://f/1/a'});
      a.addAll([late]); // from the archive: what came after it stays
      expect([for (final m in a.messages(home)) m.id], unorderedEquals(['new', 'waits']));
      expect(a.lastCleared(home), t0);
      expect(a.clearedAt(home), DateTime.utc(2026, 12, 1, 12, 5, 0, 500));
      expect(a.lastCleared('mel@example.org'), isNull);
      expect(a.takeDropped(), ['https://f/1/a']);
      expect(a.takeDropped(), isEmpty);
      final b = filled()..addAll([live]);
      expect([for (final m in b.messages(home)) m.id], ['waits']);
      expect(b.messages('mel@example.org').single.id, 'other');
      // A backup from before does not bring it back.
      a.import(filled().export().map((k, v) => MapEntry(k, v)));
      expect([for (final m in a.messages(home)) m.id], unorderedEquals(['new', 'waits']));
    });

    test('ticks, also when the receipt is read before the message', () {
      Incoming about(String id, {bool read = false, int at = 0}) => Incoming(
          chat: home, mine: false, at: t0.add(Duration(minutes: at)), received: read ? null : id, displayed: read ? id : null);
      store.addAll([about('late'), msg('late', mine: true, at: 3), msg('b', mine: true, at: 5), msg('c', mine: true, at: 7)]);
      Delivery of(String id) => store.messages(home).firstWhere((m) => m.id == id).delivery;
      expect((of('late'), of('b')), (Delivery.delivered, Delivery.sent));
      store.addAll([about('b', read: true, at: 9)]);
      expect((of('late'), of('b'), of('c')), (Delivery.read, Delivery.read, Delivery.sent));
      store.addAll([Incoming(chat: home, mine: true, at: t0, id: 'c', error: 'no such contact')]);
      expect(of('c'), Delivery.failed);
      store.retry(home, 'c');
      expect(store.waiting().single.id, 'c');
    });

    test('unread counts from the first start, until read here or elsewhere', () {
      store.startFrom('X', t0);
      store.addOlder(home, [msg('old', at: -9)], from: 'O', complete: true);
      expect(store.unread(), isEmpty);
      store.addAll([msg('a', at: 1), msg('b', at: 2), msg('me', mine: true, at: 3)]);
      expect(store.unread(), {home: 2});
      store.addAll([Incoming(chat: home, mine: true, at: t0.add(const Duration(hours: 1)), displayed: 'a')]);
      expect(store.unread(), {home: 1});
      expect(store.markRead(home), 'b');
      expect(store.markRead(home), isNull);
    });
  });

  group('client', () {
    late FakeLink link;
    late ChatClient client;
    void open() => client = ChatClient(
        account: me, domain: 'agents.example.org', store: ChatStore(sqlite3.openInMemory()), link: link);
    setUp(() => link = FakeLink());
    tearDown(() => client.close());
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 5));

    test('clearing tells the server the files, without their keys', () async {
      keptFiles = KeptFiles(() => throw MissingPluginException());
      link.clears = [];
      open();
      final store = client.store;
      link.online();
      await settle();
      store.addAll([
        Incoming(chat: home, mine: false, id: 'a', at: t0, body: 'f', urls: const ['aesgcm://f/1/a#secret']),
        Incoming(chat: 'mel@example.org', mine: true, id: 'b', at: t0, body: 'f', urls: const ['aesgcm://f/1/a#secret']),
      ]);
      await client.clearChat(home);
      expect([for (final f in link.clears!.single.children) (f.tag, f.attributes['url'])],
          [('file', 'https://f/1/a'), ('keep', 'https://f/1/a')]);
      expect(store.messages(home), isEmpty);
    });

    test('what is still waiting goes out only after the archive was read', () async {
      open();
      client.store.startFrom('0', t0);
      client.send(home, 'one');
      client.send(home, 'two');
      final one = client.store.waiting().first.id;
      final gate = Completer<ArchivePage>();
      link.pages = ({jid, after, before}) => gate.future;
      link.online();
      await settle();
      expect(link.sent, isEmpty);
      // The first did reach the server before the connection was lost.
      gate.complete(archived([("<message from='$me/a' to='$home' type='chat' id='$one'><body>one</body></message>", 'A')]));
      await settle();
      expect([for (final s in link.sent) s.firstTag('body')?.innerText()], ['two']);
      expect(client.store.caughtUpTo, 'A');
      link.online(resumed: true);
      await settle();
      expect(link.sent, hasLength(1), reason: 'the link itself sends again on a resumed stream');
    });

    test('a live message during the catch-up does not move the mark past the gap', () async {
      open();
      client.store.startFrom('0', t0);
      final gate = Completer<ArchivePage>();
      link.pages = ({jid, after, before}) => gate.future;
      link.online();
      await settle();
      const live = "<message from='$home/s' to='$me' type='chat' id='9'><body>nine</body>"
          "<stanza-id xmlns='urn:xmpp:sid:0' by='$me' id='I'/></message>";
      link.receive(live);
      expect(client.store.caughtUpTo, '0');
      gate.complete(archived([("<message from='$home/s' to='$me' type='chat' id='8'><body>eight</body></message>", 'H')]));
      await settle();
      expect(client.store.caughtUpTo, 'H');
      link.receive(live);
      expect(client.store.caughtUpTo, 'I');
      expect(client.store.count(home), 2);
    });

    test('starts over when the archive no longer goes back that far', () async {
      open();
      client.store.startFrom('gone', t0);
      client.store.addAll([msg('a')]);
      link.pages = ({jid, after, before}) async {
        if (after == 'gone') throw const ArchiveError('item-not-found');
        if (jid != null) return archived([]);
        return archived([("<message from='$home/s' to='$me' type='chat' id='z'><body>z</body></message>", 'Z')]);
      };
      link.online();
      await settle();
      expect(client.store.caughtUpTo, 'Z');
      expect(client.store.count(home), 0);
    });

    test('a message dropped just as the connection goes is sent when it resumes', () async {
      open();
      link.online();
      await settle();
      link.down = true;
      client.send(home, 'hi');
      await settle();
      expect(link.sent, isEmpty);
      link
        ..down = false
        ..online(resumed: true);
      await settle();
      expect(link.sent, hasLength(1));
    });

    test('fetches a picture once and keeps it', () async {
      open();
      link.pictures[home] = 'AAEC';
      expect(client.picture(home), isNull);
      link.online();
      await settle();
      expect(client.picture(home), [0, 1, 2]);
      expect(client.store.picture(home)!.png, [0, 1, 2]);
    });

    test('messages from strangers do not count, nor from a domain like the agents\'', () async {
      open();
      link.online();
      await settle();
      link.receive("<message from='friend@example.net/x' to='$me' type='chat' id='1'><body>hi</body></message>");
      link.receive("<message from='home@agents.example.org.evil.net/x' to='$me' type='chat' id='1'><body>hi</body></message>");
      expect(client.unread(), isEmpty);
      expect(client.people, isEmpty);
    });

    group('people', () {
      const friend = 'friend@example.net';

      test('what others see can be turned off', () async {
        open();
        link.online();
        await settle();
        link.listener.onContact(XMLNode.fromString("<item jid='$friend' name='Fred' subscription='both'/>"));
        link.listener.onPresence(XMLNode.fromString("<presence from='$friend/a'/>"));
        client.setHidesOnline(true);
        expect((link.away, client.isOnline(friend)), (true, false));
        client
          ..setActive(false)
          ..setActive(true);
        expect(link.away, isTrue);
        final sent = link.sent.length;
        client.typed(friend, 'x');
        expect(link.sent.length, sent);
        client.setHidesOnline(false);
        expect((link.away, client.isOnline(friend)), (false, true));

        bool said(String who) => link.sent.any((s) => s.to == who && s.firstTag('displayed') != null);
        client.setHidesRead(true);
        for (final who in [friend, home]) {
          link.receive("<message from='$who/x' to='$me' type='chat' id='r1'><body>hi</body></message>");
          client.markRead(who);
        }
        expect((said(friend), said(home)), (false, true));
        expect(client.unread(), isEmpty);
        client.send(friend, 'mine');
        final id = client.store.messages(friend).firstWhere((m) => m.mine).id;
        client.store.confirm(id);
        link.receive("<message from='$friend/x' to='$me' type='chat' id='r2'><displayed xmlns='urn:xmpp:chat-markers:0' id='$id'/></message>");
        Delivery delivery() => client.store.messages(friend).firstWhere((m) => m.mine).delivery;
        expect(delivery(), isNot(Delivery.read));
        client.setHidesRead(false);
        expect(delivery(), Delivery.read);
      });

      test('messages disappear by themselves', () async {
        open();
        link.online();
        await settle();
        link.listener.onContact(XMLNode.fromString("<item jid='$friend' name='Fred' subscription='both'/>"));
        link.receive("<message from='$friend/x' to='$me' type='chat' id='v1'><body>hush</body>"
            "<ephemeral xmlns='urn:xmpp:ephemeral:0' timer='1'/></message>");
        expect(client.store.messages(friend).single.body, 'hush');
        client.send(friend, 'ok');
        for (var i = 0; i < 100 && !link.sent.any((s) => s.firstTag('ephemeral') != null); i++) {
          await settle();
        }
        expect(link.sent.lastWhere((s) => s.firstTag('body') != null).firstTag('ephemeral')!.attributes['timer'], '1');
        var changes = 0;
        client.addListener(() => changes++);
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        expect(client.store.messages(friend).where((m) => !m.mine), isEmpty);
        expect(changes, greaterThan(0));
      });

      test('sees who is online, and tells who is written to', () async {
        open();
        link.online();
        await settle();
        link.listener.onContact(XMLNode.fromString("<item jid='$friend' name='Fred' subscription='both'/>"));
        void presence(String from, [String rest = '/>']) => link.listener.onPresence(XMLNode.fromString("<presence from='$from'$rest"));
        presence('$friend/phone', '><show>chat</show></presence>');
        presence('$friend/tablet', '><show>away</show></presence>');
        presence('stranger@example.net/x');
        expect((client.isOnline(friend), client.isOnline('stranger@example.net')), (true, false));
        presence('$friend/phone', '><show>away</show></presence>');
        expect(client.isOnline(friend), isFalse);

        List<String> states() => [
              for (final s in link.sent)
                if (s.tag == 'message') for (final c in s.children) if (c.xmlns == statesNs) c.tag,
            ];
        client
          ..typed(friend, 'H')
          ..typed(friend, 'He')
          ..typed(home, 'not to agents');
        expect(states(), ['composing']);
        client.typed(friend, '');
        expect(states(), ['composing', 'paused']);
        client
          ..typed(friend, 'Hi')
          ..send(friend, 'Hi');
        expect(states(), ['composing', 'paused', 'composing']);
        client.setActive(false);
        expect(link.away, isTrue);
        client.setActive(true);
        expect(link.away, isFalse);
      });
      Iterable<(String?, String?)> presences() =>
          [for (final s in link.sent) if (s.tag == 'presence') (s.to, s.type)];

      test('adds someone, who agrees and writes', () async {
        open();
        link.online();
        await settle();
        await client.addPerson(friend, name: ' Fred ');
        expect(presences(), [(friend, 'subscribe')]);
        expect((client.person(friend)!.title, client.person(friend)!.accepted), ('Fred', false));
        // They ask back: no question for someone the user added.
        link.listener.onAsked(friend, 'subscribe');
        expect(client.asking, isEmpty);
        expect(presences().last, (friend, 'subscribed'));
        link.listener.onContact(XMLNode.fromString("<item jid='$friend' name='Fred' subscription='both'/>"));
        expect(client.person(friend)!.accepted, isTrue);
        link.receive("<message from='$friend/x' to='$me' type='chat' id='m1'><body>hi</body>"
            "<request xmlns='urn:xmpp:receipts'/></message>");
        expect(client.unread(), {friend: 1});
        expect(link.sent.last.firstTag('received')!.attributes['id'], 'm1');
        await client.renamePerson(friend, 'Freddy');
        expect(client.person(friend)!.title, 'Freddy');
        await client.removePerson(friend);
        expect(client.people, isEmpty);
        expect(client.unread(), isEmpty);
      });

      test('someone asks: accepted or refused', () async {
        open();
        link.online();
        await settle();
        link.listener
          ..onAsked(friend, 'subscribe')
          ..onAsked('spam@example.net', 'subscribe')
          ..onAsked('new@agents.example.org', 'subscribe');
        // An agent of ours needs no question.
        expect(presences(), [('new@agents.example.org', 'subscribed')]);
        expect(client.asking, [friend, 'spam@example.net']);
        client.refuse('spam@example.net');
        expect(presences().last, ('spam@example.net', 'unsubscribed'));
        await client.addPerson(friend);
        expect(presences().skip(2), [(friend, 'subscribed'), (friend, 'subscribe')]);
        expect(client.asking, isEmpty);
        expect(client.person(friend)!.title, 'friend');
      });

      test('who asks during the login is kept, who no longer asks is not', () async {
        open();
        link.listener.onAsked(friend, 'subscribe'); // comes before the login is done
        link.online();
        await settle();
        expect(client.asking, [friend]);
        link.listener.onState(LinkState.lost);
        link.listener.onAsked('new@example.net', 'subscribe');
        link.online(); // and nothing more about the friend: refused on another device
        await settle();
        expect(client.asking, ['new@example.net']);
      });

      test('the list is the server\'s, without the agents, and kept', () async {
        open();
        client.store.setContact(const Contact(address: 'gone@example.net'));
        link.roster[home] = {'subscription': 'both'};
        link.roster[friend] = {'subscription': 'to', 'name': 'Fred'};
        link.online();
        await settle();
        expect([for (final c in client.people) c.title], ['Fred']);
        expect([for (final c in client.store.contacts()) (c.address, c.accepted)], [(friend, true)]);
      });
    });
  });

  test('permission prompts', () {
    const body = 'Bash: rm -r build\n\nAnswer yes / always / no, or react 👍 / ❤️ / 👎.';
    expect(promptText(body), 'Bash: rm -r build');
    expect(promptText('Run it?\nAnswer yes / no.'), 'Run it?');
    expect(answersTo('Run it?\nAnswer yes / no.'), [Answer.yes, Answer.no]);
    expect(promptText('Answer yes / always / no?'), isNull);
    ChatMessage m(String id, {String body = body, bool mine = false, List<String> reactions = const []}) =>
        ChatMessage(id: id, mine: mine, at: t0, body: body, reactions: reactions);
    expect(openPrompt([m('me', mine: true, body: 'hm'), m('p')])!.id, 'p');
    expect(openPrompt([m('p', reactions: ['👌'])]), isNull);
    expect(openPrompt([m('later', body: 'Done.'), m('p')]), isNull);
  });
}
