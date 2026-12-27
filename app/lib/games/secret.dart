import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'merge.dart' show Way;

/// Whether the hidden live games are shown on this device. Who knows how can
/// change it in 2048, with a code that is older than most who play.
class Secret extends ValueNotifier<bool> {
  Secret() : super(false);
  static const _key = 'hidden-games';
  static const code = [Way.up, Way.up, Way.down, Way.down, Way.left, Way.right, Way.left, Way.right];

  /// How much of the code is there, and then the two taps.
  int _at = 0;

  Future<void> load() async => value = (await SharedPreferences.getInstance()).getBool(_key) ?? false;

  void way(Way way) {
    if (_at < code.length && way == code[_at]) {
      _at++;
    } else if (_at != 2 || way != Way.up) {
      // Three times up still ends with two of them.
      _at = way == code[0] ? 1 : 0;
    }
  }

  /// True with the last one, when it has turned.
  Future<bool> tap() async {
    if (_at < code.length) {
      _at = 0;
      return false;
    }
    if (++_at < code.length + 2) return false;
    _at = 0;
    value = !value;
    await (await SharedPreferences.getInstance()).setBool(_key, value);
    return true;
  }
}

final secret = Secret();
