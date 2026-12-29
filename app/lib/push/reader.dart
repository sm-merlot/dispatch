import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/client.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import '../report/log.dart';
import '../ui/people_view.dart' show previewIn;
import '../xmpp/link.dart' show LinkState;
import '../xmpp/message.dart' show Secrecy;
import '../words/language.dart';

/// What a person's message says, for its notification: the server only knows
/// that there is one. Null when it can't be fetched or read in time.
Future<String?> messageText(ChatClient? Function() chats, String chat, String id,
    {Duration most = const Duration(seconds: 8)}) async {
  final time = Stopwatch()..start();
  ChatClient? woken;
  while (time.elapsed < most) {
    final client = chats();
    if (client != null) {
      final m = client.store.messages(chat, limit: 50).where((m) => !m.mine && m.id == id).firstOrNull;
      if (m != null) return m.secrecy == Secrecy.unreadable ? null : previewIn(client, chat, m);
      if (client != woken) (woken = client).wake();
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return null;
}

/// 'yes' when a message names this account, as a muted group stays quiet
/// otherwise.
Future<String?> namesMe(ChatClient? Function() chats, String chat, String id, {Duration most = const Duration(seconds: 8)}) async {
  final time = Stopwatch()..start();
  ChatClient? woken;
  while (time.elapsed < most) {
    final client = chats();
    if (client != null) {
      final m = client.store.messages(chat, limit: 50).where((m) => !m.mine && m.id == id).firstOrNull;
      if (m != null) return client.namesMe(chat, m) ? 'yes' : null;
      if (client != woken) (woken = client).wake();
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return null;
}

/// Sends what was typed on a notification. 'sent', 'waiting' when it goes out
/// once the app is opened, 'failed' when it won't, or null when it was not
/// even kept.
Future<String?> replyFrom(ChatClient? Function() chats, String chat, String text, {Duration most = const Duration(seconds: 6)}) async {
  final time = Stopwatch()..start();
  String? id;
  ChatMessage? sent() => id == null ? null : chats()?.store.mine(chat, id);
  while (time.elapsed < most) {
    final client = chats();
    if (client != null && id == null) {
      client.wake();
      id = client.reply(chat, text);
      client.markRead(chat);
    }
    switch (sent()?.delivery) {
      case Delivery.failed:
        return 'failed';
      case null || Delivery.waiting:
        await Future<void>.delayed(const Duration(milliseconds: 100));
      case _:
        return 'sent';
    }
  }
  return id == null ? null : 'waiting';
}

/// Marks a chat as read, once the message of the notification is here.
Future<String?> readFrom(ChatClient? Function() chats, String chat, String id, {Duration most = const Duration(seconds: 8)}) async {
  final time = Stopwatch()..start();
  ChatClient? woken;
  while (time.elapsed < most) {
    final client = chats();
    if (client != null) {
      if (client.state == LinkState.online && client.store.messages(chat, limit: 50).any((m) => !m.mine && m.id == id)) {
        client.markRead(chat);
        return 'read';
      }
      if (client != woken) (woken = client).wake();
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return null;
}

/// Whose chats [about] is about, of [all] on this device. When Android doesn't
/// know: everyone's.
List<String> accountsOf(Map<String, String> about, List<String> all) {
  final wanted = (about['accounts'] ?? '').split('\n');
  return wanted.contains('') ? all : [for (final a in all) if (wanted.contains(a)) a];
}

/// Sends what was written before the app was closed. 'sent', 'failed' when some
/// of it won't go out, or 'waiting' when it didn't in time. One of [chats] is
/// null until it is open.
Future<String?> sendRest(List<ChatClient?> Function() chats, {Duration most = const Duration(seconds: 50)}) async {
  final time = Stopwatch()..start();
  final woken = <ChatClient>{};
  final rest = <(ChatClient, String, String)>{};
  while (time.elapsed < most) {
    final all = chats();
    for (final client in all.nonNulls) {
      if (client.unsent == null) continue;
      rest.addAll([for (final m in client.store.waiting()) (client, m.chat, m.id)]);
      if (woken.add(client)) client.wake();
    }
    if (all.every((c) => c != null && !c.closed && c.unsent == null)) {
      return rest.any((m) => m.$1.store.mine(m.$2, m.$3)?.delivery == Delivery.failed) ? 'failed' : 'sent';
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  return 'waiting';
}

/// Declines a call.
Future<String?> declineFrom(ChatClient? Function() chats, String chat, String id, {Duration most = const Duration(seconds: 8)}) async {
  final time = Stopwatch()..start();
  ChatClient? woken;
  while (time.elapsed < most) {
    final client = chats();
    if (client != null) {
      if (client.state == LinkState.online && await client.declineCall(chat, id)) return 'declined';
      if (client != woken) (woken = client).wake();
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return null;
}

/// What Android asks for, on behalf of a notification: Push.kt.
Future<String?> askChats(ChatClient? Function() chats, String what, Map<String, String> about) {
  final session = about['session'] ?? '';
  // An agent goes by its name.
  String chat() => session.contains('@') ? session : chats()?.address(session) ?? session;
  return switch (what) {
    'text' => messageText(chats, session, about['id'] ?? ''),
    'named' => namesMe(chats, session, about['id'] ?? ''),
    'reply' => replyFrom(chats, chat(), about['text'] ?? ''),
    'read' => readFrom(chats, chat(), about['id'] ?? ''),
    'decline' => declineFrom(chats, session, (about['id'] ?? '').replaceFirst('call-', '')),
    _ => Future.value(),
  };
}

/// Whether Android's notifications of encrypted messages say what is in them.
/// Reader.kt looks at what is kept here too, before it starts anything.
class PushTexts extends AsyncNotifier<bool> {
  static const _key = 'push_texts';
  @override
  Future<bool> build() async => (await SharedPreferences.getInstance()).getBool(_key) ?? false;
  Future<void> set(bool on) async {
    await (await SharedPreferences.getInstance()).setBool(_key, on);
    state = AsyncData(on);
  }
}

final pushTextsProvider = AsyncNotifierProvider<PushTexts, bool>(PushTexts.new);

const readerChannel = MethodChannel('dispatch/reader');

/// Android runs this without the app's interface when a notification comes in
/// and the app is not running (Reader.kt). It is the same chat as in the app:
/// it fetches what is new, decrypts it and keeps it.
///
/// Only one copy may do so at a time, as each message moves the keys on:
/// before the app opens its chats it asks for this one to be closed
/// (databaseProvider).
void readInBackground() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(keepLog('reader'));
  final container = ProviderContainer();
  // Only the accounts that are asked for something get connected.
  final chats = <String, ProviderSubscription<ChatClient?>>{};
  var closed = false;
  final language = loadLanguage();
  readerChannel.setMethodCallHandler((call) async {
    await language;
    appLog.add('reader: ${call.method}');
    switch (call.method) {
      case 'close' when !closed:
        closed = true;
        final open = [for (final c in chats.values) ?c.read()];
        container.dispose();
        await Future.wait([for (final client in open) client.close()]);
      case final what when !closed:
        final about = (call.arguments as Map).cast<String, String>();
        final accounts = [for (final a in await container.read(accountsProvider.future)) a.address];
        if (what == 'send') {
          final wanted = accountsOf(about, accounts);
          for (final a in wanted) {
            if (!closed) chats[a] ??= container.listen(chatOfProvider(a), (_, _) {});
          }
          return sendRest(() => closed ? const [null] : [for (final a in wanted) chats[a]!.read()]);
        }
        final account = switch (about['account'] ?? '') { '' => accounts.firstOrNull, final a => a };
        if (closed || !accounts.contains(account)) return null;
        final of = chats[account!] ??= container.listen(chatOfProvider(account), (_, _) {});
        return askChats(() => closed ? null : of.read(), what, about);
    }
    return null;
  });
  readerChannel.invokeMethod<void>('ready');
}
