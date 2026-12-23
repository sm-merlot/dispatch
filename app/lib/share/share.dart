import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What another app shared with this one: copies of files, a text, or both.
class Shared {
  const Shared({this.text = '', this.files = const []});
  final String text;
  final List<XFile> files;

  /// The copies are of no use once attached.
  Future<void> delete() async {
    for (final f in files) {
      try {
        await File(f.path).delete();
      } on FileSystemException {
        // The system empties that folder too.
      }
    }
  }
}

/// What was shared and is still to go to a chat. The system's side keeps it
/// until it is asked for: sharing may have started the app.
class SharedNotifier extends Notifier<Shared?> {
  static const _channel = MethodChannel('dispatch/share');

  @override
  Shared? build() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared') await _take();
    });
    ref.onDispose(() => _channel.setMethodCallHandler(null));
    unawaited(_take());
    return null;
  }

  Future<void> _take() async {
    final Map<Object?, Object?>? given;
    try {
      given = await _channel.invokeMethod('take');
    } on MissingPluginException {
      return; // Not on this system.
    }
    if (given == null || !ref.mounted) return;
    unawaited(state?.delete());
    state = Shared(
      text: (given['text'] as String? ?? '').trim(),
      files: [
        for (final f in (given['files'] as List? ?? const []).cast<Map<Object?, Object?>>())
          // The last part of the path is the file's own name.
          XFile(f['path']! as String, mimeType: f['mime'] as String?),
      ],
    );
  }

  /// Hands it over: it is the caller's from here.
  Shared? take() {
    final shared = state;
    state = null;
    return shared;
  }
}

final sharedProvider = NotifierProvider<SharedNotifier, Shared?>(SharedNotifier.new);
