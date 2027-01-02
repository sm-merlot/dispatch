import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A call for which the phone opened the app. [declined]: only to say so.
/// [account]: whose it is, empty when it isn't known.
typedef OpenedFor = ({String id, String chat, String account, bool answer, bool locked, bool declined});

/// How Android rings while the app isn't in front, and shows it on a locked
/// phone: Ring.kt. An iPhone rings with the system's own screen for calls:
/// Ring.swift. Elsewhere all of this does nothing.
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
        case 'mute':
          onMute?.call(call.arguments == true);
        case 'metered':
          metered.value = call.arguments == true;
      }
    });
  }

  static const _channel = MethodChannel('dispatch/call');

  /// The app was opened for a call: see [take].
  void Function()? onOpened;

  /// The app is a small window over other apps, just large enough for a picture.
  final floating = ValueNotifier(false);

  /// Data costs on the network in use, as far as the system knows. Kept up to
  /// date while the app [watches].
  final metered = ValueNotifier(false);
  Future<void> watches(bool on) {
    _inCall = on;
    return _tell('watches', on);
  }

  bool _inCall = false;

  /// Whether data costs right now, also without a call.
  Future<bool> costs() async {
    if (_inCall) return metered.value;
    await _tell<void>('watches', true);
    // The system says it a moment later.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final costs = metered.value;
    if (!_inCall) await _tell<void>('watches', false);
    return costs;
  }

  /// Said in that window, or on the system's screen.
  void Function()? onHangUp;

  /// The microphone was turned off or on there.
  void Function(bool on)? onMute;

  Future<T?> _tell<T>(String what, [Object? about]) async {
    try {
      return await _channel.invokeMethod<T>(what, about);
    } on MissingPluginException {
      return null;
    }
  }

  OpenedFor? _back;

  /// The next one to [take] it is another account's.
  void putBack(OpenedFor it) => _back = it;

  /// The call the app was opened for, once.
  Future<OpenedFor?> take() async {
    if (_back case final it?) {
      _back = null;
      return it;
    }
    return switch (await _tell<Map<Object?, Object?>>('take')) {
        {'id': final String id, 'chat': final String chat, 'answer': final bool answer, 'locked': final bool locked} && final all =>
          (id: id, chat: chat, account: all['account'] as String? ?? '', answer: answer, locked: locked, declined: all['declined'] == true),
        _ => null,
      };
  }

  /// True when the system rings for this call, or keeps it silent for the user:
  /// then the app must not ring.
  Future<bool> rings(String id, String chat, String name, {required bool video}) async =>
      await _tell<bool>('rings', {'id': id, 'chat': chat, 'name': name, 'video': video}) ?? false;

  /// Picked up in the app.
  Future<void> answering(String id) => _tell('answering', id);

  /// Over, or never to ring.
  Future<void> ended(String id) => _tell('ended', id);
  Future<void> muted(bool on) => _tell('muted', on);

  /// The app rings, so the notification need not.
  Future<void> ringing() => _tell('ringing');

  /// The call covers all of the app: it may be seen on a locked phone.
  Future<void> covered() => _tell('covered');

  /// Keeps the screen on. Also on Apple's: Push.swift.
  Future<void> awake(bool on) => _tell('awake', on);

  /// Picked up: the microphone is needed until it is over.
  Future<void> talking(String name) => _tell('talking', name);

  /// Android wants to know before the screen is shown to anyone, and when that
  /// is over. False when it won't have it.
  Future<bool> shows(bool on) async => await _tell<bool>('shows', on) ?? true;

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
