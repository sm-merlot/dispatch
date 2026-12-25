import 'dart:async';

import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/services.dart';

/// What happens with something that is dragged over the app: it came, it left,
/// or it was dropped, with copies of its files.
typedef FileDrag = ({bool over, List<XFile> files});

/// Drags on the iPad (ios/Runner/SceneDelegate.swift). The Mac's come from
/// the desktop_drop package.
final Stream<FileDrag> drags = () {
  final all = StreamController<FileDrag>.broadcast();
  const MethodChannel('dispatch/drops').setMethodCallHandler((call) async {
    all.add((
      over: call.method == 'over',
      files: [
        if (call.method == 'dropped')
          for (final f in (call.arguments as List).cast<Map<Object?, Object?>>()) XFile(f['path']! as String, mimeType: f['mime'] as String?),
      ],
    ));
  });
  return all.stream;
}();
