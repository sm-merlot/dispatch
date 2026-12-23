import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../chat/client.dart';
import '../chat/state.dart';
import '../ui/people_view.dart' show preview;
import '../xmpp/message.dart' show Secrecy;

/// What a person's message says, for its notification: the server only knows
/// that there is one. Null when it can't be fetched or read in time.
Future<String?> messageText(ChatClient? Function() chats, String chat, String id,
    {Duration most = const Duration(seconds: 8)}) async {
  final time = Stopwatch()..start();
  ChatClient? woken;
  while (time.elapsed < most) {
    final client = chats();
    if (client != null) {
      final m = client.store.messages(chat, limit: 50).where((m) => !m.mine && m.id == id).firstOrNull;
      if (m != null) return m.secrecy == Secrecy.unreadable ? null : preview(m);
      if (client != woken) (woken = client).wake();
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return null;
}

/// Whether Android's notifications of encrypted messages say what is in them.
/// Reader.kt looks at what is kept here too, before it starts anything.
class PushTexts extends AsyncNotifier<bool> {
  static const _key = 'push_texts';
  @override
  Future<bool> build() async => (await SharedPreferences.getInstance()).getBool(_key) ?? false;
  Future<void> set(bool on) async {
    await (await SharedPreferences.getInstance()).setBool(_key, on);
    state = AsyncData(on);
  }
}

final pushTextsProvider = AsyncNotifierProvider<PushTexts, bool>(PushTexts.new);

const readerChannel = MethodChannel('dispatch/reader');

/// Android runs this without the app's interface when a notification comes in
/// and the app is not running (Reader.kt). It is the same chat as in the app:
/// it fetches what is new, decrypts it and keeps it.
///
/// Only one copy may do so at a time, as each message moves the keys on:
/// before the app opens its chats it asks for this one to be closed
/// (databaseProvider).
void readInBackground() {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer()..listen(chatProvider, (_, _) {});
  var closed = false;
  readerChannel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'text' when !closed:
        final about = (call.arguments as Map).cast<String, String>();
        return messageText(() => closed ? null : container.read(chatProvider), about['session']!, about['id']!);
      case 'close' when !closed:
        closed = true;
        final client = container.read(chatProvider);
        container.dispose();
        await client?.close();
    }
    return null;
  });
  readerChannel.invokeMethod<void>('ready');
}
