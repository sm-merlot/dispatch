import 'dart:async';
import 'dart:convert';
import 'dart:ui' show AppLifecycleState;

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/state.dart';
import '../games/game.dart';
import '../words/tr.dart' as words;

/// What is counted. The server only takes these names, see
/// server/internal/usage.
enum Feature {
  sticker('sticker'),
  gif('gif'),
  reaction('reaction'),
  poll('poll'),
  voiceMessage('voice_message'),
  file('file'),
  location('location'),
  liveLocation('live_location'),
  call('call'),
  videoCall('video_call'),
  screenShare('screen_share'),
  group('group'),
  invite('invite'),
  theme('theme'),
  search('search'),
  star('star');

  const Feature(this.id);
  final String id;
}

void Function(String name)? _counts;

/// Something was used. Only that: not by whom, with whom or what was in it.
void used(Feature feature) => _counts?.call(feature.id);
void usedGame(GameKind kind, {required bool finished}) => _counts?.call('game_${kind.id}_${finished ? 'finished' : 'started'}');

/// Sends a report. False when it has to be tried again.
final usageSenderProvider = Provider<Future<bool> Function(Map<String, Object> report)>((_) => (report) async {
      // Always to who makes the app, whichever chat server one is on.
      final reply = await http
          .post(Uri.https('board.merlot.family', '/v1/usage'), headers: {'Content-Type': 'application/json'}, body: jsonEncode(report))
          .timeout(const Duration(seconds: 20));
      return reply.statusCode == 204;
    });

/// Counts how often features are used, and sends the numbers once a day. The
/// state is whether it does. While it is off nothing is counted.
class Usage extends Notifier<bool> {
  static const _off = 'usage_off', _tally = 'usage_tally', _sent = 'usage_sent';
  static const _day = Duration(days: 1);

  final _count = <String, int>{};
  bool _sending = false;

  @override
  bool build() {
    _counts = _add;
    final life = AppLifecycleListener(onResume: () => unawaited(send()));
    ref.onDispose(() {
      life.dispose();
      _counts = null;
    });
    unawaited(_load());
    return true;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    state = !(prefs.getBool(_off) ?? false);
    if (!state) return _count.clear();
    for (final MapEntry(:key, :value) in (jsonDecode(prefs.getString(_tally) ?? '{}') as Map<String, Object?>).entries) {
      _count[key] = (_count[key] ?? 0) + (value as int);
    }
    await send();
  }

  /// The chat servers one is on, each as four digits of a hash of its name. That
  /// tells them apart, but fits thousands of names: a longer one could be found
  /// out by trying names.
  Future<List<String>> _servers() async => [
        for (final domain in {for (final a in await ref.read(accountsProvider.future)) a.domain}) await serverCode(domain),
      ];

  @visibleForTesting
  static Future<String> serverCode(String domain) async =>
      [for (final b in (await Sha256().hash(utf8.encode(domain))).bytes.take(2)) b.toRadixString(16).padLeft(2, '0')].join();

  void _add(String name) {
    if (!state) return;
    _count[name] = (_count[name] ?? 0) + 1;
    unawaited(_keep());
  }

  Future<void> _keep() async => (await SharedPreferences.getInstance()).setString(_tally, jsonEncode(_count));

  Future<void> set(bool on) async {
    state = on;
    _count.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_off, !on);
    await prefs.remove(_tally);
  }

  /// Once a day, also when nothing was used. The first time a day after the app
  /// was first there, so that who doesn't want it can turn it off before.
  @visibleForTesting
  Future<void> send({DateTime? now}) async {
    if (!state || _sending || WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) return;
    now ??= DateTime.now();
    _sending = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt(_sent);
      if (last == null) {
        await prefs.setInt(_sent, now.millisecondsSinceEpoch);
        return;
      }
      if (now.millisecondsSinceEpoch - last < _day.inMilliseconds || !ref.mounted) return;
      final going = {..._count};
      final done = await ref.read(usageSenderProvider)({
        'system': defaultTargetPlatform.name.toLowerCase(),
        // Platt counts as French: with so few who speak it one would know who it is.
        'language': words.language.system,
        'version': (await PackageInfo.fromPlatform()).version,
        'counts': going,
        'servers': await _servers(),
      });
      if (!done || !ref.mounted) return;
      // What was used in between is for the next time.
      for (final MapEntry(:key, :value) in going.entries) {
        final left = (_count[key] ?? 0) - value;
        left > 0 ? _count[key] = left : _count.remove(key);
      }
      await prefs.setInt(_sent, now.millisecondsSinceEpoch);
      await _keep();
    } on Exception {
      // Another time.
    } finally {
      _sending = false;
    }
  }
}

final usageProvider = NotifierProvider<Usage, bool>(Usage.new);
