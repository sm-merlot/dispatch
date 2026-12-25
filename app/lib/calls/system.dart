import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A call for which the phone opened the app.
typedef OpenedFor = ({String id, String chat, bool answer, bool locked});

/// How Android rings while the app isn't in front, and shows it on a locked
/// phone: Ring.kt. Elsewhere all of this does nothing.
class CallSystem {
  CallSystem() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'opened':
          onOpened?.call();
        case 'floating':
          floating.value = call.arguments == true;
        case 'hangUp':
          onHangUp?.call();
      }
    });
  }

  static const _channel = MethodChannel('dispatch/call');

  /// The app was opened for a call: see [take].
  void Function()? onOpened;

  /// The app is a small window over other apps, just large enough for a picture.
  final floating = ValueNotifier(false);

  /// Said in that window.
  void Function()? onHangUp;

  Future<T?> _tell<T>(String what, [Object? about]) async {
    try {
      return await _channel.invokeMethod<T>(what, about);
    } on MissingPluginException {
      return null;
    }
  }

  /// The call the app was opened for, once.
  Future<OpenedFor?> take() async => switch (await _tell<Map<Object?, Object?>>('take')) {
        {'id': final String id, 'chat': final String chat, 'answer': final bool answer, 'locked': final bool locked} =>
          (id: id, chat: chat, answer: answer, locked: locked),
        _ => null,
      };

  /// The app rings, so the notification need not.
  Future<void> ringing() => _tell('ringing');

  /// The call covers all of the app: it may be seen on a locked phone.
  Future<void> covered() => _tell('covered');

  /// Keeps the screen on. Also on Apple's: Push.swift.
  Future<void> awake(bool on) => _tell('awake', on);

  /// Picked up: the microphone is needed until it is over.
  Future<void> talking(String name) => _tell('talking', name);

  /// Whether the screen goes off with the phone at the ear.
  Future<void> near(bool on) => _tell('near', on);

  /// Whether the app becomes a small window when the user leaves it. Android 12
  /// and later.
  Future<void> floats(bool on) => _tell('floats', on);

  /// Before the app can be seen again: a locked phone shows its lock screen.
  Future<void> over() async {
    await _tell<void>('talking');
    await _tell<void>('near', false);
    await _tell<void>('over');
  }

  /// False when Android doesn't let a call open the app on a locked phone.
  Future<bool> allowed() async => await _tell<bool>('allowed') ?? true;
  Future<void> allow() => _tell('allow');
}

/// Whether Android lets a call open the app on a locked phone.
final ringsLockedProvider = FutureProvider.autoDispose<bool>((ref) => ref.watch(callSystemProvider).allowed());

final callSystemProvider = Provider<CallSystem>((_) => CallSystem());
