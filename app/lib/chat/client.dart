import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;
import 'package:uuid/uuid.dart';

import '../xmpp/archive.dart';
import '../xmpp/link.dart';
import '../xmpp/message.dart';
import 'store.dart';

/// The account's chats with the agents of [domain]: keeps the store in step
/// with the server and sends what is written. Notifies when anything a screen
/// shows has changed.
class ChatClient extends ChangeNotifier implements LinkListener {
  ChatClient({required this.account, required this.domain, required this.store, required this._link}) {
    _link.start(this);
  }

  /// The account's address.
  final String account;

  /// Where the agents live: a session's chat is `name@domain`. Chats with
  /// anyone else are left alone.
  final String domain;
  final ChatStore store;
  final ChatLink _link;

  LinkState _state = LinkState.connecting;
  LinkState get state => _state;

  final _typing = <String, Timer>{};
  bool isTyping(String chat) => _typing.containsKey(chat);

  /// Sent on this stream and not confirmed yet: the link sends these again
  /// itself when the stream resumes.
  final _underway = <String>{};

  /// Everything up to the newest live message is in the store.
  bool _caughtUp = false;
  int _run = 0;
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
    }
    _changed();
  }

  @override
  void onOnline({required bool resumed}) {
    if (_closed) return;
    if (!resumed) _underway.clear();
    unawaited(_catchUp(++_run));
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
          if (newest.messages.isNotEmpty) store.startFrom(newest.messages.last.id, DateTime.now().toUtc());
        } else {
          for (var complete = false; !complete;) {
            final page = await _link.archive(after: after, max: 100);
            if (!current()) return;
            if (page.messages.isEmpty) break;
            after = page.messages.last.id;
            store.addAll(_read(page), caughtUpTo: after);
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
            if (_isAgent(i.chat)) i,
      ];

  bool _isAgent(String chat) => chat.endsWith('@$domain');

  @override
  void onMessage(XMLNode message) {
    if (_closed) return;
    final m = Incoming.parse(message, account: account);
    if (m == null) return;
    final now = DateTime.now().toUtc();
    if (_caughtUp && m.archiveId != null && store.caughtUpTo == null) store.startFrom(m.archiveId!, now);
    final upTo = _caughtUp ? m.archiveId : null;
    if (!_isAgent(m.chat)) {
      if (upTo != null) store.addAll(const [], caughtUpTo: upTo);
      return;
    }
    store.addAll([m], caughtUpTo: upTo);
    if (!m.mine && m.typing != null) _setTyping(m.chat, m.typing!);
    _changed();
  }

  void _setTyping(String chat, bool typing) {
    _typing.remove(chat)?.cancel();
    if (!typing) return;
    // In case the end of it never comes: a session can work for long.
    _typing[chat] = Timer(const Duration(minutes: 30), () {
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
      if (_underway.add(m.id)) unawaited(_sendWaiting(m.id, textMessage(m.chat, m.id, m.body, url: m.url)));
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
    store.addWaiting(chat, _newId(), body, _after(chat));
    _changed();
    _flush();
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

  /// Throws [LinkError] when the file can't be sent.
  Future<void> sendFile(String chat, String name, Uint8List bytes, String mime) async {
    final url = await _link.upload(name, bytes, mime);
    if (_closed) return;
    // The address alone as the text is what other apps show as a file.
    store.addWaiting(chat, _newId(), url, _after(chat), url: url);
    _changed();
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
          final hash = (await _avatar(chat, 'urn:xmpp:avatar:metadata'))?.attributes['id'] as String?;
          if (_closed) return;
          if (hash == null || store.picture(chat)?.hash == hash) continue;
          final data = (await _avatar(chat, 'urn:xmpp:avatar:data'))?.firstTag('data')?.innerText();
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

  Future<XMLNode?> _avatar(String chat, String node) async {
    final reply = await _link.request(Stanza.iq(to: chat, type: 'get', children: [
      XMLNode.xmlns(tag: 'pubsub', xmlns: 'http://jabber.org/protocol/pubsub', children: [
        XMLNode(tag: 'items', attributes: {'node': node}),
      ]),
    ]));
    return reply.firstTag('pubsub')?.firstTag('items')?.firstTag('item');
  }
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
final _howToAnswer = RegExp(r'\s*Answer yes / always / no, or react [^\n]*$');

/// The question of a permission prompt, null when [body] isn't one.
String? promptText(String body) => _howToAnswer.hasMatch(body) ? body.replaceFirst(_howToAnswer, '') : null;

/// The prompt that still waits for an answer: the newest thing the session
/// said, which it has not acknowledged with a reaction. [messages] come newest
/// first.
ChatMessage? openPrompt(List<ChatMessage> messages) {
  final last = messages.where((m) => !m.mine).firstOrNull;
  return last == null || last.retracted || last.reactions.isNotEmpty || promptText(last.body) == null ? null : last;
}
