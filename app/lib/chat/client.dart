import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;
import 'package:uuid/uuid.dart';

import '../xmpp/archive.dart';
import '../xmpp/link.dart';
import '../xmpp/message.dart';
import 'store.dart';

/// A file to go with a message.
class Attachment {
  Attachment({required this.name, required this.bytes, required this.mime});
  final String name;
  final Uint8List bytes;
  final String mime;
  bool get isPicture => mime.startsWith('image/');

  /// Where it is, once uploaded.
  String? _url;
}

/// The account's chats, with the agents of [domain] and with people: keeps the
/// store in step with the server and sends what is written. Notifies when anything a screen
/// shows has changed.
class ChatClient extends ChangeNotifier implements LinkListener {
  ChatClient({required this.account, required this.domain, required this.store, required this._link}) {
    for (final c in store.contacts()) {
      _contacts[c.address] = c;
    }
    _link.start(this);
  }

  /// The account's address.
  final String account;

  /// Where the agents live: a session's chat is `name@domain`. Everyone else
  /// is a person.
  final String domain;
  final ChatStore store;
  final ChatLink _link;

  LinkState _state = LinkState.connecting;
  LinkState get state => _state;

  /// What was typed in a chat and not sent, until the app closes.
  final drafts = <String, String>{};

  final _typing = <String, Timer>{};
  bool isTyping(String chat) => _typing.containsKey(chat);

  /// Sent on this stream and not confirmed yet: the link sends these again
  /// itself when the stream resumes.
  final _underway = <String>{};

  /// Everything up to the newest live message is in the store.
  bool _caughtUp = false;
  int _run = 0;

  /// On a new device, what is older counts as read.
  final _began = DateTime.now().toUtc();
  bool _closed = false;

  String address(String session) => '${session.toLowerCase()}@$domain';

  Future<void> close() async {
    _closed = true;
    await _link.stop();
    for (final t in _typing.values) {
      t.cancel();
    }
    store.close();
    super.dispose();
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  void wake() => _link.wake();

  @override
  void onState(LinkState state) {
    if (_closed) return;
    _state = state;
    if (state != LinkState.online) {
      _caughtUp = false;
      _run++;
      _askedBefore.addAll(_asking);
    }
    _changed();
  }

  @override
  void onOnline({required bool resumed}) {
    if (_closed) return;
    final run = ++_run;
    if (!resumed) {
      _underway.clear();
      // Who still asks was said again, before this or after it.
      _asking.removeAll(_askedBefore);
      unawaited(_fetchContacts(run));
    }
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
          if (newest.messages.isNotEmpty) store.startFrom(newest.messages.last.id, _began);
        } else {
          for (var complete = false; !complete;) {
            final page = await _link.archive(after: after, max: 100);
            if (!current()) return;
            if (page.messages.isEmpty) break;
            after = page.messages.last.id;
            final read = [..._read(page)];
            store.addAll(read, caughtUpTo: after);
            read.forEach(_confirmReceipt);
            complete = page.complete;
            _changed();
          }
        }
        _caughtUp = true;
        _changed();
        _flush();
        unawaited(_fetchPictures());
        return;
      } on ArchiveError catch (e) {
        if (!current()) return;
        if (e.condition == 'item-not-found' && store.caughtUpTo != null) {
          store.startOver();
          _changed();
          continue;
        }
      } on LinkError {
        // Slow, or gone: the link finds out.
      }
      await Future<void>.delayed(wait);
      wait *= 2;
    }
  }

  Iterable<Incoming> _read(ArchivePage page) => [
        for (final m in page.messages)
          if (Incoming.parse(m.message, account: account, archiveId: m.id, archivedAt: m.at) case final i?)
            if (_isChat(i.chat)) i,
      ];

  bool isAgent(String chat) => domain.isNotEmpty && chat.endsWith('@$domain');

  /// Not the account itself, nor a server.
  bool _isChat(String chat) => chat != account && chat.contains('@');

  void _confirmReceipt(Incoming m) {
    // Only contacts learn when this account is online.
    if (!m.wantsReceipt || m.id == null || !_contacts.containsKey(m.chat)) return;
    unawaited(_link.send(receivedMessage(m.chat, _newId(), m.id!)));
  }

  final _contacts = <String, Contact>{};
  final _asking = <String>{};

  /// Those from before the connection was lost.
  final _askedBefore = <String>{};

  /// The people on the contact list, in no particular order.
  Iterable<Contact> get people => _contacts.values;
  Contact? person(String address) => _contacts[address];

  /// Unread messages per chat with an agent or a contact.
  Map<String, int> unread() => store.unread()..removeWhere((chat, _) => !isAgent(chat) && !_contacts.containsKey(chat));

  /// Who asks to be a contact.
  List<String> get asking => _asking.toList()..sort();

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
        for (final c in list) {
          if (store.count(c.address) == 0) await loadOlder(c.address);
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
    if (!_isChat(address) || isAgent(address)) return null;
    return Contact(
      address: address,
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
    }
    _changed();
  }

  @override
  void onAsked(String address, String type) {
    if (_closed || !_isChat(address)) return;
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
    _contacts[address] = Contact(address: address, name: name.trim(), accepted: _contacts[address]?.accepted ?? false);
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

  @override
  void onMessage(XMLNode message) {
    if (_closed) return;
    final m = Incoming.parse(message, account: account);
    if (m == null) return;
    if (_caughtUp && m.archiveId != null && store.caughtUpTo == null) store.startFrom(m.archiveId!, _began);
    final upTo = _caughtUp ? m.archiveId : null;
    if (!_isChat(m.chat)) {
      if (upTo != null) store.addAll(const [], caughtUpTo: upTo);
      return;
    }
    store.addAll([m], caughtUpTo: upTo);
    _confirmReceipt(m);
    if (!m.mine && m.typing != null) _setTyping(m.chat, m.typing!);
    _changed();
  }

  void _setTyping(String chat, bool typing) {
    _typing.remove(chat)?.cancel();
    if (!typing) return;
    // In case the end of it never comes: a session can work for long.
    _typing[chat] = Timer(Duration(minutes: isAgent(chat) ? 30 : 2), () {
      _typing.remove(chat);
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
      if (_underway.add(m.id)) unawaited(_sendWaiting(m.id, textMessage(m.chat, m.id, m.body, urls: m.urls, quote: m.quote, account: account)));
    }
  }

  Future<void> _sendWaiting(String id, Stanza message) async {
    // Dropped: the link won't send it again on a resumed stream, so the next
    // flush has to.
    if (!await _link.send(message)) _underway.remove(id);
  }

  static String _newId() => const Uuid().v4();

  void send(String chat, String text) {
    final body = text.trim();
    if (body.isEmpty) return;
    store.addWaiting(chat, _newId(), body, _after(chat), quote: _answering.remove(chat));
    _changed();
    _flush();
  }

  /// What a chat's next message answers.
  Quote? answering(String chat) => _answering[chat];
  final _answering = <String, Quote>{};

  void answerTo(String chat, ChatMessage? message) {
    if (message == null) {
      _answering.remove(chat);
    } else {
      _answering[chat] = Quote(id: message.id, mine: message.mine, text: quotable(message));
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

  /// Adds [text] to what is being written there.
  void write(String chat, String text) {
    if (_closed) return;
    final draft = drafts[chat] ?? '';
    drafts[chat] = draft.trim().isEmpty ? text : '${draft.trimRight()}\n$text';
    _changed();
  }

  void detach(String chat, Attachment file) {
    _attached[chat]?.remove(file);
    _changed();
  }

  /// Sends the added files and the text as one message. Throws [LinkError]
  /// when a file can't be sent; then all of it stays as it was.
  Future<void> sendWithFiles(String chat, String text) async {
    final files = [...attached(chat)];
    if (files.isEmpty || !_sending.add(chat)) return;
    _changed();
    try {
      for (final f in files) {
        // One that is up already stays there for the next try.
        f._url ??= await _link.upload(f.name, f.bytes, f.mime);
        if (_closed) return;
      }
      final urls = [for (final f in files) f._url!];
      store.addWaiting(chat, _newId(), [if (text.trim().isNotEmpty) text.trim(), ...urls].join('\n'), _after(chat), urls: urls, quote: _answering.remove(chat));
      _attached.remove(chat);
      drafts.remove(chat);
    } finally {
      _sending.remove(chat);
      _changed();
    }
    _flush();
  }

  /// Answers a permission prompt, the way the agents take it: with a reaction,
  /// so that it can't land on another prompt. Returns false when offline: an
  /// answer sent later could surprise.
  bool answer(String chat, String prompt, Answer answer) {
    return react(chat, prompt, answer.emoji);
  }

  /// Sets this account's reaction to a message, or takes it away with null.
  /// Returns false when offline.
  bool react(String chat, String id, String? emoji) {
    if (_state != LinkState.online) return false;
    store.react(chat, id, emoji);
    unawaited(_link.send(reactionMessage(chat, _newId(), id, [?emoji])));
    _changed();
    return true;
  }

  void markRead(String chat) {
    final id = store.markRead(chat);
    if (id == null) return;
    unawaited(_link.send(displayedMessage(chat, _newId(), id)));
    _changed();
  }

  final _loading = <String>{};

  /// Fetches older messages from the archive, until there is something new to
  /// show or nothing more.
  Future<void> loadOlder(String chat) async {
    if (_state != LinkState.online || !_loading.add(chat)) return;
    try {
      final had = store.count(chat);
      for (var i = 0; i < 10; i++) {
        final (:from, :complete) = store.olderFrom(chat);
        if (complete) return;
        final page = await _link.archive(jid: chat, before: from, max: 50);
        if (_closed) return;
        store.addOlder(chat, _read(page), from: page.messages.firstOrNull?.id, complete: page.complete || page.messages.isEmpty);
        _changed();
        if (store.count(chat) > had) return;
      }
    } on Exception {
      // The screen asks again when it is scrolled.
    } finally {
      _loading.remove(chat);
    }
  }

  final _wanted = <String>{};
  final _pictures = <String, Uint8List?>{};
  bool _fetching = false;

  /// The contact's picture: a drawing on nothing, for the screen to put a
  /// background behind. Null until there is one.
  Uint8List? picture(String chat) {
    if (_wanted.add(chat)) unawaited(_fetchPictures());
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
          final hash = about?.attributes['id'] as String?;
          if (_closed) return;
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

/// How a message starts, to quote it.
String quotable(ChatMessage m) {
  final text = [
    for (final l in m.body.split('\n'))
      if (!m.urls.contains(l.trim()) && !l.trimLeft().startsWith('```')) l,
  ].join('\n').trim();
  if (text.isEmpty) return m.urls.length > 1 ? '${m.urls.length} files' : 'A file';
  final letters = text.runes;
  return letters.length <= 300 ? text : '${String.fromCharCodes(letters.take(300)).trimRight()}…';
}

enum Answer {
  yes('Yes', '👍'),
  always('Always', '❤️'),
  no('No', '👎');

  const Answer(this.label, this.emoji);
  final String label;

  /// The reaction the agents take for it.
  final String emoji;
}

/// How a session's permission prompt ends (home, `apps/xmpp/bot.py`).
final _howToAnswer = RegExp(r'\s*Answer yes( / always)? / no, or react [^\n]*$');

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
