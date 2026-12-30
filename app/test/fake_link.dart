import 'package:client/xmpp/archive.dart';
import 'package:client/xmpp/link.dart';
import 'package:client/xmpp/message.dart' show clearNs;
import 'package:client/xmpp/message.dart' show devicesNode, nickNs, omemoNs, themesNode;
import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;

typedef Pages = Future<ArchivePage> Function({String? jid, String? after, String? before});

/// A connection the test plays the server of.
class FakeLink implements ChatLink {
  late LinkListener listener;
  final sent = <Stanza>[];

  /// The connection is gone, but the client hasn't been told.
  bool down = false;

  /// The devices contacts say they use, for encryption.
  final devices = <String, List<int>>{};

  /// Each contact's picture, in base64.
  final pictures = <String, String>{};

  /// What people call themselves, and what this account said it is called.
  final names = <String, String>{};
  Pages pages = ({jid, after, before}) async => const ArchivePage(messages: [], complete: true);

  void online({bool resumed = false}) {
    listener
      ..onState(LinkState.online)
      ..onOnline(resumed: resumed);
  }

  void receive(String xml) => listener.onMessage(XMLNode.fromString(xml));

  @override
  void start(LinkListener listener) => this.listener = listener;
  @override
  Future<void> stop() async {}
  @override
  void wake() {}
  @override
  Future<bool> send(Stanza message) async {
    if (down) return false;
    sent.add(message);
    return true;
  }
  /// The devices registered for notifications, and removed.
  final notified = <Map<String, String>>[];
  bool refusesDevices = false;

  /// The server's block list.
  final blocked = <String>{};

  /// False: anyone's chat server, without our modules.
  bool knowsDispatch = true;

  /// Who says that this server, any other one, can send notifications.
  String? pushes;

  /// What such a server was told, and the devices registered where it sends to.
  final pushesTo = <String>[];
  final gated = <Map<String, String>>[];

  /// The chats that were cleared. Null: this server can't.
  List<XMLNode>? clears;

  /// How the server's mod_accounts answers its admin, and what it was asked.
  /// Null: the user isn't one.
  String Function(XMLNode asked)? accounts;
  final asked = <String>[];

  /// The contact list, as attributes of its items.
  final roster = <String, Map<String, String>>{};

  XMLNode _changed(XMLNode query) {
    final item = query.firstTag('item');
    if (item == null) {
      return XMLNode(tag: 'iq', children: [
        XMLNode(tag: 'query', children: [
          for (final MapEntry(:key, :value) in roster.entries) XMLNode(tag: 'item', attributes: {'jid': key, ...value}),
        ]),
      ]);
    }
    final {'jid': jid as String} = item.attributes;
    final now = {'subscription': 'none', ...?roster[jid], for (final e in item.attributes.entries) e.key: '${e.value}'}..remove('jid');
    now['subscription'] == 'remove' ? roster.remove(jid) : roster[jid] = now;
    listener.onContact(XMLNode(tag: 'item', attributes: {'jid': jid, ...now}));
    return XMLNode(tag: 'iq');
  }

  bool? away;
  @override
  void setAway(bool away) => this.away = away;

  /// The groups, at groups.example.org. Null: this server has none.
  Map<String, ({String name, Map<String, String> members})>? rooms;

  /// Their pictures: a hash and the picture in base64. Null: they can't have any.
  Map<String, (String, String)>? roomPictures;

  XMLNode? _room(Stanza iq) {
    final rooms = this.rooms;
    if (rooms == null) return null;
    XMLNode reply(String xml) => XMLNode.fromString("<iq type='result'>$xml</iq>");
    if (iq.firstTag('query', xmlns: 'http://jabber.org/protocol/disco#items') != null) {
      return reply("<query><item jid='groups.example.org'/></query>");
    }
    if (iq.firstTag('query', xmlns: 'http://jabber.org/protocol/disco#info') != null) {
      final hash = roomPictures?[iq.to]?.$1;
      return reply("<query><identity category='conference' type='text' name='${rooms[iq.to]?.name ?? 'Rooms'}'/>"
          "${roomPictures == null ? '' : "<feature var='vcard-temp'/>"}"
          "<x xmlns='jabber:x:data'>${hash == null ? '' : "<field var='muc#roominfo_avatarhash'><value>$hash</value></field>"}</x></query>");
    }
    if (iq.firstTag('vCard', xmlns: 'vcard-temp') case final card? when roomPictures != null) {
      if (iq.type == 'set') {
        final data = card.firstTag('PHOTO')?.firstTag('BINVAL')?.innerText();
        data == null ? roomPictures!.remove(iq.to) : roomPictures![iq.to!] = ('set', data);
      }
      return reply("<vCard xmlns='vcard-temp'>${switch (roomPictures![iq.to]) { null => '', final p => '<PHOTO><BINVAL>${p.$2}</BINVAL></PHOTO>' }}</vCard>");
    }
    if (iq.firstTag('pubsub')?.firstTag('items')?.attributes['node'] == 'urn:xmpp:bookmarks:1') {
      return reply("<pubsub><items>${[
        for (final r in rooms.entries)
          "<item id='${r.key}'><conference xmlns='urn:xmpp:bookmarks:1' name='${r.value.name}'/></item>",
      ].join()}</items></pubsub>");
    }
    // Whoever sets up a room that isn't there makes it.
    if (iq.firstTag('query', xmlns: 'http://jabber.org/protocol/muc#owner')?.firstTag('x') case final form? when !rooms.containsKey(iq.to)) {
      final name = form.findTags('field').firstWhere((f) => f.attributes['var'] == 'muc#roomconfig_roomname').firstTag('value')!.innerText();
      rooms[iq.to!] = (name: name, members: {'me@example.org': 'owner'});
      return reply('');
    }
    // The list of groups is that of the rooms.
    if (iq.firstTag('pubsub')?.firstTag('publish')?.attributes['node'] == 'urn:xmpp:bookmarks:1') return reply('');
    final asked = iq.firstTag('query', xmlns: 'http://jabber.org/protocol/muc#admin')?.firstTag('item');
    final room = rooms[iq.to];
    if (asked == null || room == null) return null;
    if (iq.type == 'set') {
      final {'jid': jid as String, 'affiliation': now as String} = asked.attributes;
      now == 'none' ? room.members.remove(jid) : room.members[jid] = now;
      return reply('');
    }
    return reply("<query>${[
      for (final m in room.members.entries)
        if (m.value == asked.attributes['affiliation']) "<item jid='${m.key}' affiliation='${m.value}'/>",
    ].join()}</query>");
  }

  bool hasMap = false;

  /// The server's keys for GIPHY, by platform.
  Map<String, String> gifKeys = {};

  /// The themes the account has on the server.
  String? themes;
  int themesPut = 0;
  bool themesPrivate = false;

  /// Another device changed them.
  void changeThemes(String now) {
    themes = now;
    receive("<message from='me@example.org' to='me@example.org/a' type='headline'><event xmlns='http://jabber.org/protocol/pubsub#event'><items node='$themesNode'><item id='current'/></items></event></message>");
  }

  /// Whom the requests were for.
  final askedOf = <String?>[];

  @override
  Future<XMLNode> request(Stanza iq) async {
    askedOf.add(iq.to);
    if (_room(iq) case final reply?) return reply;
    if (iq.firstTag('query', xmlns: 'jabber:iq:roster') case final query?) return _changed(query);
    if (iq.firstTag('device', xmlns: 'urn:dispatch:push:0') case final device?) {
      if (iq.to == 'dispatch-push.merlot.family') {
        gated.add({...device.attributes.cast<String, String>()}..remove('xmlns'));
        return XMLNode.fromString("<iq type='result'><node xmlns='urn:dispatch:push:0' node='p-1'/></iq>");
      }
      if (!knowsDispatch) throw const LinkError('service-unavailable');
      if (refusesDevices) throw const LinkError('internal-server-error');
      notified.add({...device.attributes.cast<String, String>()}..remove('xmlns'));
      return XMLNode(tag: 'iq');
    }
    if (iq.children.firstOrNull case final set? when set.attributes['xmlns'] == 'urn:xmpp:push:0') {
      pushesTo.add('${set.tag} ${set.attributes['jid']} ${set.attributes['node']}');
      return XMLNode(tag: 'iq');
    }
    if (iq.firstTag('query', xmlns: 'http://jabber.org/protocol/disco#info') != null && pushes != null && iq.to == pushes) {
      return XMLNode.fromString("<iq type='result'><query xmlns='http://jabber.org/protocol/disco#info'><feature var='urn:xmpp:push:0'/></query></iq>");
    }
    if (iq.children.firstOrNull case final what? when what.attributes['xmlns'] == 'urn:xmpp:blocking') {
      for (final i in what.findTags('item')) {
        what.tag == 'block' ? blocked.add('${i.attributes['jid']}') : blocked.remove('${i.attributes['jid']}');
      }
      return XMLNode(tag: 'iq', children: [
        XMLNode(tag: 'blocklist', children: [for (final b in blocked) XMLNode(tag: 'item', attributes: {'jid': b})]),
      ]);
    }
    if (iq.firstTag('clear', xmlns: clearNs) case final clear?) {
      final clears = this.clears;
      if (clears == null) throw const LinkError('service-unavailable');
      clears.add(clear);
      receive("<message from='me@example.org' to='me@example.org' type='chat'><cleared xmlns='$clearNs' "
          "with='${clear.attributes['with']}' stamp='${DateTime.now().toUtc().toIso8601String()}'/></message>");
      return XMLNode(tag: 'iq');
    }
    if (iq.children.firstOrNull case final asked? when asked.attributes['xmlns'] == 'urn:merlot:accounts:0') {
      final accounts = this.accounts;
      if (accounts == null) throw const LinkError('forbidden');
      this.asked.add([asked.tag, ...asked.attributes.values.skip(1)].join(' '));
      return XMLNode.fromString("<iq type='result'>${accounts(asked)}</iq>");
    }
    if (iq.firstTag('services', xmlns: 'urn:xmpp:extdisco:2')?.attributes['type'] == 'gifs') {
      return XMLNode.fromString("<iq type='result'><services xmlns='urn:xmpp:extdisco:2'>"
          "${[for (final MapEntry(:key, :value) in gifKeys.entries) "<service type='gifs' host='api.giphy.com' username='$key' password='$value'/>"].join()}</services></iq>");
    }
    if (iq.firstTag('services', xmlns: 'urn:xmpp:extdisco:2') != null && hasMap) {
      return XMLNode.fromString("<iq type='result'><services xmlns='urn:xmpp:extdisco:2'>"
          "<service type='tiles' host='map.example.org' port='443' username='17' password='pw'/></services></iq>");
    }
    if (iq.firstTag('pubsub')?.firstTag('publish') case final publish? when publish.attributes['node'] == themesNode) {
      if (down) throw const LinkError('No answer from the server.');
      themesPrivate = iq.toXml().contains('whitelist');
      themes = publish.firstTag('item')!.firstTag('note')!.innerText();
      themesPut++;
      return XMLNode(tag: 'iq');
    }
    if (iq.firstTag('pubsub')?.firstTag('items')?.attributes['node'] == themesNode) {
      if (down) throw const LinkError('No answer from the server.');
      if (themes == null) throw const LinkError('item-not-found');
      return XMLNode(tag: 'iq', children: [
        XMLNode(tag: 'pubsub', children: [
          XMLNode(tag: 'items', children: [XMLNode(tag: 'item', children: [XMLNode(tag: 'note', text: themes)])]),
        ]),
      ]);
    }
    // The account's own devices: this server doesn't answer.
    if (iq.firstTag('pubsub')?.firstTag('publish') case final publish? when publish.attributes['node'] == nickNs) {
      names[''] = publish.firstTag('item')!.firstTag('nick')!.innerText();
      return XMLNode(tag: 'iq');
    }
    if (iq.to == null) throw const LinkError('No answer from the server.');
    final wants = iq.firstTag('pubsub')?.firstTag('items')?.attributes['node'];
    if (devices[iq.to] case final ids? when wants == devicesNode) {
      return XMLNode.fromString("<iq type='result'><pubsub><items><item><list xmlns='$omemoNs'>"
          "${[for (final id in ids) "<device id='$id'/>"].join()}</list></item></items></pubsub></iq>");
    }
    if (wants == nickNs && names.containsKey(iq.to)) {
      return XMLNode.fromString("<iq type='result'><pubsub><items><item id='current'><nick xmlns='$nickNs'>${names[iq.to]}</nick></item></items></pubsub></iq>");
    }
    final png = wants == nickNs ? null : pictures[iq.to];
    if (png == null) throw const LinkError('item-not-found');
    final node = iq.firstTag('pubsub')!.firstTag('items')!.attributes['node'];
    return XMLNode.fromString("<iq type='result'><pubsub><items><item id='${png.hashCode}'>"
        "${node == 'urn:xmpp:avatar:data#plain' ? '<data>$png</data>' : '<metadata/>'}</item></items></pubsub></iq>");
  }
  @override
  Future<ArchivePage> archive({String? jid, String? room, String? after, String? before, DateTime? start, int max = 50}) =>
      room != null ? Future.value(archived(after == null ? roomMessages : const [])) : pages(jid: jid, after: after, before: before);

  /// What is in the archives of the groups.
  List<(String, String)> roomMessages = const [];

  /// Files it refuses.
  final refuses = <String>{};
  final uploaded = <String>[];
  @override
  Future<int?> maxFileSize() async => 1024 * 1024;
  @override
  Future<String> upload(String name, List<int> bytes, String mime) async {
    if (refuses.contains(name)) throw const LinkError('The server refused the file.');
    uploaded.add(name);
    return 'https://files.example.org/1/$name';
  }
}

ArchivePage archived(List<(String xml, String id)> messages, {bool complete = true}) => ArchivePage(
      messages: [
        for (final (i, (xml, id)) in messages.indexed)
          ArchivedMessage(id: id, at: DateTime.utc(2026, 12, 1, 12, i), message: XMLNode.fromString(xml)),
      ],
      complete: complete,
    );
