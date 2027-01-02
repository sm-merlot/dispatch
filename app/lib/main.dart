import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_name.dart';
import 'calls/calls.dart';
import 'calls/less_data.dart';
import 'calls/other_accounts.dart';
import 'chat/state.dart';
import 'games/cup.dart';
import 'emoji/data.dart' show emojiLicense;
import 'emoji/data_french.dart' show cldrLicense;
import 'push/notes.dart';
import 'push/reader.dart';
import 'report/log.dart';
import 'games/secret.dart';
import 'sound/sounds.dart';
import 'state.dart';
import 'ui/account_screen.dart';
import 'ui/app_lock.dart';
import 'ui/call_view.dart';
import 'ui/editing_shortcuts.dart';
import 'ui/fast/nicknames.dart';
import 'ui/fast/live.dart';
import 'ui/games/call_games.dart' show appNavigator;
import 'ui/home_screen.dart';
import 'ui/looks.dart';
import 'ui/sign_up_screen.dart';
import 'ui/theme.dart';
import 'ui/theme_sync.dart';
import 'update/update.dart';
import 'usage/usage.dart';
import 'windows.dart';
import 'words/language.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(keepLog('app'));
  LicenseRegistry.addLicense(() => Stream.value(const LicenseEntryWithLineBreaks(['gemoji'], emojiLicense)));
  LicenseRegistry.addLicense(() => Stream.value(const LicenseEntryWithLineBreaks(['Unicode CLDR'], cldrLicense)));
  LicenseRegistry.addLicense(() async* {
    for (final font in ['Nunito', 'Lora', 'PatrickHand', 'NotoEmoji']) {
      yield LicenseEntryWithLineBreaks([font], await rootBundle.loadString('assets/fonts/$font-OFL.txt'));
    }
  });
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['ISNet (DIS)'], await rootBundle.loadString('assets/isnet-license.txt'));
  });
  await loadLanguage();
  await nicknames.load();
  await favourite.load();
  await lastSeat.load();
  await cups.load();
  await sounds.load();
  await lessData.load();
  await secret.load();
  final container = ProviderContainer();
  // First, or the app would open in the wrong colours.
  await container.read(lookProvider.future).then((_) {}, onError: (_) {});
  // Also without a screen: iOS starts the app for a call on a locked phone.
  container
    ..listen(callsProvider, (_, _) {})
    ..listen(usageProvider, (_, _) {})
    ..listen(otherCallsProvider, (_, _) {})
    ..listen(windowsDesktopProvider, (_, _) {})
    ..listen(notesProvider, (_, _) {})
    ..listen(windowsUpdateProvider, (_, _) {});
  runApp(UncontrolledProviderScope(container: container, child: const ClientApp()));
}

/// Started by Android, for a notification while the app isn't running.
@pragma('vm:entry-point')
void notificationMain() => readInBackground();

class ClientApp extends ConsumerWidget {
  const ClientApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Another account starts with its lists.
    final home = HomeScreen(key: ValueKey(ref.watch(switchesProvider)));
    ref.listen(themeSyncProvider, (_, _) {});
    final style = ref.watch(lookProvider.select((l) => l.value?.style)) ?? const Style();
    final mode = ref.watch(lookProvider.select((l) => l.value?.mode)) ?? ThemeMode.system;
    return InLanguage(
      child: MaterialApp(
        title: appName,
        navigatorKey: appNavigator,
        locale: switch (ref.watch(languageProvider)) { null => null, final l => Locale(l.system) },
        supportedLocales: [for (final l in {for (final l in Language.values) l.system}) Locale(l)],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        debugShowCheckedModeBanner: false,
        theme: appTheme(style, Brightness.light),
        darkTheme: appTheme(style, Brightness.dark),
        themeMode: mode,
        builder: (_, child) => EditingShortcuts(child: CallCover(child: LockGate(child: LiveCover(child: child!)))),
        home: InvitationGate(child: switch (ref.watch(configProvider)) {
          // Either will do: a board server, or an account to chat with.
          AsyncData(value: null) || AsyncError() => switch (ref.watch(accountProvider)) {
              AsyncData(value: null) || AsyncError() => const AccountScreen(first: true),
              AsyncData() => home,
              _ => const Scaffold(),
            },
          AsyncData() => home,
          _ => const Scaffold(),
        }),
      ),
    );
  }
}
