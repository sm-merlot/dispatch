import 'package:flutter/foundation.dart';

/// A Mac or a PC: with a mouse, a keyboard and windows of any size.
bool get onComputer => switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.windows || TargetPlatform.linux => true,
      _ => false,
    };
