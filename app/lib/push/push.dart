import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../api/board_client.dart';
import '../chat/client.dart';
import '../chat/peer.dart';
import '../chat/state.dart';
import '../state.dart';
import '../xmpp/link.dart' show LinkState;
import 'reader.dart';

/// A notification that was tapped. [session] is an agent's name or a person's
/// address; an alert has none.
typedef PushTap = ({String kind, String session});

/// The device's side: apple/Push.swift and Push.kt.
abstract interface class PushDevice {
  /// What Apple or Google call this app on this device. May change.
  Stream<String> get tokens;
  Stream<PushTap> get taps;

  /// Another one from Apple, for calls. Empty when there is none any more.
  Stream<String> get ringTokens;

  /// Asks the user if need be. False when they don't want notifications, null
  /// where there are none.
  Future<bool?> start();

  /// Asked for what a notification needs of the chats: see askChats.
  set reader(Future<String?> Function(String what, Map<String, String> about) read);

  /// The chat on screen needs no notifications, and those it has go away.
  /// Empty: the alerts.
  Future<void> showing(String? session);
}

class ChannelPush implements PushDevice {
  ChannelPush() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'token':
          _tokens.add(call.arguments as String);
        case 'ringToken':
          _ringTokens.add(call.arguments as String);
        case 'tapped':
          final about = (call.arguments as Map).cast<String, String>();
          _taps.add((kind: about['kind'] ?? '', session: about['session'] ?? ''));
        case final what:
          return _read?.call(what, (call.arguments as Map).cast<String, String>());
      }
      return null;
    });
  }

  static const _channel = MethodChannel('dispatch/push');
  final _tokens = StreamController<String>.broadcast();
  final _ringTokens = StreamController<String>.broadcast();
  final _taps = StreamController<PushTap>.broadcast();

  Future<String?> Function(String what, Map<String, String> about)? _read;
  @override
  set reader(Future<String?> Function(String what, Map<String, String> about) read) => _read = read;

  @override
  Stream<String> get tokens => _tokens.stream;
  @override
  Stream<PushTap> get taps => _taps.stream;
  @override
  Stream<String> get ringTokens => _ringTokens.stream;

  @override
  Future<bool?> start() async {
    try {
      return await _channel.invokeMethod<bool>('start');
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> showing(String? session) async {
    try {
      await _channel.invokeMethod<void>('showing', session);
    } on MissingPluginException {
      // No notifications here.
    }
  }
}

final pushDeviceProvider = Provider<PushDevice>((_) => ChannelPush());

/// Tells the server about this device, or with null to forget it. Returns the
/// HTTP status.
typedef PushRegistrar = Future<int> Function(ServerConfig server, String device, Map<String, Object>? wants);

final pushRegistrarProvider = Provider<PushRegistrar>((_) => (server, device, wants) async {
      final request = http.Request(wants == null ? 'DELETE' : 'PUT', server.endpoint('/v1/devices/$device'))
        ..followRedirects = false
        ..headers['Authorization'] = 'Bearer ${server.token}';
      if (wants != null) {
        request
          ..headers['Content-Type'] = 'application/json'
          ..body = jsonEncode(wants);
      }
      final client = http.Client();
      try {
        final response = await client.send(request).timeout(const Duration(seconds: 15));
        return response.statusCode;
      } finally {
        client.close();
      }
    });

class PushSettings {
  const PushSettings({this.sessions = true, this.alerts = true, this.people = true, this.allowed});
  final bool sessions;
  final bool people;
  final bool alerts;

  /// Whether the device lets the app show any. Null when not known.
  final bool? allowed;

  PushSettings copyWith({bool? sessions, bool? alerts, bool? people, bool? allowed}) => PushSettings(
      sessions: sessions ?? this.sessions, alerts: alerts ?? this.alerts, people: people ?? this.people, allowed: allowed ?? this.allowed);
}

/// Keeps the server informed of this device and what it wants, and opens what
/// a tapped notification is about. That is the board server, or without one
/// the chat server.
class PushNotifier extends Notifier<PushSettings> {
  static const _id = 'push_device', _sessions = 'push_sessions', _alerts = 'push_alerts', _people = 'push_people';

  String? _token;
  String _ringToken = '';
  Timer? _retry;
  int _tries = 0;

  /// Newer news about this device makes an older request's result stale.
  int _round = 0;
  String? _toOpen;

  @override
  PushSettings build() {
    final device = ref.watch(pushDeviceProvider);
    device.reader = (what, about) => askChats(() => ref.mounted ? ref.read(chatProvider) : null, what, about);
    final tokens = device.tokens.listen((t) {
      _token = t;
      unawaited(_register());
    });
    final ringTokens = device.ringTokens.listen((t) {
      _ringToken = t;
      unawaited(_register());
    });
    final taps = device.taps.listen(_tapped);
    final life = AppLifecycleListener(onResume: () {
      // Allowed in the system's settings meanwhile, or the server is back.
      if (state.allowed == false) unawaited(_start());
      if (_retry != null) unawaited(_register());
    });
    ref
      ..onDispose(() {
        _round++;
        _retry?.cancel();
        _client?.removeListener(_changed);
        life.dispose();
        unawaited(tokens.cancel());
        unawaited(ringTokens.cancel());
        unawaited(taps.cancel());
      })
      ..listen(configProvider, (_, _) => unawaited(_start()))
      ..listen(openChatProvider, (_, _) => _show())
      ..listen(tabProvider, (_, _) => _show())
      ..listen(boardProvider, (_, _) => _open())
      ..listen(accountProvider, (_, _) => unawaited(_start()))
      ..listen(chatProvider, fireImmediately: true, (_, client) {
        _client?.removeListener(_changed);
        _client = client?..addListener(_changed);
        _open();
      });
    unawaited(_load());
    return const PushSettings();
  }

  /// What is on the screen: an open chat, or the alerts, which have no name.
  void _show() {
    final open = ref.read(openChatProvider)?.key ?? (ref.read(tabProvider) == HomeTab.alerts ? '' : null);
    unawaited(ref.read(pushDeviceProvider).showing(open));
  }

  ChatClient? _client;

  /// The connection to the chat server is there, and something waits for it.
  void _changed() {
    if (_retry != null && ref.read(aloneProvider) && _client?.state == LinkState.online) unawaited(_register());
  }

  /// Before signing out: no more notifications for this account. With a board
  /// server they are not the account's.
  Future<void> leave() async {
    if (!ref.read(aloneProvider)) return;
    _round++;
    _retry?.cancel();
    _retry = null;
    final id = (await SharedPreferences.getInstance()).getString(_id);
    if (_client case final client? when id != null && client.state == LinkState.online) await client.notify(id, null);
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    state = state.copyWith(sessions: prefs.getBool(_sessions), alerts: prefs.getBool(_alerts), people: prefs.getBool(_people));
    await _start();
  }

  Future<void> _start() async {
    if (ref.read(configProvider).value == null && !(ref.read(aloneProvider) && ref.read(accountProvider).value != null)) return;
    final allowed = await ref.read(pushDeviceProvider).start();
    if (!ref.mounted || allowed == null) return;
    state = state.copyWith(allowed: allowed);
    await _register(); // the server may be another one
  }

  Future<void> want({bool? sessions, bool? alerts, bool? people}) async {
    state = state.copyWith(sessions: sessions, alerts: alerts, people: people);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_sessions, state.sessions);
    await prefs.setBool(_alerts, state.alerts);
    await prefs.setBool(_people, state.people);
    if (ref.mounted) await _register();
  }

  Future<void> _register() async {
    final server = ref.read(configProvider).value;
    final token = _token;
    final alone = ref.read(aloneProvider);
    if (server == null && !(alone && ref.read(accountProvider).value != null) || token == null) return;
    final round = ++_round;
    _retry?.cancel();
    _retry = null;
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_id);
    if (id == null) await prefs.setString(_id, id = const Uuid().v4());
    if (round != _round) return;
    final wanted = state.people || !alone && (state.sessions || state.alerts);
    int? status;
    try {
      final wants = wanted
          ? {
              'platform': defaultTargetPlatform == TargetPlatform.android ? 'android' : 'apple',
              'token': token,
              // A server that knows it rings by it: Ring.swift.
              if (_ringToken.isNotEmpty) 'voip': _ringToken,
              'sessions': state.sessions,
              'alerts': state.alerts,
              'people': state.people,
              // To see which versions are in use.
              'system': defaultTargetPlatform.name.toLowerCase(),
              'version': (await PackageInfo.fromPlatform()).version,
            }
          : null;
      if (server != null) {
        status = await ref.read(pushRegistrarProvider)(server, id, wants);
      } else if (_client case final client? when client.state == LinkState.online) {
        if (await client.notify(id, wants)) status = 204;
      }
    } catch (_) {
      // Offline: tried again below.
    }
    if (round != _round) return;
    if (status == 204) {
      _tries = 0;
      return;
    }
    // From half a minute up to an hour apart.
    _retry = Timer(Duration(seconds: min(3600, 30 << min(_tries++, 7))), () => unawaited(_register()));
  }

  void _tapped(PushTap tap) {
    if (tap.kind == 'alert') {
      ref.read(openChatProvider.notifier).close();
      ref.read(tabProvider.notifier).show(HomeTab.alerts);
      ref.read(frontProvider.notifier).bring();
      return;
    }
    _toOpen = tap.session;
    _open();
  }

  /// The board and the chats may not be here yet: the tap may have started the
  /// app.
  void _open() {
    final name = _toOpen;
    if (name == null) return;
    if (name.contains('@')) {
      final client = ref.read(chatProvider);
      if (client == null) return;
      _toOpen = null;
      final person = client.person(name);
      if (person == null) return; // removed meanwhile
      ref.read(tabProvider.notifier).show(client.isBot(name) ? HomeTab.agents : HomeTab.chats);
      ref.read(openChatProvider.notifier).open(PersonPeer(person));
      ref.read(frontProvider.notifier).bring();
      return;
    }
    final session = ref.read(boardProvider).board?.sessions.where((s) => s.name == name).firstOrNull;
    if (session == null) return;
    _toOpen = null;
    // Without an account there is no chat to show.
    unawaited(ref.read(accountProvider.future).then((account) {
      if (account == null || !ref.mounted) return;
      ref.read(tabProvider.notifier).show(HomeTab.agents);
      ref.read(openChatProvider.notifier).open(AgentPeer(session));
      ref.read(frontProvider.notifier).bring();
    }));
  }
}

final pushProvider = NotifierProvider<PushNotifier, PushSettings>(PushNotifier.new);

/// Counts the taps on notifications: each one closes what lies over the lists
/// and the open chat.
class FrontNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void bring() => state++;
}

final frontProvider = NotifierProvider<FrontNotifier, int>(FrontNotifier.new);

enum HomeTab { agents, chats, alerts }

/// The list in front.
class TabNotifier extends Notifier<HomeTab> {
  @override
  HomeTab build() => HomeTab.agents;
  void show(HomeTab tab) => state = tab;
}

final tabProvider = NotifierProvider<TabNotifier, HomeTab>(TabNotifier.new);
