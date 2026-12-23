import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_name.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import 'location.dart';

/// Where this device is, again and again, also with the app in the background.
final placesProvider = Provider<Stream<Place> Function()>((_) => () => Geolocator.getPositionStream(
      locationSettings: switch (defaultTargetPlatform) {
        TargetPlatform.android => AndroidSettings(
            intervalDuration: const Duration(seconds: 10),
            // Without it Android stops the app soon after it leaves the screen.
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Sharing your live location',
              notificationText: 'Open $appName to stop.',
              notificationChannelName: 'Live location',
              notificationIcon: AndroidResource(name: 'ic_notification'),
              enableWakeLock: true,
              setOngoing: true,
            ),
          ),
        TargetPlatform.iOS => AppleSettings(showBackgroundLocationIndicator: true, activityType: ActivityType.otherNavigation),
        _ => const LocationSettings(),
      },
    ).map(placeOf));

typedef LiveShare = ({String id, DateTime until});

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
      ..listen(accountProvider, (_, account) {
        // Signed out.
        if (account.hasValue && account.value == null && state.isNotEmpty) _set({});
      });
    return const {};
  }

  ChatClient? get _client => ref.read(chatProvider);

  /// After the app was closed meanwhile.
  Future<void> _resume(ChatClient client) async {
    if (_resumed) return;
    _resumed = true;
    final kept = (await SharedPreferences.getInstance()).getString(_kept);
    if (kept == null || !ref.mounted) return;
    try {
      final all = {
        for (final s in (jsonDecode(kept) as List).cast<Map<String, Object?>>())
          s['chat']! as String: (id: s['id']! as String, until: DateTime.fromMillisecondsSinceEpoch(s['until']! as int)),
      };
      _set({...all, ...state});
      _tick();
    } on Object {
      _set(state);
    }
  }

  void start(String chat, Place place, Duration time) {
    final client = _client;
    if (client == null) return;
    stop(chat);
    final now = DateTime.now();
    final until = now.add(time);
    final id = client.sendPlace(chat, place.live(until: until, seen: now).message);
    _sent = place;
    _sentAt = now;
    _set({...state, chat: (id: id, until: until)});
  }

  void stop(String chat) {
    final share = state[chat];
    if (share == null) return;
    final now = DateTime.now();
    final last = _placeIn(chat, share.id);
    if (last != null) {
      _client?.change(chat, share.id, last.live(until: now.isBefore(share.until) ? now : share.until, seen: last.seen ?? now).message);
    }
    _set({...state}..remove(chat));
  }

  /// Null when the message is gone.
  Place? _placeIn(String chat, String id) {
    final m = _client?.store.mine(chat, id);
    return m == null || m.retracted ? null : Place.parse(m.body);
  }

  void _moved(Place place) {
    final client = _client;
    if (client == null) return;
    final now = DateTime.now();
    final since = now.difference(_sentAt);
    final sent = _sent;
    // Standing still, a sign of life now and then is enough.
    if (since < often || since < _seldom && sent != null && sent.metresTo(place) < 10) return;
    _sent = place;
    _sentAt = now;
    for (final MapEntry(key: chat, value: share) in state.entries.toList()) {
      if (_placeIn(chat, share.id) == null) {
        _set({...state}..remove(chat)); // it was deleted
      } else if (now.isBefore(share.until)) {
        client.change(chat, share.id, place.live(until: share.until, seen: now).message);
      }
    }
  }

  void _tick() {
    if (_client == null) return;
    final now = DateTime.now();
    for (final MapEntry(key: chat, value: share) in state.entries.toList()) {
      if (!now.isBefore(share.until) || _placeIn(chat, share.id) == null) stop(chat);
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
            {'chat': chat, 'id': s.id, 'until': s.until.millisecondsSinceEpoch},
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
