import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../chat/store.dart';

const _key = 'muted_chats', _hidden = 'hidden_chats', _groups = 'muted_groups';

/// Notes the muted chats of an account where Push.kt looks before it shows a
/// notification: the app may not be running then. Again after each change. The
/// hidden ones count as muted, and [hiddenChats] tells the server of them.
Future<void> noteMuted(String account, ChatStore store) => _note(account, {
      for (final MapEntry(key: chat, value: s) in store.settings().entries)
        if (s.mutedUntil case final until?) chat: until.millisecondsSinceEpoch,
      for (final chat in store.hidden) chat: DateTime.utc(9999).millisecondsSinceEpoch,
    }, [...store.hidden], [
      for (final g in store.groups())
        if ((store.settings()[g.address]?.muted ?? false) && !store.hidden.contains(g.address)) g.address,
    ]);

/// After signing out.
Future<void> forgetMuted(String account) => _note(account, null, const [], const []);

/// Those of an account that this device leaves out, also before its chats are open.
List<String> hiddenChats(SharedPreferences prefs, String? account) =>
    [...?(jsonDecode(prefs.getString(_hidden) ?? '{}') as Map)[account] as List?];

Future<void> _note(String account, Map<String, int>? muted, List<String> hidden, List<String> groups) async {
  final prefs = await SharedPreferences.getInstance();
  // Push.kt looks into messages of these: one that names the user is shown.
  final quiet = jsonDecode(prefs.getString(_groups) ?? '{}') as Map..remove(account);
  await prefs.setString(_groups, jsonEncode({...quiet, if (groups.isNotEmpty) account: groups}));
  final all = jsonDecode(prefs.getString(_hidden) ?? '{}') as Map..remove(account);
  await prefs.setString(_hidden, jsonEncode({...all, if (hidden.isNotEmpty) account: hidden}));
  final kept = jsonDecode(prefs.getString(_key) ?? '{}') as Map<String, Object?>;
  await prefs.setString(
      _key,
      jsonEncode({
        // Until 0.60 the chats themselves were here.
        for (final MapEntry(:key, :value) in kept.entries) if (value is Map) key: value,
        account: ?muted,
      }..removeWhere((a, _) => a == account && muted == null)));
}
