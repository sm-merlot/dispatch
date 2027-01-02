// Encrypted chats between clients that share a server played by the test.
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Directory;
import 'dart:typed_data';

import 'package:client/calls/calls.dart';
import 'package:client/calls/media.dart';
import 'package:client/calls/note.dart';
import 'package:client/chat/client.dart';
import 'package:client/chat/history_sync.dart';
import 'package:client/chat/own_devices.dart';
import 'package:client/chat/previews.dart';
import 'package:client/chat/picture_menu.dart';
import 'package:client/chat/store.dart';
import 'package:client/files/kept.dart';
import 'package:client/omemo/files.dart';
import 'package:client/omemo/keys.dart';
import 'package:client/ui/pictures.dart' show isFromBefore;
import 'package:client/xmpp/archive.dart';
import 'package:client/xmpp/link.dart';
import 'package:client/xmpp/message.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:client/chat/state.dart';
import 'package:client/ui/encryption_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;
import 'package:sqlite3/sqlite3.dart';

import 'fake_call.dart';

/// Keeps the published items and passes messages on, with copies for the
/// sender's other devices.
class Hub {
  final items = <(String, String), XMLNode>{};
  final ends = <HubLink>[];
  final archive = <(String, XMLNode)>[]; // whose, what
  final log = <String>[];

  /// What accounts say of their devices.
  final devices = <String, Map<String, XMLNode>>{};

  /// And what these want of each other, with the files for it.
  final history = <String, Map<String, XMLNode>>{};
  final files = <String, List<int>>{};
  int _n = 0;

  void publish(String owner, String node, XMLNode content) {
    items[(owner, node)] = content;
    final news = "<message from='$owner' type='headline'><event xmlns='http://jabber.org/protocol/pubsub#event'>"
        "<items node='$node'><item id='current'>${content.toXml()}</item></items></event></message>";
    for (final e in ends) {
      if (e.up) e.listener.onMessage(XMLNode.fromString(news));
    }
  }

  void deliver(HubLink from, Stanza m) {
    final to = bare(m.to!);
    log.add(m.toXml());
    final x = XMLNode.fromString(m.toXml())..attributes['from'] = '${from.address}/x';
    final id = 'a${_n++}';
    for (final who in {to, from.address}) {
      archive.add((who, x..attributes['archive'] = id));
    }
    if (to == from.address) {
      // As Prosody does it: kept as sent and as received, and given to every
      // device both ways, also to the one that wrote it.
      final again = 'a${_n++}';
      archive.add((to, XMLNode.fromString(x.toXml())..attributes['archive'] = again));
      for (final e in ends.where((e) => e.up && e.address == to)) {
        String inner(String id) => x.toXml().replaceFirst('</message>', "<stanza-id xmlns='urn:xmpp:sid:0' by='$to' id='$id'/></message>");
        e.listener.onMessage(XMLNode.fromString("<message from='$to'><sent xmlns='urn:xmpp:carbons:2'>"
            "<forwarded xmlns='urn:xmpp:forward:0'>${inner(id)}</forwarded></sent></message>"));
        e.listener.onMessage(XMLNode.fromString(inner(again)));
      }
      return;
    }
    for (final e in ends.where((e) => e.up && !identical(e, from))) {
      final sid = "<stanza-id xmlns='urn:xmpp:sid:0' by='${e.address}' id='$id'/>";
      final inner = x.toXml().replaceFirst('</message>', '$sid</message>');
      if (e.address == to) {
        e.listener.onMessage(XMLNode.fromString(inner));
      } else if (e.address == from.address) {
        e.listener.onMessage(XMLNode.fromString("<message from='${e.address}'><sent xmlns='urn:xmpp:carbons:2'>"
            "<forwarded xmlns='urn:xmpp:forward:0'>$inner</forwarded></sent></message>"));
      }
    }
  }
}

class HubLink implements ChatLink {
  HubLink(this.hub, this.address, this.roster) {
    hub.ends.add(this);
  }
  final Hub hub;
  final String address;
  final List<String> roster;
  late LinkListener listener;
  bool up = false;

  void online() {
    up = true;
    listener
      ..onState(LinkState.online)
      ..onOnline(resumed: false);
  }

  void offline() {
    up = false;
    listener.onState(LinkState.lost);
  }

  @override
  void start(LinkListener listener) => this.listener = listener;
  @override
  Future<void> stop() async => up = false;
  @override
  void setAway(bool away) {}
  @override
  void wake() {}
  @override
  Future<bool> send(Stanza m) async {
    if (!up) return false;
    if (m.tag == 'message') {
      hub.deliver(this, m);
      scheduleMicrotask(() => listener.onConfirmed(m.id!));
    }
    return true;
  }

  @override
  Future<XMLNode> request(Stanza iq) async {
    if (!up) throw const LinkError('No answer from the server.');
    if (iq.firstTag('query', xmlns: rosterNs) != null) {
      return XMLNode(tag: 'iq', children: [
        XMLNode(tag: 'query', children: [
          for (final r in roster) XMLNode(tag: 'item', attributes: {'jid': r, 'subscription': 'both'}),
        ]),
      ]);
    }
    final pubsub = iq.firstTag('pubsub');
    if (pubsub == null) throw const LinkError('service-unavailable');
    final list = [for (final t in ['publish', 'retract', 'items']) ?pubsub.firstTag(t)].firstOrNull;
    if (list?.attributes['node'] case final String node when node == 'urn:dispatch:devices:0' || node == historyNode) {
      if (iq.to != null) throw const LinkError('forbidden');
      final all = (node == historyNode ? hub.history : hub.devices)[address] ??= {};
      if (node == historyNode && list!.tag != 'items') {
        scheduleMicrotask(() {
          for (final e in hub.ends.where((e) => e.up && e.address == address)) {
            e.listener.onMessage(XMLNode.fromString("<message from='$address' type='headline'><event xmlns='http://jabber.org/protocol/pubsub#event'><items node='$historyNode'/></event></message>"));
          }
        });
      }
      for (final i in list!.findTags('item')) {
        list.tag == 'publish' ? all['${i.attributes['id']}'] = i : all.remove('${i.attributes['id']}');
      }
      return XMLNode(tag: 'iq', children: [XMLNode(tag: 'pubsub', children: [XMLNode(tag: 'items', children: [...all.values])])]);
    }
    if (pubsub.firstTag('publish') case final p?) {
      hub.publish(address, p.attributes['node']! as String, p.firstTag('item')!.children.first);
      return XMLNode(tag: 'iq');
    }
    if (pubsub.firstTag('delete') case final d?) {
      hub.items.remove((address, d.attributes['node']));
      return XMLNode(tag: 'iq');
    }
    final item = hub.items[(iq.to ?? address, pubsub.firstTag('items')!.attributes['node'])];
    if (item == null) throw const LinkError('item-not-found');
    return XMLNode.fromString("<iq><pubsub><items><item id='current'>${item.toXml()}</item></items></pubsub></iq>");
  }

  @override
  Future<ArchivePage> archive({String? jid, String? room, String? after, String? before, DateTime? start, int max = 50}) async {
    var all = [
      for (final (who, m) in hub.archive)
        if (who == address && (jid == null || bare('${m.attributes['from']}') == jid || bare('${m.attributes['to']}') == jid)) m,
    ];
    String id(XMLNode m) => m.attributes['archive']! as String;
    if (after != null) all = all.sublist(all.indexWhere((m) => id(m) == after) + 1);
    if (before != null) all = all.sublist(0, all.indexWhere((m) => id(m) == before));
    final complete = all.length <= max;
    if (!complete) all = after == null ? all.sublist(all.length - max) : all.sublist(0, max);
    return ArchivePage(complete: complete, messages: [
      for (final m in all) ArchivedMessage(id: id(m), at: DateTime.now().toUtc(), message: m),
    ]);
  }

  @override
  Future<int?> maxFileSize() async => null;
  final files = <String, List<int>>{};
  bool refusesFiles = false;
  @override
  Future<String> upload(String name, List<int> bytes, String mime) async {
    if (refusesFiles) throw const LinkError('The server refused the file.');
    files[name] = bytes;
    hub.files['https://files.example.org/$name'] = bytes;
    return 'https://files.example.org/$name';
  }
}

const alice = 'alice@example.org', bob = 'bob@example.org';

class User {
  User(Hub hub, String address, String other, [Database? db, String name = 'Phone']) : db = db ?? sqlite3.openInMemory() {
    link = HubLink(hub, address, [other]);
    client = ChatClient(account: address, domain: 'agents.example.org', store: ChatStore(this.db), link: link, model: () async => name, fetchPreview: (url) async {
      looked.add(url);
      return url.contains('nothing') ? null : LinkPreview(url: url, title: 'Cake & tea', picture: Uint8List.fromList([1, 2]));
    });
  }
  final Database db;
  late final HubLink link;
  late final ChatClient client;

  /// The pages it looked at.
  final looked = <String>[];

  List<ChatMessage> said(String chat) => client.store.messages(chat).reversed.toList();
  List<String> texts(String chat) => [for (final m in said(chat)) m.secrecy == Secrecy.unreadable ? '(unreadable)' : m.body];
}

Future<void> until(bool Function() yes, [String what = '']) async {
  for (var i = 0; i < 1000 && !yes(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(yes(), isTrue, reason: 'never: $what');
}

void main() {
  setUp(() => keptFiles = KeptFiles(() => throw MissingPluginException()));
  late Hub hub;
  late List<User> all;
  setUp(() => (hub, all) = (Hub(), []));
  tearDown(() async {
    for (final u in all) {
      await u.client.close();
    }
  });

  Future<User> user(String address, {Database? db}) async {
    final u = User(hub, address, address == alice ? bob : alice, db);
    all.add(u);
    u.link.online();
    await until(() => u.client.store.keys.id != null && u.client.store.keys.published && listed(hub, address, u), 'published');
    return u;
  }

  group('a new device', () {
    late Directory folder;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('history');
      keptFiles = KeptFiles(() async => folder);
    });
    tearDown(() => folder.deleteSync(recursive: true));

    /// What they fetch comes from the hub.
    void fetches(User u) => u.client.history.fetch = (url) async {
          final at = url.replaceFirst('aesgcm://', 'https://').split('#').first, bytes = hub.files[at];
          if (bytes == null) throw const SealedFileError('gone', gone: true);
          return unsealFile(Uint8List.fromList(bytes), Uri.parse(url).fragment);
        };

    Future<(User, User)> two() async {
      final a = await user(alice), b = await user(bob);
      fetches(a);
      a.client.send(bob, 'the old plan');
      b.client.send(alice, 'agreed');
      await until(() => a.texts(bob).length == 2 && b.texts(alice).length == 2, 'said');
      final fresh = User(hub, alice, bob, null, 'iPad');
      all.add(fresh);
      fetches(fresh);
      fresh.link.online();
      return (a, fresh);
    }

    test('gets the messages once the user says yes, and the files', () async {
      final a = await user(alice);
      final photo = await sealFile(Uint8List.fromList([7, 8, 9])), url = sealedAddress('https://files.example.org/old.png', photo.key);
      a.client.store.addAll([Incoming(chat: bob, mine: false, at: DateTime.utc(2026, 1, 2), id: 'p', body: url, urls: [url], secrecy: Secrecy.encrypted)]);
      await keptFiles.keep(url, photo.bytes);
      final (_, fresh) = await () async {
        fetches(a);
        final b = await user(bob);
        b.client.send(alice, 'agreed');
        await until(() => a.texts(bob).contains('agreed'), 'said');
        final fresh = User(hub, alice, bob, null, 'iPad');
        all.add(fresh);
        fetches(fresh);
        fresh.link.online();
        return (a, fresh);
      }();
      await until(() => a.client.history.asking.isNotEmpty, 'asks');
      expect((a.client.history.asking.single.name, a.client.history.asking.single.id), ('iPad', fresh.client.store.keys.id));
      expect((fresh.client.history.waits, fresh.texts(bob).contains('agreed')), (true, false));
      expect(hub.files, isEmpty, reason: 'nothing leaves before the yes');
      // The new one has a folder of its own, as on another phone.
      await a.client.history.answer(a.client.history.asking.single, yes: true);
      await until(() => fresh.texts(bob).contains('agreed') && !fresh.client.history.waits, 'arrives');
      expect(fresh.said(bob).first.urls, [url]);
      await until(() => a.client.store.historyFilesFor.isEmpty && hub.history[alice]!.isEmpty, 'the list is empty again');
      expect((hub.files.length, a.client.history.asking.length), (2, 0));
      expect(hub.files.values.any((f) => String.fromCharCodes(f).contains('agreed')), false);
    });

    test('files come too, later where data costs', () async {
      final (a, fresh) = await two();
      final photo = await sealFile(Uint8List.fromList([7, 8, 9])), url = sealedAddress('https://files.example.org/old.png', photo.key);
      a.client.store.addAll([Incoming(chat: bob, mine: false, at: DateTime.utc(2026, 1, 2), id: 'p', body: url, urls: [url], secrecy: Secrecy.encrypted)]);
      await keptFiles.keep(url, photo.bytes);
      var costs = true;
      fresh.client.history.metered = () async => costs;
      await until(() => a.client.history.asking.isNotEmpty, 'asks');
      await a.client.history.answer(a.client.history.asking.single, yes: true);
      await until(() => !fresh.client.history.waits && a.client.store.historyFilesFor.isEmpty, 'messages');
      await keptFiles.clear(); // it is another phone
      await fresh.client.history.check();
      expect(await keptFiles.read(url), null);
      costs = false;
      await fresh.client.history.check();
      expect(await keptFiles.read(url), photo.bytes);
      expect(hub.history[alice], isEmpty);
    });

    test('and from then on they fill in what the other misses, once a day', () async {
      final (a, fresh) = await two();
      await until(() => a.client.history.asking.isNotEmpty, 'asks');
      await a.client.history.answer(a.client.history.asking.single, yes: true);
      final ids = (a.client.store.keys.id!, fresh.client.store.keys.id!);
      await until(() => fresh.client.store.historyPeers.contains(ids.$1) && a.client.store.historyPeers.contains(ids.$2), 'each knows the other');
      await until(() => fresh.client.store.levelled(ids.$1) != null && a.client.store.levelled(ids.$2) != null && hub.history[alice]!.isEmpty, 'compared');
      final before = hub.files.length;

      Incoming old(String id, String body, {int month = 3}) => Incoming(chat: bob, mine: false, at: DateTime.utc(2026, month, 2), id: id, body: body, secrecy: Secrecy.encrypted);
      a.client.store.addAll([old('x', 'only on the phone'), old('same', 'on both', month: 4)]);
      fresh.client.store.addAll([old('y', 'only on the iPad'), old('same', 'on both', month: 4)]);
      // Deleted on one device: the other one keeps it.
      fresh.client.store.addAll([old('z', 'not wanted here', month: 5)]);
      a.client.store.addAll([old('z', 'not wanted here', month: 5)]);
      fresh.client.store.forget(bob, fresh.said(bob).firstWhere((m) => m.id == 'z'));
      // Not before a day is over.
      await a.client.history.check();
      expect(hub.files.length, before);
      Future<void> nextDay() async {
        for (final (u, other) in [(a, ids.$2), (fresh, ids.$1)]) {
          u.client.store.setLevelled(other, DateTime.utc(2026));
        }
        await Future.wait([a.client.history.check(), fresh.client.history.check()]);
        await until(() => hub.history[alice]!.isEmpty && a.client.store.levelled(ids.$2)!.year > 2026 && fresh.client.store.levelled(ids.$1)!.year > 2026, 'compared again');
      }

      await nextDay();
      await until(() => fresh.texts(bob).contains('only on the phone') && a.texts(bob).contains('only on the iPad'), 'level');
      expect(fresh.texts(bob), isNot(contains('not wanted here')));
      // Long ones go as a file.
      HistorySync.mostInList = 10;
      addTearDown(() => HistorySync.mostInList = 60000);
      a.client.store.addAll([old('w', 'one more', month: 6)]);
      await nextDay();
      await until(() => fresh.texts(bob).contains('one more'), 'also so');
      HistorySync.mostInList = 60000;
      // The same difference isn't sent every day.
      await nextDay();
      final after = hub.files.length;
      await nextDay();
      expect(hub.files.length, after);
    });

    test('takes nothing from a device that the user did not allow', () async {
      final (a, fresh) = await two();
      await until(() => a.client.history.asking.isNotEmpty, 'asks');
      final me = a.client.store.keys.id!;
      const said = '{"urls":["aesgcm://x"],"until":"2027-01-01T00:00:00Z","months":{},"lacks":[],"peers":[1]}';
      for (final item in ['more-$me-1', 'level-${fresh.client.store.keys.id}-$me']) {
        final sealed = await fresh.client.omemo.sealFor(me, said);
        hub.history[alice]![item] = XMLNode(tag: 'item', attributes: {'id': item}, children: [XMLNode(tag: 'give', children: [sealed])]);
        await a.client.history.check();
      }
      expect((hub.history[alice]!.keys.where((k) => !k.startsWith('ask-')).length, a.client.store.historyPeers.length, hub.files.length), (0, 0, 0));
    });

    test('gets nothing after a no, until it asks anew', () async {
      final (a, fresh) = await two();
      await until(() => a.client.history.asking.isNotEmpty, 'asks');
      await a.client.history.answer(a.client.history.asking.single, yes: false);
      await a.client.history.check();
      expect((a.client.history.asking.length, hub.files.length), (0, 0));
      await fresh.client.history.ask();
      await until(() => a.client.history.asking.isNotEmpty, 'asks again');
    });

    test('without a question where the user chose that', () async {
      final a = await user(alice);
      a.client.store.givesHistory = true;
      final (_, fresh) = (a, null);
      expect(fresh, null);
      final b = await user(bob);
      fetches(a);
      b.client.send(alice, 'agreed');
      await until(() => a.texts(bob).isNotEmpty, 'said');
      final ipad = User(hub, alice, bob);
      all.add(ipad);
      fetches(ipad);
      ipad.link.online();
      await until(() => ipad.texts(bob).contains('agreed'), 'arrives');
      expect(a.client.history.asking, isEmpty);
    });

    test('asks nobody where there is no other', () async {
      final b = await user(bob);
      b.client.send(alice, 'hello');
      final a = await user(alice);
      await until(() => !a.client.history.waits, 'gives up');
      expect(hub.history[alice] ?? const {}, isEmpty);
    });
  });

  test('both ways, on all devices, and nothing readable on the way', () async {
    final a = await user(alice), a2 = await user(alice), b = await user(bob);
    a.client.send(bob, 'Bonjour 🎄 été');
    await until(() => b.said(alice).isNotEmpty && a2.said(bob).isNotEmpty, 'arrives');
    expect(b.texts(alice), ['Bonjour 🎄 été']);
    expect(a2.texts(bob), ['Bonjour 🎄 été']);
    expect(a2.said(bob).single.mine, isTrue);
    for (final m in [a.said(bob).single, a2.said(bob).single, b.said(alice).single]) {
      expect(m.secrecy, Secrecy.encrypted);
    }
    for (var i = 0; i < 5; i++) {
      b.client.send(alice, 'answer $i');
      a2.client.send(bob, 'more $i');
    }
    await until(() => a.said(bob).length == 11 && b.said(alice).length == 11 && a2.said(bob).length == 11, 'all');
    expect({...a.texts(bob)}, {...b.texts(alice)});
    expect(hub.log.join(), isNot(contains('Bonjour')));
    expect(hub.log.join(), isNot(contains('answer')));
  });

  test('the picture bot tells what it can do, and none of it shows', () async {
    const images = 'images@chat.merlot.family';
    final a = User(hub, alice, images), a2 = User(hub, alice, images), b = User(hub, images, alice);
    for (final u in [a, a2, b]) {
      all.add(u);
      u.link.online();
      await until(() => u.client.store.keys.id != null && u.client.store.keys.published && listed(hub, u.client.account, u), 'published');
    }
    Future<XMLNode> asked() async {
      await until(() => hub.log.any((m) => m.contains('<menu')), 'asked');
      return XMLNode.fromString(hub.log.lastWhere((m) => m.contains('<menu')));
    }

    Future<void> answer(String id, String body) async {
      final sealed = await b.client.omemo.seal(alice, body);
      await b.link.send(Stanza.message(to: alice, type: 'chat', id: 'r$id', children: [
        sealed!,
        XMLNode.xmlns(tag: 'menu', xmlns: menuNs, attributes: {'for': id}),
      ]));
    }

    final got = a.client.askPictureMenu(images);
    final question = await asked();
    for (final (tag, ns) in [('private', 'urn:xmpp:carbons:2'), ('no-store', hintsNs), ('no-copy', hintsNs)]) {
      expect(question.firstTag(tag, xmlns: ns), isNotNull, reason: tag);
    }
    a.client.setPictureOptions(images, PictureKind.fresh, const PictureOptions(model: 'old', loras: {'film': 0.5, 'gone': 1}));
    await answer('someone else', '{"ready":true,"models":[]}');
    await answer('${question.attributes['id']}', '{"worker":"M4","ready":true,"models":[{"name":"krea","makes":["new"],"usual":["new"],"loras":[{"name":"film"}]}]}');
    expect(await got, isTrue);
    expect(a.client.pictureMenu(images)!.models.single.name, 'krea');
    expect(a.client.pictureOptions(images, PictureKind.fresh).toJson(), {'loras': {'film': 0.5}});
    expect(hub.log.join(), isNot(contains('krea')));
    // Kept for the next start.
    expect(ChatStore(a.db).pictureMenu(images), contains('krea'));

    // How the user wants to see one goes to the bot, which answers with all.
    hub.log.clear();
    final placed = a.client.placeLora(images, 'film', const LoraPlace(title: 'Reel', hidden: true));
    await answer('${(await asked()).attributes['id']}', '{"ready":false,"models":[{"name":"krea","makes":["new"],"usual":["new"],"loras":[{"name":"film","own":{"title":"Reel","hidden":true}}]}]}');
    expect(await placed, isTrue);
    expect(a.client.pictureMenu(images)!.models.single.loras.single.label, 'Reel');
    expect(a.client.pictureOptions(images, PictureKind.fresh).isEmpty, isTrue);
    expect(hub.log.join(), isNot(contains('Reel')));

    // One is added with how the user wants to see it. The answer comes at once.
    hub.log.clear();
    final added = a.client.addLora(images, 'x', 'https://civitai.com/models/12', const LoraPlace(title: 'Secret', hidden: true));
    await answer('${(await asked()).attributes['id']}', '{"ready":true,"can":["add"],"adding":[{"id":"x","text":"Looking","over":false}],"models":[]}');
    expect(await added, isTrue);
    expect(a.client.pictureMenu(images)!.adding.single, (id: 'x', text: 'Looking', over: false, added: false));
    expect(hub.log.join(), isNot(anyOf(contains('Secret'), contains('civitai'))));

    // And one can be deleted there. The answer is what is left.
    hub.log.clear();
    final deleted = a.client.deleteLora(images, 'film');
    await answer('${(await asked()).attributes['id']}', '{"ready":true,"can":["delete"],"models":[{"name":"krea","makes":["new"],"usual":["new"],"loras":[]}]}');
    expect(await deleted, isTrue);
    expect((a.client.pictureMenu(images)!.models.single.loras.length, a.client.pictureMenu(images)!.deletes), (0, true));
    expect(hub.log.join(), isNot(contains('film')));

    // The keys still work after messages that some devices never read.
    a.client.send(images, 'a cat');
    await until(() => b.texts(alice).contains('a cat') && a2.texts(images).contains('a cat'), 'arrives');
    for (final u in [a, a2]) {
      expect(u.texts(images), ['a cat']);
    }
    expect(b.texts(alice), ['a cat']);
    a.link.offline();
    a.link.online();
    await until(() => a.client.state == LinkState.online);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(a.texts(images), ['a cat']);

    // No answer.
    expect(await a.client.askPictureMenu(images, patience: const Duration(milliseconds: 50)), isFalse);
    a.link.offline();
    expect(await a.client.askPictureMenu(images), isFalse);
  });

  test('calls ring on all devices, and one picks up', () async {
    final a = await user(alice), a2 = await user(alice), b = await user(bob), b2 = await user(bob);
    a.client.send(bob, 'hi');
    await until(() => b.texts(alice).isNotEmpty && b2.texts(alice).isNotEmpty && a2.texts(bob).isNotEmpty, 'all know each other');
    final sounds = <User, List<FakeSound>>{};
    final systems = <User, FakeSystem>{};
    final ringing = <User>{};
    Calls callsOf(User u) {
      final calls = Calls(
        client: u.client,
        media: () {
          final sound = FakeSound();
          (sounds[u] ??= []).add(sound);
          return sound;
        },
        ringer: FakeRinger((on) => on ? ringing.add(u) : ringing.remove(u)),
        system: systems[u] = FakeSystem(),
      );
      addTearDown(calls.dispose);
      return calls;
    }

    final ca = callsOf(a), ca2 = callsOf(a2), cb = callsOf(b), cb2 = callsOf(b2);
    hub.log.clear();
    unawaited(ca.start(bob));
    await until(() => cb.call?.phase == CallPhase.ringing && cb2.call?.phase == CallPhase.ringing && ca.call!.rings, 'rings');
    expect(ringing, {b, b2});
    expect(ca2.call, isNull);
    await cb.pickUp();
    await until(() => ca.call!.phase == CallPhase.connecting && cb2.call!.isOver, 'picked up');
    expect(cb2.call!.why, 'Answered on another device');
    expect(ringing, isEmpty);
    expect((sounds[a]!.single.heard, sounds[b]!.single.heard, sounds[b2]), ('answer', 'offer', null));
    sounds[a]!.single.onState(MediaState.connected);
    sounds[b]!.single.onState(MediaState.connected);
    expect((ca.call!.phase, cb.call!.phase), (CallPhase.talking, CallPhase.talking));

    // On mobile data both sides send less, until one is on Wi-Fi again.
    List<bool> save() => [sounds[a]!.single.saves, sounds[b]!.single.saves];
    expect([...save(), systems[a]!.watching], [false, false, true]);
    systems[a]!.metered.value = true;
    await until(() => save().every((s) => s), 'both save');
    systems[b]!.metered.value = true;
    systems[a]!.metered.value = false;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(save(), [true, true], reason: 'the other still is');
    systems[b]!.metered.value = false;
    await until(() => save().every((s) => !s), 'as usual');

    // Someone who is in a call is busy.
    unawaited(ca2.start(bob));
    await until(() => ca2.call?.why == 'They\'re on another call' && !cb2.busy, 'busy');
    expect(cb.call!.phase, CallPhase.talking);

    ca.end();
    await until(() => cb.call!.isOver, 'hung up');
    expect((ca.call, cb.call!.why), (null, 'Call ended'));
    expect([sounds[a]!.first.closed, sounds[b]!.first.closed], [true, true]);
    expect(systems[a]!.watching, isFalse);

    // Declined on one device, for all.
    unawaited(ca.start(bob));
    await until(() => cb.call?.phase == CallPhase.ringing && cb2.call?.phase == CallPhase.ringing, 'rings again');
    cb2.end();
    await until(() => ca.call!.isOver && cb.call == null, 'declined');
    expect(ca.call!.why, 'Declined');

    // Both of bob's pick up at the same moment: only one stays.
    unawaited(ca.start(bob));
    await until(() => cb.call?.phase == CallPhase.ringing && cb2.call?.phase == CallPhase.ringing, 'rings a third time');
    unawaited(cb.pickUp());
    unawaited(cb2.pickUp());
    await until(() => ca.call!.phase == CallPhase.connecting && [cb, cb2].where((c) => c.busy).length == 1, 'one is left');
    ca.end();
    await until(() => !cb.busy && !cb2.busy, 'over');

    // Between one's own devices.
    unawaited(ca.start(alice));
    await until(() => ca2.call?.phase == CallPhase.ringing, 'the other rings');
    await ca2.pickUp();
    await until(() => ca.call!.phase == CallPhase.connecting, 'and picks up');
    ca2.end();
    await until(() => !ca.busy, 'over');

    // Nothing of it can be read on the way or shows up in a chat.
    expect(hub.log.join(), isNot(contains('offer')));
    const missed = CallNote(CallOutcome.missed), failed = CallNote(CallOutcome.failed), declined = CallNote(CallOutcome.declined);
    await until(() => [a, a2].every((u) => u.texts(bob).length == 5 && u.texts(alice).length == 1), 'a line about each');
    for (final u in [a, a2]) {
      // The busy one was a call of the other device, sent at the same time as others.
      expect([for (final t in u.texts(bob).skip(1)) CallNote.parse(t)!.outcome.name]..sort(), ['declined', 'failed', 'missed', 'talked']);
      expect(u.texts(alice), [failed.message]);
    }
    await until(() => b.texts(alice).length == 5, 'also on their side');
    expect(b.texts(alice), containsAll([missed.message, declined.message]));
    a.link.offline();
    a.link.online();
    await until(() => a.client.state == LinkState.online);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(a.texts(bob), hasLength(5));
    expect(ca.busy, isFalse, reason: 'an old call does not ring');
  });

  test('notes to oneself are on all own devices, once, and encrypted', () async {
    final alone = await user(alice);
    alone.client.send(alice, 'milk');
    await until(() => alone.said(alice).single.delivery == Delivery.sent, 'sent with no other device');
    expect(alone.said(alice).single.secrecy, Secrecy.encrypted);

    final other = await user(alice);
    await until(() => alone.client.store.keys.devices(alice).where((d) => d.listed).length == 2, 'the other is known');
    alone.client.send(alice, 'eggs');
    await until(() => other.texts(alice).contains('eggs'), 'arrives');
    other.client.send(alice, 'bread');
    await until(() => alone.texts(alice).contains('bread'), 'comes back');
    other.link.offline();
    alone.client.send(alice, 'tea');
    await until(() => alone.said(alice).last.delivery == Delivery.sent, 'sent');
    alone.client.delete(alice, alone.said(alice).firstWhere((m) => m.body == 'eggs'));
    other.link.online();
    await until(() => other.texts(alice).contains('tea') && other.said(alice).any((m) => m.retracted), 'caught up');
    expect(alone.texts(alice), ['milk', '', 'bread', 'tea']);
    // Written before that device was there.
    expect({...other.texts(alice)}, {'(unreadable)', '', 'bread', 'tea'});
    expect(other.said(alice), hasLength(4));
    expect(other.said(alice).every((m) => m.mine), isTrue);
    expect(other.client.unread(), isEmpty);
    expect(isFromBefore(other.said(alice).firstWhere((m) => m.secrecy == Secrecy.unreadable), other.client.store.keys.since), isTrue);
    final log = hub.log.join();
    for (final word in ['milk', 'eggs', 'bread', 'tea<']) {
      expect(log, isNot(contains(word)));
    }
  });

  test('what was missed is read later, once, and a new device can\'t read old messages', () async {
    final a = await user(alice), b = await user(bob);
    a.client.send(bob, 'one');
    await until(() => b.said(alice).length == 1, 'one');
    b.link.offline();
    for (var i = 0; i < 4; i++) {
      a.client.send(bob, 'missed $i');
    }
    await until(() => a.client.store.waiting().isEmpty && a.said(bob).length == 5, 'sent');
    b.link.online();
    await until(() => b.said(alice).length == 5, 'caught up');
    expect(b.texts(alice), ['one', 'missed 0', 'missed 1', 'missed 2', 'missed 3']);
    // Again from the archive: it stays as it was read.
    await b.client.loadOlder(alice);
    expect(b.texts(alice), ['one', 'missed 0', 'missed 1', 'missed 2', 'missed 3']);

    final b2 = await user(bob);
    await until(() => b2.said(alice).length == 5, 'the history');
    expect({...b2.texts(alice)}, {'(unreadable)'});
    a.client.send(bob, 'for both');
    await until(() => b2.texts(alice).last == 'for both' && b.texts(alice).last == 'for both', 'both');
    b.client.send(alice, 'thanks');
    await until(() => b2.texts(alice).last == 'thanks', 'the copy');
  });

  test('a device that hides a chat takes nothing of it, until it shows it again', () async {
    final a = await user(alice), b = await user(bob), b2 = await user(bob);
    a.client.send(bob, 'one');
    await until(() => b.said(alice).length == 1 && b2.said(alice).length == 1, 'one');
    b2.client.hide(alice);
    expect((b2.said(alice).length, b2.client.person(alice), b2.client.people.length), (0, null, 0));
    expect(b2.client.hiddenChats.keys, [alice]);
    a.client.send(bob, 'live');
    b.client.send(alice, 'from the other device');
    await until(() => b.said(alice).length == 3 && a.said(bob).length == 3, 'live');
    b2.link.offline();
    a.client.send(bob, 'missed');
    await until(() => b.said(alice).length == 4, 'missed');
    b2.link.online();
    await until(() => b2.client.state == LinkState.online);
    await b2.client.loadOlder(alice);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect((b2.said(alice).length, b2.client.unread().length), (0, 0));
    // Also after a start.
    expect(ChatStore(b2.db).hidden, {alice});
    b2.client.unhide(alice);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    a.client.send(bob, 'again');
    await until(() => b2.said(alice).isNotEmpty, 'again');
    await b2.client.loadOlder(alice);
    expect(b2.texts(alice), ['again']);
    b2.client.send(alice, 'hello');
    await until(() => a.texts(bob).last == 'hello' && b.texts(alice).last == 'hello', 'hello');
  });

  test('two devices that start with the same key are both read', () async {
    final a = await user(alice), a2 = await user(alice), b = await user(bob);
    final bundle = hub.items[(bob, 'eu.siacs.conversations.axolotl.bundles:${b.client.store.keys.id}')]!;
    final prekeys = bundle.firstTag('prekeys')!;
    final one = prekeys.children.first;
    prekeys.children = [one];
    a.client.send(bob, 'first');
    a2.client.send(bob, 'second');
    await until(() => b.said(alice).length == 2, 'both');
    expect({...b.texts(alice)}, {'first', 'second'});
    // Kept for others who took it, but not offered any more.
    final keys = b.client.store.keys;
    final id = int.parse('${one.attributes['preKeyId']}');
    expect(keys.preKeys().map((k) => k.id), isNot(contains(id)));
    expect(await keys.containsPreKey(id), isTrue);
    keys.forgetUsed(DateTime.now().add(const Duration(days: 8)));
    expect(await keys.containsPreKey(id), isFalse);
  });

  test('two that make new keys at once do not give one number to two', () async {
    final u = await user(alice);
    final keys = u.client.store.keys, from = keys.nextPreKey;
    final one = NewKeys.makePreKeys(from, 1), other = NewKeys.makePreKeys(from, 2);
    keys
      ..addPreKeys(one)
      ..addPreKeys(other);
    expect(keys.preKeys().map((k) => k.id), [for (var i = 1; i <= from + 1; i++) i]);
    expect((await keys.loadPreKey(from)).serialize(), one.single);
    expect((await keys.loadPreKey(from + 1)).serialize(), other.last);

    // One from before is not offered any more, and replaced.
    u.db.execute('INSERT INTO omemo_prekeys(id, record) VALUES(?, ?)', [from + 2, other.last]);
    u.db.execute('UPDATE omemo_me SET next_prekey = next_prekey + 1');
    expect(keys.preKeys().map((k) => k.id), isNot(contains(from + 2)));
    expect(keys.preKeys().where((k) => k.id == from + 1), hasLength(1));
  });

  test('keys that were used are replaced', () async {
    final a = await user(alice), b = await user(bob);
    XMLNode bundle() => hub.items[(bob, 'eu.siacs.conversations.axolotl.bundles:${b.client.store.keys.id}')]!;
    Set<String> ids() => {for (final k in bundle().firstTag('prekeys')!.findTags('preKeyPublic')) '${k.attributes['preKeyId']}'};
    final before = ids();
    a.client.send(bob, 'hello');
    await until(() => b.said(alice).isNotEmpty && ids().difference(before).isNotEmpty, 'replaced');
    expect(ids(), hasLength(100));
    expect(before.difference(ids()), hasLength(1));
    // Without bob writing: alice's device knows that its first message arrived.
    await until(() {
      a.client.send(bob, 'again');
      return !hub.log.last.contains('prekey=');
    }, 'the conversation is confirmed');
  });

  test('without encryption on their side it goes out as it is, and says so', () async {
    final a = await user(alice);
    a.client.send(bob, 'hello');
    await until(() => hub.log.isNotEmpty, 'sent');
    expect(hub.log.single, contains('>hello<'));
    expect(a.said(bob).single.secrecy, Secrecy.plain);
  });

  test('never in the clear once it was encrypted', () async {
    final a = await user(alice), b = await user(bob);
    a.client.send(bob, 'one');
    await until(() => b.said(alice).isNotEmpty, 'one');
    b.link.up = false;
    hub.publish(bob, devicesNode, XMLNode.fromString("<list xmlns='$omemoNs'/>"));
    a.client.send(bob, 'secret');
    await until(() => a.said(bob).last.delivery == Delivery.failed, 'refused');
    expect(hub.log.join(), isNot(contains('secret')));
    expect(a.said(bob).last.error, contains('encrypted'));
  });

  test('a new device gets messages at once, until it is switched off', () async {
    final a = await user(alice), b = await user(bob);
    a.client.send(bob, 'one');
    await until(() => b.said(alice).isNotEmpty, 'one');
    final device = a.client.store.keys.devices(bob).single;
    expect(device.fingerprint.replaceAll(' ', ''), hasLength(64));
    expect(device.fingerprint, fingerprintOf(b.client.store.keys.ownKey!));
    expect(a.client.store.keys.added(bob), isEmpty); // the first one is not news

    final b2 = await user(bob);
    await until(() => a.client.store.keys.added(bob).isNotEmpty, 'the new device is noticed');
    a.client.send(bob, 'two');
    await until(() => b.texts(alice).contains('two') && b2.texts(alice).contains('two'), 'two');
    expect(a.client.store.keys.added(bob), hasLength(1)); // told once

    final other = a.client.store.keys.devices(bob).singleWhere((d) => d.id == b2.client.store.keys.id);
    a.client.omemo.allow([other], false);
    expect(a.client.omemo.leftOut(bob).single.id, other.id);
    a.client.send(bob, 'three');
    await until(() => b.texts(alice).contains('three') && b2.said(alice).any((m) => m.secrecy == Secrecy.unreadable), 'three');
    expect(b2.texts(alice), isNot(contains('three')));
    b2.client.send(alice, 'who am I?');
    await until(() => a.texts(bob).contains('who am I?'), 'reads it all the same');
    expect(a.said(bob).last.secrecy, Secrecy.unverified);

    a.client.omemo.allow(a.client.store.keys.devices(bob), false);
    a.client.send(bob, 'four');
    await until(() => a.said(bob).last.delivery == Delivery.failed, 'refused');
    expect(a.said(bob).last.error, contains('switched off'));
    a.client.omemo.allow(a.client.store.keys.devices(bob), true);
    a.client.send(bob, 'five');
    await until(() => b.texts(alice).contains('five') && b2.texts(alice).contains('five'), 'five');
  });

  test('the others are removed at once, and one in use adds itself again', () async {
    final a = await user(alice);
    final a2 = await user(alice), a3 = await user(alice);
    a3.link.offline(); // no longer in use
    List<int> ids() => [for (final d in a.client.store.keys.devices(alice)) if (d.listed) d.id];
    await until(() => ids().length == 3, 'three');
    final [mine, second, third] = [for (final u in [a, a2, a3]) u.client.store.keys.id!];
    await a.client.omemo.removeOwn({second, third});
    await until(() => ids().length == 2, 'the one in use is back');
    expect({...ids()}, {mine, second});
    expect(hub.items.keys.where((k) => k.$2.endsWith(':$third')), isEmpty);
    final b = await user(bob);
    b.client.send(alice, 'still here?');
    await until(() => a2.texts(bob).contains('still here?') && a.texts(bob).contains('still here?'), 'both read it');

    // One that was away when it was removed, too.
    a3.link.online();
    await until(() => ids().length == 3, 'the third is back');
    await until(() => b.client.store.keys.devices(alice).where((d) => d.listed).length == 3, 'bob knows');
    b.client.send(alice, 'and you?');
    await until(() => a3.texts(bob).contains('and you?'), 'reads again');
  });

  test('what was written can be changed and taken back, also offline', () async {
    final a = await user(alice), a2 = await user(alice), b = await user(bob);
    for (final text in ['one', 'two', 'three']) {
      a.client.send(bob, text);
    }
    await until(() => b.said(alice).length == 3 && a2.said(bob).length == 3, 'arrive');
    ChatMessage of(User u, String chat, int i) => u.said(chat)[i];
    a.client.startEdit(bob, of(a, bob, 0));
    a.client.endEdit(bob, 'uno, a secret');
    await until(() => of(b, alice, 0).body == 'uno, a secret' && of(a2, bob, 0).body == 'uno, a secret', 'changed');
    expect(of(b, alice, 0).edited, isTrue);
    expect(of(b, alice, 0).secrecy, Secrecy.encrypted);
    expect(hub.log.join(), isNot(contains('a secret')));
    await until(() => of(a, bob, 0).delivery != Delivery.waiting, 'is said to be out');

    // Without a connection it waits; the last change counts.
    a.link.offline();
    a.client.startEdit(bob, of(a, bob, 1));
    a.client.endEdit(bob, 'dos');
    a.client.delete(bob, of(a, bob, 1));
    a.client.startEdit(bob, of(a, bob, 2));
    a.client.endEdit(bob, 'tres');
    expect(of(a, bob, 1).retracted, isTrue);
    expect(of(a, bob, 1).delivery, Delivery.waiting);
    // One that never went out just goes, or goes out as changed.
    a.client.send(bob, 'four');
    a.client.send(bob, 'five');
    a.client.delete(bob, of(a, bob, 3));
    a.client.startEdit(bob, of(a, bob, 3));
    a.client.endEdit(bob, 'cinco');
    expect(a.texts(bob), ['uno, a secret', '', 'tres', 'cinco']);
    expect(b.texts(alice), ['uno, a secret', 'two', 'three']);
    a.link.online();
    await until(() => b.texts(alice).join('|') == 'uno, a secret||tres|cinco', 'all of it');
    expect(of(b, alice, 1).retracted, isTrue);
    expect(of(b, alice, 3).edited, isFalse);
    await until(() => a.client.store.changes().isEmpty, 'nothing left to send');
    // Only one's own.
    b.client.delete(alice, of(b, alice, 0));
    expect(of(b, alice, 0).retracted, isFalse);
  });

  test('read backwards, a deleted message stays deleted', () {
    final store = ChatStore(sqlite3.openInMemory());
    final at = DateTime.utc(2026);
    store.addOlder(bob, [Incoming(chat: bob, mine: false, at: at.add(const Duration(minutes: 5)), id: 'r', archiveId: '9', retracts: 'm')], complete: false);
    store.addOlder(bob, [Incoming(chat: bob, mine: false, at: at, id: 'm', archiveId: '1', body: 'oops')], complete: true);
    final m = store.messages(bob).single;
    expect((m.retracted, m.body, m.at), (true, '', at));
    store.close();
  });

  test('a picture reaches the contacts, and goes away again', () async {
    final a = await user(alice), b = await user(bob);
    expect(b.client.picture(alice), isNull);
    await until(() => b.client.state == LinkState.online, 'online');
    await a.client.setOwnPicture(Uint8List.fromList([1, 2, 3]));
    await until(() => b.client.picture(alice)?.length == 3, 'seen');
    expect(a.client.picture(alice), [1, 2, 3]);
    await a.client.setOwnPicture(Uint8List.fromList([4]));
    await until(() => b.client.picture(alice)?.length == 1, 'the new one');
    await a.client.setOwnPicture(null);
    await until(() => b.client.picture(alice) == null, 'gone');
    expect(a.client.picture(alice), isNull);
  });

  test('devices have names and say when they were used, to their account only', () async {
    final a = await user(alice), mac = await user(alice);
    await until(() => hub.devices[alice]?.length == 2, 'both');
    final (one, two) = (a.client.store.keys.id!, mac.client.store.keys.id!);
    var all = await mac.client.devices.all();
    expect((all[one]!.name, all[one]!.renamed, DateTime.now().difference(all[one]!.at).inMinutes), ('Phone', false, 0));
    // Named by the other one, and it keeps that name.
    await mac.client.devices.rename(one, all[one]!, ' Kitchen ');
    await OwnDevices(link: a.link, id: () => one, model: () async => 'Phone').used();
    all = await a.client.devices.all();
    expect((all[one]!.name, all[two]!.name), ('Kitchen', 'Phone'));
    await mac.client.omemo.removeOwn({one});
    await mac.client.devices.forget([one]);
    expect((await mac.client.devices.all()).keys, [two]);
    // Not in the list that everyone sees.
    expect(hub.items.values.any((x) => x.toXml().contains('Phone')), isFalse);
  });

  testWidgets('the list of devices', (t) async {
    final (a, mac) = (await t.runAsync(() async {
      final a = await user(alice), mac = await user(alice);
      await until(() => hub.devices[alice]?.length == 2, 'both');
      final id = mac.client.store.keys.id!;
      await OwnDevices(link: mac.link, id: () => id, model: () async => '').rename(
          id, OwnDevice(name: '', renamed: true, at: DateTime.now().toUtc().subtract(const Duration(days: 3, hours: 1))), 'Mac in the kitchen');
      return (a, mac);
    }))!;
    await t.pumpWidget(ProviderScope(
      overrides: [chatProvider.overrideWithValue(a.client)],
      child: const MaterialApp(home: EncryptionScreen.mine()),
    ));
    Future<void> settle() async {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pumpAndSettle();
    }

    await settle();
    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('This device'), findsOneWidget);
    expect(find.text('Last used 3 d ago'), findsOneWidget);
    await t.tap(find.text('Phone'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'My Pixel');
    await t.tap(find.text('Save'));
    await settle();
    expect(find.text('My Pixel'), findsOneWidget);
    await t.tap(find.text('Remove'));
    await t.pumpAndSettle();
    expect(find.text('Remove Mac in the kitchen?'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Remove'));
    await settle();
    expect(hub.devices[alice]!.keys, isNot(contains('${mac.client.store.keys.id}')));
    await t.pumpWidget(const SizedBox());
  });

  test('a link goes with its preview, encrypted, until that is taken away', () async {
    final a = await user(alice), b = await user(bob);
    const cake = 'https://example.org/cake';
    ChatMessage last(User u, String chat) => u.said(chat).last;
    String? seen(User u, String chat) => u.client.previewOf(chat, last(u, chat))?.title;
    a.client.send(bob, 'hi');
    await until(() => b.texts(alice).length == 1, 'first');
    Future<void> write(String text) async {
      a.client.lookAt(bob, text);
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }

    await write('See $cake.');
    expect((a.looked.single, a.client.newPreview(bob)?.site), (cake, 'example.org'));
    a.client.send(bob, 'See $cake.');
    expect(a.client.newPreview(bob), isNull);
    await until(() => b.texts(alice).length == 2, 'second');
    expect((seen(a, bob), seen(b, alice), last(b, alice).edited), ('Cake & tea', 'Cake & tea', false));
    expect(b.looked, isEmpty);
    // By the one who got it: only there.
    b.client.removePreview(alice, last(b, alice));
    expect((seen(a, bob), seen(b, alice)), ('Cake & tea', null));
    // By the one who sent it: for both. Nothing was edited.
    await write('And $cake');
    a.client.send(bob, 'And $cake');
    await until(() => b.texts(alice).length == 3 && seen(b, alice) != null, 'third');
    a.client.removePreview(bob, last(a, bob));
    expect(seen(a, bob), isNull);
    await until(() => seen(b, alice) == null, 'gone there');
    expect((last(a, bob).edited, last(b, alice).edited, last(b, alice).body), (false, false, 'And $cake'));
    // Not wanted before it is sent, a page that says nothing, and switched off.
    await write('Or $cake');
    a.client.dropPreview(bob);
    a.client.lookAt(bob, 'Or $cake!');
    expect(a.client.newPreview(bob), isNull);
    await write('https://nothing.example.org');
    expect(a.client.newPreview(bob), isNull);
    a.client.setPreviews(false);
    final looked = a.looked.length;
    await write('https://other.example.org');
    // Agents get no preview: theirs are not encrypted.
    a.client.setPreviews(true);
    a.client.lookAt('home@agents.example.org', cake);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    expect(a.looked.length, looked);
  });

  test('read backwards, a preview that was taken away stays away', () {
    final store = ChatStore(sqlite3.openInMemory());
    final at = DateTime.utc(2026);
    const json = '{"url":"https://a.example.org","title":"A"}';
    Incoming m(String id, String archive, int s, {String? replaces, String? preview, String body = 'https://a.example.org'}) => Incoming(
        chat: bob, mine: false, at: at.add(Duration(seconds: s)), id: id, archiveId: archive, body: body, replaces: replaces, preview: preview);
    store.addOlder(bob, [m('2', '12', 2, replaces: '1')], complete: false);
    store.addOlder(bob, [m('1', '11', 1, preview: json), m('0', '10', 0, preview: json)], complete: true);
    expect((store.preview(bob, '1', mine: false), store.preview(bob, '0', mine: false)), ('', json));
    expect([for (final m in store.messages(bob)) m.edited], [false, false]);
    store.addAll([Incoming(chat: bob, mine: false, at: at, id: '3', retracts: '0')]);
    expect(store.preview(bob, '0', mine: false), isNull);
    store.close();
  });

  test('in a group nobody can change what someone else wrote', () {
    final store = ChatStore(sqlite3.openInMemory());
    const room = 'r@groups.example.org';
    Incoming by(String who, {String? id, String body = '', String? replaces, String? retracts, String? reactsTo}) => Incoming(
        chat: room, mine: false, sender: who, at: DateTime.utc(2026), id: id, body: body,
        replaces: replaces, retracts: retracts, reactsTo: reactsTo, reactions: [if (reactsTo != null) '👍']);
    store.addAll([
      by(bob, id: '1', body: 'mine'),
      by(alice, id: '2', retracts: '1'),
      by(alice, id: '3', body: 'forged', replaces: '1'),
      by(alice, id: '4', reactsTo: '1'),
      by(bob, id: '5', reactsTo: '1'),
    ]);
    final m = store.messages(room).singleWhere((m) => m.id == '1');
    expect((m.body, m.edited, m.retracted, m.reactions.length), ('mine', false, false, 2));
    store.addAll([by(bob, id: '6', body: 'mine, better', replaces: '1')]);
    expect(store.messages(room).singleWhere((m) => m.id == '1').body, 'mine, better');
    store.close();
  });

  test('messages are found by what they say, newest first', () {
    final store = ChatStore(sqlite3.openInMemory());
    void add(String chat, String id, String body, {List<String> urls = const []}) => store.addAll([
          Incoming(chat: chat, mine: false, at: DateTime.utc(2026, 1, int.parse(id)), id: id, body: body, urls: urls),
        ]);
    add(bob, '1', 'Été à la plage');
    add(bob, '2', 'nothing');
    add('home@agents.example.org', '3', 'the plage of an agent');
    add(bob, '4', 'PLAGE?');
    add(bob, '5', 'https://x.org/plage.png', urls: ['https://x.org/plage.png']);
    expect([for (final f in store.search('plage', {bob})) f.message.id], ['4', '1']);
    expect(store.search('été', {bob}).single.message.id, '1');
    store.close();
  });

  test('a conversation whose keys were lost starts again', () async {
    final a = await user(alice), b = await user(bob);
    a.client.send(bob, 'one');
    await until(() => b.said(alice).isNotEmpty, 'one');
    b.client.send(alice, 'two');
    await until(() => a.said(bob).length == 2, 'two');
    b.db.execute('DELETE FROM omemo_sessions');
    a.client.send(bob, 'three');
    await until(() => b.said(alice).length == 3, 'three');
    expect(b.texts(alice).last, '(unreadable)');
    await until(() {
      a.client.send(bob, 'four');
      return b.texts(alice).contains('four');
    }, 'healed');
  });

  test('an app that takes us off its list is told again', () async {
    final a = await user(alice);
    hub.publish(alice, devicesNode, XMLNode.fromString("<list xmlns='$omemoNs'><device id='7'/></list>"));
    await until(() => listed(hub, alice, a), 'listed again');
    expect(hub.items[(alice, devicesNode)]!.toXml(), contains("'7'"));
    await a.client.leave();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(listed(hub, alice, a), isFalse);
    await a.client.close();
    await a.client.close(); // by the background reader, and whoever made it
  });

  test('the result of a game goes with a picture, or alone when that fails', () async {
    final a = await user(alice), b = await user(bob);
    await a.client.sendResult(bob, 'Daily word 7: 2/6', Uint8List.fromList([1, 2, 3]), play: 'solo: daily', instead: '\n🟩');
    await until(() => b.said(alice).length == 2, 'both');
    expect(b.said(alice).first.body, 'Daily word 7: 2/6\nsolo: daily');
    expect((isSealedFile(b.said(alice).last.urls.single), fileName(b.said(alice).last.body)), (true, 'result.png'));
    a.link.refusesFiles = true;
    await a.client.sendResult(bob, 'Daily word 8: 3/6', Uint8List.fromList([1, 2, 3]), play: 'solo: daily', instead: '\n🟩');
    await until(() => b.said(alice).length == 3, 'the text');
    expect(b.said(alice).last.body, 'Daily word 8: 3/6\n🟩\nsolo: daily');
  });

  test('files go up encrypted, each in its own message', () async {
    final a = await user(alice), b = await user(bob);
    await a.client.omemo.look(bob);
    final bytes = Uint8List.fromList(utf8.encode('a picture, more or less'));
    a.client.attach(bob, Attachment(name: 'Holiday at the lake.PNG', bytes: bytes, mime: 'image/png'));
    await a.client.sendWithFiles(bob, 'Look!');
    await until(() => b.said(alice).length == 2, 'both');
    final [text, file] = b.said(alice);
    expect(text.body, 'Look!');
    expect(file.urls.single, file.body);
    expect(file.body, matches(RegExp(r'^aesgcm://files\.example\.org/[A-Za-z0-9_-]{150}\.png#[0-9a-f]{88}$')));
    expect(fileName(file.body), 'Holiday at the lake.PNG');
    final up = a.link.files.values.single;
    expect(utf8.decode(up, allowMalformed: true), isNot(contains('picture')));
    expect(a.link.files.keys.single, isNot(contains('Holiday')));
    expect(await unsealFile(Uint8List.fromList(up), Uri.parse(file.body).fragment), bytes);
    up[0] ^= 1;
    expect(unsealFile(Uint8List.fromList(up), Uri.parse(file.body).fragment), throwsA(isA<SealedFileError>()));
  });

  test('the name of an encrypted file is encrypted too', () {
    final key = 'ab' * 12 + 'cd' * 32;
    String at(String name, [String? k]) => 'aesgcm://files.example.org/1/$name#${k ?? key}';
    String there(String name, String end) => fileName(at(sealName(name, key, end)));
    expect(there('Grüße & mehr.PDF', '.pdf'), 'Grüße & mehr.PDF');
    expect(there('notes', ''), 'notes');
    expect(there('cut.sticker.png', '.sticker.png'), 'cut.sticker.png');
    expect(there('.zip', '.zip'), '.zip');
    // The length says nothing, and a long name keeps its end.
    expect(sealName('a.zip', key, '.zip').length, sealName('${'long ' * 40}.zip', key, '.zip').length);
    expect(there('${'ü' * 200}.zip', '.zip'), '${'ü' * 46}.zip');
    // Nothing in it can hide how it ends, or lead to another folder.
    expect(there('a\u202egpj\n.exe', '.exe'), 'agpj.exe');
    expect(there('../../a.zip', '.zip'), '.._.._a.zip');

    // The wrong key, a changed name or end, and names from elsewhere.
    final sealed = sealName('a.zip', key, '.zip');
    final other = '${sealed[0] == 'A' ? 'B' : 'A'}${sealed.substring(1)}';
    for (final (name, k) in [(sealed, 'ef' * 44), (sealed, ''), (other, key), (sealed.replaceFirst('.zip', '.png'), key), ('0b1c-22.zip', key), ('${'A' * 150}.zip', key)]) {
      expect(fileName(at(name, k)), name);
    }
    // Some servers write the address their own way, and some apps a longer key.
    expect(fileName(at(sealed.replaceAll('_', '%5f').replaceAll('-', '%2D'))), 'a.zip');
    expect(fileName(at(sealed, 'ab' * 16 + 'cd' * 32)), 'a.zip');
    expect(fileName('https://files.example.org/1/My%20file.pdf'), 'My file.pdf');
  });

  test('a marked area goes up encrypted, and its address behind the prompt', () async {
    final a = await user(alice), b = await user(bob);
    await a.client.omemo.look(bob);
    final mask = Uint8List.fromList(utf8.encode('white here, black there'));
    a.client.send(bob, 'A photo');
    await until(() => a.said(bob).isNotEmpty, 'one');
    a.client
      ..answerTo(bob, a.said(bob).single)
      ..mark(bob, mask);
    await a.client.sendWithFiles(bob, 'a red hat --seed 4');
    await until(() => b.said(alice).length == 2, 'both');
    final m = b.said(alice).last;
    expect((m.urls.length, m.quote?.text, a.client.marked(bob), a.client.answering(bob)), (0, 'A photo', null, null));
    final p = PicturePrompt.parse(m.body);
    expect([p.prompt, ...p.names, ...p.words()], ['a red hat', 'seed', 'mask', 'seed 4']);
    expect(await unsealFile(Uint8List.fromList(a.link.files.values.single), Uri.parse(p.mask!).fragment), mask);
    expect(quotable(m), 'a red hat --seed 4');

    // Of the first attached picture, and gone with it.
    final one = Attachment(name: 'a.png', bytes: mask, mime: 'image/png'), two = Attachment(name: 'b.png', bytes: mask, mime: 'image/png');
    a.client..attach(bob, one)..attach(bob, two)..mark(bob, mask);
    a.client.detach(bob, two);
    expect((a.client.toMark(bob), a.client.marked(bob)), (one, mask));
    a.client.detach(bob, one);
    expect(a.client.marked(bob), isNull);
  });

  test('an attached picture goes by itself, with an order that answers it', () async {
    final a = await user(alice), b = await user(bob);
    await a.client.omemo.look(bob);
    final bytes = Uint8List.fromList(utf8.encode('a picture'));
    final one = Attachment(name: 'a.png', bytes: bytes, mime: 'image/png'), two = Attachment(name: 'b.png', bytes: bytes, mime: 'image/png');
    a.client..attach(bob, one)..attach(bob, two)..mark(bob, bytes);
    a.client.drafts[bob] = 'half a thought';
    final sending = a.client.sendPicture(bob, one);
    expect(await a.client.sendPicture(bob, two), isNull);
    a.client.upscale(bob, (await sending)!, 2);
    await until(() => b.said(alice).length == 2, 'both');
    final [picture, order] = b.said(alice);
    expect(await unsealFile(Uint8List.fromList(a.link.files.values.single), Uri.parse(picture.urls.single).fragment), bytes);
    expect((order.body, order.quote?.id, order.quote?.mine), ('upscale 2x', picture.id, false));
    expect((a.client.attached(bob).single, a.client.marked(bob), a.client.drafts[bob]), (two, null, 'half a thought'));
  });

  test('a quote is inside the encrypted text', () async {
    final a = await user(alice), b = await user(bob);
    a.client.send(bob, 'Lunch at noon?');
    await until(() => b.said(alice).isNotEmpty, 'one');
    b.client.answerTo(alice, b.said(alice).single);
    b.client.send(alice, 'Yes!');
    await until(() => a.said(bob).length == 2, 'the answer');
    final m = a.said(bob).last;
    expect((m.body, m.quote?.text, m.quote?.mine), ('Yes!', 'Lunch at noon?', true));
    expect(hub.log.join(), isNot(contains('Lunch')));
  });

  test('an answer to the picture bot says where the picture is, only inside the encrypted text', () async {
    const images = 'images@chat.merlot.family';
    final a = User(hub, alice, images), b = User(hub, images, alice);
    for (final u in [a, b]) {
      all.add(u);
      u.link.online();
      await until(() => u.client.store.keys.id != null && u.client.store.keys.published && listed(hub, u.client.account, u), 'published');
    }
    String at(String name) => 'aesgcm://f.example.org/$name.png#${name}key';
    final t = DateTime.utc(2026, 12, 1);
    a.client.store.addAll([
      for (final (i, (id, body, mine)) in [
        ('p1', 'a cat', true),
        ('s1', 'Done with krea in 9 s, seed 1', false),
        ('b1', at('cat'), false),
        ('p2', 'a dog', true),
        ('s2', 'Failed: no', false),
        ('s3', 'Done with krea in 8 s, seed 2', false),
        ('b3', at('dog'), false),
      ].indexed)
        Incoming(chat: images, mine: mine, at: t.add(Duration(minutes: i)), id: id, body: body,
            urls: [if (body.startsWith('aesgcm')) body], secrecy: Secrecy.encrypted),
    ]);
    Future<String> answer(String id) async {
      final before = b.said(alice).length;
      a.client.answerTo(images, a.said(images).firstWhere((m) => m.id == id));
      a.client.send(images, 'with a hat');
      await until(() => b.said(alice).length > before, 'answer to $id');
      final m = b.said(alice).last;
      expect(m.body, 'with a hat');
      expect(m.quote!.id, id);
      expect(m.quote!.text, isNot(contains('aesgcm')));
      final sent = XMLNode.fromString(hub.log.lastWhere((x) => x.contains('urn:xmpp:reply:0')));
      return sent.firstTag('fallback')!.firstTag('body')!.attributes['end'] as String;
    }

    int length(String quoted) => quoted.runes.length;
    expect(await answer('b1'), '${length('> 📷 Photo\n> ${at('cat')}\n')}');
    expect(await answer('s1'), '${length('> Done with krea in 9 s, seed 1\n> ${at('cat')}\n')}');
    expect(await answer('s3'), '${length('> Done with krea in 8 s, seed 2\n> ${at('dog')}\n')}');
    expect(await answer('s2'), '${length('> Failed: no\n')}');
    expect(hub.log.join(), isNot(contains('catkey')));
    expect(hub.log.join(), isNot(contains('aesgcm')));
  });
}

bool listed(Hub hub, String address, User u) =>
    (hub.items[(address, devicesNode)]?.findTags('device') ?? []).any((d) => d.attributes['id'] == '${u.client.store.keys.id}');
