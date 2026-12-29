import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../calls/calls.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import '../state.dart';
import '../ui/app_lock.dart';
import '../ui/group_screen.dart' show nameOf;
import '../ui/people_view.dart' show previewIn;
import '../windows.dart';
import '../words/tr.dart';
import 'push.dart';

/// Notifications on Windows. No server sends any to it: the app shows them
/// itself, as long as it runs.
class Notes extends Notifier<void> {
  /// How many were new in each chat at the last look. None before a client has
  /// all that came while it was away.
  final _unread = <ChatClient, Map<String, int>>{};

  /// The last message told of in each chat.
  final _told = <(ChatClient, String), String>{};
  final _listening = <ChatClient, VoidCallback>{};
  Set<String>? _alerts;
  Calls? _calls;
  String? _rang;

  @override
  void build() {
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    ref
      ..listen(chatsProvider, fireImmediately: true, (_, clients) => _follow(clients))
      ..listen(boardProvider.select((v) => v.board), fireImmediately: true, (_, board) => _look(board))
      ..listen(callsProvider, fireImmediately: true, (_, calls) {
        _calls?.removeListener(_ring);
        _calls = calls?..addListener(_ring);
        _ring();
      })
      ..onDispose(() {
        _calls?.removeListener(_ring);
        _follow(const {});
      });
  }

  void _follow(Map<String, ChatClient> clients) {
    final now = {...clients.values};
    _listening.removeWhere((client, listener) {
      if (now.contains(client)) return false;
      client.removeListener(listener);
      _unread.remove(client);
      _told.removeWhere((key, _) => key.$1 == client);
      return true;
    });
    for (final client in now) {
      if (_listening.containsKey(client)) continue;
      void listener() => _read(client);
      _listening[client] = listener;
      client.addListener(listener);
      _read(client);
    }
  }

  void _read(ChatClient client) {
    if (client.closed || !client.caughtUp) return;
    final now = client.unread(), before = _unread[client];
    _unread[client] = now;
    // Read here or on another device, or before the app was started.
    if (before == null || before.keys.any((chat) => !now.containsKey(chat))) {
      unawaited(ref.read(pushDeviceProvider).unread([for (final chat in now.keys) _key(client, chat)], account: client.account));
    }
    if (before == null) return; // from when the app wasn't running
    for (final MapEntry(key: chat, value: n) in now.entries) {
      if (n > (before[chat] ?? 0)) _tell(client, chat);
    }
  }

  /// The name of an agent, the address of a person: see Peer.key.
  String _key(ChatClient client, String chat) => client.isAgent(chat) && !client.isBot(chat) ? chat.split('@').first : chat;

  void _tell(ChatClient client, String chat) {
    final m = client.store.messages(chat, limit: 10, moves: false).where((m) => !m.mine).firstOrNull;
    if (m == null || _told[(client, chat)] == m.id) return;
    _told[(client, chat)] = m.id;
    final agent = client.isAgent(chat) && !client.isBot(chat);
    final want = ref.read(pushProvider);
    if (agent || client.isBot(chat) ? !want.sessions : !want.people) return;
    if ((client.store.settings()[chat]?.muted ?? false) && !client.namesMe(chat, m)) return;
    final key = _key(client, chat);
    if (_seen(client, key)) return;
    final person = client.person(chat);
    final session = agent ? ref.read(boardProvider).board?.sessions.where((s) => s.name == key).firstOrNull : null;
    final sender = person is Group && m.sender != null ? nameOf(client, m.sender!) : null;
    _show(
        title: session?.title ?? person?.title ?? key,
        body: [?sender, previewIn(client, chat, m)].join(': '),
        kind: agent ? 'message' : 'person',
        session: key,
        account: client.account);
  }

  bool get _front => WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  /// The chat is before the user.
  bool _seen(ChatClient client, String key) => _front && ref.read(openChatProvider)?.key == key && ref.read(chatsWith(key)) == client;

  void _look(Board? board) {
    if (board == null) return;
    final now = {for (final a in board.alerts) a.id}, before = _alerts;
    _alerts = now;
    if (before == null || !ref.read(pushProvider).alerts || _front && ref.read(tabProvider) == HomeTab.alerts && ref.read(openChatProvider) == null) return;
    final fresh = [for (final a in board.alerts) if (!before.contains(a.id)) a];
    if (fresh.isEmpty) return;
    _show(
        title: fresh.length == 1 ? fresh.single.name : tr('{0} new alerts', [fresh.length]),
        body: fresh.length == 1 ? fresh.single.summary : [for (final a in fresh) a.name].join(', '),
        kind: 'alert',
        account: ref.read(boardAccountProvider).value ?? '');
  }

  void _ring() {
    final call = _calls?.call;
    if (call == null || call.phase != CallPhase.ringing || call.id == _rang) return;
    _rang = call.id;
    unawaited(ref.read(windowsDesktopProvider.notifier).front());
    if (!_front) {
      final client = ref.read(chatProvider);
      _show(title: client?.person(call.chat)?.title ?? call.chat, body: tr('Incoming call'), kind: 'call', account: client?.account ?? '');
    }
  }

  void _show({required String title, required String body, required String kind, String session = '', required String account}) {
    // What is behind the lock is not told either.
    final hide = kind != 'alert' && kind != 'call' && ref.read(appLockProvider).value?.on != false;
    unawaited(ref.read(pushDeviceProvider).note(title: title, body: hide ? tr('New message') : body, kind: kind, session: session, account: account));
  }
}

final notesProvider = NotifierProvider<Notes, void>(Notes.new);
