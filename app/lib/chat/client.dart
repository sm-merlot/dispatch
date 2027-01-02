import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart' show Sha1;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:mime/mime.dart';
import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../gifs/gifs.dart';
import '../calls/note.dart';
import '../location/location.dart';
import '../files/backup.dart';
import '../files/kept.dart';
import '../files/shrink.dart';
import '../games/game.dart' show GameMessage;
import '../games/invite.dart' show Invite;
import '../games/result.dart' show Result;
import '../games/score.dart' show Score;
import '../games/solo_result.dart';
import '../omemo/files.dart';
import '../omemo/omemo.dart';
import '../voice/voice.dart' show isPicture, isSound, isVideo, recordingName, soundName, stickerEnd;
import '../xmpp/archive.dart';
import '../xmpp/forms.dart';
import '../xmpp/link.dart';
import '../xmpp/message.dart';
import '../xmpp/map_server.dart';
import '../xmpp/relays.dart';
import 'groups.dart';
import 'shared_note.dart';
import 'shared_theme.dart';
import '../device_model.dart';
import 'history_sync.dart';
import 'own_devices.dart';
import 'picture_job.dart';
import 'picture_menu.dart';
import 'previews.dart';
import 'poll.dart';
import 'mentions.dart';
import 'store.dart';
import '../usage/usage.dart';
import '../words/tr.dart';

/// A file to go with a message.
class Attachment {
  Attachment({required this.name, required this.bytes, required this.mime}) : video = null;
  Attachment.video({required this.name, required WaitingVideo this.video, required this.mime}) : bytes = Uint8List(0);
  final String name;

  /// None for a [video]: that is still on the disk.
  final Uint8List bytes;
  final WaitingVideo? video;
  final String mime;
  bool get isPicture => mime.startsWith('image/');
  bool get isVideo => mime.startsWith('video/');

  /// Where it is, once uploaded.
  String? _url;
}

/// The account's chats, with the agents of [domain] and with people: keeps the
/// store in step with the server and sends what is written. Notifies when anything a screen
/// shows has changed.
class ChatClient extends ChangeNotifier implements LinkListener {
  ChatClient({required this.account, required this.domain, required this.store, required this._link, this._fetchPreview = fetchPreview, this._model = deviceModel}) {
    _chosen.addAll(store.chosenNames());
    for (final c in store.contacts()) {
      _contacts[c.address] = c;
    }
    if (store.hidesOnline) _link.setAway(true);
    _link.start(this);
  }

  /// The account's address.
  final String account;

  /// Where the agents live: a session's chat is `name@domain`. Everyone else
  /// is a person.
  final String domain;
  final ChatStore store;
  final Future<LinkPreview?> Function(String url) _fetchPreview;
  final Future<String> Function() _model;
  late final devices = OwnDevices(link: _link, id: () => _closed ? null : store.keys.id, model: _model);
  late final omemo = Omemo(account: account, keys: store.keys, link: _link, changed: _changed);
  late final history = HistorySync(account: account, store: store, link: _link, omemo: omemo, model: _model, changed: _changed);
  final ChatLink _link;
  late final groups = Groups(account: account, store: store, link: _link, read: _readGroup, changed: _changed,
      pictured: (room, hash) => unawaited(_groupPictured(room, hash)));

  /// The themes the user made and chose, as looks.dart writes them.
  late final themes = SharedNote(themesNode, account: account, link: _link);

  Future<void> _readGroup(String room, ArchivePage page) async {
    final read = await _read(
        page,
        (read, and) => store.addAll(read, and: () {
              and?.call();
              store.setGroupUpTo(room, page.messages.last.id, page.messages.last.at);
            }),
        room: room);
    if (_closed) return;
    // Once for all that came together.
    final newest = read.where((m) => !m.mine && m.id != null && m.wantsReceipt).lastOrNull;
    if (newest != null) _got[room] = newest.id!;
    if (page.complete) {
      if (_got.remove(room) case final id?) unawaited(_post(gotMessage(room, _newId(), id)));
    }
    _changed();
    unawaited(omemo.settle(_answers));
  }

  /// The newest message in a group that is here, before the others know.
  final _got = <String, String>{};

  /// The others in a group. Null for any other chat.
  Iterable<String>? othersIn(String chat) => groups[chat]?.members.keys.where((m) => m != account);

  /// To a person, or to all in a group.
  Future<bool> _post(Stanza message) =>
      _link.send(groups.has(message.to ?? '') ? message.copyWith(type: 'groupchat') : message);

  LinkState _state = LinkState.connecting;
  LinkState get state => _state;

  /// The server could not be reached, and that hasn't changed since. Also while
  /// it is being tried again.
  bool get cutOff => _cutOff;
  bool _cutOff = false;

  /// What was typed in a chat and not sent, until the app closes.
  final drafts = <String, String>{};

  final _typing = <String, Timer>{};
  /// Who doesn't show it doesn't see it of others. Agents don't count.
  bool isTyping(String chat) => _typing.containsKey(chat) && (isAgent(chat) || !store.hidesOnline);

  final _typingSince = <String, DateTime>{};
  DateTime? typingSince(String chat) => _typingSince[chat];

  /// When they last stopped, since the app started.
  DateTime? typedUntil(String chat) => _typedUntil[chat];
  final _typedUntil = <String, DateTime>{};

  /// Sent on this stream and not confirmed yet: the link sends these again
  /// itself when the stream resumes.
  final _underway = <String>{};

  /// Everything up to the newest live message is in the store.
  bool _caughtUp = false;
  bool get caughtUp => _caughtUp;
  int _run = 0;

  /// On a new device, what is older counts as read.
  final _began = DateTime.now().toUtc();
  bool _closed = false;
  bool get closed => _closed;

  /// Of an agent. A bot's name is its address already (ui/bots.dart).
  String address(String session) => session.contains('@') ? session : '${session.toLowerCase()}@$domain';

  Future<void>? _closing;
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    omemo.close();
    history.close();
    groups.close();
    await _link.stop();
    for (final t in _typing.values.followedBy(_telling.values)) {
      t.cancel();
    }
    for (final l in _links.values) {
      l.timer.cancel();
    }
    store.close();
    super.dispose();
  }

  void _changed() {
    if (_closed) return;
    _forgetFiles(store.takeDropped());
    notifyListeners();
  }

  void _forgetFiles(Iterable<String> urls) {
    for (final url in urls) {
      if (isSealedFile(url)) unawaited(keptFiles.forget(url));
    }
  }

  void wake() => _link.wake();

  /// The chat of something written here that has not reached the server. Null
  /// when all has.
  String? get unsent => _closed ? null : store.waiting().firstOrNull?.chat ?? store.changes().firstOrNull?.chat ?? _sending.firstOrNull;

  @override
  void onState(LinkState state) {
    if (_closed) return;
    _state = state;
    if (state != LinkState.connecting) _cutOff = state == LinkState.lost;
    if (state != LinkState.online) {
      _caughtUp = false;
      _run++;
      groups.offline();
      _askedBefore.addAll(_asking);
    }
    _changed();
  }

  @override
  void onOnline({required bool resumed}) {
    if (_closed) return;
    final run = ++_run;
    if (!resumed) {
      _here.clear();
      _underway.clear();
      _stream++;
      unawaited(omemo.online().then((_) {
        _used();
        // A new device has its keys only now.
        if (!_closed) unawaited(history.check());
      }));
      // Who still asks was said again, before this or after it.
      _asking.removeAll(_askedBefore);
      unawaited(_fetchContacts(run));
    }
    themes.onNews?.call();
    _askedBefore.clear();
    _checkAsking();
    unawaited(_catchUp(run));
  }

  /// Fetches what was missed, then sends what is still waiting. In that order:
  /// the archive shows which of those the server already has.
  Future<void> _catchUp(int run) async {
    bool current() => !_closed && run == _run;
    var wait = const Duration(seconds: 2);
    while (current()) {
      try {
        var after = store.caughtUpTo;
        if (after == null) {
          final newest = await _link.archive(max: 1);
          if (!current()) return;
          // An empty archive: the first live message starts it.
          if (newest.messages.isNotEmpty) store.startFrom(newest.messages.last.id, _began, asks: true);
        } else {
          for (var complete = false; !complete;) {
            final page = await _link.archive(after: after, max: 100);
            if (!current()) return;
            if (page.messages.isEmpty) break;
            after = page.messages.last.id;
            final upTo = after;
            final read = await _read(page, (read, and) => store.addAll(read, caughtUpTo: upTo, and: and));
            if (!current()) return;
            read.forEach(_confirmReceipt);
            read.forEach(_checkInvite);
            complete = page.complete;
            _changed();
          }
        }
        _caughtUp = true;
        _changed();
        unawaited(groups.online());
        unawaited(omemo.settle(_answers));
        unawaited(history.check());
        _flush();
        unawaited(_fetchPictures());
        unawaited(_fetchNames());
        return;
      } on ArchiveError catch (e) {
        if (!current()) return;
        if (e.condition == 'item-not-found' && store.caughtUpTo != null) {
          store.startOver();
          _changed();
          continue;
        }
      } on SealError {
        return; // signed out
      } on LinkError {
        // Slow, or gone: the link finds out.
      }
      await Future<void>.delayed(wait);
      wait *= 2;
    }
  }

  /// Reads a page and has [save] keep it, together with the keys that changed
  /// on the way.
  Future<List<Incoming>> _read(ArchivePage page, void Function(List<Incoming> read, void Function()? and) save,
      {bool old = false, String? room}) async {
    Incoming? parse(ArchivedMessage m, {Opened? opened}) =>
        Incoming.parse(m.message, account: account, archiveId: m.id, archivedAt: m.at, opened: opened, room: room);
    final all = [
      for (final m in page.messages)
        if (parse(m) case final i? when !hides(i.chat)) (m, i),
    ];
    if (!all.any((m) => m.$2.sealed != null)) {
      final read = [for (final (_, m) in all) if (_isChat(m.chat)) m];
      save(read, null);
      return read;
    }
    return omemo.inTurn(() async {
      final read = <Incoming>[];
      for (final (raw, m) in all) {
        final clear = m.sealed == null ? m : await _open(m, (opened) => parse(raw, opened: opened), old: old);
        if (clear != null && _isChat(clear.chat)) read.add(clear);
      }
      if (_closed) throw SealError(tr('Signed out'));
      read.removeWhere((m) => hides(m.chat)); // since a moment ago
      save(read, store.keys.commit);
      return read;
    });
  }

  /// Decrypts a message. Null when there is nothing to show.
  Future<Incoming?> _open(Incoming m, Incoming? Function(Opened) again, {bool old = false}) async {
    if (isAgent(m.chat)) return m; // they don't
    // It can be decrypted only once.
    if (_isChat(m.chat) && store.has(m)) {
      if (groups.has(m.chat)) store.timed(m);
      return null;
    }
    final by = m.mine ? account : m.sender ?? m.chat;
    final opened = await omemo.open(m.sealed!, by, old: old);
    if (opened == null) return null;
    final about = m.sealedPreview == null ? null : await omemo.open(m.sealedPreview!, by, old: true);
    return again((text: opened.text, secrecy: opened.secrecy, preview: about?.secrecy == Secrecy.encrypted ? about!.text : null));
  }

  /// Who may learn that this device is there.
  bool _answers(String address) =>
      address == account || _contacts.containsKey(address) || groups.all.any((g) => g.members.containsKey(address));

  bool isAgent(String chat) => domain.isNotEmpty && chat.endsWith('@$domain');

  /// A bot that is shown as the agents are, where there are any. This is only
  /// about looks: in all else it is a contact, with encrypted messages.
  bool isBot(String chat) => domain.isNotEmpty && bots.contains(chat);

  /// A language model, that can read a board and answer. A picture bot can't.
  bool isModel(String chat) => isAgent(chat) || isBot(chat) && !takesOptions(chat);
  static const bots = {..._pictureBots, 'quinn@chat.merlot.family'};
  static const _pictureBots = {'images@chat.merlot.family'};

  /// Not a server. The account's own address is its chat with itself.
  static bool _isChat(String chat) => chat.contains('@');
  bool _isPerson(String address) => address != account && _isChat(address);

  void _confirmReceipt(Incoming m) {
    // Only contacts learn when this account is online.
    if (!m.wantsReceipt || m.id == null || !_contacts.containsKey(m.chat)) return;
    unawaited(_link.send(receivedMessage(m.chat, _newId(), m.id!)));
  }

  void _checkInvite(Incoming m) {
    if (m.invite case final room? when !m.mine && _contacts.containsKey(m.chat)) unawaited(groups.invited(room, m.at));
  }

  final _contacts = <String, Contact>{};
  final _asking = <String>{};

  /// Those from before the connection was lost.
  final _askedBefore = <String>{};

  /// The people on the contact list and the groups, in no particular order.
  Iterable<Contact> get people => _contacts.values.where((c) => !hides(c.address)).followedBy(groups.all);
  Contact? person(String address) => address == account ? me : hides(address) ? null : _contacts[address] ?? groups[address];

  /// This device leaves the chat out: it shows nothing of it, and doesn't
  /// decrypt or keep what comes. The server sends all chats in one, so it does
  /// arrive.
  bool hides(String chat) => store.hidden.contains(chat);

  /// Address and name of those that are left out.
  Map<String, String> get hiddenChats => {for (final c in store.hidden) c: _contacts[c]?.title ?? c};

  void hide(String chat) {
    if (_closed) return;
    _setTyping(chat, false);
    _typedUntil.remove(chat);
    _editing.remove(chat);
    _answering.remove(chat);
    drafts.remove(chat);
    _menus.remove(chat);
    store.hide(chat);
    _changed();
  }

  /// With new messages only.
  void unhide(String chat) {
    if (_closed) return;
    store.unhide(chat);
    unawaited(omemo.renew(chat, _answers));
    _changed();
  }

  /// The account's chat with itself.
  Contact get me => Me(account, chosen: _chosen[account] ?? '');

  /// Unread messages per chat with an agent or a contact.
  Map<String, int> unread() => store.unread()..removeWhere((chat, _) => !isAgent(chat) && !_contacts.containsKey(chat) && !groups.has(chat) || hides(chat));

  /// Who asks to be a contact.
  List<String> get asking => _asking.where((a) => !hides(a)).toList()..sort();

  Future<void> _fetchContacts(int run) async {
    var wait = const Duration(seconds: 2);
    while (!_closed && run == _run) {
      try {
        final reply = await _link.request(_roster('get'));
        if (_closed || run != _run) return;
        final list = [for (final i in reply.firstTag('query')?.findTags('item') ?? const <XMLNode>[]) ?_contact(i)];
        store.setContacts(list);
        _contacts
          ..clear()
          ..addEntries([for (final c in list) MapEntry(c.address, c)]);
        _checkAsking();
        _changed();
        // On a new device the list shows the last messages at once.
        for (final chat in [for (final c in list) c.address, account]) {
          if (store.count(chat) == 0) await loadOlder(chat);
        }
        return;
      } on LinkError {
        await Future<void>.delayed(wait);
        wait *= 2;
      }
    }
  }

  Stanza _roster(String type, [XMLNode? item]) =>
      Stanza.iq(type: type, children: [XMLNode.xmlns(tag: 'query', xmlns: rosterNs, children: [?item])]);

  /// Null when it isn't a person.
  Contact? _contact(XMLNode item) {
    final address = ('${item.attributes['jid'] ?? ''}').toLowerCase();
    final state = item.attributes['subscription'];
    if (!_isPerson(address) || isAgent(address)) return null;
    return Contact(
      address: address,
      chosen: _chosen[address] ?? '',
      name: (item.attributes['name'] as String? ?? '').trim(),
      accepted: state == 'to' || state == 'both',
    );
  }

  @override
  void onContact(XMLNode item) {
    if (_closed) return;
    final contact = item.attributes['subscription'] == 'remove' ? null : _contact(item);
    if (contact == null) {
      final address = ('${item.attributes['jid'] ?? ''}').toLowerCase();
      if (_contacts.remove(address) == null) return;
      store.removeContact(address);
    } else {
      final news = contact.accepted && !(_contacts[contact.address]?.accepted ?? false);
      _contacts[contact.address] = contact;
      store.setContact(contact);
      _checkAsking(); // added on another device
      // Now they let us see their picture.
      if (news && _fetched.remove(contact.address)) unawaited(_fetchPictures());
      if (news) unawaited(_fetchNames());
    }
    _changed();
  }

  @override
  void onAsked(String address, String type) {
    if (_closed || !_isPerson(address)) return;
    if (type != 'subscribe') {
      if (_asking.remove(address)) _changed();
      return;
    }
    _askedBefore.remove(address);
    if (_asking.add(address)) {
      _checkAsking();
      _changed();
    }
  }

  @override
  void onPresence(XMLNode presence) {
    if (_closed) return;
    groups.heardPresence(presence);
    final from = '${presence.attributes['from'] ?? ''}';
    final person = bare(from).toLowerCase();
    if (!_contacts.containsKey(person)) return;
    final type = presence.attributes['type'];
    if (type != null && type != 'unavailable') return;
    // An app in the background says that it is away.
    final here = type == null && const {null, 'chat'}.contains(presence.firstTag('show')?.innerText());
    final apps = _here[person] ??= {};
    final was = apps.isNotEmpty;
    here ? apps.add(from) : apps.remove(from);
    if (was != apps.isNotEmpty) _changed();
  }

  /// The apps each person has open.
  final _here = <String, Set<String>>{};

  /// They have their app open.
  bool isOnline(String person) => !store.hidesOnline && _state == LinkState.online && (_here[person]?.isNotEmpty ?? false);

  /// Whether the user has this app before them. Contacts see it.
  bool _active = true;
  void setActive(bool active) {
    if (_closed || active == _active) return;
    _active = active;
    if (!active) _telling.keys.toList().forEach(_stopTyping);
    _used();
    if (!store.hidesOnline) _link.setAway(!active);
  }

  /// Not when it only got something in the background.
  void _used() {
    if (!_active || _closed || _state != LinkState.online) return;
    unawaited(devices.used());
    unawaited(history.daily());
  }

  /// Whether contacts see that this account is online and typing.
  void setHidesOnline(bool on) {
    if (on) _telling.keys.toList().forEach(_stopTyping);
    store.hidesOnline = on;
    _link.setAway(on || !_active);
    _changed();
  }

  /// Whether people see that their messages were read.
  void setHidesRead(bool on) {
    store.hidesRead = on;
    _changed();
  }

  final _telling = <String, Timer>{};

  /// Something is being typed there: tells the other side, once, and again
  /// when it stops.
  void typed(String chat, String text) {
    if (_closed || _state != LinkState.online || store.hidesOnline || isAgent(chat) || !(_contacts[chat]?.accepted ?? false)) return;
    if (text.trim().isEmpty) return _stopTyping(chat);
    final known = _telling.remove(chat);
    known?.cancel();
    _telling[chat] = Timer(const Duration(seconds: 6), () => _stopTyping(chat));
    if (known == null) unawaited(_link.send(typingMessage(chat, _newId(), typing: true)));
  }

  /// [quietly] when a message says it as well.
  void _stopTyping(String chat, {bool quietly = false}) {
    final timer = _telling.remove(chat);
    if (timer == null) return;
    timer.cancel();
    if (!quietly && !_closed) unawaited(_link.send(typingMessage(chat, _newId(), typing: false)));
  }

  /// Our own agents, and those the user added first, need no question.
  void _checkAsking() {
    if (_state != LinkState.online) return;
    for (final address in [..._asking]) {
      if (!isAgent(address) && !_contacts.containsKey(address)) continue;
      _asking.remove(address);
      _presence(address, 'subscribed');
    }
  }

  void _presence(String to, String type) => unawaited(_link.send(Stanza.presence(to: to, type: type)));

  /// Puts [address] on the contact list and asks them to agree. Also the way
  /// to accept someone who asks. Throws [LinkError].
  Future<void> addPerson(String address, {String name = ''}) async {
    await _link.request(_roster(
        'set', XMLNode(tag: 'item', attributes: {'jid': address, if (name.trim().isNotEmpty) 'name': name.trim()})));
    if (_closed) return;
    if (_asking.remove(address)) _presence(address, 'subscribed');
    _presence(address, 'subscribe');
    _contacts[address] = Contact(address: address, name: name.trim(), accepted: _contacts[address]?.accepted ?? false, chosen: _chosen[address] ?? '');
    store.setContact(_contacts[address]!);
    _changed();
  }

  void refuse(String address) {
    if (_state != LinkState.online || !_asking.remove(address)) return;
    _presence(address, 'unsubscribed');
    _changed();
  }

  /// Throws [LinkError].
  Future<void> renamePerson(String address, String name) =>
      _link.request(_roster('set', XMLNode(tag: 'item', attributes: {'jid': address, 'name': name.trim()})));

  /// Takes them off the list, on both sides. The messages stay. Throws
  /// [LinkError].
  Future<void> removePerson(String address) async {
    await _link.request(_roster('set', XMLNode(tag: 'item', attributes: {'jid': address, 'subscription': 'remove'})));
    if (_closed) return;
    _contacts.remove(address);
    store.removeContact(address);
    _changed();
  }

  static const _blocking = 'urn:xmpp:blocking';

  /// Who is blocked (XEP-0191). Throws [LinkError].
  Future<List<String>> blocked() async {
    final reply = await _link.request(Stanza.iq(type: 'get', children: [XMLNode.xmlns(tag: 'blocklist', xmlns: _blocking)]));
    return [
      for (final i in reply.firstTag('blocklist')?.findTags('item') ?? const <XMLNode>[])
        if (i.attributes['jid'] case final String address) address,
    ]..sort();
  }

  /// Takes them off the list, and the server lets nothing of them through any
  /// more: no messages, calls or requests. They aren't told. Throws [LinkError].
  Future<void> block(String address) async {
    // Before they are blocked, as the server then tells them nothing either.
    if (_contacts.containsKey(address)) await removePerson(address);
    refuse(address);
    await _block('block', address);
  }

  /// They can ask again. Throws [LinkError].
  Future<void> unblock(String address) => _block('unblock', address);

  Future<void> _block(String what, String address) => _link.request(Stanza.iq(type: 'set', children: [
        XMLNode.xmlns(tag: what, xmlns: _blocking, children: [XMLNode(tag: 'item', attributes: {'jid': address})]),
      ]));

  @override
  void onMessage(XMLNode message) {
    if (_closed) return;
    _heardPicture(message);
    _heardName(message);
    if (_heardCall(message) || groups.heard(message) || themes.heard(message) || history.heard(message) || omemo.heard(message) || _heardMenu(message)) return;
    final m = Incoming.parse(message, account: account);
    if (m == null) return;
    if ((m.sealed == null || hides(m.chat)) && _opening == 0) return _take(m, caughtUp: _caughtUp);
    // Those behind an encrypted one wait for it, to stay in order.
    final caughtUp = _caughtUp;
    _opening++;
    unawaited(omemo.inTurn(() async {
      final clear = m.sealed == null || hides(m.chat)
          ? m
          : await _open(m, (opened) => Incoming.parse(message, account: account, opened: opened));
      if (_closed) return;
      if (clear == null) {
        store.addAll(const [], caughtUpTo: caughtUp && _caughtUp ? m.archiveId : null, and: store.keys.commit);
      } else {
        _take(clear, caughtUp: caughtUp && _caughtUp, and: store.keys.commit);
      }
    }).whenComplete(() {
      if (--_opening == 0 && _caughtUp) unawaited(omemo.settle(_answers));
    }).catchError((Object _) {}, test: (e) => e is SealError));
  }

  int _opening = 0;

  void _take(Incoming m, {required bool caughtUp, void Function()? and}) {
    if (caughtUp && m.archiveId != null && store.caughtUpTo == null) store.startFrom(m.archiveId!, _began);
    final upTo = caughtUp ? m.archiveId : null;
    if (!_isChat(m.chat) || hides(m.chat)) {
      if (upTo != null || and != null) store.addAll(const [], caughtUpTo: upTo, and: and);
      return;
    }
    store.addAll([m], caughtUpTo: upTo, and: and);
    _confirmReceipt(m);
    _checkInvite(m);
    if (!m.mine && (CallNote.parse(m.body)?.known ?? false) && unread()[m.chat] == 1) markRead(m.chat);
    if (!m.mine && m.typing != null) _setTyping(m.chat, m.typing!);
    _changed();
  }

  void _setTyping(String chat, bool typing) {
    _typing.remove(chat)?.cancel();
    if (!typing) {
      if (_typingSince.remove(chat) != null) _typedUntil[chat] = DateTime.now().toUtc();
      return;
    }
    _typingSince[chat] ??= DateTime.now().toUtc();
    // In case the end of it never comes: a session can work for long.
    _typing[chat] = Timer(Duration(minutes: isAgent(chat) ? 30 : 2), () {
      _typing.remove(chat);
      _typingSince.remove(chat);
      _changed();
    });
  }

  @override
  void onConfirmed(String id) {
    if (_closed) return;
    _underway.remove(id);
    if (store.confirm(id)) _changed();
  }

  void _flush() {
    if (!_caughtUp) return;
    for (final m in store.waiting()) {
      if (!_underway.add(m.id)) continue;
      if (isAgent(m.chat)) {
        unawaited(_sendWaiting(m.id, textMessage(m.chat, m.id, m.body, urls: m.urls, quote: m.quote, account: account, replaces: _quietly(m))));
      } else {
        final stream = _stream;
        _toPeople = _toPeople.then((_) => _sendToPerson(m, stream));
      }
    }
    for (final c in store.changes()) {
      if (!_underway.add(c.id)) continue;
      final stream = _stream;
      _toPeople = _toPeople.then((_) => _sendChange(c, stream));
    }
  }

  /// The others in a group as it is now: whoever was taken out must not get
  /// the keys any more. Null for a chat with one person.
  Future<List<String>?> _others(String chat) async {
    if (!groups.has(chat)) return null;
    await groups.refresh(chat);
    final group = groups[chat];
    if (group == null || !group.accepted) throw SealError(tr('You\'re no longer in this group'));
    return [for (final m in group.members.keys) if (m != account) m];
  }

  /// Counts the streams, not those that were resumed.
  int _stream = 0;

  /// One after the other, or they arrive in another order.
  Future<void> _toPeople = Future.value();

  /// The server doesn't ring for a change of a message. One that changes itself
  /// is new everywhere, and still doesn't ring.
  static String? _quietly(WaitingMessage m) => Result.isOne(m.body) ? m.id : null;

  Future<void> _sendToPerson(WaitingMessage m, int stream) async {
    // On a new stream, that one has its own go at it.
    bool current() => !_closed && stream == _stream;
    if (!current()) return;
    try {
      final others = await _others(m.chat);
      final quote = _withPicture(m.chat, m.quote);
      final sealed = await omemo.seal(m.chat, quotedText(m.body, quote), members: others, strangers: others?.where((o) => !_contacts.containsKey(o)) ?? const []);
      if (!current()) return;
      if (sealed == null && m.urls.any(isSealedFile)) throw SealError(tr('Their app can\'t open encrypted files'));
      store.setEncrypted(m.chat, m.id, encrypted: sealed != null);
      _changed();
      XMLNode? about;
      if (sealed != null) {
        if (store.preview(m.chat, m.id, mine: true) case final json? when json.isNotEmpty) {
          try {
            about = await omemo.seal(m.chat, json, members: others);
          } on SealError {
            // The message goes without.
          }
          if (!current()) return;
        }
      }
      await _sendWaiting(
          m.id,
          textMessage(m.chat, m.id, sealed == null ? m.body : omemoFallback,
              urls: m.urls, quote: sealed == null ? m.quote : quote, account: account, sealed: sealed, preview: about, replaces: _quietly(m)));
    } on SealError catch (e) {
      _notSent(m, current(), e.message);
    } on LinkError {
      _notSent(m, current() && _state == LinkState.online, tr('Couldn\'t get their encryption keys'));
    }
  }

  Future<void> _sendChange(WaitingChange c, int stream) async {
    bool current() => !_closed && stream == _stream;
    if (!current()) return;
    final body = c.body;
    if (body == null) return _sendWaiting(c.id, retractMessage(c.chat, c.id, c.target));
    if (isAgent(c.chat)) return _sendWaiting(c.id, textMessage(c.chat, c.id, body, quote: c.quote, account: account, replaces: c.target));
    try {
      final others = await _others(c.chat);
      final quote = _withPicture(c.chat, c.quote);
      final sealed = await omemo.seal(c.chat, quotedText(body, quote), members: others, strangers: others?.where((o) => !_contacts.containsKey(o)) ?? const []);
      if (!current()) return;
      store.setEncrypted(c.chat, c.target, encrypted: sealed != null);
      _changed();
      await _sendWaiting(
          c.id,
          textMessage(c.chat, c.id, sealed == null ? body : omemoFallback,
              quote: sealed == null ? c.quote : quote, account: account, sealed: sealed, replaces: c.target));
    } on SealError {
      _underway.remove(c.id); // it still shows as waiting
    } on LinkError {
      _underway.remove(c.id);
    }
  }

  /// How long after it was sent a message can be changed.
  static const editable = Duration(hours: 24);

  /// Text this account wrote can be changed for a day. That to an agent only
  /// while it can still make a difference: until the agent has read it, and the
  /// newest one while the agent is [busy]. The agent server has the last word.
  bool canEdit(String chat, ChatMessage m, {bool busy = false}) {
    if (!_isText(m)) return false;
    if (m.delivery == Delivery.waiting || m.delivery == Delivery.failed) return true;
    if (DateTime.now().difference(m.at) > editable) return false;
    if (!isAgent(chat)) return true;
    return busy && store.isNewest(chat, m) || m.delivery != Delivery.read && !store.hidesRead;
  }

  static bool _isText(ChatMessage m) =>
      m.mine && !m.retracted && m.urls.isEmpty && m.secrecy != Secrecy.unreadable && Place.parse(m.body) == null && Poll.parse(m.body) == null && Gif.parse(m.body) == null && SharedTheme.parse(m.body) == null && GameMessage.parse(m.body) == null && Score.parse(m.body) == null && Invite.parse(m.body) == null && CallNote.parse(m.body) == null;
  bool canDelete(String chat, ChatMessage m) => m.mine && !m.retracted && !isAgent(chat);

  /// The message whose text is being changed in the message box, and what was
  /// being written there before.
  final _editing = <String, ({ChatMessage message, String draft})>{};
  ChatMessage? editing(String chat) => _editing[chat]?.message;

  void startEdit(String chat, ChatMessage m) {
    if (_closed || !_isText(m)) return;
    _editing[chat] = (message: m, draft: _editing[chat]?.draft ?? drafts[chat] ?? '');
    drafts[chat] = mentions(chat)?.shown(m.body) ?? m.body;
    _changed();
  }

  /// With [text] the message gets it; without, it stays as it was.
  void endEdit(String chat, [String? text]) {
    final edit = _editing.remove(chat);
    if (edit == null) return;
    drafts[chat] = edit.draft;
    final body = _toSend(chat, text?.trim() ?? '');
    if (body.isNotEmpty && body != edit.message.body) _change(chat, edit.message.id, body);
    _changed();
  }

  /// Takes a message back, on both sides.
  void delete(String chat, ChatMessage m) {
    if (_closed || !canDelete(chat, m)) return;
    if (_editing[chat]?.message.id == m.id) endEdit(chat);
    _change(chat, m.id, null);
    _changed();
  }

  /// Removes messages from this device only.
  void deleteHere(String chat, List<ChatMessage> messages) {
    for (final m in messages) {
      if (_editing[chat]?.message.id == m.id) endEdit(chat);
      store.forget(chat, m);
      _forgetFiles(m.urls);
    }
    _changed();
  }

  /// The server may do this for agents and bots only (clear-chat.lua).
  bool canClear(String chat) => isAgent(chat) || isBot(chat);

  /// Empties a chat on the server, with its files. The server then tells all
  /// the account's devices, also this one. Throws [LinkError].
  Future<void> clearChat(String chat) async {
    final files = store.filesOf(chat);
    // An encrypted file's address holds its key, which the server must not get.
    XMLNode file(String tag, String url) => XMLNode(tag: tag, attributes: {
          'url': (isSealedFile(url) ? url.replaceFirst(sealedScheme, 'https') : url).split('#').first,
        });
    await _link.request(Stanza.iq(type: 'set', children: [
      XMLNode.xmlns(tag: 'clear', xmlns: clearNs, attributes: {'with': chat}, children: [
        for (final url in files.all) file('file', url),
        for (final url in files.shared) file('keep', url),
      ]),
    ]));
    if (_closed) return;
    endEdit(chat);
    _answering.remove(chat);
    _changed();
  }

  /// Sends a place that will [change], as a message of its own. Returns its id.
  String sendPlace(String chat, String body) => sendAside(chat, body);

  void change(String chat, String id, String body) {
    if (_closed) return;
    _change(chat, id, body);
    _changed();
  }

  void _change(String chat, String id, String? body) {
    final unsent = store.isUnsent(chat, id) && !_underway.contains(id);
    if (unsent && body == null) {
      store.drop(chat, id);
    } else if (unsent) {
      store.rewrite(chat, id, body!);
      return retry(chat, id);
    } else {
      store.change(chat, id, _newId(), body);
      _flush();
    }
  }

  void _notSent(WaitingMessage m, bool failed, String why) {
    _underway.remove(m.id);
    if (_closed || !failed) return;
    store.fail(m.chat, m.id, why);
    _changed();
  }

  /// True when what is written in [chat] gets encrypted.
  bool encryptsTo(String chat) => !isAgent(chat) && (chat == account || groups.has(chat) || omemo.encryptsTo(chat));

  /// A person's chat is opened: finds out whether it will be encrypted.
  void look(String chat) {
    if (isAgent(chat) || _state != LinkState.online) return;
    for (final address in groups[chat]?.members.keys ?? [chat]) {
      unawaited(omemo.look(address));
    }
  }

  // ----------------------------------------------------------------- calls

  /// What a device says about a call: in which chat, and whether it is one of
  /// this account.
  void Function(String chat, bool mine, Map<String, Object?> said)? onCall;

  /// Calls go to people and groups, and between the account's own devices.
  bool canCall(String chat) => switch (groups[chat]) {
        final group? => group.accepted && group.members.length > 1,
        _ => !isAgent(chat) && !isBot(chat) && encryptsTo(chat),
      };

  List<Relay> _relays = const [];
  DateTime? _relaysUntil;

  /// What helps a call to connect. Empty when the chat server knows of nothing,
  /// or doesn't say so soon: the call goes on without.
  Future<List<Relay>> relays() async {
    if (_relaysUntil case final until? when DateTime.now().isBefore(until)) return _relays;
    try {
      final reply = await _link
          .request(Stanza.iq(to: account.split('@').last, type: 'get', children: [XMLNode.xmlns(tag: 'services', xmlns: relaysNs)]))
          .timeout(const Duration(seconds: 3));
      _relays = Relay.read(reply);
      // The passwords have to last for the call too.
      var until = DateTime.now().add(const Duration(hours: 1));
      for (final r in _relays) {
        final end = r.until?.subtract(const Duration(hours: 4));
        if (end != null && end.isBefore(until)) until = end;
      }
      _relaysUntil = until;
      return _relays;
    } catch (_) {
      return const [];
    }
  }

  String? _gifKey;

  /// The chat server's key for GIPHY. Null when it has none, or can't be reached.
  Future<String?> gifKey() async {
    if (_gifKey case final known?) return known;
    try {
      final reply = await _link
          .request(Stanza.iq(to: account.split('@').last, type: 'get', children: [
            XMLNode.xmlns(tag: 'services', xmlns: relaysNs, attributes: {'type': 'gifs'}),
          ]))
          .timeout(const Duration(seconds: 3));
      return _gifKey = Relay.gifKey(reply, defaultTargetPlatform.name.toLowerCase());
    } catch (_) {
      return null;
    }
  }

  MapServer? _mapServer;

  /// Whether this chat server has a place to meet for the live games, which is
  /// where the map comes from. As long as it can't be asked: yes.
  Future<bool> hasLiveGames() async {
    if (await mapServer() != null) return true;
    return !_noMapServer;
  }

  /// It said that it has none.
  bool _noMapServer = false;

  /// Where a map comes from. Null when the chat server knows of none, or can't
  /// be reached.
  Future<MapServer?> mapServer() async {
    final known = _mapServer;
    if (known != null && (known.until?.isAfter(DateTime.now().add(const Duration(hours: 1))) ?? false)) return known;
    try {
      final reply = await _link
          .request(Stanza.iq(to: account.split('@').last, type: 'get', children: [
            XMLNode.xmlns(tag: 'services', xmlns: relaysNs, attributes: {'type': 'tiles'}),
          ]))
          .timeout(const Duration(seconds: 3));
      _mapServer = MapServer.read(reply);
      _noMapServer = _mapServer == null;
      return _mapServer;
    } catch (e) {
      _noMapServer = e is LinkError && const {'service-unavailable', 'feature-not-implemented', 'item-not-found'}.contains(e.message);
      return null;
    }
  }

  /// False when it didn't get out.
  /// [rings] and [over] are for the server, which reads nothing else of it:
  /// notifications come and go by them.
  Future<bool> sendCall(String chat, Map<String, Object?> what, {bool rings = false, bool over = false}) async {
    if (_closed || _state != LinkState.online) return false;
    // Android's side goes by these: Ring.kt.
    final group = groups[chat];
    if (group == null) over = what['what'] == 'answer' || what['what'] == 'end';
    final id = rings ? 'call-${what['id']}' : over ? 'callend-${what['id']}-${_newId()}' : _newId();
    try {
      final others = group == null ? null : [for (final m in group.members.keys) if (m != account) m];
      final sealed = await omemo.seal(chat, jsonEncode(what), members: others);
      return !_closed && sealed != null && await _post(callMessage(chat, id, sealed, rings: rings, over: over, last: what['last'] == 'true'));
    } on SealError {
      return false;
    } on LinkError {
      return false;
    }
  }

  /// Declines a call from its notification, for all devices of this account.
  Future<bool> declineCall(String chat, String id) {
    final said = {'id': id, 'what': groups.has(chat) ? 'no' : 'end', 'by': 'notification', 'who': account, 'at': DateTime.now().toUtc().toIso8601String(), 'why': 'declined'};
    onCall?.call(chat, true, said);
    return sendCall(chat, said, over: true);
  }

  /// True when [message] is about a call.
  bool _heardCall(XMLNode message) {
    final m = uncopied(message, account);
    final call = m?.firstTag('call', xmlns: callNs);
    if (m == null || call == null) return false;
    final room = m.attributes['type'] == 'groupchat' ? bare('${m.attributes['from']}').toLowerCase() : null;
    if (room != null && !groups.has(room)) return true;
    // In a group each goes by their address. That it is theirs, the keys tell.
    final from = (room == null ? bare('${m.attributes['from'] ?? account}') : '${m.attributes['from']}'.split('/').skip(1).join('/')).toLowerCase();
    final mine = from == account;
    final chat = room ?? (mine ? bare('${m.attributes['to'] ?? account}').toLowerCase() : from);
    final sealed = call.firstTag('encrypted', xmlns: omemoNs);
    if (sealed == null || m.attributes['type'] == 'error' || room == null && !mine && !_contacts.containsKey(from)) return true;
    unawaited(omemo.inTurn(() async {
      final opened = await omemo.open(sealed, from);
      if (_closed) return;
      store.keys.commit();
      // Not from a device that was switched off.
      if (opened == null || opened.secrecy != Secrecy.encrypted) return;
      if (jsonDecode(opened.text) case final Map<String, Object?> said) onCall?.call(chat, mine, {...said, 'who': from});
    }).whenComplete(() => omemo.settle(_answers)).catchError((Object _) {}));
    return true;
  }

  // ------------------------------------------------------- the picture bot

  /// The bot takes options with a prompt.
  bool takesOptions(String chat) => _pictureBots.contains(chat);

  /// What the bot said last that it can do.
  PictureMenu? pictureMenu(String chat) => _menus[chat] ?? switch (store.pictureMenu(chat)) {
        null => null,
        final kept => switch (PictureMenu.parse(kept)) { null => null, final menu => _menus[chat] = menu },
      };
  final _menus = <String, PictureMenu>{};

  /// Who waits for its answer, by the id of the question.
  final _menuAsked = <String, (String chat, Completer<bool> answer)>{};

  /// Asks the bot what it can do now. False when it didn't say.
  Future<bool> askPictureMenu(String chat, {String order = 'menu', Duration patience = const Duration(seconds: 10)}) async {
    if (_closed || _state != LinkState.online) return false;
    final id = _newId();
    final answer = Completer<bool>();
    _menuAsked[id] = (chat, answer);
    // From here on: fetching its keys can take as long.
    final late = Timer(patience, () => answer.isCompleted ? null : answer.complete(false));
    unawaited(() async {
      try {
        final sealed = await omemo.seal(chat, order);
        if (!_closed && !answer.isCompleted && sealed != null && await _post(menuMessage(chat, id, sealed))) return;
      } on Exception {
        // As when it doesn't answer.
      }
      if (!answer.isCompleted) answer.complete(false);
    }());
    try {
      return await answer.future;
    } finally {
      late.cancel();
      _menuAsked.remove(id);
    }
  }

  /// Has the bot keep how the user wants to see one of its LoRAs. False when it
  /// did not say that it did.
  Future<bool> placeLora(String chat, String name, LoraPlace place) async {
    if (!await askPictureMenu(chat, order: 'menu ${jsonEncode({name: place.toJson()})}')) return false;
    if (!_closed) _dropHidden(chat);
    return true;
  }

  /// Has the bot cancel the job of its message [id]. False when it did not say
  /// that it did.
  Future<bool> cancelPicture(String chat, String id) => askPictureMenu(chat, order: 'cancel $id');

  /// The picture that the bot is making now, or else the first that waits.
  (ChatMessage, PictureJob)? pictureInWork(String chat) {
    if (!takesOptions(chat)) return null;
    (ChatMessage, PictureJob)? waiting;
    for (final m in store.messages(chat, limit: 50)) {
      if (m.mine || m.retracted) continue;
      final job = PictureJob.parse(m.body);
      if (job == null) continue;
      if (!job.waits) return (m, job);
      waiting = (m, job); // from the newest to the oldest
    }
    return waiting;
  }

  /// When the bot said what stands in [m] now, as far as this app saw it.
  DateTime saidAt(ChatMessage m) {
    if (_said case (final id, final body, final at) when id == m.id && body == m.body) return at;
    final now = DateTime.now();
    _said = (m.id, m.body, now);
    return now;
  }
  (String id, String body, DateTime at)? _said;

  /// Has the computer add the one behind [link], for all models that it has a
  /// version for. False when the bot did not say that it will. How it goes is
  /// in the menu, under [id].
  Future<bool> addLora(String chat, String id, String link, LoraPlace place) =>
      askPictureMenu(chat, order: 'add ${jsonEncode({'id': id, 'link': link, ...place.toJson()})}');

  /// Has the computer delete it, for all models. False when it is not known to
  /// be gone. What is chosen goes with the new menu.
  Future<bool> deleteLora(String chat, String name) => askPictureMenu(chat, order: 'delete $name');

  /// Whether the hidden LoRAs are on the list for now, on this device. Until
  /// the chat is cleared, or they are put away again.
  bool showsHiddenLoras(String chat) => store.showsHiddenLoras(chat);
  void showHiddenLoras(String chat, bool on) {
    if (_closed) return;
    store.setShowsHiddenLoras(chat, on);
    _dropHidden(chat);
  }

  /// One that can't be seen is not chosen. Also when the computer is off.
  void _dropHidden(String chat) {
    final hidden = {
      if (!showsHiddenLoras(chat))
        for (final m in pictureMenu(chat)?.models ?? const <PictureModel>[])
          for (final l in m.loras)
            if (l.place.hidden) l.name,
    };
    for (final kind in PictureKind.values) {
      final now = pictureOptions(chat, kind), left = hidden.fold(now, (o, name) => o.withLora(name, null));
      if (left.loras.length != now.loras.length) _keepOptions(chat, kind, left);
    }
    _changed();
  }

  /// Takes the bot's answer. True when [message] is one, asked for or not.
  bool _heardMenu(XMLNode message) {
    final menu = message.firstTag('menu', xmlns: menuNs);
    if (menu == null) return false;
    final from = bare('${message.attributes['from'] ?? ''}').toLowerCase();
    final sealed = message.firstTag('encrypted', xmlns: omemoNs);
    final (chat, answer) = _menuAsked[menu.attributes['for']] ?? ('', null);
    if (answer == null || chat != from || sealed == null || message.attributes['type'] == 'error') return true;
    unawaited(omemo.inTurn(() async {
      final opened = await omemo.open(sealed, from);
      if (_closed) return;
      store.keys.commit();
      final read = opened == null || opened.secrecy == Secrecy.unreadable ? null : PictureMenu.parse(opened.text);
      if (read != null) {
        _menus[chat] = read;
        store.setPictureMenu(chat, opened!.text);
        // What the bot no longer has would only fail.
        if (read.ready) {
          for (final kind in PictureKind.values) {
            _keepOptions(chat, kind, pictureOptions(chat, kind).fitting(read, kind, hidden: showsHiddenLoras(chat)));
          }
        }
      }
      if (!answer.isCompleted) answer.complete(read != null);
      _changed();
    }).whenComplete(() => omemo.settle(_answers)).catchError((Object _) {
      if (!answer.isCompleted) answer.complete(false);
    }));
    return true;
  }

  Map<PictureKind, PictureOptions> _optionsOf(String chat) => switch (store.pictureOptions(chat)) {
        null => {},
        final kept => {
            for (final MapEntry(:key, :value) in (jsonDecode(kept) as Map).entries)
              for (final kind in PictureKind.values)
                if (kind.name == key) kind: PictureOptions.fromJson(value),
          },
      };

  /// What goes with the next prompts, until something else is chosen or the
  /// chat is cleared.
  PictureOptions pictureOptions(String chat, PictureKind kind) => _optionsOf(chat)[kind] ?? const PictureOptions();

  void _keepOptions(String chat, PictureKind kind, PictureOptions options) {
    final all = _optionsOf(chat)..[kind] = options;
    store.setPictureOptions(chat, jsonEncode({for (final o in all.entries) if (!o.value.isEmpty) o.key.name: o.value.toJson()}));
  }

  void setPictureOptions(String chat, PictureKind kind, PictureOptions options) {
    if (_closed) return;
    _keepOptions(chat, kind, options);
    _changed();
  }

  /// Whether the next prompt changes a picture: one goes with it, or it
  /// answers a message with one, or the user has chosen so.
  PictureKind nextPicture(String chat) => _withOne(chat) || editsPictures(chat) ? PictureKind.edit : PictureKind.fresh;

  /// The user wants to change pictures, so a prompt without one is a mistake.
  bool editsPictures(String chat) => _edits.contains(chat);
  final _edits = <String>{};

  void setEditsPictures(String chat, bool edits) {
    if (_closed) return;
    edits ? _edits.add(chat) : _edits.remove(chat);
    _changed();
  }

  /// [text] is a prompt that needs a picture, and there is none.
  bool lacksPicture(String chat, String text) =>
      takesOptions(chat) && editsPictures(chat) && !_withOne(chat) && !PictureOptions.isAgain(text) && !PictureOptions.isOrder(text);

  bool _withOne(String chat) {
    if (attached(chat).any((f) => f.isPicture)) return true;
    final quote = answering(chat);
    if (quote == null) return false;
    final m = store.messages(chat, limit: 500).where((m) => m.mine == quote.mine && m.id == quote.id).firstOrNull;
    // When it is done, its message about that stands for the picture.
    return m != null && (_pictureOf(m) != null || !m.mine && m.body.startsWith('Done'));
  }

  /// What the bot makes of [text]. "again" is what it repeats: the job of the
  /// message that is answered, or else the last one.
  PictureKind kindOfPrompt(String chat, String text) =>
      (PictureOptions.isAgain(text) ? _repeated(chat, answering(chat)) : null) ?? nextPicture(chat);

  /// Goes through the chat as the bot did. Null when there was no job.
  PictureKind? _repeated(String chat, Quote? quote) {
    final models = pictureMenu(chat)?.models ?? const [];
    final kinds = <(bool, String), PictureKind>{};
    final withPicture = <(bool, String)>{};
    // It says "Done" in the message above each picture.
    final done = <String>[];
    PictureKind? last;
    ChatMessage? prompt; // the last thing sent, if it was one
    var held = false; // a picture that waits for its prompt
    for (final m in store.messages(chat, limit: 2000).reversed) {
      final key = (m.mine, m.id);
      final picture = _pictureOf(m) != null;
      final isDone = !m.mine && m.body.startsWith('Done');
      if (picture || isDone) withPicture.add(key);
      if (!m.mine) {
        final name = RegExp(r'^Done with (\S+)').firstMatch(m.body)?[1];
        final makes = models.where((a) => a.name == name).firstOrNull?.makes;
        final kind = picture && done.isNotEmpty
            ? kinds[(false, done.removeAt(0))]
            : makes != null && makes.length == 1
                ? makes.single
                : last;
        if (kind != null) kinds[key] = kind;
        if (isDone) done.add(m.id);
        continue;
      }
      if (m.retracted) continue;
      final text = PicturePrompt.parse(m.body.split('\n').where((l) => !m.urls.contains(l.trim())).join('\n')).prompt;
      if (text.isEmpty) {
        if (!picture) continue;
        // It is sent right after the text that it belongs to.
        if (prompt != null && m.at.difference(prompt.at).inSeconds < 10) {
          last = kinds[(true, prompt.id)] = PictureKind.edit;
        } else {
          held = true;
        }
        continue;
      }
      prompt = null;
      if (PictureOptions.isOrder(text)) continue;
      final about = switch (m.quote) { null => null, final q => (q.mine, q.id) };
      if (PictureOptions.isAgain(text)) {
        last = kinds[about] ?? last;
      } else {
        last = picture || held || withPicture.contains(about) ? PictureKind.edit : PictureKind.fresh;
        held = false;
        prompt = m;
      }
      if (last != null) kinds[key] = last;
    }
    return quote == null ? last : kinds[(quote.mine, quote.id)] ?? last;
  }

  /// Null for what it shows of a picture that it is still making: that has the
  /// step above it.
  static String? _pictureOf(ChatMessage m) {
    final url = m.retracted ? null : m.urls.where((u) => isSealedFile(u) && isPicture(u)).firstOrNull;
    return url != null && !m.mine && !m.body.trimLeft().startsWith(url) ? null : url;
  }

  /// The picture bot forgets its pictures: an answer to one says where it is.
  Quote? _withPicture(String chat, Quote? quote) {
    if (quote == null || !takesOptions(chat)) return quote;
    final messages = store.messages(chat, limit: 2000).reversed;
    String? found;
    // It draws one after the other, and says "Done" in the message above each.
    final done = <String>[];
    for (final m in messages) {
      final picture = _pictureOf(m);
      if (m.id == quote.id && m.mine == quote.mine && picture != null) {
        found = picture;
        break;
      }
      if (m.mine) continue;
      if (picture == null) {
        if (m.body.startsWith('Done')) done.add(m.id);
      } else if (done.isNotEmpty && done.removeAt(0) == quote.id && !quote.mine) {
        found = picture;
        break;
      }
    }
    return found == null ? quote : Quote(id: quote.id, mine: quote.mine, text: quote.text, sender: quote.sender, picture: found);
  }

  /// [text] with what was chosen. A seed is for one time only: with it kept,
  /// each prompt would give the same picture again.
  String withPictureOptions(String chat, String text) => takesOptions(chat) ? _withOptions(chat, text, kindOfPrompt(chat, text)) : text;

  String _withOptions(String chat, String text, PictureKind kind) {
    final options = pictureOptions(chat, kind);
    final all = options.addTo(text);
    if (all != text && options.seed != null && PictureOptions.takesSeed(text)) setPictureOptions(chat, kind, options.withSeed(null));
    return all;
  }

  /// A picture that the bot has finished, so that it can be repeated.
  bool canRepeat(String chat, ChatMessage message) => takesOptions(chat) && !message.mine && _pictureOf(message) != null;

  /// Asks the bot for [picture] once more. What is being written, and what that
  /// answers, stays as it is.
  void repeat(String chat, ChatMessage picture, Repeat how) {
    if (_closed) return;
    final quote = quoteOf(picture);
    _answerPicture(chat, quote, _withOptions(chat, how.order, _repeated(chat, quote) ?? PictureKind.fresh));
  }

  bool canUpscale(String chat) => takesOptions(chat) && (pictureMenu(chat)?.upscales ?? false);

  /// Asks the bot to make [picture] [times] as large.
  void upscale(String chat, Quote picture, int times) {
    if (!_closed) _answerPicture(chat, picture, 'upscale ${times}x');
  }

  bool canExtend(String chat) => takesOptions(chat) && (pictureMenu(chat)?.of(PictureKind.edit).any((m) => m.extends_) ?? false);

  /// Asks the bot to make [picture] larger on these [sides], by [percent] of it
  /// each. [scene] can say what the whole shows.
  void extend(String chat, Quote picture, Set<PictureSide> sides, int percent, [String scene = '']) {
    if (_closed || sides.isEmpty) return;
    final where = [for (final s in PictureSide.values) if (sides.contains(s)) '${s.name}:$percent'].join(',');
    // The bot knows this word as none.
    final text = scene.trim().isEmpty ? 'extend' : scene.trim();
    _answerPicture(chat, picture, '${_withOptions(chat, text, PictureKind.edit)} --extend $where');
  }

  /// For an answer to [m].
  static Quote quoteOf(ChatMessage m) => Quote(id: m.id, mine: m.mine, text: quotable(m), sender: m.sender);

  void _answerPicture(String chat, Quote quote, String text) {
    _used();
    store.addWaiting(chat, _newId(), text, _after(chat), quote: quote, encrypted: encryptsTo(chat));
    _changed();
    _flush();
  }

  /// Adds the messages of a backup. Throws [BackupError].
  Future<int> restore(File backup, String password) async {
    final n = await readBackup(backup, store: store, account: account, password: password, files: keptFiles);
    _changed();
    return n;
  }

  /// Signing out for good.
  Future<void> leave() async {
    if (_state == LinkState.online) await omemo.leave().timeout(const Duration(seconds: 5), onTimeout: () {});
  }

  Future<void> _sendWaiting(String id, Stanza message) async {
    // Dropped: the link won't send it again on a resumed stream, so the next
    // flush has to.
    if (!await _post(message)) _underway.remove(id);
  }

  static String _newId() => const Uuid().v4();

  /// The people in a group, to name them in a message. Null in another chat.
  Mentions? mentions(String chat) {
    final group = groups[chat];
    if (group == null) return null;
    return Mentions({for (final a in group.members.keys) a: a == account ? _ownName : person(a)?.title ?? chosenName(a) ?? a.split('@').first}, account);
  }

  String get _ownName => switch (Contact(address: account, chosen: _chosen[account] ?? '').title) {
        '' => '',
        final t => t[0].toUpperCase() + t.substring(1),
      };

  /// A message without what this device calls people.
  String _toSend(String chat, String text) => mentions(chat)?.written(text) ?? text;

  /// Whether a message of someone else names this account.
  bool namesMe(String chat, ChatMessage m) => !m.mine && !m.retracted && (mentions(chat)?.namesMe(m.body) ?? false);

  /// Answers from a notification.
  String reply(String chat, String text) => sendAside(chat, _toSend(chat, text));

  void send(String chat, String text) {
    final body = _toSend(chat, text.trim());
    if (body.isEmpty) return;
    _used();
    _stopTyping(chat, quietly: true);
    final id = _newId();
    store.addWaiting(chat, id, body, _after(chat), quote: _answering.remove(chat), encrypted: encryptsTo(chat));
    if (newPreview(chat) case final about? when links(body).contains(about.url)) store.setPreview(chat, id, about.toJson(), mine: true);
    lookAt(chat, '');
    _changed();
    _flush();
  }

  // ------------------------------------------------------------ link previews

  /// The link in what is being written in a chat, and what its page says.
  final _links = <String, ({String url, Timer timer, LinkPreview? about})>{};
  LinkPreview? newPreview(String chat) => _links[chat]?.about;

  /// The user doesn't want them for these.
  final _bareLinks = <(String, String)>{};

  /// [text] is being written in a chat: looks at the first link in it, once
  /// nothing was typed for a moment. Only where it can be sent encrypted.
  void lookAt(String chat, String text) {
    if (_closed) return;
    final url = store.noPreviews || Gif.parse(text) != null || isAgent(chat) || isBot(chat) || !encryptsTo(chat)
        ? null
        : links(text).where((l) => !_bareLinks.contains((chat, l))).firstOrNull;
    final before = _links[chat];
    if (before?.url == url) return;
    before?.timer.cancel();
    if (url == null) {
      _links.remove(chat);
    } else {
      _links[chat] = (url: url, about: null, timer: Timer(const Duration(milliseconds: 700), () => unawaited(_look(chat, url))));
    }
    if (before?.about != null) _changed();
  }

  Future<void> _look(String chat, String url) async {
    final about = await _fetchPreview(url);
    final now = _links[chat];
    if (_closed || about == null || now == null || now.url != url) return;
    _links[chat] = (url: url, about: about, timer: now.timer);
    _changed();
  }

  /// This link goes without.
  void dropPreview(String chat) {
    final url = _links[chat]?.url;
    if (url == null) return;
    _bareLinks.add((chat, url));
    lookAt(chat, '');
  }

  void setPreviews(bool on) {
    store.noPreviews = !on;
    if (!on) _links.keys.toList().forEach((c) => lookAt(c, ''));
    _changed();
  }

  /// What came with a link in a message. Kept: a picture that is decoded again
  /// each time flickers.
  LinkPreview? previewOf(String chat, ChatMessage m) {
    if (m.retracted || !m.body.contains('https://')) return null;
    final json = store.preview(chat, m.id, mine: m.mine) ?? '';
    if (json.isEmpty) return null;
    if (_previews.length > 200) _previews.clear();
    return _previews.putIfAbsent((json, m.body), () => LinkPreview.parse(json, body: m.body));
  }

  final _previews = <(String, String), LinkPreview?>{};

  /// Of one's own message it goes for everyone, of another only here.
  void removePreview(String chat, ChatMessage m) {
    if (_closed) return;
    store.dropPreview(chat, m.id, mine: m.mine);
    if (canEdit(chat, m)) _change(chat, m.id, m.body);
    _changed();
  }

  /// Sends a text that has nothing to do with the message box. Returns its id.
  String sendAside(String chat, String text, {String? id}) {
    id ??= _newId();
    store.addWaiting(chat, id, text.trim(), _after(chat), encrypted: encryptsTo(chat));
    _changed();
    _flush();
    return id;
  }

  /// Sends messages from another chat on to this one. False, and nothing sent,
  /// when that would take something encrypted to a chat that is not, unless
  /// the user wants that: then [open] decrypts the files, and they are uploaded
  /// again as they are. An agent gets all as one message, and is told [from]
  /// whom: it would take them for the user's own words.
  ///
  /// Throws [LinkError], and what [open] throws.
  Future<bool> forward(String chat, List<ChatMessage> messages, {String? from, Future<Uint8List> Function(String url)? open}) async {
    if (_state == LinkState.online && !isAgent(chat) && !groups.has(chat)) await omemo.look(chat);
    if (_closed) return false;
    final sealing = encryptsTo(chat);
    final bare = <String, String>{};
    if (!sealing && messages.any((m) => m.secrecy != Secrecy.plain || m.urls.any(isSealedFile))) {
      if (open == null) return false;
      for (final url in {for (final m in messages) ...[...m.urls.where(isSealedFile), for (final link in _sealedLink.allMatches(m.body)) link[0]!]}) {
        final name = fileName(url);
        bare[url] = await _link.upload(name, await open(url), lookupMimeType(name) ?? 'application/octet-stream');
        if (_closed) return false;
      }
    }
    String body(ChatMessage m) => m.body.replaceAllMapped(_sealedLink, (link) => bare[link[0]] ?? link[0]!);
    List<String> urls(ChatMessage m) => [for (final url in m.urls) bare[url] ?? url];
    if (isAgent(chat)) {
      store.addWaiting(chat, _newId(), [if (from != null) tr('Forwarded from {0}:', [from]), for (final m in messages) body(m)].join('\n'), _after(chat),
          urls: [for (final m in messages) ...urls(m)]);
    }
    for (final m in isAgent(chat) ? const <ChatMessage>[] : messages) {
      // Other apps show an encrypted file only when it is all of a message.
      store.addWaiting(chat, _newId(), body(m), _after(chat), urls: urls(m), encrypted: sealing);
    }
    _changed();
    _flush();
    return true;
  }

  void star(String chat, List<ChatMessage> messages, bool on) {
    if (on) used(Feature.star);
    for (final m in messages) {
      store.star(chat, m, on);
    }
    _changed();
  }

  void arrange(String chat, {bool? pinned, bool? archived, DateTime? mutedUntil}) {
    store.arrange(chat, pinned: pinned, archived: archived, mutedUntil: mutedUntil);
    _changed();
  }

  /// What a chat's next message answers.
  Quote? answering(String chat) => _answering[chat];
  final _answering = <String, Quote>{};

  void answerTo(String chat, ChatMessage? message) {
    endEdit(chat);
    _marked.remove(chat); // it was for the picture before
    if (message == null) {
      _answering.remove(chat);
    } else {
      _answering[chat] = quoteOf(message);
    }
    _changed();
  }

  /// Now, or just after the newest message if this device's clock is behind:
  /// what is written last must come last.
  DateTime _after(String chat) {
    final now = DateTime.now().toUtc();
    final newest = store.messages(chat, limit: 1).firstOrNull?.at;
    return newest == null || newest.isBefore(now) ? now : newest.add(const Duration(milliseconds: 1));
  }

  void retry(String chat, String id) {
    store.retry(chat, id);
    _underway.remove(id);
    _changed();
    _flush();
  }

  /// The files added to a chat's next message.
  List<Attachment> attached(String chat) => _attached[chat] ?? const [];
  final _attached = <String, List<Attachment>>{};

  /// Its message is on the way up, with its files.
  bool isSending(String chat) => _sending.contains(chat);
  final _sending = <String>{};

  /// The largest file the server takes. Null when it can't be asked, or
  /// doesn't say.
  Future<int?> maxFileSize() async {
    if (_state != LinkState.online) return null;
    try {
      return await _link.maxFileSize();
    } on LinkError {
      return null;
    }
  }

  void attach(String chat, Attachment file) {
    if (_closed) return;
    (_attached[chat] ??= []).add(file);
    _changed();
  }

  /// Asks the chat to show its new files large, before they are sent, and to
  /// say [note] there.
  void lookOver(String chat, {String? note}) {
    if (_closed) return;
    _toLookOver[chat] = (note: note);
    _changed();
  }

  /// Whether that was asked. Only the first to call it is told.
  ({String? note})? takeLookOver(String chat) => _toLookOver.remove(chat);
  final _toLookOver = <String, ({String? note})>{};

  /// Chooses what of a waiting [file] is sent.
  void trim(String chat, Attachment file, {required ({Duration start, Duration end})? part, required bool mute}) {
    if (isSending(chat)) return;
    file.video!
      ..part = part
      ..mute = mute;
    file._url = null;
    _changed();
  }

  /// Adds [text] to what is being written there.
  void write(String chat, String text) {
    if (_closed) return;
    endEdit(chat);
    final draft = drafts[chat] ?? '';
    drafts[chat] = draft.trim().isEmpty ? text : '${draft.trimRight()}\n$text';
    lookAt(chat, drafts[chat]!);
    _changed();
  }

  /// Puts an edited file in the place of [old].
  void replace(String chat, Attachment old, Attachment by) {
    final files = _attached[chat];
    final i = files?.indexOf(old) ?? -1;
    if (i < 0 || isSending(chat)) return;
    if (identical(old, toMark(chat))) _marked.remove(chat);
    files![i] = by;
    _changed();
  }

  /// What is to change of the next picture for the bot, see `markArea`.
  Uint8List? marked(String chat) => _marked[chat]?.bytes;
  final _marked = <String, Attachment>{};

  /// See [toMark] for the picture that it is of.
  void mark(String chat, Uint8List? mask) {
    if (_closed || isSending(chat)) return;
    if (mask == null) {
      _marked.remove(chat);
    } else {
      _marked[chat] = Attachment(name: 'mask.png', bytes: mask, mime: 'image/png');
    }
    _changed();
  }

  /// Whether the bot can change a part only.
  bool canMark(String chat) => takesOptions(chat) && (pictureMenu(chat)?.of(PictureKind.edit).any((m) => m.masks) ?? false);

  /// The attached picture that a mark would be for. The one that is answered
  /// would come before it.
  Attachment? toMark(String chat) => _answering[chat] != null ? null : attached(chat).where((f) => f.isPicture).firstOrNull;

  /// The address of the picture in [message], or null.
  String? pictureIn(ChatMessage message) => _pictureOf(message);

  /// The picture that [quote] is about.
  String? pictureBehind(String chat, Quote? quote) => _withPicture(chat, quote)?.picture;

  /// The picture that [prompt] is about: the one it answers, or else the one
  /// that went with it, which is a message of its own.
  String? pictureToChange(String chat, ChatMessage prompt) {
    if (prompt.quote case final quote?) return pictureBehind(chat, quote);
    final messages = store.messages(chat, limit: 2000);
    final at = messages.indexWhere((m) => m.id == prompt.id && m.mine == prompt.mine);
    final next = messages.take(at < 0 ? 0 : at).where((m) => m.mine).lastOrNull;
    return next == null ? null : _pictureOf(next);
  }

  void detach(String chat, Attachment file) {
    if (identical(file, toMark(chat))) _marked.remove(chat);
    if (_attached[chat]?.remove(file) ?? false) file.video?.delete();
    _changed();
  }

  /// Sends the added files and the text as one message. Throws [LinkError]
  /// when a file can't be sent; then all of it stays as it was.
  Future<void> sendWithFiles(String chat, String text) async {
    text = _toSend(chat, text);
    final files = [...attached(chat)];
    final mask = _marked[chat];
    if (files.isEmpty && mask == null || !_sending.add(chat)) return;
    _changed();
    try {
      if (!isAgent(chat) && !groups.has(chat)) await omemo.look(chat);
      if (_closed) return;
      final sealing = encryptsTo(chat);
      for (final f in files) {
        // One that is up already stays there for the next try.
        if (f._url == null || isSealedFile(f._url!) != sealing) {
          final now = await _ready(chat, f);
          if (_closed) return;
          f._url = await (sealing ? _uploadSealed(now) : _link.upload(now.name, now.bytes, now.mime));
        }
        if (_closed) return;
      }
      if (mask != null) {
        // Its address has the key with it.
        if (!sealing) throw LinkError(tr('Not encrypted'));
        mask._url ??= await _uploadSealed(mask);
        if (_closed) return;
        text = '${text.trim()} --mask ${mask._url}';
      }
      final urls = [for (final f in files) f._url!];
      used(Feature.file);
      if (sealing) {
        // Other apps show an encrypted file only when it is all of a message.
        final quote = _answering.remove(chat);
        for (final (i, part) in [if (text.trim().isNotEmpty) text.trim(), ...urls].indexed) {
          store.addWaiting(chat, _newId(), part, _after(chat),
              urls: [if (isSealedFile(part)) part], quote: i == 0 ? quote : null, encrypted: true);
        }
      } else {
        store.addWaiting(chat, _newId(), [if (text.trim().isNotEmpty) text.trim(), ...urls].join('\n'), _after(chat), urls: urls, quote: _answering.remove(chat));
      }
      _attached.remove(chat);
      for (final f in files) {
        f.video?.delete();
      }
      _marked.remove(chat);
      drafts.remove(chat);
      lookAt(chat, '');
    } finally {
      _sending.remove(chat);
      _changed();
    }
    _flush();
  }

  /// A waiting video as it goes up. Throws [LinkError].
  Future<Attachment> _ready(String chat, Attachment f) async {
    final video = f.video;
    if (video == null) return f;
    try {
      final made = await video.ready(smaller: !isAgent(chat));
      if (made == null) throw LinkError(tr('Couldn\'t trim {0}. Nothing was sent.', [f.name]));
      final most = await maxFileSize();
      if (most != null && made.bytes.length > most) {
        throw LinkError(tr('{0} is too big ({1}). The limit is {2}.', [f.name, megabytes(made.bytes.length), megabytes(most)]));
      }
      return made.made
          ? Attachment(name: '${p.basenameWithoutExtension(f.name)}.mp4', bytes: made.bytes, mime: 'video/mp4')
          : Attachment(name: f.name, bytes: made.bytes, mime: f.mime);
    } on FileSystemException {
      throw LinkError(tr('Can\'t read {0}.', [f.name]));
    }
  }

  /// Sends an attached picture by itself, encrypted, for an order that answers
  /// it. What is being written stays. Throws [LinkError], and then it is still
  /// attached. Null when something is being sent already.
  Future<Quote?> sendPicture(String chat, Attachment picture) async {
    if (!_sending.add(chat)) return null;
    _changed();
    try {
      await omemo.look(chat);
      if (_closed) return null;
      if (!encryptsTo(chat)) throw LinkError(tr('Not encrypted'));
      if (picture._url == null || !isSealedFile(picture._url!)) picture._url = await _uploadSealed(picture);
      if (_closed) return null;
      used(Feature.file);
      final (id, url) = (_newId(), picture._url!);
      store.addWaiting(chat, id, url, _after(chat), urls: [url], encrypted: true);
      detach(chat, picture);
      return quoteOf(store.messages(chat).firstWhere((m) => m.id == id));
    } finally {
      _sending.remove(chat);
      _changed();
      _flush();
    }
  }

  /// Sends a voice message by itself, encrypted. False when it couldn't: then
  /// it waits with what is being written in that chat.
  Future<bool> sendVoice(String chat, Uint8List bytes) async {
    used(Feature.voiceMessage);
    final voice = Attachment(name: recordingName, bytes: bytes, mime: 'audio/mp4');
    try {
      final url = await _uploadSealed(voice);
      if (_closed) return false;
      store.addWaiting(chat, _newId(), url, _after(chat), urls: [url], encrypted: true);
      _changed();
      _flush();
      return true;
    } on LinkError {
      attach(chat, voice);
      return false;
    }
  }

  /// Sends how a game went: [text], and then [picture]. Without a connection the
  /// text goes alone, with [instead]. Last is the line [play]: which game it was.
  Future<void> sendResult(String chat, String text, Uint8List picture, {required String play, String instead = ''}) async {
    final file = Attachment(name: 'result.png', bytes: picture, mime: 'image/png');
    String? url;
    var sealing = true;
    try {
      if (!groups.has(chat)) await omemo.look(chat);
      if (_closed) return;
      sealing = encryptsTo(chat);
      url = await (sealing ? _uploadSealed(file) : _link.upload(file.name, file.bytes, file.mime));
    } on LinkError {
      // The text says it too.
    }
    if (_closed) return;
    if (url == null) {
      sendAside(chat, '$text$instead\n$play');
    } else if (sealing) {
      // Other apps show an encrypted file only when it is all of a message.
      sendAside(chat, '$text\n$play');
      store.addWaiting(chat, _newId(), url, _after(chat), urls: [url], encrypted: true);
    } else {
      store.addWaiting(chat, _newId(), '$text\n$play\n$url', _after(chat), urls: [url]);
    }
    _changed();
    _flush();
  }

  /// Sends a sticker by itself. Throws [LinkError].
  Future<void> sendSticker(String chat, Uint8List bytes) async {
    used(Feature.sticker);
    if (!groups.has(chat)) await omemo.look(chat);
    if (_closed) return;
    final sealing = encryptsTo(chat);
    final sticker = Attachment(name: 'cut$stickerEnd', bytes: bytes, mime: 'image/png');
    final url = await (sealing ? _uploadSealed(sticker) : _link.upload('${_newId()}$stickerEnd', bytes, sticker.mime));
    if (_closed) return;
    store.addWaiting(chat, _newId(), url, _after(chat), urls: [url], encrypted: sealing);
    _changed();
    _flush();
  }

  /// The server learns only how the name ends, which tells other apps to show a
  /// picture. The rest of it goes along encrypted.
  Future<String> _uploadSealed(Attachment f) async {
    final sealed = await sealFile(f.bytes);
    final end = f.name.endsWith(stickerEnd) ? stickerEnd : RegExp(r'\.[A-Za-z0-9]{1,8}$').firstMatch(f.name)?[0]?.toLowerCase() ?? '';
    final url = await _link.upload(sealName(f.name, sealed.key, end), sealed.bytes, 'application/octet-stream');
    unawaited(keptFiles.keep(sealedAddress(url, ''), sealed.bytes));
    return sealedAddress(url, sealed.key);
  }

  /// A request to the server. Throws [LinkError].
  Future<XMLNode> ask(Stanza iq) => _link.request(iq);

  /// Asks the chat server to send this account's notifications to a device, or
  /// with null to stop. False when it didn't.
  Future<bool> notify(String device, Map<String, Object>? wants) async {
    try {
      await _link.request(Stanza.iq(type: 'set', children: [
        XMLNode.xmlns(tag: 'device', xmlns: 'urn:dispatch:push:0', attributes: {
          'id': device,
          if (wants != null)
            for (final k in const ['platform', 'token', 'voip', 'system', 'version'])
              if (wants[k] case final value?) k: '$value',
        }),
      ]));
      return true;
    } on LinkError catch (e) {
      // Not one that knows Dispatch.
      return switch (e.message) {
        'service-unavailable' || 'feature-not-implemented' => _notifyElsewhere(device, wants),
        _ => false,
      };
    }
  }

  /// Only those who make the app can send to it through Apple and Google. So any
  /// other chat server tells this address when there is something new, and
  /// nothing of what it is (XEP-0357).
  static const pushGate = 'dispatch-push.merlot.family';

  /// What such a notification says it is about: no chat has it.
  static const pushedNew = 'new@push';

  /// Whether this chat server can have notifications sent. Null when unknown.
  bool? get canNotify => _canNotify;
  bool? _canNotify;

  /// Whether its notifications only say that there is something new.
  bool get notifiesNewOnly => _notifiesNewOnly;
  bool _notifiesNewOnly = false;

  Future<bool> _notifyElsewhere(String device, Map<String, Object>? wants) async {
    const ns = 'urn:xmpp:push:0';
    Future<bool> has(String to) async {
      try {
        final about = await _link.request(Stanza.iq(to: to, type: 'get', children: [
          XMLNode.xmlns(tag: 'query', xmlns: 'http://jabber.org/protocol/disco#info'),
        ]));
        return about.firstTag('query')?.findTags('feature').any((f) => f.attributes['var'] == ns) ?? false;
      } on LinkError {
        return false;
      }
    }

    // By the rules it is the account that has it. Some servers say it of themselves.
    final can = await has(account) || await has(account.split('@').last);
    if (_canNotify != can) {
      _canNotify = can;
      _changed();
    }
    // Nothing to try again.
    if (!can) return true;
    try {
      final reply = await _link.request(Stanza.iq(to: pushGate, type: 'set', children: [
        XMLNode.xmlns(tag: 'device', xmlns: 'urn:dispatch:push:0', attributes: {
          'id': device,
          if (wants != null)
            for (final k in const ['platform', 'token', 'system', 'version'])
              if (wants[k] case final value?) k: '$value',
        }),
      ]));
      final node = reply.firstTag('node')?.attributes['node'];
      if (node is! String) return false;
      await _link.request(Stanza.iq(type: 'set', children: [
        XMLNode.xmlns(tag: wants == null ? 'disable' : 'enable', xmlns: ns, attributes: {'jid': pushGate, 'node': node}),
      ]));
      _notifiesNewOnly = wants != null;
      return true;
    } on LinkError {
      return false;
    }
  }

  /// Answers a permission prompt, the way the agents take it: with a reaction,
  /// so that it can't land on another prompt. Returns false when offline: an
  /// answer sent later could surprise. A bot gets a reply with the word instead:
  /// reactions are not encrypted.
  bool answer(String chat, ChatMessage prompt, Answer answer) {
    if (!isBot(chat)) return react(chat, prompt.id, answer.emoji);
    if (_state != LinkState.online) return false;
    final quote = Quote(id: prompt.id, mine: false, text: quotable(prompt), sender: prompt.sender);
    store.addWaiting(chat, _newId(), answer.text, _after(chat), quote: quote, encrypted: encryptsTo(chat));
    _changed();
    _flush();
    return true;
  }

  /// Sets this account's reaction to a message, or takes it away with null.
  /// Returns false when offline.
  bool react(String chat, String id, String? emoji) {
    if (_state != LinkState.online) return false;
    if (emoji != null) used(Feature.reaction);
    store.react(chat, id, emoji);
    unawaited(_post(reactionMessage(chat, _newId(), id, [?emoji])));
    _changed();
    return true;
  }

  void markRead(String chat) {
    final id = store.markRead(chat);
    if (id == null) return;
    // A group's gets there in any case, for the account's other devices.
    if (isAgent(chat) || groups.has(chat) || !store.hidesRead) unawaited(_post(displayedMessage(chat, _newId(), id, shown: groups.has(chat) && !store.hidesRead)));
    _changed();
  }

  final _loading = <String>{};

  /// Fetches older messages from the archive, until there is something new to
  /// show or nothing more.
  Future<void> loadOlder(String chat) async {
    if (_state != LinkState.online || groups.has(chat) || hides(chat) || !_loading.add(chat)) return;
    try {
      final had = store.count(chat);
      for (var i = 0; i < 10; i++) {
        final (:from, :complete) = store.olderFrom(chat);
        if (complete) return;
        final page = await _link.archive(jid: chat, before: from, max: 50);
        if (_closed) return;
        await _read(
            page,
            (read, and) => store.addOlder(chat, read,
                from: page.messages.firstOrNull?.id, complete: page.complete || page.messages.isEmpty || _emptied(chat, page), and: and),
            old: true);
        if (_closed) return;
        _changed();
        if (store.count(chat) > had) return;
      }
    } on Exception {
      // The screen asks again when it is scrolled.
    } finally {
      _loading.remove(chat);
    }
  }

  /// All before a message that was cleared was cleared too.
  bool _emptied(String chat, ArchivePage page) =>
      canClear(chat) && page.messages.any((m) => m.message.firstTag('emptied', xmlns: clearNs) != null);

  final _wanted = <String>{};
  final _pictures = <String, Uint8List?>{};
  bool _fetching = false;

  /// The contact's picture: a drawing on nothing, for the screen to put a
  /// background behind. Null until there is one.
  Uint8List? picture(String chat) {
    // A group's comes with its members: groups.dart.
    if (!groups.has(chat) && _wanted.add(chat)) unawaited(_fetchPictures());
    return _pictures.putIfAbsent(chat, () {
      final kept = store.picture(chat)?.png;
      return kept == null ? null : Uint8List.fromList(kept);
    });
  }

  final _fetched = <String>{};

  /// One at a time, once per start.
  Future<void> _fetchPictures() async {
    if (_fetching || !_caughtUp) return;
    _fetching = true;
    try {
      while (true) {
        final chat = _wanted.difference(_fetched).firstOrNull;
        if (chat == null) return;
        _fetched.add(chat);
        try {
          var kind = _plain;
          XMLNode? about;
          try {
            about = await _avatar(chat, '$_metadata$kind');
          } on LinkError {
            kind = '';
            about = await _avatar(chat, _metadata);
          }
          final info = about?.firstTag('metadata');
          final hash = (info?.firstTag('info')?.attributes['id'] ?? about?.attributes['id']) as String?;
          if (_closed) return;
          if (kind.isEmpty && info != null && info.children.isEmpty) {
            // Taken away.
            store.removePicture(chat);
            _pictures[chat] = null;
            _changed();
            continue;
          }
          if (hash == null || store.picture(chat)?.hash == hash) continue;
          final data = (await _avatar(chat, '$_data$kind'))?.firstTag('data')?.innerText();
          if (_closed) return;
          if (data == null) continue;
          final png = base64Decode(data.replaceAll(RegExp(r'\s'), ''));
          store.setPicture(chat, hash, png);
          _pictures[chat] = png;
          _changed();
        } on LinkError {
          // It has none, or the connection is gone. The initials do.
        } on FormatException {
          // Not a picture.
        }
      }
    } finally {
      _fetching = false;
    }
  }

  Future<void> _groupPictured(String room, String? hash) async {
    if (store.picture(room)?.hash == hash) return;
    try {
      final png = hash == null ? null : await groups.picture(room);
      if (!_closed && groups.has(room)) _keepPicture(room, hash, png);
    } on LinkError {
      // The next time that the group is looked at.
    }
  }

  void _keepPicture(String chat, String? hash, Uint8List? png) {
    hash == null || png == null ? store.removePicture(chat) : store.setPicture(chat, hash, png);
    _pictures[chat] = png;
    _changed();
  }

  /// Gives a group a picture, or with null takes it away. Throws [LinkError].
  Future<void> setGroupPicture(String room, Uint8List? png) async {
    await groups.setPicture(room, png);
    if (!_closed) _keepPicture(room, png == null ? null : await _hashOf(png), png);
  }

  static Future<String> _hashOf(Uint8List png) async =>
      [for (final b in (await Sha1().hash(png)).bytes) b.toRadixString(16).padLeft(2, '0')].join();

  /// Someone has a new picture, or this account on another device.
  void _heardPicture(XMLNode message) {
    final items = message.firstTag('event', xmlns: 'http://jabber.org/protocol/pubsub#event')?.firstTag('items');
    if (items?.attributes['node'] != _metadata) return;
    final chat = bare(message.attributes['from'] as String? ?? account).toLowerCase();
    final hash = items!.firstTag('item')?.firstTag('metadata')?.firstTag('info')?.attributes['id'];
    if (hash != null && hash == store.picture(chat)?.hash) return;
    if (_fetched.remove(chat)) unawaited(_fetchPictures());
  }

  /// Shows [png], or with null nothing, to the account's contacts. Throws
  /// [LinkError].
  Future<void> setOwnPicture(Uint8List? png) async {
    Future<void> publish(String node, String id, XMLNode content) => _link.request(Stanza.iq(type: 'set', children: [
          XMLNode.xmlns(tag: 'pubsub', xmlns: 'http://jabber.org/protocol/pubsub', children: [
            XMLNode(tag: 'publish', attributes: {'node': node}, children: [
              XMLNode(tag: 'item', attributes: {'id': id}, children: [content]),
            ]),
          ]),
        ]));
    if (png == null) {
      await publish(_metadata, 'current', XMLNode.xmlns(tag: 'metadata', xmlns: _metadata));
      if (_closed) return;
      store.removePicture(account);
    } else {
      final hash = await _hashOf(png);
      await publish(_data, hash, XMLNode.xmlns(tag: 'data', xmlns: _data, text: base64Encode(png)));
      await publish(_metadata, hash, XMLNode.xmlns(tag: 'metadata', xmlns: _metadata, children: [
        XMLNode(tag: 'info', attributes: {'id': hash, 'type': 'image/png', 'bytes': '${png.length}', 'width': '192', 'height': '192'}),
      ]));
      if (_closed) return;
      store.setPicture(account, hash, png);
    }
    _pictures[account] = png;
    _changed();
  }

  // ------------------------------------------------- how people name themselves

  final _chosen = <String, String>{};
  final _asked = <String>{};
  bool _asks = false;

  /// What someone calls themselves, or null when they don't say. Asks for it
  /// when it isn't known.
  String? chosenName(String address) {
    if (!_asked.contains(address) && _isPerson(address) && !isAgent(address)) {
      _alsoAsk.add(address);
      unawaited(_fetchNames());
    }
    return _chosen[address];
  }

  /// In a group with us, but no contacts.
  final _alsoAsk = <String>{};

  /// Once per start; after that the server tells of a contact's new one.
  Future<void> _fetchNames() async {
    if (_asks || !_caughtUp) return;
    _asks = true;
    try {
      while (!_closed && _state == LinkState.online) {
        final who = {account, for (final c in _contacts.values) if (c.accepted) c.address, ..._alsoAsk}.difference(_asked).firstOrNull;
        if (who == null) return;
        _asked.add(who);
        try {
          _keepName(who, (await _avatar(who, nickNs))?.firstTag('nick')?.innerText() ?? '');
        } on LinkError {
          // They have none, or don't tell us.
        }
      }
    } finally {
      _asks = false;
    }
  }

  void _heardName(XMLNode message) {
    final items = message.firstTag('event', xmlns: 'http://jabber.org/protocol/pubsub#event')?.firstTag('items');
    if (items?.attributes['node'] != nickNs) return;
    final who = bare(message.attributes['from'] as String? ?? account).toLowerCase();
    if (who != account && !_contacts.containsKey(who)) return;
    if (items!.firstTag('item') case final item?) _keepName(who, item.firstTag('nick')?.innerText() ?? '');
  }

  void _keepName(String address, String said) {
    final name = tidyName(said);
    if (_closed || name == (_chosen[address] ?? '')) return;
    name.isEmpty ? _chosen.remove(address) : _chosen[address] = name;
    store.setChosenName(address, name);
    if (_contacts[address] case final c?) _contacts[address] = Contact(address: address, name: c.name, accepted: c.accepted, chosen: name);
    _changed();
  }

  /// One's own, or empty.
  String get ownName => _chosen[account] ?? '';

  /// For everyone who knows the address: also people in the same group, who are
  /// no contacts. Throws [LinkError].
  Future<void> setOwnName(String name) async {
    final tidy = tidyName(name);
    await _link.request(Stanza.iq(type: 'set', children: [
      XMLNode.xmlns(tag: 'pubsub', xmlns: 'http://jabber.org/protocol/pubsub', children: [
        XMLNode(tag: 'publish', attributes: {'node': nickNs}, children: [
          XMLNode(tag: 'item', attributes: {'id': 'current'}, children: [XMLNode.xmlns(tag: 'nick', xmlns: nickNs, text: tidy)]),
        ]),
        XMLNode(tag: 'publish-options', children: [
          filledForm('http://jabber.org/protocol/pubsub#publish-options', {'pubsub#access_model': 'open'}),
        ]),
      ]),
    ]));
    _keepName(account, tidy);
  }

  static const _metadata = 'urn:xmpp:avatar:metadata';
  static const _data = 'urn:xmpp:avatar:data';

  /// Our bot's own: the picture without the tile it draws for other apps.
  static const _plain = '#plain';

  Future<XMLNode?> _avatar(String chat, String node) async {
    final reply = await _link.request(Stanza.iq(to: chat, type: 'get', children: [
      XMLNode.xmlns(tag: 'pubsub', xmlns: 'http://jabber.org/protocol/pubsub', children: [
        XMLNode(tag: 'items', attributes: {'node': node}),
      ]),
    ]));
    return reply.firstTag('pubsub')?.firstTag('items')?.firstTag('item');
  }
}

/// A name on one line, of a sensible length, without letters that can't be seen
/// or that turn the text around.
String tidyName(String name) {
  final seen = name.replaceAll(RegExp(r'[\p{Cc}\p{Cf}\p{Co}\p{Zl}\p{Zp}]', unicode: true), ' ').replaceAll('@', '').replaceAll(RegExp(r'\s+'), ' ').trim();
  return seen.characters.take(30).toString().trim();
}

/// How a message starts, to quote it: in English, for it goes along with the
/// answer. [shownQuote] is what the user sees.
String quotable(ChatMessage m) {
  final text = [
    for (final l in m.body.split('\n'))
      if (!m.urls.contains(l.trim()) && !l.trimLeft().startsWith('```')) PicturePrompt.withoutMask(l),
  ].join('\n').trim();
  if (Place.parse(text) case final place?) return place.until == null ? '📍 Location' : '📍 Live location';
  if (Poll.parse(text) case final poll?) return '📊 ${poll.question}';
  if (SharedTheme.parse(text) case final theme?) return theme.line;
  if (Invite.parse(text) case final invite?) return invite.said;
  if (GameMessage.parse(text) != null || GameMessage.ofUnknown(text) != null || Score.parse(text) != null) return text.split('\n').first;
  if (SoloResult.parse(text) case final solo?) return solo.text;
  if (Gif.parse(m.body) != null) return 'GIF';
  if (text.isEmpty && m.urls.length == 1 && isSound(m.urls.single)) {
    final name = soundName(m.urls.single);
    return name == null ? '🎤 Voice message' : '🎵 $name';
  }
  if (text.isEmpty && m.urls.length == 1 && isVideo(m.urls.single)) return '🎬 Video';
  if (text.isEmpty && m.urls.length == 1 && isPicture(m.urls.single)) return '📷 Photo';
  if (text.isEmpty) return m.urls.length > 1 ? '${m.urls.length} files' : 'A file';
  final letters = text.runes;
  return letters.length <= 300 ? text : '${String.fromCharCodes(letters.take(300)).trimRight()}…';
}

String shownQuote(String quoted) {
  if (GameMessage.saidIn(quoted) case final said?) return said;
  final files = RegExp(r'^(\d+) files$').firstMatch(quoted);
  return files == null ? trKnown(quoted) : tr('{0} files', [files[1]]);
}

enum Answer {
  yes('Yes', '👍'),
  always('Always', '❤️'),
  no('No', '👎');

  const Answer(this.text, this.emoji);

  /// What is sent.
  final String text;
  String get label => tr(text);

  /// The reaction the agents take for it.
  final String emoji;
}

/// How a permission prompt ends, of an agent (home, `apps/xmpp/bot.py`) or of
/// Quinn (imagebot, `quinn/agent.py`).
final _sealedLink = RegExp('$sealedScheme://\\S+');

final _howToAnswer = RegExp(r'\s*Answer yes( / always)? / no(?:, or react [^\n]*|\.)$');

/// The question of a permission prompt, null when [body] isn't one.
String? promptText(String body) => _howToAnswer.hasMatch(body) ? body.replaceFirst(_howToAnswer, '') : null;

/// The answers a prompt offers: not every one has an "always".
List<Answer> answersTo(String body) =>
    [Answer.yes, if (_howToAnswer.firstMatch(body)?[1] != null) Answer.always, Answer.no];

/// The prompt that still waits for an answer: the newest thing the session
/// said, which it has not acknowledged with a reaction. [messages] come newest
/// first.
ChatMessage? openPrompt(List<ChatMessage> messages) {
  final last = messages.where((m) => !m.mine).firstOrNull;
  return last == null || last.retracted || last.reactions.isNotEmpty || promptText(last.body) == null ? null : last;
}
