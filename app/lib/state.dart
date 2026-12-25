import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/board_client.dart';
import 'api/models.dart';

/// The device's keychain.
const deviceSecrets = FlutterSecureStorage(
  // Readable after the first unlock, so a locked phone can still use it.
  iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  // The login keychain: the data protection one needs a signed build.
  mOptions: MacOsOptions(usesDataProtectionKeychain: false),
);

/// Where the server's address and token are kept.
abstract interface class ConfigStore {
  Future<ServerConfig?> load();
  Future<void> save(ServerConfig config);
}

class DeviceConfigStore implements ConfigStore {
  static const _url = 'server_url';
  static const _token = 'server_token';

  @override
  Future<ServerConfig?> load() async {
    final url = ServerConfig.parseUrl((await SharedPreferences.getInstance()).getString(_url) ?? '');
    final token = await deviceSecrets.read(key: _token);
    return url == null || token == null ? null : ServerConfig(url: url, token: token);
  }

  @override
  Future<void> save(ServerConfig config) async {
    await deviceSecrets.write(key: _token, value: config.token);
    await (await SharedPreferences.getInstance()).setString(_url, config.url.toString());
  }
}

final configStoreProvider = Provider<ConfigStore>((_) => DeviceConfigStore());

class ConfigNotifier extends AsyncNotifier<ServerConfig?> {
  @override
  Future<ServerConfig?> build() => ref.watch(configStoreProvider).load();

  Future<void> save(ServerConfig config) async {
    await ref.read(configStoreProvider).save(config);
    state = AsyncData(config);
  }
}

final configProvider = AsyncNotifierProvider<ConfigNotifier, ServerConfig?>(ConfigNotifier.new);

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

final wrapUpProvider = Provider<Future<String?> Function(ServerConfig, String agent)>((_) => askToWrapUp);

final boardConnectorProvider = Provider<BoardConnector>((_) => boardStream);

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
      },
      onError: (Object e) => _dropped(e),
      onDone: () => _dropped(null),
      cancelOnError: true,
    );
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
