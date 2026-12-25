import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;
import 'package:uuid/uuid.dart';

import '../xmpp/archive.dart';
import '../xmpp/link.dart';
import '../xmpp/message.dart';
import 'store.dart';

const _muc = 'http://jabber.org/protocol/muc';
const _pubsub = 'http://jabber.org/protocol/pubsub';
const _bookmarks = 'urn:xmpp:bookmarks:1';
const _disco = 'http://jabber.org/protocol/disco';
const _vcard = 'vcard-temp';

/// The account's groups: rooms (XEP-0045) for members only on our own server,
/// where every member sees who is who. All messages in them are encrypted for
/// the members' devices.
///
/// What is written there is only read from the room's archive, also when it
/// comes live. The server notes in it who sent what, and nothing is missed or
/// comes twice.
class Groups {
  Groups({required this.account, required this._store, required this._link, required this._read, required this._changed, required this._pictured}) {
    for (final g in _store.groups()) {
      _all[g.address] = g;
    }
  }

  final String account;
  final ChatStore _store;
  final ChatLink _link;

  /// Takes in a page of a room's archive.
  final Future<void> Function(String room, ArchivePage page) _read;
  final void Function() _changed;

  /// Which picture a room has now, by its hash, or null for none.
  final void Function(String room, String? hash) _pictured;

  /// Rooms that can have a picture: not every server lets them.
  final _canPicture = <String>{};

  /// Whether this account may give the group a picture.
  bool canPicture(String room) => _canPicture.contains(room) && (_all[room]?.accepted ?? false) && _all[room]?.members[account] == 'owner';

  final _all = <String, Group>{};
  Iterable<Group> get all => _all.values;
  Group? operator [](String address) => _all[address];
  bool has(String address) => _all.containsKey(address);

  bool _closed = false;
  void close() {
    _closed = true;
    _again?.cancel();
  }
  int _run = 0;

  /// Where the server has its rooms. Null when it has none, or before that is
  /// known.
  String? get host => _host ??= _store.groupsHost;
  String? _host;

  Future<void> online() async {
    final run = ++_run;
    _syncing.clear();
    var wait = const Duration(seconds: 2);
    while (!_closed && run == _run) {
      try {
        await _findHost();
        if (_closed || run != _run || host == null) return;
        await fetchList();
        if (_closed || run != _run) return;
        _all.keys.toList().forEach(_enter);
        return;
      } on LinkError {
        final again = Completer<void>();
        _again = Timer(wait, again.complete);
        await again.future;
        wait *= 2;
      }
    }
  }

  /// The next try to find out about the groups.
  Timer? _again;

  void offline() {
    _run++;
    _again?.cancel();
  }

  Future<void> _findHost() async {
    final domain = account.split('@').last;
    final items = await _link.request(Stanza.iq(to: domain, type: 'get', children: [XMLNode.xmlns(tag: 'query', xmlns: '$_disco#items')]));
    String? found;
    for (final i in items.firstTag('query')?.findTags('item') ?? const <XMLNode>[]) {
      final jid = '${i.attributes['jid']}';
      // Only rooms of our own server.
      if (jid.contains('@') || !jid.endsWith('.$domain')) continue;
      try {
        final info = await _link.request(Stanza.iq(to: jid, type: 'get', children: [XMLNode.xmlns(tag: 'query', xmlns: '$_disco#info')]));
        final kinds = info.firstTag('query')?.findTags('identity') ?? const <XMLNode>[];
        if (kinds.any((k) => k.attributes['category'] == 'conference')) found = jid;
      } on LinkError {
        // Not that one.
      }
      if (found != null) break;
    }
    if (_closed || found == host) return;
    _store.groupsHost = _host = found;
    _changed();
  }

  bool _ours(String room) => host != null && room.endsWith('@$host');

  // ------------------------------------------------------------- the list

  /// Kept with the account (XEP-0402), so that all its devices have the same.
  Future<void> fetchList() async {
    XMLNode reply;
    try {
      reply = await _link.request(Stanza.iq(type: 'get', children: [
        XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [XMLNode(tag: 'items', attributes: {'node': _bookmarks})]),
      ]));
    } on LinkError catch (e) {
      if (e.message != 'item-not-found') rethrow;
      return;
    }
    if (_closed) return;
    final listed = {
      for (final i in reply.firstTag('pubsub')?.firstTag('items')?.findTags('item') ?? const <XMLNode>[])
        '${i.attributes['id']}'.toLowerCase(): '${i.firstTag('conference')?.attributes['name'] ?? ''}',
    }..removeWhere((room, _) => !_ours(room));
    for (final room in _all.keys.toList()) {
      if (!listed.containsKey(room) && !_adding.contains(room)) _drop(room);
    }
    for (final MapEntry(key: room, value: name) in listed.entries) {
      if (_all.containsKey(room)) continue;
      // What was written before can't be read here.
      _put(Group(address: room, name: name, accepted: true), since: DateTime.now().toUtc());
      _enter(room);
    }
    _changed();
  }

  final _adding = <String>{};

  Future<void> _list(String room, String name) => _link.request(Stanza.iq(type: 'set', children: [
        XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [
          XMLNode(tag: 'publish', attributes: {'node': _bookmarks}, children: [
            XMLNode(tag: 'item', attributes: {'id': room}, children: [
              XMLNode.xmlns(tag: 'conference', xmlns: _bookmarks, attributes: {'name': name, 'autojoin': 'true'}),
            ]),
          ]),
          XMLNode(tag: 'publish-options', children: [
            _form('$_pubsub#publish-options', {
              'pubsub#persist_items': 'true',
              'pubsub#max_items': 'max',
              'pubsub#send_last_published_item': 'never',
              'pubsub#access_model': 'whitelist',
            }),
          ]),
        ]),
      ]));

  Future<void> _unlist(String room) => _link.request(Stanza.iq(type: 'set', children: [
        XMLNode.xmlns(tag: 'pubsub', xmlns: _pubsub, children: [
          XMLNode(tag: 'retract', attributes: {'node': _bookmarks, 'notify': 'true'}, children: [
            XMLNode(tag: 'item', attributes: {'id': room}),
          ]),
        ]),
      ]));

  void _put(Group g, {DateTime? since}) {
    _all[g.address] = g;
    _store.setGroup(g, since: since);
  }

  void _drop(String room) {
    _all.remove(room);
    _store.removeGroup(room);
  }

  // ------------------------------------------------------- being in a room

  void _enter(String room) {
    // The whole address as the name in the room: no two members share it.
    unawaited(_link.send(Stanza.presence(to: '$room/$account', children: [
      XMLNode.xmlns(tag: 'x', xmlns: _muc, children: [XMLNode(tag: 'history', attributes: {'maxstanzas': '0'})]),
    ])));
    unawaited(_quietly(() async {
      await refresh(room);
      await sync(room);
    }));
  }

  Future<void> _quietly(Future<void> Function() work) async {
    try {
      await work();
    } on LinkError {
      // The next stream does it.
    } on ArchiveError {
      // The same.
    }
  }

  /// Asks for the name and the members. Throws [LinkError].
  Future<void> refresh(String room) async {
    final members = <String, String>{};
    try {
      final lists = await Future.wait([
        for (final kind in const ['owner', 'admin', 'member'])
          _link.request(Stanza.iq(to: room, type: 'get', children: [
            XMLNode.xmlns(tag: 'query', xmlns: '$_muc#admin', children: [XMLNode(tag: 'item', attributes: {'affiliation': kind})]),
          ])),
      ]);
      for (final list in lists) {
        for (final i in list.firstTag('query')?.findTags('item') ?? const <XMLNode>[]) {
          members[bare('${i.attributes['jid']}').toLowerCase()] = '${i.attributes['affiliation']}';
        }
      }
    } on LinkError catch (e) {
      if (!const {'forbidden', 'item-not-found', 'not-allowed', 'not-authorized', 'registration-required', 'gone'}.contains(e.message)) rethrow;
      members.clear();
    }
    final g = _all[room];
    if (_closed || g == null) return;
    if (!members.containsKey(account)) {
      // Taken out, or the group is gone.
      if (g.accepted) {
        _put(g.copyWith(accepted: false));
        _changed();
      }
      return;
    }
    final info = await _link.request(Stanza.iq(to: room, type: 'get', children: [XMLNode.xmlns(tag: 'query', xmlns: '$_disco#info')]));
    final about = info.firstTag('query');
    final name = about?.firstTag('identity')?.attributes['name'] as String?;
    if (_closed || !_all.containsKey(room)) return;
    _put(g.copyWith(name: name, accepted: true, members: members));
    if (about?.findTags('feature').any((f) => f.attributes['var'] == _vcard) ?? false) {
      _canPicture.add(room);
      final field = about!.firstTag('x', xmlns: 'jabber:x:data')?.findTags('field').where((f) => f.attributes['var'] == 'muc#roominfo_avatarhash').firstOrNull;
      final hash = field?.firstTag('value')?.innerText().trim() ?? '';
      _pictured(room, hash.isEmpty ? null : hash);
    }
    _changed();
  }

  final _syncing = <String, bool>{};

  /// Fetches what is new in the room. Asked again meanwhile, it looks again.
  Future<void> sync(String room) async {
    if (_syncing.containsKey(room)) {
      _syncing[room] = true;
      return;
    }
    final run = _run;
    try {
      do {
        _syncing[room] = false;
        for (var complete = false; !complete;) {
          if (_closed || run != _run || !_all.containsKey(room)) return;
          final (:upTo, :since) = _store.groupUpTo(room);
          final ArchivePage page;
          try {
            page = await _link.archive(room: room, after: upTo, start: upTo == null ? since : null, max: 100);
          } on ArchiveError catch (e) {
            if (e.condition != 'item-not-found' || upTo == null) rethrow;
            _store.setGroupUpTo(room, null, since); // no longer in the archive
            continue;
          }
          if (_closed || run != _run) return;
          if (page.messages.isEmpty) break;
          await _read(room, page);
          complete = page.complete;
        }
      } while (!_closed && _syncing[room] == true);
    } finally {
      if (run == _run) _syncing.remove(room);
    }
  }

  /// True when [message] is a room's, or news about the list of groups.
  bool heard(XMLNode message) {
    final items = message.firstTag('event', xmlns: '$_pubsub#event')?.firstTag('items');
    if (items != null) {
      if (items.attributes['node'] != _bookmarks) return false;
      if (bare('${message.attributes['from'] ?? account}') == account) unawaited(_quietly(fetchList));
      return true;
    }
    final room = bare('${message.attributes['from'] ?? ''}').toLowerCase();
    if (!_ours(room)) return false;
    // About a message of ours that was turned away.
    if (message.attributes['type'] == 'error') return false;
    if (!_all.containsKey(room)) return true;
    final news = message.firstTag('x', xmlns: '$_muc#user') != null || message.firstTag('subject') != null;
    unawaited(_quietly(() => news ? refresh(room) : sync(room)));
    return true;
  }

  /// The server says so when what someone may do in a room changes, also when
  /// they are taken out.
  void heardPresence(XMLNode presence) {
    final room = bare('${presence.attributes['from'] ?? ''}').toLowerCase();
    final g = _all[room];
    final item = presence.firstTag('x', xmlns: '$_muc#user')?.firstTag('item');
    if (g == null || item == null) return;
    final from = '${presence.attributes['from']}';
    final jid = item.attributes['jid'] as String?;
    final who = jid != null ? bare(jid).toLowerCase() : from.substring(from.indexOf('/') + 1).toLowerCase();
    final now = item.attributes['affiliation'];
    if ((g.members[who] ?? 'none') != now) unawaited(_quietly(() => refresh(room)));
  }

  /// Someone on the contact list added the account to a group.
  Future<void> invited(String room, DateTime at) => _quietly(() async {
        if (!_ours(room) || (_all[room]?.accepted ?? false) || !_adding.add(room)) return;
        try {
          _put(Group(address: room, accepted: true), since: at);
          await refresh(room);
          final g = _all[room];
          if (_closed || g == null) return;
          if (!g.accepted) return _drop(room); // taken out again since
          await _list(room, g.name);
          if (_closed) return;
          _enter(room);
        } finally {
          _adding.remove(room);
        }
      });

  // ------------------------------------------------------------- changing

  Future<void> _admin(String room, String person, String affiliation) => _link.request(Stanza.iq(to: room, type: 'set', children: [
        XMLNode.xmlns(tag: 'query', xmlns: '$_muc#admin', children: [
          XMLNode(tag: 'item', attributes: {'jid': person, 'affiliation': affiliation}),
        ]),
      ]));

  Future<void> _configure(String room, Map<String, String> fields) => _link.request(Stanza.iq(to: room, type: 'set', children: [
        XMLNode.xmlns(tag: 'query', xmlns: '$_muc#owner', children: [_form('$_muc#roomconfig', fields)]),
      ]));

  /// Returns the new group's address. Throws [LinkError].
  Future<String> create(String name, Iterable<String> people) async {
    final host = this.host;
    if (host == null) throw const LinkError('The server has no groups.');
    final room = '${const Uuid().v4()}@$host';
    _adding.add(room);
    try {
      await _link.send(Stanza.presence(to: '$room/$account', children: [XMLNode.xmlns(tag: 'x', xmlns: _muc)]));
      await _configure(room, {
        'muc#roomconfig_roomname': name.trim(),
        'muc#roomconfig_persistentroom': '1',
        'muc#roomconfig_membersonly': '1',
        'muc#roomconfig_publicroom': '0',
        'muc#roomconfig_whois': 'anyone',
        'muc#roomconfig_changesubject': '0',
        'muc#roomconfig_enablearchiving': '1',
      });
      await _list(room, name.trim());
      if (_closed) return room;
      _put(Group(address: room, name: name.trim(), accepted: true, members: {account: 'owner'}), since: DateTime.now().toUtc());
      await add(room, people);
      _changed();
      return room;
    } finally {
      _adding.remove(room);
    }
  }

  /// Throws [LinkError].
  Future<void> add(String room, Iterable<String> people) async {
    for (final p in people) {
      await _admin(room, p, 'member');
      // To them, not through the room: so it also reaches them later.
      await _link.send(inviteMessage(p, const Uuid().v4(), room));
    }
    await refresh(room);
  }

  /// Throws [LinkError].
  Future<void> remove(String room, String person) async {
    await _admin(room, person, 'none');
    await refresh(room);
  }

  /// Throws [LinkError].
  Future<void> rename(String room, String name) async {
    await _configure(room, {'muc#roomconfig_roomname': name.trim()});
    await _list(room, name.trim());
    await refresh(room);
  }

  /// A room's picture (XEP-0486), or null without one. Throws [LinkError].
  Future<Uint8List?> picture(String room) async {
    final reply = await _link.request(Stanza.iq(to: room, type: 'get', children: [XMLNode.xmlns(tag: 'vCard', xmlns: _vcard)]));
    final data = reply.firstTag('vCard')?.firstTag('PHOTO')?.firstTag('BINVAL')?.innerText();
    try {
      return data == null ? null : base64Decode(data.replaceAll(RegExp(r'\s'), ''));
    } on FormatException {
      return null;
    }
  }

  /// With null it has none any more. Throws [LinkError].
  Future<void> setPicture(String room, Uint8List? png) => _link.request(Stanza.iq(to: room, type: 'set', children: [
        XMLNode.xmlns(tag: 'vCard', xmlns: _vcard, children: [
          if (png != null)
            XMLNode(tag: 'PHOTO', children: [XMLNode(tag: 'TYPE', text: 'image/png'), XMLNode(tag: 'BINVAL', text: base64Encode(png))]),
        ]),
      ]));

  /// Throws [LinkError].
  Future<void> leave(String room) async {
    final g = _all[room];
    if (g != null && g.accepted) {
      final others = [for (final m in g.members.keys) if (m != account) m];
      final owners = [for (final MapEntry(key: m, value: a) in g.members.entries) if (a == 'owner') m];
      if (others.isEmpty && g.manages(account)) {
        await _link.request(Stanza.iq(to: room, type: 'set', children: [
          XMLNode.xmlns(tag: 'query', xmlns: '$_muc#owner', children: [XMLNode(tag: 'destroy')]),
        ]));
      } else {
        // Someone has to be able to add people.
        if (owners.length == 1 && owners.single == account) await _admin(room, others.first, 'owner');
        if (owners.contains(account)) {
          await _admin(room, account, 'none');
        } else {
          await _link.request(Stanza.iq(to: room, type: 'set', children: [
            XMLNode.xmlns(tag: 'query', xmlns: 'jabber:iq:register', children: [XMLNode(tag: 'remove')]),
          ]));
        }
      }
    }
    await _link.send(Stanza.presence(to: '$room/$account', type: 'unavailable'));
    try {
      await _unlist(room);
    } on LinkError catch (e) {
      if (e.message != 'item-not-found') rethrow;
    }
    if (_closed) return;
    _drop(room);
    _changed();
  }

  static XMLNode _form(String kind, Map<String, String> fields) =>
      XMLNode.xmlns(tag: 'x', xmlns: 'jabber:x:data', attributes: {'type': 'submit'}, children: [
        XMLNode(tag: 'field', attributes: {'var': 'FORM_TYPE', 'type': 'hidden'}, children: [XMLNode(tag: 'value', text: kind)]),
        for (final MapEntry(:key, :value) in fields.entries)
          XMLNode(tag: 'field', attributes: {'var': key}, children: [XMLNode(tag: 'value', text: value)]),
      ]);
}
