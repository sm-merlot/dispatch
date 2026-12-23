import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../chat/store.dart';

/// Notes the muted chats where Push.kt looks before it shows a notification:
/// the app may not be running then. Again after each change, and after signing
/// out.
Future<void> noteMuted(ChatStore store) async {
  final muted = {
    for (final MapEntry(key: chat, value: s) in store.settings().entries)
      if (s.mutedUntil case final until?) chat: until.millisecondsSinceEpoch,
  };
  await (await SharedPreferences.getInstance()).setString('muted_chats', jsonEncode(muted));
}
