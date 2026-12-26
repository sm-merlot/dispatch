import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../words/tr.dart';

const _channel = MethodChannel('dispatch/update');

/// Whether the app installs its new versions by itself (Update.kt). Null where
/// it can't: only Android lets an app do so.
class SelfUpdate extends AsyncNotifier<bool?> {
  @override
  Future<bool?> build() async {
    try {
      return await _channel.invokeMethod<bool>('on');
    } on MissingPluginException {
      return null;
    }
  }

  /// False when it was not allowed in the phone's settings, which this opens.
  Future<bool> set(bool on) async {
    final now = await _channel.invokeMethod<bool>('set', on) ?? false;
    if (ref.mounted) state = AsyncData(now);
    return now == on;
  }

  /// Gets a new version now. What to tell the user; null when Android goes on
  /// from here, and ends the app.
  Future<String?> now() async => switch (await _channel.invokeMethod<String>('now')) {
        'found' => null,
        'newest' => tr('This is the newest version.'),
        _ => tr('The update could not be fetched.'),
      };
}

final selfUpdateProvider = AsyncNotifierProvider<SelfUpdate, bool?>(SelfUpdate.new);
