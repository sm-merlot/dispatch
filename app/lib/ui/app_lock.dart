import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_name.dart';
import '../calls/system.dart';
import '../words/tr.dart';

const _channel = MethodChannel('dispatch/lock');

Future<bool?> _device(String method, [Object? arguments]) async {
  try {
    return await _channel.invokeMethod<bool>(method, arguments);
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return false;
  }
}

/// Whether the device has a lock of its own to ask for.
final canLockProvider = FutureProvider<bool>((_) async => await _device('able') ?? false);

/// Whether the app asks for the device's own lock before it shows anything.
typedef LockState = ({bool on, bool locked});

class AppLock extends AsyncNotifier<LockState> {
  static const _key = 'app_lock';

  @override
  Future<LockState> build() async {
    final on = (await SharedPreferences.getInstance()).getBool(_key) ?? false;
    if (on) await _device('hide', true);
    return (on: on, locked: on);
  }

  /// Asks first, also to turn it off: else anyone could.
  Future<void> set(bool on) async {
    if (await _device('ask') != true) return;
    await (await SharedPreferences.getInstance()).setBool(_key, on);
    await _device('hide', on);
    if (ref.mounted) state = AsyncData((on: on, locked: false));
  }

  void lock() {
    if (state.value case (on: true, locked: false)) state = const AsyncData((on: true, locked: true));
  }

  bool _asking = false;
  Future<void> unlock() async {
    if (_asking) return;
    _asking = true;
    final yes = await _device('ask');
    _asking = false;
    if (yes == true && ref.mounted) state = AsyncData((on: state.value?.on ?? true, locked: false));
  }
}

final appLockProvider = AsyncNotifierProvider<AppLock, LockState>(AppLock.new);

/// Covers the app while it is locked. What is under it stays as it was.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;

  /// How long the app may be out of sight before it locks.
  static Duration after = const Duration(minutes: 1);

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate> {
  late final AppLifecycleListener _life;
  DateTime? _away;

  /// A call in a small window: the app can be seen, but nobody is in it.
  late final _floating = ref.read(callSystemProvider).floating;
  void _floated() {
    if (_floating.value) _away ??= DateTime.now();
  }

  /// iOS takes a picture of the app for the list of recent ones.
  bool _veiled = false;

  @override
  void initState() {
    super.initState();
    _floating.addListener(_floated);
    _life = AppLifecycleListener(
      onInactive: () {
        if (defaultTargetPlatform == TargetPlatform.iOS) setState(() => _veiled = true);
      },
      onHide: () => _away ??= DateTime.now(),
      onResume: () {
        final away = _away;
        _away = null;
        if (_veiled) setState(() => _veiled = false);
        final lock = ref.read(appLockProvider.notifier);
        // The device's question hides the app too: that is not being away.
        if (ref.read(appLockProvider).value?.locked != false || away == null) return;
        if (DateTime.now().difference(away) >= LockGate.after) lock.lock();
      },
    );
    ref.listenManual(appLockProvider, fireImmediately: true, (before, now) {
      if (now.value?.locked == true && before?.value?.locked != true) ref.read(appLockProvider.notifier).unlock();
    });
  }

  @override
  void dispose() {
    _floating.removeListener(_floated);
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    final locked = lock.value?.locked ?? !lock.hasError;
    final covered = locked || _veiled && lock.value?.on == true;
    final theme = Theme.of(context);
    return Stack(
      children: [
        ExcludeSemantics(
          excluding: covered,
          child: ExcludeFocus(excluding: covered, child: widget.child),
        ),
        if (covered)
          Positioned.fill(
            child: Material(
              color: theme.colorScheme.surface,
              child: lock.value == null
                  ? null
                  : Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 16,
                        children: [
                          Icon(Icons.lock_outline, size: 40, color: theme.colorScheme.primary),
                          Text(tr('{0} is locked', [appName]), style: theme.textTheme.titleMedium),
                          FilledButton(onPressed: ref.read(appLockProvider.notifier).unlock, child: Text(tr('Unlock'))),
                        ],
                      ),
                    ),
            ),
          ),
      ],
    );
  }
}
