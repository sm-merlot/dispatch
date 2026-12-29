import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:moxxmpp/moxxmpp.dart';

import 'lookup.dart';

typedef TcpConnect = Future<Socket> Function(String host, int port);

/// The TCP connection under XMPP, with STARTTLS. Unlike moxxmpp's own it
/// decodes text as a stream, since a letter may arrive in two packets, and
/// checks the certificate against the account's domain.
class XmppSocket extends BaseSocketWrapper {
  XmppSocket({TcpConnect? connect, this.context, this.log}) : _lookup = connect == null ? _shared : ServerLookup(connect: connect);

  /// All connections know what one found.
  static final _shared = ServerLookup();
  final ServerLookup _lookup;

  /// Told what happens, without where it is.
  final void Function(String line)? log;

  /// The certificates to trust; the system's when null.
  final SecurityContext? context;

  final _data = StreamController<String>.broadcast();
  final _events = StreamController<XmppSocketEvent>.broadcast();
  Socket? _socket;
  StreamSubscription<String>? _sub;
  bool _secure = false;

  /// Completed when the socket goes while it is being secured.
  Completer<SecureSocket?>? _dropped;

  void _tellDropped() {
    if (!(_dropped?.isCompleted ?? true)) _dropped!.complete(null);
  }

  @override
  Stream<String> getDataStream() => _data.stream;

  @override
  Stream<XmppSocketEvent> getEventStream() => _events.stream;

  @override
  bool isSecure() => _secure;

  @override
  bool whitespacePingAllowed() => true;

  @override
  bool managesKeepalives() => false;

  @override
  Future<bool> connect(String domain, {String? host, int? port}) async {
    _drop();
    try {
      _listen(await (host == null ? _lookup.connect(domain) : Socket.connect(host, port ?? 5222, timeout: const Duration(seconds: 10))));
      log?.call('reached the server');
      return true;
    } on Exception catch (e) {
      log?.call('server out of reach: ${_kind(e)}');
      return false;
    }
  }

  static String _kind(Object e) => ['${e.runtimeType}', if (e is SocketException) ?e.osError?.errorCode].join(' ');

  @override
  Future<bool> secure(String domain) async {
    final plain = _socket;
    if (plain == null) return false;
    final dropped = _dropped = Completer<SecureSocket?>();
    final handshake = SecureSocket.secure(plain, host: domain, context: context);
    try {
      // On its own the handshake never ends when the server falls silent, not
      // even once the socket is closed.
      final secured = await Future.any([handshake, dropped.future]);
      if (secured == null) {
        log?.call('the connection went during the handshake');
        unawaited(handshake.then<void>((late) => late.destroy(), onError: (_) {}));
        return false;
      }
      _listen(secured);
      return _secure = true;
    } on Exception catch (e) {
      log?.call('handshake failed: ${_kind(e)}');
      if (dropped.isCompleted) return false;
      _drop();
      return false;
    }
  }

  void _listen(Socket socket) {
    _socket = socket;
    // The write side reports a lost connection here too; the read side
    // already tells it.
    unawaited(socket.done.then<void>((_) {}, onError: (_) {}));
    _sub = socket.cast<List<int>>().transform(const Utf8Decoder(allowMalformed: true)).listen(
      _data.add,
      onError: (Object e) => _lost(socket, _kind(e)),
      onDone: () => _lost(socket, 'closed'),
      cancelOnError: true,
    );
  }

  void _lost(Socket socket, String why) {
    // Not after a close or a move to another connection, nor when STARTTLS
    // takes the plain socket over.
    if (!identical(socket, _socket)) return;
    log?.call('the connection ended: $why');
    _drop();
    _events.add(XmppSocketClosureEvent(false));
  }

  void _drop() {
    _tellDropped();
    unawaited(_sub?.cancel());
    _sub = null;
    _socket?.destroy();
    _socket = null;
    _secure = false;
  }

  @override
  void close() {
    final socket = _socket;
    if (socket == null) return;
    _tellDropped();
    unawaited(_sub?.cancel());
    _sub = null;
    _socket = null;
    _secure = false;
    // Lets what was just written (the stream's end) go out first.
    unawaited(socket.close().then<void>((_) => socket.destroy(), onError: (_) => socket.destroy()));
    _events.add(XmppSocketClosureEvent(true));
  }

  @override
  void write(String data) => _socket?.write(data);

  @override
  void prepareDisconnect() {}
}
