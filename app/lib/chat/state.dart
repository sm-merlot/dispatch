import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' hide Session;

import '../api/models.dart' show Session;
import '../state.dart';
import '../xmpp/link.dart';
import 'client.dart';
import 'store.dart';

/// Where the XMPP account is kept.
abstract interface class AccountStore {
  Future<ChatAccount?> load();
  Future<void> save(ChatAccount? account);
}

class DeviceAccountStore implements AccountStore {
  static const _address = 'chat_address';
  static const _password = 'chat_password';

  @override
  Future<ChatAccount?> load() async {
    final address = (await SharedPreferences.getInstance()).getString(_address);
    final password = await deviceSecrets.read(key: _password);
    return address == null || password == null ? null : ChatAccount(address: address, password: password);
  }

  @override
  Future<void> save(ChatAccount? account) async {
    final prefs = await SharedPreferences.getInstance();
    if (account == null) {
      await deviceSecrets.delete(key: _password);
      await prefs.remove(_address);
    } else {
      await deviceSecrets.write(key: _password, value: account.password);
      await prefs.setString(_address, account.address);
    }
  }
}

final accountStoreProvider = Provider<AccountStore>((_) => DeviceAccountStore());

class AccountNotifier extends AsyncNotifier<ChatAccount?> {
  @override
  Future<ChatAccount?> build() => ref.watch(accountStoreProvider).load();

  Future<void> save(ChatAccount? account) async {
    await ref.read(accountStoreProvider).save(account);
    state = AsyncData(account);
  }
}

final accountProvider = AsyncNotifierProvider<AccountNotifier, ChatAccount?>(AccountNotifier.new);

/// Tries an account. Null when it can log in, else what to tell the user.
final accountCheckProvider = Provider<Future<String?> Function(ChatAccount)>((_) => XmppLink.check);

final linkProvider = Provider<ChatLink Function(ChatAccount)>((_) => XmppLink.new);

/// Opens an account's chats on this device.
final databaseProvider = Provider<Future<Database> Function(ChatAccount)>((_) => (account) async {
      final folder = await getApplicationSupportDirectory();
      // An address can't hold a slash.
      return sqlite3.open(p.join(folder.path, 'chat-${account.address}.db'));
    });

final chatDomainProvider = Provider<String>((ref) => ref.watch(boardProvider.select((v) => v.board?.chatDomain ?? '')));

/// The session whose chat is open, as it was when it was opened.
class OpenSession extends Notifier<Session?> {
  @override
  Session? build() {
    // Signing out closes it.
    ref.listen(accountProvider, (_, account) {
      if (account.hasValue && account.value == null) state = null;
    });
    return null;
  }

  void open(Session session) => state = session;
  void close() => state = null;
}

final openSessionProvider = NotifierProvider<OpenSession, Session?>(OpenSession.new);

/// The chats with the sessions. Null without an account, or before the board
/// has said where the sessions are.
class ChatNotifier extends AsyncNotifier<ChatClient?> {
  @override
  Future<ChatClient?> build() async {
    final account = await ref.watch(accountProvider.future);
    final domain = ref.watch(chatDomainProvider);
    if (account == null || domain.isEmpty) return null;
    var gone = false;
    ChatClient? client;
    final life = AppLifecycleListener(onResume: () => client?.wake());
    ref.onDispose(() {
      gone = true;
      life.dispose();
      unawaited(client?.close());
    });
    final db = await ref.read(databaseProvider)(account);
    if (gone) {
      db.close();
      return null;
    }
    return client = ChatClient(
      account: account.address,
      domain: domain,
      store: ChatStore(db),
      link: ref.read(linkProvider)(account),
    );
  }
}

final _chatProvider = AsyncNotifierProvider<ChatNotifier, ChatClient?>(ChatNotifier.new);

final chatProvider = Provider<ChatClient?>((ref) {
  final chat = ref.watch(_chatProvider);
  // While a new one is made this still holds the old one, which is closed.
  return chat.isLoading ? null : chat.value;
});
