import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../chat/store.dart';

const _key = 'muted_chats';

/// Notes the muted chats of an account where Push.kt looks before it shows a
/// notification: the app may not be running then. Again after each change.
Future<void> noteMuted(String account, ChatStore store) => _note(account, {
      for (final MapEntry(key: chat, value: s) in store.settings().entries)
        if (s.mutedUntil case final until?) chat: until.millisecondsSinceEpoch,
    });

/// After signing out.
Future<void> forgetMuted(String account) => _note(account, null);

Future<void> _note(String account, Map<String, int>? muted) async {
  final prefs = await SharedPreferences.getInstance();
  final kept = jsonDecode(prefs.getString(_key) ?? '{}') as Map<String, Object?>;
  await prefs.setString(
      _key,
      jsonEncode({
        // Until 0.60 the chats themselves were here.
        for (final MapEntry(:key, :value) in kept.entries) if (value is Map) key: value,
        account: ?muted,
      }..removeWhere((a, _) => a == account && muted == null)));
}
