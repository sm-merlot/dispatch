import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The short sounds of the games, made by tool/sounds.py. Those that are heard
/// often have a few [kinds], so that they don't sound like a machine.
enum Sfx {
  tick,
  go,
  win,
  lose,
  over,
  good,
  bad,
  coin,
  swing(2),
  hit(3),
  smash,
  out,
  jump,
  land,
  shield,
  burst,
  special,
  kick(2),
  shot,
  wall,
  save,
  whistle,
  cheer,
  chop(2),
  pick,
  sizzle,
  ready,
  serve,
  burnt,
  splash,
  wash,
  place,
  card,
  pop;

  const Sfx([this.kinds = 1]);
  final int kinds;
  List<String> get files => kinds == 1 ? [name] : [for (var i = 1; i <= kinds; i++) '$name$i'];
}

/// Plays them. By the app's own few lines on each system, as they have to come
/// at once, must not stop the user's music, and must leave the microphone alone
/// while people talk.
class Sounds extends ValueNotifier<bool> {
  Sounds() : super(true);
  static const channel = MethodChannel('dispatch/sounds'), _key = 'game-sounds';

  /// The same sound twice at once is only louder.
  static const _gap = 45;
  final _clock = Stopwatch()..start(), _last = <Sfx, int>{};
  final _chance = Random();
  Future<bool>? _loaded;
  bool _can = false;

  /// Softer, while people talk.
  bool quiet = false;

  /// The same, for as long as a call lasts.
  bool calling = false;

  Future<void> load() async => value = (await SharedPreferences.getInstance()).getBool(_key) ?? true;

  Future<void> turn(bool on) async {
    value = on;
    await (await SharedPreferences.getInstance()).setBool(_key, on);
    if (on) play(Sfx.good);
  }

  /// Early, so that the first one isn't late.
  Future<bool> prepare() => _loaded ??= _load();

  Future<bool> _load() async {
    try {
      await channel.invokeMethod<void>('load', {
        for (final s in Sfx.values)
          for (final file in s.files) file: Uint8List.sublistView(await rootBundle.load('assets/sounds/$file.wav')),
      });
      return _can = true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// [side] is from -1 for the left to 1.
  void play(Sfx what, {double loud = 1, double side = 0}) {
    if (!value) return;
    final now = _clock.elapsedMilliseconds;
    if (now - (_last[what] ?? -_gap) < _gap) return;
    _last[what] = now;
    if (_can) return _say(what, loud, side);
    unawaited(prepare().then((can) {
      // Not when it comes much too late.
      if (can && _clock.elapsedMilliseconds - now < 400) _say(what, loud, side);
    }));
  }

  void _say(Sfx what, double loud, double side) =>
      unawaited(channel.invokeMethod<void>('play', [what.files[_chance.nextInt(what.kinds)], (loud * (quiet || calling ? 0.35 : 1)).clamp(0.0, 1.0), side.clamp(-1.0, 1.0)]).catchError((_) {}));
}

final sounds = Sounds();
