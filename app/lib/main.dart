import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_name.dart';
import 'calls/calls.dart';
import 'chat/state.dart';
import 'emoji/data.dart' show emojiLicense;
import 'push/reader.dart';
import 'state.dart';
import 'ui/account_screen.dart';
import 'ui/app_lock.dart';
import 'ui/call_view.dart';
import 'ui/editing_shortcuts.dart';
import 'ui/home_screen.dart';
import 'ui/looks.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() => Stream.value(const LicenseEntryWithLineBreaks(['gemoji'], emojiLicense)));
  final container = ProviderContainer();
  // First, or the app would open in the wrong colours.
  await container.read(lookProvider.future).then((_) {}, onError: (_) {});
  // Also without a screen: iOS starts the app for a call on a locked phone.
  container.listen(callsProvider, (_, _) {});
  runApp(UncontrolledProviderScope(container: container, child: const ClientApp()));
}

/// Started by Android, for a notification while the app isn't running.
@pragma('vm:entry-point')
void notificationMain() => readInBackground();

class ClientApp extends ConsumerWidget {
  const ClientApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:look, :mode) = ref.watch(lookProvider).value ?? (look: Look.classic, mode: ThemeMode.system);
    return MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: appTheme(look, Brightness.light),
        darkTheme: appTheme(look, Brightness.dark),
        themeMode: mode,
        builder: (_, child) => EditingShortcuts(child: CallCover(child: LockGate(child: child!))),
        home: switch (ref.watch(configProvider)) {
          // Either will do: a board server, or an account to chat with.
          AsyncData(value: null) || AsyncError() => switch (ref.watch(accountProvider)) {
              AsyncData(value: null) || AsyncError() => const AccountScreen(first: true),
              AsyncData() => const HomeScreen(),
              _ => const Scaffold(),
            },
          AsyncData() => const HomeScreen(),
          _ => const Scaffold(),
        },
      );
  }
}
