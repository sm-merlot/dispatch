import 'package:moxxmpp/moxxmpp.dart';

const relaysNs = 'urn:xmpp:extdisco:2';

/// A server that helps two devices to reach each other in a call, or passes the
/// call on when they can't (XEP-0215).
class Relay {
  const Relay(this.url, {this.username, this.password, this.until});
  final String url;
  final String? username, password;

  /// When the password stops working.
  final DateTime? until;

  /// Those in the chat server's answer that WebRTC can use.
  static List<Relay> read(XMLNode reply) => [
        for (final s in reply.firstTag('services', xmlns: relaysNs)?.findTags('service') ?? const <XMLNode>[])
          if (s.attributes case {'type': final String type, 'host': final String host} when _types.contains(type) && host.isNotEmpty)
            Relay(
              '$type:${host.contains(':') && !host.startsWith('[') ? '[$host]' : host}'
              '${s.attributes['port'] == null ? '' : ':${s.attributes['port']}'}'
              // WebRTC refuses it with stun.
              '${type.startsWith('turn') && s.attributes['transport'] != null ? '?transport=${s.attributes['transport']}' : ''}',
              username: s.attributes['username'] as String?,
              password: s.attributes['password'] as String?,
              until: DateTime.tryParse('${s.attributes['expires']}'),
            ),
      ];

  /// The key for GIPHY that the chat server gives its people, one for each
  /// [platform] as GIPHY wants it. Null when it has none.
  static String? gifKey(XMLNode reply, String platform) => reply
      .firstTag('services', xmlns: relaysNs)
      ?.findTags('service')
      .where((s) => s.attributes['type'] == 'gifs' && s.attributes['username'] == platform)
      .firstOrNull
      ?.attributes['password'] as String?;

  static const _types = {'stun', 'stuns', 'turn', 'turns'};
}
