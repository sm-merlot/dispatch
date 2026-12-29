import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';

/// What this device is, in words its owner knows: "Google Pixel 8".
Future<String> deviceModel() async {
  try {
    final info = DeviceInfoPlugin();
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        final a = await info.androidInfo;
        final maker = a.manufacturer.isEmpty ? '' : a.manufacturer[0].toUpperCase() + a.manufacturer.substring(1);
        return a.model.toLowerCase().startsWith(maker.toLowerCase()) ? a.model : '$maker ${a.model}';
      case TargetPlatform.iOS:
        return (await info.iosInfo).modelName;
      case TargetPlatform.macOS:
        return (await info.macOsInfo).modelName;
      case TargetPlatform.windows:
        final w = await info.windowsInfo;
        return w.computerName.isEmpty ? 'Windows PC' : 'Windows PC (${w.computerName})';
      default:
    }
  } catch (_) {
    // Its kind has to do.
  }
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'Android device',
    TargetPlatform.iOS => 'iPhone or iPad',
    TargetPlatform.macOS => 'Mac',
    TargetPlatform.windows => 'Windows PC',
    _ => 'Computer',
  };
}
