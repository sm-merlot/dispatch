import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// When calls are to use less data.
enum LessData {
  never,

  /// Where the system says that data costs: also on a phone's hotspot.
  mobile,
  always,
}

/// The user's choice for this device.
class LessDataChoice extends ValueNotifier<LessData> {
  LessDataChoice() : super(LessData.mobile);
  static const _key = 'call_less_data';

  Future<void> load() async => value = LessData.values.asNameMap()[(await SharedPreferences.getInstance()).getString(_key)] ?? LessData.mobile;

  Future<void> choose(LessData when) async {
    value = when;
    await (await SharedPreferences.getInstance()).setString(_key, when.name);
  }
}

final lessData = LessDataChoice();
