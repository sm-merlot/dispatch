import 'package:flutter/material.dart';

import 'looks.dart';
import 'theme.dart';

/// A chat in a list, with the background and the colours of the theme it has
/// for itself: [style]. Without one it is like the rest of the list.
class DressedRow extends StatelessWidget {
  const DressedRow({super.key, required this.style, this.margin = EdgeInsets.zero, required this.child});
  final Style? style;
  final EdgeInsets margin;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = this.style;
    if (style == null) return child;
    final theme = appTheme(style, Theme.of(context).brightness);
    return Theme(
      data: theme,
      child: Padding(
        padding: margin,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: ColoredBox(
            color: theme.colorScheme.surface,
            child: ChatBackground(
              // What is tapped lights up above the background.
              child: Material(
                type: MaterialType.transparency,
                // In line with the rows that have no margin.
                child: ListTileTheme.merge(
                  contentPadding: EdgeInsets.only(left: 16 - margin.left, right: 24 - margin.right),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
