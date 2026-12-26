import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'socket.dart' show TcpConnect;

typedef ServerPlace = ({String host, int port});

/// Finds a domain's chat server. It is at the domain itself, or where the
/// domain's DNS says (SRV records, RFC 6120). Those are only looked up when
/// there is none at the domain, over HTTPS at Cloudflare: Dart can't ask the
/// system for them. A wrong answer can do no harm, since the server has to show
/// a certificate for the domain.
class ServerLookup {
  ServerLookup({TcpConnect? connect, http.Client Function()? web, DateTime Function()? now})
      : _connect = connect ?? _tcp,
        _web = web ?? http.Client.new,
        _now = now ?? DateTime.now;

  final TcpConnect _connect;
  final http.Client Function() _web;
  final DateTime Function() _now;

  static Future<Socket> _tcp(String host, int port) => Socket.connect(host, port, timeout: const Duration(seconds: 6));

  /// Where the domains said their servers are, and until when that holds.
  final _said = <String, ({List<ServerPlace> places, DateTime until})>{};

  /// Where it was found last: tried first.
  final _last = <String, ServerPlace>{};

  Future<Socket> connect(String domain) async {
    final own = (host: domain, port: 5222);
    final first = _last[domain] ?? own;
    try {
      return await _to(domain, first);
    } on IOException {
      final others = [for (final p in {own, ...await _places(domain)}) if (p != first) p];
      for (final place in others) {
        try {
          return await _to(domain, place);
        } on IOException {
          // The next one, then.
        }
      }
      rethrow;
    }
  }

  Future<Socket> _to(String domain, ServerPlace place) async {
    final socket = await _connect(place.host, place.port);
    _last[domain] = place;
    return socket;
  }

  Future<List<ServerPlace>> _places(String domain) async {
    final known = _said[domain];
    if (known != null && known.until.isAfter(_now())) return known.places;
    final web = _web();
    try {
      final answer = await web.get(
        Uri.https('cloudflare-dns.com', '/dns-query', {'name': '_xmpp-client._tcp.$domain', 'type': 'SRV'}),
        headers: {'accept': 'application/dns-json'},
      ).timeout(const Duration(seconds: 5));
      if (answer.statusCode != 200) return const [];
      final places = read(jsonDecode(utf8.decode(answer.bodyBytes)));
      // So that an app that keeps trying doesn't keep asking.
      _said[domain] = (places: places, until: _now().add(const Duration(hours: 1)));
      return places;
    } on Exception {
      return const [];
    } finally {
      web.close();
    }
  }

  /// The places in the answer, the preferred one first.
  static List<ServerPlace> read(Object? answer) {
    final found = <({int priority, int weight, ServerPlace place})>[];
    if (answer case {'Answer': final List records}) {
      for (final r in records) {
        if (r case {'type': 33, 'data': final String data}) {
          if (data.trim().split(RegExp(r'\s+')) case [final p, final w, final port, final host]) {
            final name = host.endsWith('.') ? host.substring(0, host.length - 1) : host;
            // A dot alone says that there is none.
            if ((int.tryParse(p), int.tryParse(w), int.tryParse(port)) case (final p?, final w?, final port?) when name.isNotEmpty) {
              found.add((priority: p, weight: w, place: (host: name, port: port)));
            }
          }
        }
      }
    }
    found.sort((a, b) => a.priority != b.priority ? a.priority - b.priority : b.weight - a.weight);
    return [for (final f in found.take(4)) f.place];
  }
}
