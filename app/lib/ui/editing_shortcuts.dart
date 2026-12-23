import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The keys of a terminal and of other systems, in every text field and on
/// every device with a keyboard, on top of the system's own.
class EditingShortcuts extends StatelessWidget {
  const EditingShortcuts({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Shortcuts(
        shortcuts: {
          const SingleActivator(LogicalKeyboardKey.keyW, control: true):
              const DeleteToNextWordBoundaryIntent(forward: false),
          const SingleActivator(LogicalKeyboardKey.backspace, control: true):
              const DeleteToNextWordBoundaryIntent(forward: false),
          const SingleActivator(LogicalKeyboardKey.delete, control: true):
              const DeleteToNextWordBoundaryIntent(forward: true),
          // A Mac has this one already.
          if (defaultTargetPlatform == TargetPlatform.iOS)
            const SingleActivator(LogicalKeyboardKey.backspace, alt: true):
                const DeleteToNextWordBoundaryIntent(forward: false),
          const SingleActivator(LogicalKeyboardKey.keyU, control: true): const DeleteToLineBreakIntent(forward: false),
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): const DeleteToLineBreakIntent(forward: true),
          for (final (key, forward) in [(LogicalKeyboardKey.arrowLeft, false), (LogicalKeyboardKey.arrowRight, true)])
            for (final shift in [false, true])
              SingleActivator(key, control: true, shift: shift):
                  ExtendSelectionToNextWordBoundaryIntent(forward: forward, collapseSelection: !shift),
        },
        child: child,
      );
}
