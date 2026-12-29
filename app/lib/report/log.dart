import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// What the app did about its connections, for a report that the user sends:
/// see ReportScreen. It stays on the device until then, also when the app is
/// restarted, as that is what one tries first. Only fixed words, kinds of
/// errors and numbers: never a message, a name, an address or a password.
class AppLog {
  AppLog({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  static const _most = 200 * 1024;

  File? _file;
  final _lines = <String>[];
  Future<void>? _writing;
  final _accounts = <String>[];

  /// Keeps it in [file] from now on, and the newest half of what is there when
  /// that is long.
  Future<void> open(File file) async {
    try {
      if (await file.exists() && await file.length() > _most) {
        final all = await file.readAsString();
        await file.writeAsString(all.substring(all.indexOf('\n', all.length ~/ 2) + 1));
      }
      _file = file;
      await flush();
    } on Exception {
      // Without a file it has what happened since the start.
    }
  }

  void add(String line) {
    final at = _now().toIso8601String();
    _lines.add('${at.substring(0, at.length < 23 ? at.length : 23).replaceFirst('T', ' ')} $line');
    if (_file != null) {
      unawaited(flush());
    } else if (_lines.length > 500) {
      _lines.removeAt(0);
    }
  }

  /// Which account, without saying whose.
  String account(String address) {
    if (!_accounts.contains(address)) _accounts.add(address);
    return 'account ${_accounts.indexOf(address) + 1}';
  }

  Future<void> flush() async {
    if (_writing == null && _lines.isNotEmpty) _writing = _write();
    await _writing;
  }

  Future<void> _write() async {
    try {
      while (_lines.isNotEmpty) {
        final n = _lines.length;
        await _file!.writeAsString('${_lines.take(n).join('\n')}\n', mode: FileMode.append);
        _lines.removeRange(0, n);
      }
    } on Exception {
      // Such as a full disk.
      _lines.clear();
    } finally {
      _writing = null;
    }
  }

  Future<String> text() async {
    try {
      if (_file case final file?) {
        await flush();
        return await file.readAsString();
      }
    } on Exception {
      // Then what is in memory.
    }
    return _lines.map((l) => '$l\n').join();
  }
}

final appLog = AppLog();

/// Starts it, for the app or [who] else runs its code. Also notes errors in
/// the app: of what kind and where, as their words may hold what was typed.
Future<void> keepLog(String who) async {
  appLog.add('$who started');
  final shown = FlutterError.onError;
  FlutterError.onError = (details) {
    appLog.add(errorLine(details.exception, details.stack));
    shown?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, trace) {
    appLog.add(errorLine(error, trace));
    return false;
  };
  AppLifecycleListener(onStateChange: (state) => appLog.add('$who ${state.name}'));
  try {
    await appLog.open(File(p.join((await getApplicationSupportDirectory()).path, 'log.txt')));
  } catch (_) {
    // See AppLog.open.
  }
}

String errorLine(Object error, StackTrace? trace) {
  final where = '$trace'.split('\n').where((l) => l.contains('package:client/') || l.contains('package:moxxmpp/')).take(4);
  return ['error ${error.runtimeType}', for (final l in where) l.replaceFirst(RegExp(r'^#\d+\s+'), '').trim()].join(' < ');
}
