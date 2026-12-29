// The chat client against a private Prosody (dev/prosody/up.sh):
// XMPP_TEST=<its certificate>. Bob (dave) plays the session.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:client/chat/client.dart';
import 'package:client/chat/store.dart';
import 'package:client/xmpp/link.dart';
import 'package:client/xmpp/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;
import 'package:sqlite3/sqlite3.dart';

final cert = Platform.environment['XMPP_TEST'];

/// The way to the server, which can be cut.
class Wire {
  final _ends = <Socket>[];
  bool open = true;

  Future<Socket> connect(String host, int port) async {
    if (!open) throw const SocketException('cut');
    // Through a proxy: a socket can't be destroyed from outside once TLS has
    // taken it over.
    final proxy = await ServerSocket.bind('127.0.0.1', 0);
    unawaited(proxy.first.then((near) async {
      final far = await Socket.connect('127.0.0.1', port);
      _ends.addAll([near, far]);
      for (final (from, to) in [(near, far), (far, near)]) {
        from.listen(to.add, onError: (_) => to.destroy(), onDone: to.destroy);
        unawaited(from.done.then<void>((_) {}, onError: (_) {}));
      }
    }));
    return Socket.connect('127.0.0.1', proxy.port);
  }

  void cut() {
    open = false;
    for (final s in _ends) {
      s.destroy();
    }
    _ends.clear();
  }
}

SecurityContext trust() => SecurityContext()..setTrustedCertificates(cert!);

ChatClient carol(Database db, [Wire? wire]) => ChatClient(
      account: 'carol@localhost',
      domain: 'localhost',
      store: ChatStore(db),
      link: XmppLink(const ChatAccount(address: 'carol@localhost', password: 'pw-carol'),
          trust: trust(), connect: (wire ?? Wire()).connect),
    );

class Bob implements LinkListener {
  Bob() {
    link.start(this);
  }
  final link = XmppLink(const ChatAccount(address: 'dave@localhost', password: 'pw-dave'),
      trust: trust(), connect: Wire().connect);
  final got = <Incoming>[];
  final confirmed = <String>{};
  final online = Completer<void>();
  @override
  void onState(LinkState state) {}
  @override
  void onOnline({required bool resumed}) => online.isCompleted ? null : online.complete();
  @override
  void onConfirmed(String id) => confirmed.add(id);
  @override
  void onContact(XMLNode item) {}
  @override
  void onPresence(XMLNode presence) {}
  @override
  void onAsked(String address, String type) {}
  @override
  void onMessage(XMLNode m) => got.add(Incoming.parse(m, account: 'dave@localhost')!);

  /// Returns once the server has it.
  Future<void> say(String text) async {
    final id = '${DateTime.now().microsecondsSinceEpoch}';
    await link.send(textMessage('carol@localhost', id, text));
    await until(() => confirmed.contains(id), 'the server takes "$text"');
  }

  Future<void> tell(List<XMLNode> children) =>
      link.send(Stanza.message(to: 'carol@localhost', type: 'chat', children: children));
}

class _Quiet implements LinkListener {
  final online = Completer<void>();
  @override
  void onOnline({required bool resumed}) => online.isCompleted ? null : online.complete();
  @override
  dynamic noSuchMethod(Invocation _) => null;
}

Future<void> until(bool Function() ok, [String what = '']) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (!ok()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out: $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  const chat = 'dave@localhost';
  List<String> bodies(ChatClient c, int n) => [for (final m in c.store.messages(chat, limit: n).reversed) m.body];

  // Needs our module on the server: home/apps/xmpp/clear-chat.lua.
  test('clears a chat on the server and on all devices', skip: Platform.environment['CLEAR'] == null, () async {
    const alice = 'alice@localhost';
    final bob = Bob();
    await bob.online.future;
    final other = XmppLink(const ChatAccount(address: alice, password: 'pw-alice'), trust: trust(), connect: Wire().connect);
    final heard = _Quiet();
    other.start(heard);
    await heard.online.future;
    final wire = Wire(), away = sqlite3.openInMemory();
    final a = carol(sqlite3.openInMemory()), b = carol(away, wire);
    await until(() => a.state == LinkState.online && b.state == LinkState.online, 'both devices');
    await Future<void>.delayed(const Duration(milliseconds: 500));

    Future<String> put(XmppLink link, String name) => link.upload(name, utf8.encode(name), 'text/plain');
    final (gone, shared) = (await put(bob.link, 'gone.txt'), await put(bob.link, 'shared.txt'));
    await other.send(textMessage('carol@localhost', 'keep-1', 'From Alice, see $shared'));
    await bob.say('One');
    await bob.say(gone);
    await bob.say('Also $shared');
    a.send(chat, 'Two');
    await until(() => bodies(a, 9).length >= 4 && bodies(b, 9).length >= 4, 'both have the chat');
    await until(() => a.store.messages(alice).isNotEmpty && b.store.messages(alice).isNotEmpty, 'and the other one');
    expect((await http.get(Uri.parse(gone))).statusCode, 200);

    // One device is away while the other clears.
    wire.cut();
    await until(() => b.state != LinkState.online, 'cut off');
    await a.clearChat(chat);
    await until(() => bodies(a, 9).isEmpty, 'cleared here');
    await bob.say('Three');
    await until(() => bodies(a, 9).length == 1, 'the next one arrives');
    final kept = b.store.messages(alice).single.id;
    wire.open = true;
    b.wake();
    await until(() => bodies(b, 9).join() == 'Three', 'cleared there too: ${bodies(b, 9)}');
    expect(b.store.messages(alice).single.id, kept);

    expect((await http.get(Uri.parse(gone))).statusCode, isNot(200));
    expect((await http.get(Uri.parse(shared))).statusCode, 200);

    // A new device finds nothing of it, and one that starts again with what
    // it had goes on from there.
    final c = carol(sqlite3.openInMemory());
    await until(() => c.state == LinkState.online, 'a new device');
    await c.loadOlder(chat);
    expect(bodies(c, 9), ['Three']);
    expect(c.store.olderFrom(chat).complete, isTrue);
    await c.loadOlder(alice);
    expect(c.store.messages(alice).map((m) => m.body), contains(contains('From Alice')));

    // Not any chat.
    await expectLater(a.clearChat('someone@elsewhere.example'), throwsA(isA<LinkError>()));
    for (final d in [a, b, c]) {
      await d.close();
    }
    await other.stop();
    await bob.link.stop();
  });

  test('online, typing, away', () async {
    ChatClient user(String name) => ChatClient(
          account: '$name@localhost', domain: 'agents.localhost', store: ChatStore(sqlite3.openInMemory()),
          link: XmppLink(ChatAccount(address: '$name@localhost', password: 'pw-$name'), trust: trust(), connect: Wire().connect));
    final a = user('alice'), c = user('carol');
    await until(() => a.state == LinkState.online && c.state == LinkState.online, 'online');
    await a.addPerson(c.account);
    await c.addPerson(a.account);
    await until(() => a.isOnline(c.account) && c.isOnline(a.account), 'see each other');
    a.typed(c.account, 'Hel');
    await until(() => c.isTyping(a.account), 'typing');
    a.typed(c.account, '');
    await until(() => !c.isTyping(a.account), 'stopped');
    a.setActive(false);
    await until(() => !c.isOnline(a.account), 'away');
    // The server still tells an app that is away of new devices.
    await until(() => a.store.keys.published && c.store.keys.published, 'keys');
    final before = a.store.keys.devices(c.account).length;
    final c2 = user('carol');
    await until(() => a.store.keys.devices(c.account).length > before, 'the new device');
    a.setActive(true);
    await until(() => c.isOnline(a.account), 'back');
    // As the other tests expect it.
    await a.removePerson(c.account);
    await c.removePerson(a.account);
    for (final x in [a, c, c2]) {
      await x.close();
    }
  }, skip: cert == null);

  test('talks, catches up and loses nothing', () async {
    final bob = Bob();
    await bob.online.future;
    final run = '${DateTime.now().microsecondsSinceEpoch}';
    await bob.say('before $run');
    final wire = Wire();
    final file = '${Directory.systemTemp.createTempSync().path}/chat.db';
    var a = carol(sqlite3.open(file), wire);
    await until(() => a.store.caughtUpTo != null, 'first start');

    // History is fetched when a chat is opened, and counts as read.
    await a.loadOlder(chat);
    expect(bodies(a, 1), ['before $run']);
    expect(a.store.unread(), isEmpty);

    // Both ways, with text that has to be escaped, and the ticks.
    a.send(chat, 'x < y && "é🎺" $run');
    await until(() => bob.got.any((m) => m.body == 'x < y && "é🎺" $run'), 'bob gets it');
    ChatMessage mine() => a.store.messages(chat).firstWhere((m) => m.mine);
    await until(() => mine().delivery == Delivery.sent, 'confirmed');
    final sent = mine().id;
    await bob.tell([XMLNode.xmlns(tag: 'received', xmlns: receiptsNs, attributes: {'id': sent})]);
    await until(() => mine().delivery == Delivery.delivered, 'delivered');
    await bob.tell([XMLNode.xmlns(tag: 'displayed', xmlns: markersNs, attributes: {'id': sent})]);
    await until(() => mine().delivery == Delivery.read, 'read');
    await bob.tell([XMLNode.xmlns(tag: 'composing', xmlns: statesNs)]);
    await until(() => a.isTyping(chat), 'typing');
    await bob.say('live $run');
    await until(() => a.store.unread()[chat] == 1, 'unread');
    expect(a.isTyping(chat), isFalse);

    // The line is cut: both sides write meanwhile.
    wire.cut();
    await until(() => a.state == LinkState.lost, 'notices the cut');
    a.send(chat, 'written offline $run');
    await bob.say('while away 1 $run');
    wire.open = true;
    a.wake();
    await until(() => bob.got.any((m) => m.body == 'written offline $run'), 'sent after the cut');
    await until(() => bodies(a, 9).contains('while away 1 $run'), 'got what came meanwhile');

    // Closed and started again.
    a.send(chat, 'last words $run');
    await a.close();
    await bob.say('while closed $run');
    a = carol(sqlite3.open(file));
    await until(() => bodies(a, 9).contains('while closed $run'), 'catches up after a restart');
    await until(() => a.store.waiting().isEmpty, 'nothing left waiting');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final all = bodies(a, 100).where((b) => b.endsWith(run)).toList();
    expect(all.toSet().length, all.length, reason: 'nothing twice: $all');
    expect(all, hasLength(7));
    for (final text in ['x < y && "é🎺" $run', 'written offline $run', 'last words $run']) {
      expect(bob.got.where((m) => m.body == text), hasLength(1), reason: text);
    }

    // A second device sees what this one sends and reads.
    final b = carol(sqlite3.openInMemory());
    await until(() => b.store.caughtUpTo != null && b.state == LinkState.online, 'second device');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await bob.say('to both $run');
    await until(() => b.store.unread()[chat] == 1, 'second device gets it');
    a.send(chat, 'from the first $run');
    await until(() => bodies(b, 1).single == 'from the first $run', 'copy of what the first sent');
    await until(() => bodies(a, 9).contains('to both $run'));
    a.markRead(chat);
    await until(() => b.store.unread().isEmpty, 'read on one is read on the other');

    // A file.
    await a.maxFileSize().then((max) => expect(max, isNotNull));
    a
      ..attach(chat, Attachment(name: 'note.txt', bytes: utf8.encode('hello'), mime: 'text/plain'))
      ..attach(chat, Attachment(name: 'two.txt', bytes: utf8.encode('hello again'), mime: 'text/plain'));
    await a.sendWithFiles(chat, 'Two notes');
    await until(() => bob.got.any((m) => m.urls.length == 2 && m.body.startsWith('Two notes\n')), 'bob gets the files');
    expect((await http.get(Uri.parse(bob.got.last.urls.first))).body, 'hello');

    await a.close();
    await b.close();
    await bob.link.stop();
  }, skip: cert == null, timeout: const Timeout(Duration(seconds: 90)));

  test('two people: ask, agree, write, part', () async {
    ChatClient person(String name) => ChatClient(
          account: '$name@localhost',
          domain: 'agents.localhost',
          store: ChatStore(sqlite3.openInMemory()),
          link: XmppLink(ChatAccount(address: '$name@localhost', password: 'pw-$name'),
              trust: trust(), connect: Wire().connect),
        );
    const alice = 'alice@localhost', bob = 'bob@localhost';
    final a = person('alice');
    await until(() => a.state == LinkState.online, 'alice is online');
    await a.addPerson(bob, name: 'Bob');
    // Asked while he was away: the server tells him when he comes.
    final b = person('bob');
    await until(() => b.asking.contains(alice), 'bob is asked');
    expect(a.person(bob)!.accepted, isFalse);
    await b.addPerson(alice);
    await until(() => a.person(bob)!.accepted && b.person(alice)!.accepted, 'both agreed');
    expect(a.asking, isEmpty);
    expect(a.person(bob)!.title, 'Bob');

    a.send(bob, 'Hello 🎺');
    await until(() => b.unread()[alice] == 1, 'bob gets it');
    await until(() => a.store.messages(bob).first.delivery == Delivery.delivered, 'his app says so');
    b.markRead(alice);
    await until(() => a.store.messages(bob).first.delivery == Delivery.read, 'and that he read it');

    await a.renamePerson(bob, 'Bobby');
    await until(() => a.person(bob)!.title == 'Bobby', 'renamed');
    await a.removePerson(bob);
    await until(() => !(b.person(alice)?.accepted ?? false), 'bob is told');
    expect(a.people, isEmpty);
    await b.removePerson(alice);
    await a.close();
    await b.close();
  }, skip: cert == null, timeout: const Timeout(Duration(seconds: 90)));

  test('a wrong password is refused', () async {
    expect(await XmppLink.check(const ChatAccount(address: 'carol@localhost', password: 'no'), trust: trust()),
        'Wrong address or password.');
    expect(await XmppLink.check(const ChatAccount(address: 'carol@localhost', password: 'pw-carol'), trust: trust()),
        isNull);
  }, skip: cert == null);

  test('a new device is made known to the others', () async {
    ChatClient alice() {
      final client = ChatClient(
        account: 'alice@localhost',
        domain: 'agents.localhost',
        store: ChatStore(sqlite3.openInMemory()),
        link: XmppLink(const ChatAccount(address: 'alice@localhost', password: 'pw-alice'), trust: trust(), connect: Wire().connect),
      );
      addTearDown(client.close);
      return client;
    }

    Set<int> listed(ChatClient c) => {for (final d in c.store.keys.devices('alice@localhost')) if (d.listed) d.id};
    Future<void> until(bool Function() yes) async {
      for (var i = 0; i < 150 && !yes(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(yes(), isTrue);
    }

    final one = alice();
    await until(() => listed(one).contains(one.store.keys.id));
    final two = alice();
    await until(() => two.store.keys.id != null && listed(one).contains(two.store.keys.id));
    await two.leave();
    await until(() => !listed(one).contains(two.store.keys.id));
    expect(listed(one), contains(one.store.keys.id));
  }, skip: cert == null);

  test('notes to oneself reach the other devices, once', () async {
    const me = 'alice@localhost';
    ChatClient device() {
      final client = ChatClient(
        account: me,
        domain: 'agents.localhost',
        store: ChatStore(sqlite3.openInMemory()),
        link: XmppLink(const ChatAccount(address: me, password: 'pw-alice'), trust: trust(), connect: Wire().connect),
      );
      addTearDown(client.close);
      return client;
    }

    bool ready(ChatClient c, ChatClient other) =>
        other.store.keys.id != null && c.store.keys.devices(me).any((d) => d.listed && d.id == other.store.keys.id);
    List<String> notes(ChatClient c) =>
        [for (final m in c.store.messages(me).reversed) if (m.secrecy != Secrecy.unreadable && m.body.startsWith('note')) m.body];
    final one = device(), two = device();
    await until(() => ready(one, two) && ready(two, one), 'they know each other');
    one.send(me, 'note 1');
    await until(() => notes(two).contains('note 1'), 'arrives');
    two.send(me, 'note 2');
    await until(() => notes(one).contains('note 2'), 'and back');
    await Future<void>.delayed(const Duration(seconds: 1)); // for the copies
    for (final c in [one, two]) {
      expect(notes(c), ['note 1', 'note 2']);
      expect(c.store.messages(me).where((m) => m.body.startsWith('note')).every((m) => m.mine && m.secrecy == Secrecy.encrypted), isTrue);
      expect(c.store.messages(me).where((m) => m.secrecy == Secrecy.unreadable), isEmpty);
      expect(c.unread(), isEmpty);
    }
    // Known to the archive, but not to a device that came later.
    final three = device();
    await until(() => three.store.count(me) >= 2, 'fetched');
    expect(notes(three), isEmpty);
  }, skip: cert == null);

  // dev/omemo-echo.sh starts slixmpp-omemo's echo client as bob.
  test('encrypted, with an app that isn\'t ours', () async {
    final db = sqlite3.openInMemory();
    final client = ChatClient(
      account: 'carol@localhost',
      domain: 'agents.localhost',
      store: ChatStore(db),
      link: XmppLink(const ChatAccount(address: 'carol@localhost', password: 'pw-carol'), trust: trust(), connect: Wire().connect),
    );
    addTearDown(client.close);
    const echo = 'bob@localhost';
    List<ChatMessage> heard() => [for (final m in client.store.messages(echo).reversed) if (!m.mine) m];
    Future<void> until(bool Function() yes) async {
      for (var i = 0; i < 200 && !yes(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(yes(), isTrue);
    }

    await until(() => client.store.keys.id != null && client.store.keys.published);
    await client.omemo.look(echo);
    expect(client.encryptsTo(echo), isTrue);
    for (var i = 0; i < 5; i++) {
      client.send(echo, 'Bonjour, été 🎄 $i');
      if (i.isEven) await until(() => heard().length > i);
    }
    await until(() => heard().length >= 5);
    for (final m in heard()) {
      printOnFailure('${m.secrecy} ${m.body}');
      expect(m.secrecy, Secrecy.encrypted);
      expect(m.body, contains('Bonjour, été 🎄'));
    }
    await client.omemo.fetchKeys(echo);
    expect(client.store.keys.devices(echo).where((d) => d.fingerprint.isNotEmpty), isNotEmpty);
  }, skip: Platform.environment['OMEMO_ECHO'] == null);
}
