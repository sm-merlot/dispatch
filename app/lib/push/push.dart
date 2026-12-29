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
import '../calls/calls.dart' show callsProvider;
import '../chat/client.dart';
import '../chat/peer.dart';
import '../chat/state.dart';
import '../state.dart';
import '../tailnet.dart';
import '../words/tr.dart';
import '../xmpp/link.dart' show ChatAccount, LinkState;
import 'muted.dart';
import 'reader.dart';
/// A notification that was tapped. [session] is an agent's name or a person's
/// address; an alert has none. [account]: whose it is, empty when the server
/// didn't say.
typedef PushTap = ({String kind, String session, String account});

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
  Future<void> showing(String? session, {String account});

  /// Shows a notification, on a system where the app does that itself.
  Future<void> note({required String title, required String body, String kind, String session, String account});

  /// Only these chats of [account] still have something new, on such a system:
  /// the notifications of its others go away.
  Future<void> unread(List<String> sessions, {required String account});

  /// The user leaves the app while [accounts] have something that is not sent
  /// yet, the first of it in the chat [session] of [account]. None: all is sent,
  /// or the user is back.
  Future<void> unsent(List<String> accounts, {String account, String session});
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
          final about = switch (call.arguments) {
            // Windows gives back the link of it.
            final String link => Uri.parse(link).queryParameters,
            final given => (given as Map).cast<String, String>(),
          };
          _taps.add((kind: about['kind'] ?? '', session: about['session'] ?? '', account: about['account'] ?? ''));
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
  Future<void> showing(String? session, {String account = ''}) async {
    try {
      await _channel.invokeMethod<void>('showing', {'session': session, 'account': account});
    } on MissingPluginException {
      // No notifications here.
    }
  }

  @override
  Future<void> note({required String title, required String body, String kind = '', String session = '', String account = ''}) async {
    try {
      await _channel.invokeMethod<void>('note', {
        'title': title, 'body': body, 'kind': kind, 'session': session, 'account': account, //
        'link': '${Uri(scheme: 'com.scme0.dispatch', path: 'note', queryParameters: {'kind': kind, 'session': session, 'account': account})}',
      });
    } on MissingPluginException {
      // The server has it shown.
    }
  }

  @override
  Future<void> unread(List<String> sessions, {required String account}) async {
    try {
      await _channel.invokeMethod<void>('unread', {'sessions': sessions, 'account': account});
    } on MissingPluginException {
      // The server does it.
    }
  }

  @override
  Future<void> unsent(List<String> accounts, {String account = '', String session = ''}) async {
    try {
      await _channel.invokeMethod<void>('unsent', {
        'accounts': accounts, 'account': account, 'session': session, //
        'title': tr('Not sent yet'), 'body': inTailnet(account.split('@').last)
            ? tr('Connect Tailscale and open Dispatch to send your message.')
            : tr('Open Dispatch to send your message.'),
      });
    } on MissingPluginException {
      // A computer doesn't stop an app that is out of sight.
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
    device.reader = (what, about) => what == 'send'
        ? sendRest(() => ref.mounted ? _chatsOf(accountsOf(about, [for (final a in ref.read(accountsProvider).value ?? const <ChatAccount>[]) a.address])) : const [null])
        : askChats(() => ref.mounted ? _chatsFor(about) : null, what, about);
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
      _show();
      _back();
    }, onInactive: _leave, onHide: _leave);
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) _back();
    ref
      ..onDispose(() {
        _round++;
        _retry?.cancel();
        _follow(const {});
        life.dispose();
        unawaited(tokens.cancel());
        unawaited(ringTokens.cancel());
        unawaited(taps.cancel());
      })
      ..listen(configProvider, (_, config) {
        // Not when only another account came in front.
        final (account, server) = (ref.read(boardAccountProvider).value, config.value);
        final known = _servers[account];
        if (!config.isLoading && (!_servers.containsKey(account) || known?.url != server?.url || known?.token != server?.token)) unawaited(_start());
      })
      ..listen(addressProvider, (_, _) => _show())
      ..listen(openChatProvider, (_, _) => _show())
      ..listen(tabProvider, (_, _) => _show())
      ..listen(boardProvider, (_, _) => _open())
      ..listen(accountsProvider, (before, now) {
        // Not when only another one came in front.
        final (was, here) = (before?.value ?? const [], now.value ?? const []);
        if (was.length != here.length || !was.toSet().containsAll(here)) unawaited(_start());
      })
      ..listen(chatsProvider, fireImmediately: true, (_, clients) => _follow(clients))
      ..listen(chatProvider, fireImmediately: true, (_, _) => _open())
      ..listen(agentChatProvider, (_, _) => _open());
    unawaited(_load());
    return const PushSettings();
  }

  /// What is on the screen: an open chat, or the alerts, which have no name.
  void _show() {
    final open = ref.read(openChatProvider)?.key ?? (ref.read(tabProvider) == HomeTab.alerts ? '' : null);
    final account = open == null ? ref.read(addressProvider) : _accountOf(open);
    final device = ref.read(pushDeviceProvider);
    // The app is open, so what is new can be seen.
    if (_clients.values.any((c) => c.notifiesNewOnly)) unawaited(device.showing(ChatClient.pushedNew));
    unawaited(device.showing(open, account: account ?? ''));
  }

  /// Whose chat [name] is, or the alerts, which have no name.
  String? _accountOf(String name) =>
      chatsWith(name) == agentChatProvider ? ref.read(boardAccountProvider).value : ref.read(addressProvider);

  /// The chats that a notification is about.
  ChatClient? _chatsFor(Map<String, String> about) =>
      switch (about['account'] ?? '') { '' => ref.read(chatProvider), final account => ref.read(chatsProvider)[account] };

  List<ChatClient?> _chatsOf(Iterable<String> accounts) => [for (final a in accounts) ref.read(chatsProvider)[a]];

  Map<String, ChatClient> _clients = const {};

  /// What the system knows of what is not sent. Null while the app is in front.
  Map<String, String>? _unsent;

  void _leave() {
    _unsent ??= const {};
    _tellUnsent();
  }

  void _back() {
    _unsent = null;
    unawaited(ref.read(pushDeviceProvider).unsent(const []));
  }

  void _tellUnsent() {
    final now = {for (final MapEntry(key: account, value: client) in _clients.entries) account: ?client.unsent};
    if (mapEquals(now, _unsent)) return;
    _unsent = now;
    final first = now.entries.firstOrNull;
    // An agent goes by its name.
    final chat = first?.value ?? '';
    final agent = first != null && _clients[first.key]!.isAgent(chat) && !_clients[first.key]!.isBot(chat);
    unawaited(ref.read(pushDeviceProvider).unsent([...now.keys], account: first?.key ?? '', session: agent ? chat.split('@').first : chat));
  }

  void _follow(Map<String, ChatClient> clients) {
    for (final c in _clients.values) {
      c.removeListener(_changed);
    }
    for (final c in clients.values) {
      c.addListener(_changed);
    }
    // Before 0.134 it wasn't noted which of the muted chats are groups.
    if (defaultTargetPlatform == TargetPlatform.android) {
      for (final MapEntry(key: account, value: c) in clients.entries) {
        if (!_clients.containsKey(account)) unawaited(noteMuted(account, c.store));
      }
    }
    _clients = clients;
    _changed();
  }

  /// The board servers of the accounts, as they were registered with.
  Map<String?, ServerConfig?> _servers = const {};

  /// The accounts that could not be registered because their chat server was
  /// not reached.
  final _waiting = <String>{};

  /// The connection to the chat server is there, and something waits for it.
  void _changed() {
    if (_waiting.any((a) => _clients[a]?.state == LinkState.online)) unawaited(_register());
    if (_unsent?.isNotEmpty ?? false) _tellUnsent();
  }

  /// Before the account in front signs out: no more notifications for it. Those
  /// from a board server go on while no other account takes its place.
  Future<void> leave() async {
    final account = ref.read(addressProvider);
    final config = ref.read(configOfProvider(account)).value;
    final last = (ref.read(accountsProvider).value?.length ?? 0) < 2;
    if (config != null && last) return;
    _round++;
    _retry?.cancel();
    _retry = null;
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_id);
    if (id == null) return;
    var left = false;
    try {
      if (config != null) {
        left = await ref.read(pushRegistrarProvider)(config, id, null) == 204;
      } else if (_clients[account] case final client? when client.state == LinkState.online) {
        left = await client.notify(id, null);
      }
    } catch (_) {
      // Offline.
    }
    // As a new device this one drops out of all that it was registered for.
    if (!left) await prefs.remove(_id);
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    state = state.copyWith(sessions: prefs.getBool(_sessions), alerts: prefs.getBool(_alerts), people: prefs.getBool(_people));
    await _start();
  }

  Future<void> _start() async {
    if (ref.read(configProvider).value == null && (ref.read(accountsProvider).value ?? const []).isEmpty) return;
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

  /// After a chat was hidden, or is shown again.
  Future<void> hiddenChanged(ChatClient client) async {
    await noteMuted(client.account, client.store);
    if (ref.mounted) await _register();
  }

  /// For each account: with its board server, or its chat server where there is
  /// none, or one that sends no notifications.
  Future<void> _register() async {
    final token = _token;
    if (token == null) return;
    final round = ++_round;
    _retry?.cancel();
    _retry = null;
    _waiting.clear();
    final accounts = await ref.read(accountsProvider.future);
    // The one in front last: a board server before 0.19 only keeps that.
    final all = [for (final a in accounts.reversed) a.address, if (accounts.isEmpty) null];
    final configs = [for (final a in all) ref.mounted ? await ref.read(configOfProvider(a).future) : null];
    _servers = Map.fromIterables(all, configs);
    final prefs = await SharedPreferences.getInstance();
    if (round != _round) return;
    var id = prefs.getString(_id);
    if (id == null) await prefs.setString(_id, id = const Uuid().v4());
    final version = (await PackageInfo.fromPlatform()).version;
    var done = true;
    for (final (i, account) in all.indexed) {
      if (round != _round) return;
      final server = configs[i];
      if (server == null && account == null) continue;
      final wants = state.people || server != null && (state.sessions || state.alerts)
          ? {
              'platform': defaultTargetPlatform == TargetPlatform.android ? 'android' : 'apple',
              'token': token,
              // A server that knows it rings by it: Ring.swift.
              if (_ringToken.isNotEmpty) 'voip': _ringToken,
              'sessions': state.sessions,
              'alerts': state.alerts,
              'people': state.people,
              if (hiddenChats(prefs, account) case final hidden when server != null && hidden.isNotEmpty) 'hidden': hidden,
              // To tell with a notification whose it is.
              if (server != null) 'address': ?account,
              // To see which versions are in use.
              'system': defaultTargetPlatform.name.toLowerCase(),
              'version': version,
            }
          : null;
      var ok = false;
      try {
        if (server != null) {
          final said = await ref.read(pushRegistrarProvider)(server, id, wants);
          ok = said == 204;
          // Without an account there is nobody else to ask.
          if (said == 404) ok = account == null || await _withChats(account, id, state.sessions ? wants : null);
        } else {
          ok = await _withChats(account!, id, wants);
        }
      } catch (_) {
        // Offline: tried again below.
      }
      done &= ok;
    }
    if (round != _round) return;
    if (done) {
      _tries = 0;
      return;
    }
    // From half a minute up to an hour apart.
    _retry = Timer(Duration(seconds: min(3600, 30 << min(_tries++, 7))), () => unawaited(_register()));
  }

  /// Has the chat server of [account] tell of what is new. It waits until that
  /// is reached.
  Future<bool> _withChats(String account, String id, Map<String, Object>? wants) async {
    if (_clients[account] case final client? when client.state == LinkState.online) return client.notify(id, wants);
    _waiting.add(account);
    return false;
  }

  Future<void> _tapped(PushTap tap) async {
    // The agents are there, whoever is in front.
    final other = tap.account.isNotEmpty && tap.account != _accountOf(tap.kind == 'alert' ? '' : tap.session);
    // Another account in front would end the call.
    if (other && (ref.read(callsProvider)?.busy ?? false)) return;
    if (other && !await ref.read(accountsProvider.notifier).show(tap.account)) return; // signed out meanwhile
    if (!ref.mounted) return;
    if (tap.kind == 'alert') {
      ref.read(openChatProvider.notifier).close();
      ref.read(tabProvider.notifier).show(HomeTab.alerts);
      ref.read(frontProvider.notifier).bring();
      return;
    }
    if (tap.session.isEmpty) return; // about nothing in the app
    _toOpen = tap.session;
    _open();
  }

  /// The board and the chats may not be here yet: the tap may have started the
  /// app.
  void _open() {
    final name = _toOpen;
    if (name == null) return;
    if (name.contains('@')) {
      final client = ref.read(chatsWith(name));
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
    unawaited(ref.read(accountsProvider.future).then((accounts) {
      if (accounts.isEmpty || !ref.mounted) return;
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

  /// After [account] was chosen: its chats, when the agents are another one's.
  void showFor(String account) {
    if (ref.read(boardAccountProvider).value != account) state = HomeTab.chats;
  }
}

final tabProvider = NotifierProvider<TabNotifier, HomeTab>(TabNotifier.new);
