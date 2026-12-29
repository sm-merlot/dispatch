import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_name.dart';
import 'push/push.dart' show pushDeviceProvider;
import 'words/tr.dart';

/// [keeps]: closing the window leaves the app running, for its notifications.
/// [startup]: it starts with Windows.
typedef WindowsChoices = ({bool keeps, bool startup});

/// The app's icon by the clock, and what the user chose for it. Null on other
/// systems. Talks to windows/runner/desktop.cpp.
class WindowsDesktop extends AsyncNotifier<WindowsChoices?> {
  static const _channel = MethodChannel('dispatch/windows');
  static const _keeps = 'windows_keeps', _told = 'windows_told';

  /// The window was closed, and the app goes on without it.
  bool closed = false;

  /// Before the app ends.
  Future<void> Function()? onQuit;

  @override
  Future<WindowsChoices?> build() async {
    if (defaultTargetPlatform != TargetPlatform.windows) return null;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'closed':
          closed = true;
          await _tell();
        case 'quit':
          await onQuit?.call();
      }
    });
    final life = AppLifecycleListener(onShow: () => closed = false);
    ref.onDispose(life.dispose);
    final keeps = (await SharedPreferences.getInstance()).getBool(_keeps) ?? true;
    await _icon(keeps);
    return (keeps: keeps, startup: await _channel.invokeMethod<bool>('startup') ?? false);
  }

  Future<void> _icon(bool keeps) =>
      _channel.invokeMethod<void>('icon', {'keeps': keeps, 'open': tr('Open {0}', [appName]), 'quit': tr('Quit {0}', [appName])});

  /// Once: else it seems to be gone.
  Future<void> _tell() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_told) ?? false) return;
    await prefs.setBool(_told, true);
    await ref.read(pushDeviceProvider).note(
        title: tr('{0} is still running', [appName]), body: tr('So you get notifications. To quit, right-click its icon by the clock.'));
  }

  Future<void> setKeeps(bool on) async {
    await (await SharedPreferences.getInstance()).setBool(_keeps, on);
    await _icon(on);
    if (ref.mounted) state = AsyncData((keeps: on, startup: state.value?.startup ?? false));
  }

  Future<void> setStartup(bool on) async {
    final now = await _channel.invokeMethod<bool>('startup', on) ?? false;
    if (ref.mounted) state = AsyncData((keeps: state.value?.keeps ?? true, startup: now));
  }

  /// Someone calls.
  Future<void> front() => _channel.invokeMethod<void>('front');
}

final windowsDesktopProvider = AsyncNotifierProvider<WindowsDesktop, WindowsChoices?>(WindowsDesktop.new);
