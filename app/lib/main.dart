import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_name.dart';
import 'emoji/data.dart' show emojiLicense;
import 'state.dart';
import 'ui/editing_shortcuts.dart';
import 'ui/home_screen.dart';
import 'ui/setup_screen.dart';
import 'ui/theme.dart';

void main() {
  LicenseRegistry.addLicense(() => Stream.value(const LicenseEntryWithLineBreaks(['gemoji'], emojiLicense)));
  runApp(const ProviderScope(child: ClientApp()));
}

class ClientApp extends ConsumerWidget {
  const ClientApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: appTheme(Brightness.light),
        darkTheme: appTheme(Brightness.dark),
        builder: (_, child) => EditingShortcuts(child: child!),
        home: switch (ref.watch(configProvider)) {
          AsyncData(value: null) || AsyncError() => const SetupScreen(),
          AsyncData() => const HomeScreen(),
          _ => const Scaffold(),
        },
      );
}
