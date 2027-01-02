import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import '../calls/system.dart';
import '../state.dart';
import '../xmpp/link.dart';
import 'client.dart';
import 'peer.dart';
import 'store.dart';

/// Where the XMPP accounts are kept, the one in front first.
abstract interface class AccountStore {
  Future<List<ChatAccount>> load();
  Future<void> save(List<ChatAccount> accounts);
}

class DeviceAccountStore implements AccountStore {
  static const _front = 'chat_address', _others = 'chat_others';

  /// From when there was one account: it has no address.
  static const _password = 'chat_password';
  static String _passwordOf(String address) => '$_password:$address';

  static List<String> _addresses(SharedPreferences prefs) =>
      [?prefs.getString(_front), ...?prefs.getStringList(_others)];

  @override
  Future<List<ChatAccount>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final front = prefs.getString(_front);
    return [
      for (final address in _addresses(prefs))
        if (await deviceSecrets.read(key: _passwordOf(address)) ?? (address == front ? await deviceSecrets.read(key: _password) : null)
            case final password?)
          ChatAccount(address: address, password: password),
    ];
  }

  @override
  Future<void> save(List<ChatAccount> accounts) async {
    final prefs = await SharedPreferences.getInstance();
    final before = _addresses(prefs);
    for (final a in accounts) {
      await deviceSecrets.write(key: _passwordOf(a.address), value: a.password);
    }
    if (accounts.isEmpty) {
      await prefs.remove(_front);
    } else {
      await prefs.setString(_front, accounts.first.address);
    }
    await prefs.setStringList(_others, [for (final a in accounts.skip(1)) a.address]);
    await deviceSecrets.delete(key: _password);
    for (final gone in before.toSet().difference({for (final a in accounts) a.address})) {
      await deviceSecrets.delete(key: _passwordOf(gone));
    }
  }
}

final accountStoreProvider = Provider<AccountStore>((_) => DeviceAccountStore());

/// The accounts on this device. The first is in front: the app shows its chats.
class AccountsNotifier extends AsyncNotifier<List<ChatAccount>> {
  @override
  Future<List<ChatAccount>> build() => ref.watch(accountStoreProvider).load();

  Future<void> _keep(List<ChatAccount> accounts) async {
    await ref.read(accountStoreProvider).save(accounts);
    final front = accounts.firstOrNull?.address;
    // Its board is known by the time it is in front: else the screen would be
    // empty for a moment, and start anew.
    if (front != state.value?.firstOrNull?.address) {
      ref.invalidate(configOfProvider(front));
      await ref.read(configOfProvider(front).future);
    }
    state = AsyncData(accounts);
  }

  /// Adds one that was signed in to, or gives it a new password, and shows it.
  Future<void> add(ChatAccount account) async =>
      _keep([account, for (final a in await future) if (a.address != account.address) a]);

  /// Another one comes in front, if there is one.
  Future<void> remove(String address) async => _keep([for (final a in await future) if (a.address != address) a]);

  /// False when it is not on this device.
  Future<bool> show(String address) async {
    final all = await future;
    final wanted = all.where((a) => a.address == address).firstOrNull;
    if (wanted == null) return false;
    if (wanted != all.first) await _keep([wanted, for (final a in all) if (a != wanted) a]);
    return true;
  }
}

final accountsProvider = AsyncNotifierProvider<AccountsNotifier, List<ChatAccount>>(AccountsNotifier.new);

/// The account in front. Null without any.
final accountProvider = Provider<AsyncValue<ChatAccount?>>((ref) => ref.watch(accountsProvider).whenData((all) => all.firstOrNull));

/// Its address.
final addressProvider = Provider<String?>((ref) => ref.watch(accountProvider).value?.address);

/// Counts how often another account came in front. What is on the screen then
/// starts anew.
class SwitchesNotifier extends Notifier<int> {
  @override
  int build() {
    ref.listen(accountsProvider, (before, now) {
      final (was, front) = (before?.value?.firstOrNull?.address, now.value?.firstOrNull?.address);
      if (was != null && front != null && was != front) state++;
    });
    return 0;
  }
}

final switchesProvider = NotifierProvider<SwitchesNotifier, int>(SwitchesNotifier.new);

/// Tries an account. Null when it can log in, else what to tell the user.
final accountCheckProvider = Provider<Future<String?> Function(ChatAccount)>((_) => XmppLink.check);

final linkProvider = Provider<ChatLink Function(ChatAccount)>((_) => XmppLink.new);

/// Opens an account's chats on this device.
final databaseProvider = Provider<Future<Database> Function(ChatAccount)>((_) => (account) async {
      try {
        // On Android another copy may have them open, to read a message for
        // its notification. Two would spoil the encryption keys.
        await const MethodChannel('dispatch/reader').invokeMethod<void>('free');
      } on MissingPluginException {
        // Only there.
      }
      final folder = await getApplicationSupportDirectory();
      // An address can't hold a slash.
      return sqlite3.open(p.join(folder.path, 'chat-${account.address}.db'));
    });

/// Where an account's agents chat. Empty without a board, null while that has
/// not said yet.
final _domainProvider = FutureProvider.family<String?, String>((ref, account) async {
  final config = await ref.watch(configOfProvider(account).future);
  if (config == null) return '';
  // Only one board is connected.
  final live = ref.watch(boardAccountProvider).value == account ? ref.watch(boardProvider.select((v) => v.board?.chatDomain)) : null;
  final domain = live ?? (await KeptBoard.load(config))?.board.chatDomain ?? '';
  return domain.isEmpty ? null : domain;
});

/// Who the open chat is with.
class OpenChat extends Notifier<Peer?> {
  @override
  Peer? build() {
    // Signing out closes it, and so does another account.
    ref.listen(accountsProvider, (before, now) {
      final was = before?.value?.firstOrNull?.address;
      if (now.hasValue && was != null && was != now.value!.firstOrNull?.address) state = null;
    });
    return null;
  }

  void open(Peer peer) => state = peer;
  void close() => state = null;
}

final openChatProvider = NotifierProvider<OpenChat, Peer?>(OpenChat.new);

/// The chats of one account. Null without it, or before its board, if it has
/// one, has said where the agents are.
class ChatNotifier extends AsyncNotifier<ChatClient?> {
  ChatNotifier(this.address);
  final String address;

  @override
  Future<ChatClient?> build() async {
    final account = ref.watch(accountsProvider.select((all) => all.value?.where((a) => a.address == address).firstOrNull));
    final domain = ref.watch(_domainProvider(address).select((d) => d.value));
    if (account == null || domain == null) return null;
    var gone = false;
    ChatClient? client;
    // Also for Android's reader, which has no screen.
    bool seen() => switch (WidgetsBinding.instance.lifecycleState) {
          // Nor has an iPhone's, when the app was started for a call.
          null => defaultTargetPlatform != TargetPlatform.iOS,
          AppLifecycleState.resumed || AppLifecycleState.inactive => true,
          _ => false,
        };
    // The user looks at the one in front, and at the agents' one.
    void show([bool? on]) =>
        client?.setActive((on ?? seen()) && (ref.read(addressProvider) == address || ref.read(boardAccountProvider).value == address));
    final life = AppLifecycleListener(
      onResume: () {
        show(true);
        client?.wake();
      },
      onHide: () => show(false),
    );
    ref
      ..listen(addressProvider, (_, _) => show())
      ..listen(boardAccountProvider, (_, _) => show())
      ..onDispose(() {
        gone = true;
        life.dispose();
        unawaited(client?.close());
      });
    final db = await ref.read(databaseProvider)(account);
    if (gone) {
      db.close();
      return null;
    }
    client = ChatClient(
      account: account.address,
      domain: domain,
      store: ChatStore(db),
      link: ref.read(linkProvider)(account),
    );
    client.history.metered = ref.read(callSystemProvider).costs;
    show();
    return client;
  }
}

final _clientProvider = AsyncNotifierProvider.family<ChatNotifier, ChatClient?, String>(ChatNotifier.new);

/// The chats of one account.
final chatOfProvider = Provider.family<ChatClient?, String>((ref, address) {
  final chat = ref.watch(_clientProvider(address));
  // While a new one is made this still holds the old one, which is closed.
  return chat.isLoading ? null : chat.value;
});

/// The chats of all accounts, by address. They stay connected together: the
/// others show how much is new, and take calls.
final chatsProvider = Provider<Map<String, ChatClient>>((ref) {
  final accounts = ref.watch(accountsProvider).value ?? const [];
  return {for (final a in accounts) a.address: ?ref.watch(chatOfProvider(a.address))};
});

/// The chats of the account in front.
final chatProvider = Provider<ChatClient?>((ref) => ref.watch(chatsProvider)[ref.watch(addressProvider)]);

/// The chats of the account with the board: those with the agents and the bots.
/// Mostly the same.
final agentChatProvider = Provider<ChatClient?>((ref) => ref.watch(chatsProvider)[ref.watch(boardAccountProvider).value]);

/// The chats that the one with [key], see [Peer.key], is among.
Provider<ChatClient?> chatsWith(String key) => !key.contains('@') || ChatClient.bots.contains(key) ? agentChatProvider : chatProvider;
