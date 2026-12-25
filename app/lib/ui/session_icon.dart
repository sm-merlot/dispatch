import 'package:flutter/material.dart';

import '../api/models.dart';
import '../chat/client.dart';
import '../chat/store.dart';

class SessionIcon extends StatelessWidget {
  const SessionIcon({super.key, required this.session, required this.client, this.size = 40});
  final Session session;
  final ChatClient? client;
  final double size;

  @override
  Widget build(BuildContext context) => _Picture(
      client: client, address: client?.address(session.name), title: session.title, size: size, radius: size * 0.28);
}

/// Round, to tell people from agents and bots.
class PersonIcon extends StatelessWidget {
  const PersonIcon(this.person, {super.key, required this.client, this.size = 40});
  final Contact person;
  final ChatClient client;
  final double size;

  @override
  Widget build(BuildContext context) => person.isGroup && client.picture(person.address) == null
      ? ExcludeSemantics(child: CircleAvatar(radius: size / 2, child: Icon(Icons.group, size: size * 0.55)))
      : _Picture(client: client, address: person.address, title: person.title, size: size,
          radius: client.isBot(person.address) ? size * 0.28 : size / 2);
}

/// Someone's picture on a background from the theme: the pictures are
/// drawings on nothing. Its initial until there is one.
class _Picture extends StatelessWidget {
  const _Picture({required this.client, required this.address, required this.title, required this.size, required this.radius});
  final ChatClient? client;
  final String? address;
  final String title;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final png = address == null ? null : client?.picture(address!);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          // Lighter in the dark theme, or black drawings vanish on it.
          color: scheme.brightness == Brightness.dark ? scheme.outlineVariant : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: png != null
            ? Image.memory(png, width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true,
                filterQuality: FilterQuality.medium)
            : Text(
                title.isEmpty ? '?' : title.characters.first.toUpperCase(),
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontSize: size * 0.45, color: scheme.onSurfaceVariant),
              ),
      ),
    );
  }
}
