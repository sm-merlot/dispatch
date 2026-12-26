import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_name.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import '../xmpp/link.dart' show ChatAccount;
import 'location.dart';
import '../words/tr.dart';

/// Where this device is, again and again, also with the app in the background.
final placesProvider = Provider<Stream<Place> Function()>((_) => () => Geolocator.getPositionStream(
      locationSettings: switch (defaultTargetPlatform) {
        TargetPlatform.android => AndroidSettings(
            intervalDuration: const Duration(seconds: 10),
            // Without it Android stops the app soon after it leaves the screen.
            foregroundNotificationConfig: ForegroundNotificationConfig(
              notificationTitle: tr('Sharing your live location'),
              notificationText: tr('Open {0} to stop.', [appName]),
              notificationChannelName: tr('Live location'),
              notificationIcon: AndroidResource(name: 'ic_notification'),
              enableWakeLock: true,
              setOngoing: true,
            ),
          ),
        TargetPlatform.iOS => AppleSettings(showBackgroundLocationIndicator: true, activityType: ActivityType.otherNavigation),
        _ => const LocationSettings(),
      },
    ).map(placeOf));

/// With the account that shares it.
typedef LiveShare = ({String id, DateTime until, String account});

final liveProvider = NotifierProvider<LiveNotifier, Map<String, LiveShare>>(LiveNotifier.new);

/// The chats this device shares its live location with. The place is one
/// message, which is changed as the device moves: encrypted like any other,
/// and other apps show it as a place that was edited.
class LiveNotifier extends Notifier<Map<String, LiveShare>> {
  static const _kept = 'live_shares';
  @visibleForTesting
  static Duration often = const Duration(seconds: 14);
  static const _seldom = Duration(seconds: 60);

  StreamSubscription<Place>? _places;
  Timer? _clock;
  Place? _sent;
  DateTime _sentAt = DateTime(0);
  bool _resumed = false;

  @override
  Map<String, LiveShare> build() {
    ref
      ..onDispose(_rest)
      ..listen(chatProvider, (_, client) {
        if (client != null) unawaited(_resume(client));
      }, fireImmediately: true)
      ..listen(accountsProvider, (_, accounts) {
        // Signed out.
        final here = {for (final a in accounts.value ?? const <ChatAccount>[]) a.address};
        final left = {...state}..removeWhere((_, s) => !here.contains(s.account));
        if (accounts.hasValue && left.length < state.length) _set(left);
      });
    return const {};
  }

  /// The chats of the account that shares it. Null while they are being opened.
  ChatClient? _clientOf(LiveShare share) => ref.read(chatsProvider)[share.account];

  /// After the app was closed meanwhile.
  Future<void> _resume(ChatClient client) async {
    if (_resumed) return;
    _resumed = true;
    final kept = (await SharedPreferences.getInstance()).getString(_kept);
    if (kept == null || !ref.mounted) return;
    try {
      final all = {
        for (final s in (jsonDecode(kept) as List).cast<Map<String, Object?>>())
          s['chat']! as String: (id: s['id']! as String, until: DateTime.fromMillisecondsSinceEpoch(s['until']! as int), account: s['account'] as String? ?? client.account),
      };
      _set({...all, ...state});
      _tick();
    } on Object {
      _set(state);
    }
  }

  void start(String chat, Place place, Duration time) {
    final client = ref.read(chatProvider);
    if (client == null) return;
    stop(chat);
    final now = DateTime.now();
    final until = now.add(time);
    final id = client.sendPlace(chat, place.live(until: until, seen: now).message);
    _sent = place;
    _sentAt = now;
    _set({...state, chat: (id: id, until: until, account: client.account)});
  }

  void stop(String chat) {
    final share = state[chat];
    if (share == null) return;
    final now = DateTime.now();
    final last = _placeIn(chat, share);
    if (last != null) {
      _clientOf(share)?.change(chat, share.id, last.live(until: now.isBefore(share.until) ? now : share.until, seen: last.seen ?? now).message);
    }
    _set({...state}..remove(chat));
  }

  /// Null when the message is gone.
  Place? _placeIn(String chat, LiveShare share) {
    final m = _clientOf(share)?.store.mine(chat, share.id);
    return m == null || m.retracted ? null : Place.parse(m.body);
  }

  void _moved(Place place) {
    final now = DateTime.now();
    final since = now.difference(_sentAt);
    final sent = _sent;
    // Standing still, a sign of life now and then is enough.
    if (since < often || since < _seldom && sent != null && sent.metresTo(place) < 10) return;
    _sent = place;
    _sentAt = now;
    for (final MapEntry(key: chat, value: share) in state.entries.toList()) {
      final client = _clientOf(share);
      if (client == null) continue;
      if (_placeIn(chat, share) == null) {
        _set({...state}..remove(chat)); // it was deleted
      } else if (now.isBefore(share.until)) {
        client.change(chat, share.id, place.live(until: share.until, seen: now).message);
      }
    }
  }

  void _tick() {
    final now = DateTime.now();
    for (final MapEntry(key: chat, value: share) in state.entries.toList()) {
      if (_clientOf(share) != null && (!now.isBefore(share.until) || _placeIn(chat, share) == null)) stop(chat);
    }
  }

  void _set(Map<String, LiveShare> shares) {
    state = shares;
    if (shares.isEmpty) {
      _rest();
    } else {
      _places ??= ref.read(placesProvider)().listen(_moved, onError: (_) => _lost(), onDone: _lost);
      _clock ??= Timer.periodic(const Duration(seconds: 15), (_) => _tick());
    }
    unawaited(() async {
      final prefs = await SharedPreferences.getInstance();
      if (shares.isEmpty) {
        await prefs.remove(_kept);
      } else {
        await prefs.setString(_kept, jsonEncode([
          for (final MapEntry(key: chat, value: s) in shares.entries)
            {'chat': chat, 'id': s.id, 'until': s.until.millisecondsSinceEpoch, 'account': s.account},
        ]));
      }
    }());
  }

  /// Location was turned off, or is no longer allowed.
  void _lost() {
    if (!ref.mounted) return;
    [...state.keys].forEach(stop);
  }

  void _rest() {
    unawaited(_places?.cancel());
    _clock?.cancel();
    _places = null;
    _clock = null;
  }
}
