import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/board_client.dart';
import 'api/models.dart';
import 'chat/state.dart';
import 'xmpp/link.dart' show ChatAccount;

/// The device's keychain.
const deviceSecrets = FlutterSecureStorage(
  // Readable after the first unlock, so a locked phone can still use it.
  iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  // The login keychain: the data protection one needs a signed build.
  mOptions: MacOsOptions(usesDataProtectionKeychain: false),
);

/// Where the board server's address and token are kept, for each account. A
/// board needs no account: then that is null.
abstract interface class ConfigStore {
  Future<ServerConfig?> load(String? account);
  Future<void> save(String? account, ServerConfig config);
  Future<void> remove(String? account);
}

class DeviceConfigStore implements ConfigStore {
  static const _url = 'server_url';
  static const _token = 'server_token';

  /// Whose the first board is. It was there before there could be several
  /// accounts, or before the account.
  static const _owner = 'server_account';

  /// What the keys of an account's board end with. The first account to come
  /// takes the first board, and gives it back when no account is left.
  static Future<String> _end(SharedPreferences prefs, String? account) async {
    if (account == null) {
      await prefs.remove(_owner);
      return '';
    }
    final owner = prefs.getString(_owner);
    if (owner == null) await prefs.setString(_owner, account);
    return owner == null || owner == account ? '' : ':$account';
  }

  @override
  Future<ServerConfig?> load(String? account) async {
    final prefs = await SharedPreferences.getInstance();
    final end = await _end(prefs, account);
    final url = ServerConfig.parseUrl(prefs.getString('$_url$end') ?? '');
    final token = await deviceSecrets.read(key: '$_token$end');
    return url == null || token == null ? null : ServerConfig(url: url, token: token);
  }

  @override
  Future<void> save(String? account, ServerConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    final end = await _end(prefs, account);
    await deviceSecrets.write(key: '$_token$end', value: config.token);
    await prefs.setString('$_url$end', config.url.toString());
  }

  @override
  Future<void> remove(String? account) async {
    final prefs = await SharedPreferences.getInstance();
    final end = await _end(prefs, account);
    await prefs.remove('$_url$end');
    await deviceSecrets.delete(key: '$_token$end');
  }
}

final configStoreProvider = Provider<ConfigStore>((_) => DeviceConfigStore());

/// The board server of an account, or with null of whoever has none.
class ConfigNotifier extends AsyncNotifier<ServerConfig?> {
  ConfigNotifier(this.account);
  final String? account;

  @override
  Future<ServerConfig?> build() => ref.watch(configStoreProvider).load(account);

  Future<void> save(ServerConfig config) async {
    await ref.read(configStoreProvider).save(account, config);
    state = AsyncData(config);
    if (account == null) return;
    // A board server is one account's: its agents chat with nobody else.
    for (final other in ref.read(accountsProvider).value ?? const <ChatAccount>[]) {
      if (other.address == account) continue;
      final has = await ref.read(configOfProvider(other.address).future);
      if (has?.url == config.url) await ref.read(configOfProvider(other.address).notifier).remove();
    }
  }

  Future<void> remove() async {
    await ref.read(configStoreProvider).remove(account);
    state = const AsyncData(null);
  }
}

final configOfProvider = AsyncNotifierProvider.family<ConfigNotifier, ServerConfig?, String?>(ConfigNotifier.new);

/// The account whose board the app shows, and whose agents: the one in front,
/// or when that has no board server, another one that has. So the agents can
/// have an account of their own beside the one for people. The one in front
/// when none has a board, null without accounts.
final boardAccountProvider = Provider<AsyncValue<String?>>((ref) {
  final accounts = ref.watch(accountsProvider);
  if (!accounts.hasValue && !accounts.hasError) return const AsyncLoading();
  final all = [for (final a in accounts.value ?? const <ChatAccount>[]) a.address];
  final front = all.firstOrNull;
  for (final account in [front, ...all.skip(1).toList()..sort()]) {
    final config = ref.watch(configOfProvider(account));
    if (config.value != null) return AsyncData(account);
    if (config.isLoading && !config.hasValue) return const AsyncLoading();
  }
  return AsyncData(front);
});

/// The board server of that account.
final configProvider = Provider<AsyncValue<ServerConfig?>>((ref) => switch (ref.watch(boardAccountProvider)) {
      AsyncData(:final value) => ref.watch(configOfProvider(value)),
      _ => const AsyncLoading(),
    });

/// The app is used without a board server: for chats with people only.
final aloneProvider = Provider<bool>((ref) {
  final config = ref.watch(configProvider);
  return !config.isLoading && config.value == null;
});

enum Link { connecting, live, lost, wrongToken }

/// The last board received, and whether it is still being kept current.
class BoardView {
  const BoardView({this.board, this.link = Link.connecting, this.skew = Duration.zero, this.receivedAt});

  final Board? board;
  final Link link;

  /// The server's clock minus this device's.
  final Duration skew;
  final DateTime? receivedAt;

  BoardView linked(Link l) => BoardView(board: board, link: l, skew: skew, receivedAt: receivedAt);
}

/// The last board, kept on the device: away from the server, the app still
/// knows the agents and where their chats are.
abstract final class KeptBoard {
  static const _key = 'last_board';

  static Future<({Board board, DateTime at})?> load(ServerConfig config) async {
    try {
      final j = jsonDecode((await SharedPreferences.getInstance()).getString(_key) ?? 'null') as Json?;
      if (j == null || j['server'] != '${config.url}') return null;
      return (board: Board.fromJson(j['board'] as Json), at: DateTime.parse(j['at'] as String));
    } on Object {
      return null; // from another version of the app
    }
  }

  static Future<void> save(ServerConfig config, Board board, DateTime at) async {
    if (board.json == null) return;
    await (await SharedPreferences.getInstance()).setString(
        _key, jsonEncode({'server': '${config.url}', 'at': at.toIso8601String(), 'board': board.json}));
  }
}

typedef BoardConnector = Stream<Board> Function(ServerConfig config);

/// To replace in tests.
/// Null without a server.
final agentWatchProvider = Provider<AgentWatch?>((ref) => switch (ref.watch(configProvider).value) {
      null => null,
      final config => AgentWatch(config),
    });

/// Null without a server.
final remindersProvider = Provider<ReminderList?>((ref) => switch (ref.watch(configProvider).value) {
      null => null,
      final config => ReminderList(config),
    });

final wrapUpProvider = Provider<Future<String?> Function(ServerConfig, String agent)>((_) => askToWrapUp);

final accountAskProvider = Provider<Future<bool?> Function(ServerConfig, String account)>((_) => askAboutAccount);

/// Whether a board server's agents chat with an account. When the server
/// doesn't know, by where the account is. Throws a [ServerFailure].
final accountFitsProvider = Provider<Future<bool> Function(ServerConfig, Board, String account)>((ref) {
  final ask = ref.watch(accountAskProvider);
  return (config, board, account) async => board.chatDomain.isEmpty || (await ask(config, account) ?? board.isNear(account));
});

final boardConnectorProvider = Provider<BoardConnector>((_) => boardStream);

/// Whether there can be alerts: not every board server has them.
final hasAlertsProvider = Provider<bool>((ref) => ref.watch(boardProvider.select((v) => v.board?.hasAlerts ?? true)));

/// Keeps one connection open while the app is in front, and opens it again
/// when it drops.
class BoardNotifier extends Notifier<BoardView> {
  StreamSubscription<Board>? _sub;
  Timer? _retry;
  int _failures = 0;
  ServerConfig? _config;

  @override
  BoardView build() {
    _config = ref.watch(configProvider).value;
    final life = AppLifecycleListener(onResume: reconnect, onPause: _close);
    ref.onDispose(() {
      life.dispose();
      _close();
    });
    _failures = 0;
    _kept = null;
    if (_config case final config?) {
      _open();
      unawaited(_recall(config));
    }
    return const BoardView();
  }

  /// When the board was last kept.
  DateTime? _kept;

  Future<void> _recall(ServerConfig config) async {
    final last = await KeptBoard.load(config);
    if (last == null || !ref.mounted || !identical(config, _config) || state.board != null) return;
    state = BoardView(board: last.board, link: state.link, receivedAt: last.at);
  }

  /// Now, without waiting for the next try.
  void reconnect() {
    _failures = 0;
    if (state.link != Link.live || _sub == null) state = state.linked(Link.connecting);
    _open();
  }

  void _close() {
    _retry?.cancel();
    unawaited(_sub?.cancel());
    _sub = null;
  }

  void _open() {
    _close();
    final config = _config;
    if (config == null) return;
    _sub = ref.read(boardConnectorProvider)(config).listen(
      (board) {
        _failures = 0;
        final now = DateTime.now().toUtc();
        state = BoardView(board: board, link: Link.live, skew: board.now.difference(now), receivedAt: now);
        if (_kept == null || now.difference(_kept!) > const Duration(minutes: 1)) {
          _kept = now;
          unawaited(KeptBoard.save(config, board, now));
        }
        unawaited(_settle(config, board));
      },
      onError: (Object e) => _dropped(e),
      onDone: () => _dropped(null),
      cancelOnError: true,
    );
  }

  /// For which server and accounts this was looked at.
  String? _settled;

  /// Gives the board server to the account that its agents chat with, when it
  /// is another one's: that may have been added later.
  Future<void> _settle(ServerConfig config, Board board) async {
    final now = ref.read(boardAccountProvider).value;
    final all = [for (final a in ref.read(accountsProvider).value ?? const <ChatAccount>[]) a.address]..sort();
    final about = '${config.url} $now $all';
    if (now == null || all.length < 2 || about == _settled) return;
    _settled = about;
    final fits = ref.read(accountFitsProvider);
    try {
      if (await fits(config, board, now)) return;
      for (final account in all) {
        // Not one that has another board server.
        if (!ref.mounted) return;
        if (account == now || await ref.read(configOfProvider(account).future) != null) continue;
        if (!await fits(config, board, account)) continue;
        if (ref.mounted && identical(config, _config)) await ref.read(configOfProvider(account).notifier).save(config);
        return;
      }
    } on ServerFailure {
      _settled = null; // with the next board
    }
  }

  void _dropped(Object? error) {
    _close();
    if (error is WrongToken) {
      state = state.linked(Link.wrongToken);
      return;
    }
    state = state.linked(Link.lost);
    _retry = Timer(retryDelay(_failures++), _open);
  }

  static Duration retryDelay(int failures) => Duration(seconds: min(30, 1 << min(failures, 5)));
}

final boardProvider = NotifierProvider<BoardNotifier, BoardView>(BoardNotifier.new);

/// Rebuilds times on screen.
final tickProvider = StreamProvider<DateTime>((_) async* {
  yield DateTime.now().toUtc();
  yield* Stream.periodic(const Duration(seconds: 5), (_) => DateTime.now().toUtc());
});

/// The server's time, by which every age and countdown is worked out.
final serverNowProvider = Provider<DateTime>((ref) {
  final now = ref.watch(tickProvider).value ?? DateTime.now().toUtc();
  return now.add(ref.watch(boardProvider.select((v) => v.skew)));
});
