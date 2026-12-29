import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../calls/calls.dart' show callsProvider;
import '../chat/state.dart';
import '../windows.dart';
import '../words/tr.dart';
import 'windows.dart';

const _channel = MethodChannel('dispatch/update');

/// Null on other systems, and for one that the installer didn't put there.
final windowsUpdateProvider = FutureProvider<WindowsUpdate?>((ref) async {
  if (defaultTargetPlatform != TargetPlatform.windows) return null;
  if (!await File(p.join(p.dirname(Platform.resolvedExecutable), 'unins000.exe')).exists()) return null;
  final desktop = ref.read(windowsDesktopProvider.notifier);
  final update = WindowsUpdate(
    closed: () => desktop.closed,
    version: (await PackageInfo.fromPlatform()).version,
    folder: () async => Directory(p.join((await getTemporaryDirectory()).path, 'dispatch-update')),
    inUse: () =>
        (ref.read(callsProvider)?.busy ?? false) || ref.read(chatsProvider).values.any((c) => c.drafts.values.any((d) => d.trim().isNotEmpty)),
  );
  desktop.onQuit = update.closing;
  final life = AppLifecycleListener(
    onInactive: update.left,
    onHide: update.left,
    onResume: update.back,
  );
  ref.onDispose(() {
    life.dispose();
    update.stop();
  });
  await update.start();
  return update;
});

/// Whether the app installs its new versions by itself (Update.kt, windows.dart).
/// Null where it can't: only Android and Windows let an app do so.
class SelfUpdate extends AsyncNotifier<bool?> {
  @override
  Future<bool?> build() async {
    if (await ref.watch(windowsUpdateProvider.future) case final windows?) return windows.on;
    try {
      return await _channel.invokeMethod<bool>('on');
    } on MissingPluginException {
      return null;
    }
  }

  /// False when it was not allowed in the phone's settings, which this opens.
  Future<bool> set(bool on) async {
    final windows = await ref.read(windowsUpdateProvider.future);
    await windows?.set(on);
    final now = windows?.on ?? await _channel.invokeMethod<bool>('set', on) ?? false;
    if (ref.mounted) state = AsyncData(now);
    return now == on;
  }

  /// Gets a new version now. What to tell the user; null when the system goes
  /// on from here, and ends the app.
  Future<String?> now() async {
    final windows = await ref.read(windowsUpdateProvider.future);
    return switch (windows == null ? await _channel.invokeMethod<String>('now') : await _onWindows(windows)) {
      'found' => null,
      'newest' => tr('You\'re up to date.'),
      _ => tr('Couldn\'t download the update.'),
    };
  }

  Future<String> _onWindows(WindowsUpdate windows) async {
    try {
      if (!await windows.get()) return 'newest';
      await windows.install(Again.normal);
      return 'failed'; // still here
    } on Exception {
      return 'failed';
    }
  }
}

final selfUpdateProvider = AsyncNotifierProvider<SelfUpdate, bool?>(SelfUpdate.new);
