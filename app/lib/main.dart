import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_name.dart';
import 'chat/state.dart';
import 'emoji/data.dart' show emojiLicense;
import 'push/reader.dart';
import 'state.dart';
import 'ui/account_screen.dart';
import 'ui/app_lock.dart';
import 'ui/editing_shortcuts.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

void main() {
  LicenseRegistry.addLicense(() => Stream.value(const LicenseEntryWithLineBreaks(['gemoji'], emojiLicense)));
  runApp(const ProviderScope(child: ClientApp()));
}

/// Started by Android, for a notification while the app isn't running.
@pragma('vm:entry-point')
void notificationMain() => readInBackground();

class ClientApp extends ConsumerWidget {
  const ClientApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        builder: (_, child) => EditingShortcuts(child: LockGate(child: child!)),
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
