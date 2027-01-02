import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../xmpp/map_server.dart';
import 'netplay.dart';

/// Who is in a room, as each says of themselves.
typedef Guest = Map<String, Object?>;

/// [watch]: who comes during a game can look on.
typedef Peek = ({int people, bool playing, bool watch});

/// Why one is not in the room (any more).
enum Out { full, started, gone, closed, unreachable }

/// A room on the play server, where people meet for a fast game. Who knows its
/// name is invited.
class Room extends ChangeNotifier {
  Room(this.server, this.name, this._about, {String? key, Future<WebSocket> Function(Uri, String)? connect, this.patience = const Duration(seconds: 12)}) : key = key ?? newName(), _connect = connect ?? _open {
    unawaited(_stay());
  }

  static String newName() => [for (var i = 0; i < 16; i++) Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')].join();

  static Future<WebSocket> _open(Uri at, String authorization) =>
      WebSocket.connect('$at', headers: {'Authorization': authorization}).timeout(const Duration(seconds: 8));

  /// The people of the chat server run it, as they do the map, and one password
  /// is for both.
  final MapServer server;
  final String name;
  final Future<WebSocket> Function(Uri, String) _connect;

  /// How long it tries to come back.
  final Duration patience;

  /// Who has it can have the seat back, also in the middle of a game.
  final String key;
  Guest _about;
  WebSocket? _socket;
  bool _left = false, _been = false;

  /// During a game first those who play, then who looks on.
  List<Guest> guests = const [];
  int me = 0;

  /// Who looks on.
  List<Guest> watchers = const [];
  bool get watches => playing && me >= _seats;
  Out? out;

  /// Whether the server passes on what one [tells] the others.
  bool passes = false;

  /// Whether it begins a game for one, against bots.
  bool alone = false;
  void Function(String what)? onTold;
  void tells(String what) => _say({'tell': what});

  /// The last game went on and ended without this side.
  bool cut = false;
  bool get here => guests.isNotEmpty;

  /// A game has begun: what the first in the room chose, and chance for all.
  void Function(Object? how, int seed, int seats)? onStart;
  int _seats = 0;
  Netplay? _play;

  /// Whether a game goes on.
  bool get playing => _play != null;

  /// From now on [play] is told what all press. For [onStart].
  void join(Netplay play) => _play = play;

  static Uri _at(MapServer server, String name, {required bool stay}) {
    final tiles = Uri.parse(server.tiles.split('{').first), plain = tiles.scheme == 'http';
    return Uri(scheme: stay ? (plain ? 'ws' : 'wss') : tiles.scheme, host: tiles.host, port: tiles.hasPort ? tiles.port : null, path: '/v1/play/$name');
  }

  /// How many are in the room [name], for who is invited. Null: a server from
  /// before 0.39 doesn't say.
  static Future<Peek?> peek(MapServer server, String name, http.Client by) async {
    try {
      final got = await by.get(_at(server, name, stay: false), headers: {'Authorization': server.authorization}).timeout(const Duration(seconds: 8));
      if (got.statusCode != 200) return null;
      return switch (jsonDecode(got.body)) { {'people': final int people, 'playing': final bool playing, 'watch': final watch} => (people: people, playing: playing, watch: watch == true), _ => null };
    } catch (_) {
      return null;
    }
  }

  Future<void> _stay() async {
    final lost = Stopwatch()..start();
    while (!_left && out == null) {
      try {
        final socket = await _connect(_at(server, name, stay: true), server.authorization);
        if (_left) return unawaited(socket.close());
        _socket = socket;
        _say({'key': key, 'about': _about, 'from': _play?.known ?? 0, 'watch': true});
        final ping = Timer.periodic(const Duration(seconds: 1), (_) => _say({'ping': 1 + _clock.elapsedMicroseconds}));
        _say({'ping': 1 + _clock.elapsedMicroseconds});
        var heard = false;
        try {
          await for (final said in socket) {
            heard = _been = true;
            said is String ? _heard(jsonDecode(said) as Map<String, Object?>) : _told(said as Uint8List);
          }
        } finally {
          ping.cancel();
          _socket = null;
          // From now on, however long the phone was asleep before it noticed.
          if (heard) lost.reset();
        }
        if (socket.closeCode == WebSocketStatus.policyViolation) {
          out = switch (socket.closeReason) { 'full' => Out.full, 'started' => Out.started, 'closed' => Out.closed, _ => Out.gone };
        }
      } catch (_) {
        // Tried again below.
      }
      if (_left) return;
      if (out == null && lost.elapsed > (_been ? patience : patience ~/ 2)) out = Out.unreachable;
      if (out != null) return notifyListeners();
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
  }

  final _clock = Stopwatch()..start();
  final _ways = <int>[];
  Duration _way = const Duration(milliseconds: 60);

  void _heard(Map<String, Object?> said) {
    switch (said) {
      case {'pong': final int at}:
        _ways.add(_clock.elapsedMicroseconds + 1 - at);
        if (_ways.length > 6) _ways.removeAt(0);
        // Not the worst: one hiccup isn't the rule.
        final sorted = [..._ways]..sort();
        _way = Duration(microseconds: sorted[(sorted.length - 1) * 3 ~/ 4]);
        _play?.way(_way);
      case {'told': final String what}:
        onTold?.call(what);
      case {'players': final List<Object?> all, 'you': final int you}:
        passes = said['tells'] == true;
        alone = said['alone'] == true;
        guests = [for (final g in all) g is Guest ? g : const {}];
        me = you;
        watchers = const [];
        // Over for the others, but not seen here: it was away for too long.
        cut = !(_play?.over ?? true);
        _play = null;
        notifyListeners();
      case {'watchers': final List<Object?> all}:
        watchers = [for (final g in all) g is Guest ? g : const {}];
        notifyListeners();
      case {'start': final how, 'seed': final int seed, 'seats': final int seats}:
        _seats = seats;
        // After a break it goes on where it was.
        if ((_play?.known ?? 0) > 0) return;
        onStart?.call(how, seed, seats);
        _play?.way(_way);
    }
  }

  void _told(Uint8List raw) {
    final d = ByteData.sublistView(raw);
    _play?.told(d.getUint32(0), [
      for (var at = 4; at < raw.length; at += 2 * _seats) [for (var s = 0; s < _seats; s++) d.getUint16(at + 2 * s)],
    ]);
  }

  void _say(Object what) => _socket?.add(jsonEncode(what));

  /// Changes what the others see of this one.
  void tell(Guest about) {
    _about = about;
    _say({'about': about});
  }

  void begin(Object how) => _say({'start': how});
  void stop() => _say({'stop': true});

  /// For all. Not while they play.
  void close() => _say({'close': true});
  void press(int frame, int press) => _socket?.add((ByteData(6)..setUint32(0, frame)..setUint16(4, press)).buffer.asUint8List());

  @override
  void dispose() {
    _left = true;
    // Then the others don't wait.
    if (!(_play?.over ?? true)) _say({'leave': true});
    unawaited(_socket?.close());
    super.dispose();
  }
}
