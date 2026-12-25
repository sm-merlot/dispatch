import 'dart:convert';

import 'package:moxxmpp/moxxmpp.dart';

import 'relays.dart' show relaysNs;

/// Where the pieces of the map come from: a server of the same people as the
/// chat server, which gives a password for it (XEP-0215). So whoever makes the
/// map doesn't learn where somebody looks.
class MapServer {
  const MapServer(this.tiles, this.authorization, {this.until});

  /// With {z}, {x} and {y} in it.
  final String tiles;
  final String authorization;
  final DateTime? until;

  /// Null when the chat server knows of none.
  static MapServer? read(XMLNode reply) {
    for (final s in reply.firstTag('services', xmlns: relaysNs)?.findTags('service') ?? const <XMLNode>[]) {
      if (s.attributes case {'type': 'tiles', 'host': final String host, 'username': final String name, 'password': final String password}
          when host.isNotEmpty) {
        final port = s.attributes['port'] ?? '443';
        return MapServer(
          'https://$host${port == '443' ? '' : ':$port'}/v1/tiles/{z}/{x}/{y}',
          'Basic ${base64Encode(utf8.encode('$name:$password'))}',
          until: DateTime.tryParse('${s.attributes['expires']}'),
        );
      }
    }
    return null;
  }
}
