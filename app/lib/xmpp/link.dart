import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:moxxmpp/moxxmpp.dart';

import 'archive.dart';
import 'message.dart' show nickNs, devicesNode, historyNode, themesNode;
import 'socket.dart';
import '../report/log.dart';
import '../words/tr.dart';

/// Someone's XMPP account.
class ChatAccount {
  const ChatAccount({required this.address, required this.password});

  /// `name@domain`, in lower case.
  final String address;
  final String password;

  String get domain => address.substring(address.indexOf('@') + 1);

  static String? parseAddress(String raw) {
    final s = raw.trim().toLowerCase();
    return RegExp(r'^[^\s@/<>&"]+@[^\s@/<>&":]+$').hasMatch(s) ? s : null;
  }
}

/// `name@domain` without the device's part.
String bare(String address) => address.split('/').first;

enum LinkState {
  connecting,
  online,

  /// Down, and trying again by itself.
  lost,

  /// The server turned the account away: trying again won't help.
  refused,
}

class LinkError implements Exception {
  const LinkError(this.message);

  /// To show as it is.
  final String message;
  @override
  String toString() => message;
}

/// What a [ChatLink] reports.
abstract interface class LinkListener {
  void onState(LinkState state);

  /// Logged in. When [resumed] the server carries on where the connection was
  /// lost: nothing was missed, and what it had not confirmed is sent again.
  void onOnline({required bool resumed});

  void onMessage(XMLNode message);

  /// The server has the message with this id.
  void onConfirmed(String id);

  /// An entry of the contact list was added, changed or removed, here or on
  /// another device.
  void onContact(XMLNode item);

  /// `subscribe`: [address] asks to be a contact. The server says so again on
  /// every new stream until it is answered. `unsubscribe`: no longer.
  void onAsked(String address, String type);

  /// Someone is there, or gone. In a group also: what they may do there.
  void onPresence(XMLNode presence);
}

/// A connection to the account's server that is kept up until [stop].
abstract interface class ChatLink {
  void start(LinkListener listener);
  Future<void> stop();

  /// Now rather than at the next try; checks a connection that seems up.
  void wake();

  /// Sends a message or presence if the connection is up, else drops it and
  /// returns false.
  Future<bool> send(Stanza stanza);

  /// Whether the user has the app before them. Kept for the next streams.
  void setAway(bool away);

  /// The answer to a request; [LinkError] when it is an error or none comes.
  Future<XMLNode> request(Stanza iq);

  Future<ArchivePage> archive({String? jid, String? room, String? after, String? before, DateTime? start, int max = 50});

  /// The largest file the server takes, in bytes. Null when unknown.
  Future<int?> maxFileSize();

  /// Puts a file on the server and returns its address.
  Future<String> upload(String name, List<int> bytes, String mime);
}

class XmppLink implements ChatLink {
  XmppLink(this.account, {SecurityContext? trust, TcpConnect? connect, Duration patience = const Duration(seconds: 20)})
      : _connection = XmppConnection(
          _NoReconnection(),
          AlwaysConnectedConnectivityManager(),
          ClientToServerNegotiator(),
          XmppSocket(context: trust, connect: connect, log: (line) => appLog.add('${appLog.account(account.address)}: $line')),
          connectingTimeout: patience,
        ),
        _patience = patience {
    _connection.connectionSettings =
        ConnectionSettings(jid: JID.fromString(account.address), password: account.password);
  }

  final ChatAccount account;
  final XmppConnection _connection;
  final Duration _patience;
  final _archive = ArchiveManager();
  final _stream = _StreamManagement();
  final _uploads = HttpFileUploadManager();
  final _presence = PresenceManager();

  @override
  void setAway(bool away) {
    _presence.show = away ? 'away' : 'chat';
    unawaited(() async {
      // Else the next stream says it.
      if (await _connection.getConnectionState() == XmppConnectionState.connected) await _presence.sendInitialPresence();
    }());
  }
  LinkListener? _listener;
  StreamSubscription<XmppEvent>? _events;
  Timer? _retry;
  Timer? _pulse;
  Future<void>? _ready;
  int _failures = 0;
  bool _busy = false;
  bool _stopped = false;

  Future<void> _register() async {
    await _connection.registerManagers([
      _presence,
      DiscoManager([const Identity(category: 'client', type: 'phone', name: 'Dispatch')])
        // The server then tells of the contacts' new devices and pictures,
        // and of groups joined or left on another device, or themes changed.
        ..addFeatures(['$devicesNode+notify', 'urn:xmpp:avatar:metadata+notify', '$nickNs+notify', 'urn:xmpp:bookmarks:1+notify', '$themesNode+notify', '$historyNode+notify']),
      _Capabilities(),
      _archive,
      _stream,
      _uploads,
      _Inbox((m) => _listener?.onMessage(m)),
      _Contacts(account, () => _listener),
    ]);
    await _connection.registerFeatureNegotiators([
      StartTlsNegotiator(),
      // Never the password itself.
      SaslScramNegotiator(12, '', '', ScramHashType.sha512),
      SaslScramNegotiator(11, '', '', ScramHashType.sha256),
      SaslScramNegotiator(10, '', '', ScramHashType.sha1),
      ResourceBindingNegotiator(),
      StreamManagementNegotiator(),
    ]);
  }

  @override
  void start(LinkListener listener) {
    _listener = listener;
    _events = _connection.asBroadcastStream().listen(_onEvent);
    _pulse = Timer.periodic(const Duration(minutes: 1), (_) => _check());
    unawaited(_connect());
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _listener = null;
    _retry?.cancel();
    _pulse?.cancel();
    await _events?.cancel();
    if (await _connection.getConnectionState() == XmppConnectionState.connected) await _connection.disconnect();
  }

  @override
  void wake() {
    _log(_busy ? 'woken while connecting' : _retry?.isActive ?? false ? 'woken, connects at once' : 'woken, asks the server for a sign of life');
    _failures = 0;
    if (_retry?.isActive ?? false) {
      _retry!.cancel();
      unawaited(_connect());
    } else {
      _check();
    }
  }

  /// Asks the server for a sign of life; without one the stream management
  /// drops the connection.
  void _check() {
    if (!_busy && _stream.isStreamManagementEnabled()) _stream.sendAckRequestPing();
  }

  Future<void> _connect() async {
    if (_busy || _stopped) return;
    _busy = true;
    final since = Stopwatch()..start();
    _log('connects, try ${_failures + 1}');
    _listener?.onState(LinkState.connecting);
    XmppError? error;
    try {
      await (_ready ??= _register());
      // The library gives up by itself. Should it ever not, the next try still
      // has to come: without it the app is cut off until it is restarted.
      final result = await _connection
          .connect(waitUntilLogin: true, shouldReconnect: false, enableReconnectOnSuccess: false)
          .timeout(_patience * 4);
      if (result.isType<XmppError>()) error = result.get<XmppError>();
    } catch (e) {
      _log('connecting failed with ${e.runtimeType}');
      error = TimeoutError();
    }
    _busy = false;
    if (_stopped) {
      // Stopped while logging in.
      if (error == null) await _connection.disconnect();
      return;
    }
    if (error != null) {
      _log('not connected after ${since.elapsed.inSeconds} s: ${_kind(error)}');
      return _down(error);
    }
    if (await _connection.getConnectionState() != XmppConnectionState.connected) return _down(null);
    _failures = 0;
    final resumed = _stream.streamResumed;
    _log('online after ${since.elapsedMilliseconds} ms${resumed ? ', resumed' : ''}');
    if (!resumed) unawaited(_carbons());
    _listener?.onState(LinkState.online);
    _listener?.onOnline(resumed: resumed);
  }

  /// Has the server copy to this device what the account's others send and get.
  Future<void> _carbons() async {
    try {
      await request(Stanza.iq(type: 'set', children: [XMLNode.xmlns(tag: 'enable', xmlns: 'urn:xmpp:carbons:2')]));
    } on LinkError {
      // Then this device misses what the others send, until the next start.
    }
  }

  void _log(String line) => appLog.add('${appLog.account(account.address)}: $line');

  static String _kind(XmppError error) => '${error is NegotiatorReturnedError ? error.error.runtimeType : error.runtimeType}';

  void _down(XmppError? error) {
    final cause = error is NegotiatorReturnedError ? error.error : error;
    if (cause != null && !cause.isRecoverable()) {
      _log('refused, does not try again');
      _listener?.onState(LinkState.refused);
      return;
    }
    _listener?.onState(LinkState.lost);
    _retry?.cancel();
    _retry = Timer(Duration(seconds: min(30, 1 << min(_failures++, 5))), _connect);
  }

  void _onEvent(XmppEvent event) {
    if (_stopped) return;
    switch (event) {
      case StanzaAckedEvent(:final stanza) when stanza.id != null:
        _listener?.onConfirmed(stanza.id!);
      case ConnectionStateChangedEvent(state: XmppConnectionState.notConnected || XmppConnectionState.error)
          when !_busy && !(_retry?.isActive ?? false):
        _log('lost the connection');
        _down(null);
      default:
    }
  }

  @override
  Future<bool> send(Stanza message) async {
    // The library would keep it and send it on the next stream, where the
    // client sends it as well.
    if (await _connection.getConnectionState() != XmppConnectionState.connected) return false;
    await _connection.sendStanza(StanzaDetails(message, awaitable: false));
    return true;
  }

  @override
  Future<XMLNode> request(Stanza iq) async {
    final reply = await _soon(_connection.sendStanza(StanzaDetails(iq)));
    if (reply?.attributes['type'] != 'result') {
      throw LinkError(reply?.firstTag('error')?.children.firstOrNull?.tag ?? tr('No answer from the server.'));
    }
    return reply!;
  }

  @override
  Future<ArchivePage> archive({String? jid, String? room, String? after, String? before, DateTime? start, int max = 50}) =>
      _soon(_archive.page(jid: jid, room: room, after: after, before: before, start: start, max: max));

  static Future<T> _soon<T>(Future<T> f) =>
      f.timeout(const Duration(seconds: 20), onTimeout: () => throw LinkError(tr('No answer from the server.')));

  @override
  Future<int?> maxFileSize() => _soon(_uploads.maxUploadSize());

  @override
  Future<String> upload(String name, List<int> bytes, String mime) async {
    final result = await _soon(_uploads.requestUploadSlot(name, bytes.length, contentType: mime));
    if (result.isType<HttpFileUploadError>()) {
      throw LinkError(switch (result.get<HttpFileUploadError>()) {
        FileTooBigError() => tr('The file is too big for the server.'),
        NoEntityKnownError() => tr('The server doesn\'t accept files.'),
        _ => tr('The server refused the file.'),
      });
    }
    final slot = result.get<HttpFileUploadSlot>();
    try {
      final reply = await http
          .put(Uri.parse(slot.putUrl), headers: {...slot.headers, 'Content-Type': mime}, body: bytes)
          .timeout(const Duration(minutes: 5));
      if (reply.statusCode >= 300) throw LinkError(tr('The server refused the file ({0}).', [reply.statusCode]));
    } on LinkError {
      rethrow;
    } on Exception {
      throw LinkError(tr('The upload failed.'));
    }
    return slot.getUrl;
  }

  /// Logs in once. Null when that works, else what to tell the user.
  static Future<String?> check(ChatAccount account, {SecurityContext? trust}) async {
    final link = XmppLink(account, trust: trust);
    final result = Completer<String?>();
    link.start(_Checker((state) {
      if (result.isCompleted) return;
      switch (state) {
        case LinkState.connecting:
          break;
        case LinkState.online:
          result.complete(null);
        case LinkState.refused:
          result.complete(tr('Wrong address or password.'));
        case LinkState.lost:
          result.complete(tr('Can\'t reach {0}, or its certificate isn\'t valid.', [account.domain]));
      }
    }));
    final said = await result.future;
    await link.stop();
    return said;
  }
}

class _Checker implements LinkListener {
  _Checker(this._onState);
  final void Function(LinkState) _onState;
  @override
  void onState(LinkState state) => _onState(state);
  @override
  void onOnline({required bool resumed}) {}
  @override
  void onMessage(XMLNode message) {}
  @override
  void onConfirmed(String id) {}
  @override
  void onContact(XMLNode item) {}
  @override
  void onPresence(XMLNode presence) {}
  @override
  void onAsked(String address, String type) {}
}

/// Tells the server what this app can do, and doesn't ask others.
class _Capabilities extends EntityCapabilitiesManager {
  _Capabilities() : super('https://github.com/sm-merlot/dispatch');
  @override
  List<StanzaHandler> getIncomingStanzaHandlers() => [];
}

/// [XmppLink] reconnects by itself, so that a lost connection, a failed login
/// and [XmppLink.wake] all go through one place.
class _NoReconnection extends ReconnectionPolicy {
  @override
  Future<void> onSuccess() async {}
}

class _StreamManagement extends StreamManagementManager {
  // Sending again on a new stream is the client's work, after the archive has
  // told it what did arrive.
  _StreamManagement() : super(ackTimeout: const Duration(seconds: 15), resendOnNewStream: false);

  @override
  bool shouldTriggerAckedEvent(Stanza stanza) => stanza.tag == 'message';
}

/// Takes every message the archive didn't, so that live and archived ones go
/// through the same reader.
class _Inbox extends XmppManagerBase {
  _Inbox(this._onMessage) : super('client.inbox');
  final void Function(XMLNode) _onMessage;

  @override
  Future<bool> isSupported() async => true;

  @override
  List<StanzaHandler> getIncomingPreStanzaHandlers() => [
        StanzaHandler(
          stanzaTag: 'message',
          callback: (stanza, state) async {
            state
              ..done = true
              ..skip = true;
            _onMessage(stanza);
            return state;
          },
        ),
      ];
}

const rosterNs = 'jabber:iq:roster';

/// Changes to the contact list, and who asks to be on it.
class _Contacts extends XmppManagerBase {
  _Contacts(this._account, this._listener) : super('client.contacts');
  final ChatAccount _account;
  final LinkListener? Function() _listener;

  @override
  Future<bool> isSupported() async => true;

  @override
  List<StanzaHandler> getIncomingPreStanzaHandlers() => [
        StanzaHandler(stanzaTag: 'presence', callback: _presence),
        StanzaHandler(stanzaTag: 'iq', tagName: 'query', tagXmlns: rosterNs, callback: _roster),
      ];

  Future<StanzaHandlerData> _presence(Stanza presence, StanzaHandlerData state) async {
    _listener()?.onPresence(presence);
    final from = presence.from;
    if (from == null || !{'subscribe', 'unsubscribe'}.contains(presence.type)) return state;
    _listener()?.onAsked(bare(from).toLowerCase(), presence.type!);
    return state
      ..done = true
      ..skip = true;
  }

  Future<StanzaHandlerData> _roster(Stanza iq, StanzaHandlerData state) async {
    if (iq.type != 'set') return state;
    final from = iq.from;
    state
      ..done = true
      ..skip = true;
    // Only the account's own server may change the list.
    if (from != null && from.isNotEmpty && from != _account.address) return state;
    final item = iq.firstTag('query', xmlns: rosterNs)?.firstTag('item');
    if (item != null) _listener()?.onContact(item);
    await getAttributes().sendStanza(StanzaDetails(
      Stanza.iq(to: from, type: 'result', id: iq.id),
      awaitable: false,
      addId: false,
    ));
    return state;
  }
}
