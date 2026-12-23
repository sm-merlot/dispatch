import 'package:flutter/material.dart';

import '../api/models.dart';
import '../chat/client.dart';

/// A session's picture on a background from the theme: the pictures are
/// drawings on nothing. Its initial until there is one.
class SessionIcon extends StatelessWidget {
  const SessionIcon({super.key, required this.session, required this.client, this.size = 40});
  final Session session;
  final ChatClient? client;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final client = this.client;
    final png = client?.picture(client.address(session.name));
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          // Lighter in the dark theme, or black drawings vanish on it.
          color: scheme.brightness == Brightness.dark ? scheme.outlineVariant : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
        child: png != null
            ? Image.memory(png, width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true,
                filterQuality: FilterQuality.medium)
            : Text(
                session.title.isEmpty ? '?' : session.title.characters.first.toUpperCase(),
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontSize: size * 0.45, color: scheme.onSurfaceVariant),
              ),
      ),
    );
  }
}
