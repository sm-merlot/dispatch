import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The app's window on a Mac (MainFlutterWindow.swift), which can make room for
/// something by itself.
class HostWindow {
  const HostWindow();
  static const _channel = MethodChannel('dispatch/window');

  /// At least that wide, or as wide as the screen lets it. Gives how wide it is
  /// then, 0 when that is not known.
  Future<double> widen(double width) async => await _call<double>('widen', width) ?? 0;

  /// As it was before, unless it was resized since.
  Future<void> restore() => _call<void>('restore');

  Future<T?> _call<T>(String what, [Object? value]) async {
    try {
      return await _channel.invokeMethod<T>(what, value);
    } on Exception {
      return null; // it stays as it is
    }
  }
}

/// Null where the window is not the app's to change.
final hostWindowProvider = Provider<HostWindow?>((_) => defaultTargetPlatform == TargetPlatform.macOS ? const HostWindow() : null);
