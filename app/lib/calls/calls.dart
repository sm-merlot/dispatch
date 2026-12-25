import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../chat/client.dart';
import '../chat/state.dart';
import 'media.dart';
import 'note.dart';
import 'system.dart';

enum CallPhase {
  /// We called, and nobody picked up yet.
  calling,

  /// The phone opened the app for it, and their side is still to be heard.
  arriving,

  /// They call us.
  ringing,

  /// Picked up, and not connected yet.
  connecting,
  talking,

  /// Shown for a moment, with the reason.
  over,
}

/// A call as it is now.
class Call {
  Call._(this.id, this.chat, this.phase);
  final String id;

  /// Who it is with: the address of their chat. The account's own when it is
  /// with another device of it.
  final String chat;
  CallPhase phase;

  /// Our call went out: the chat gets a line about it.
  bool _went = false;
  bool _declined = false;

  /// The phone is locked: nothing but the call may be seen.
  bool locked = false;

  /// Picked up on the notification already.
  bool _answer = false;

  /// Their device rings.
  bool rings = false;

  /// Connected once, but not at this moment.
  bool interrupted = false;
  bool muted = false;
  bool speaker = false;
  DateTime? since;

  /// Nobody picked up: a message can be left instead.
  bool canLeave = false;

  /// That message is being recorded.
  bool leaving = false;

  /// Why it is over.
  String? why;

  bool get isOver => phase == CallPhase.over;
}

/// One call at a time, with sound, between two devices that have the app open.
///
/// What they tell each other goes through the chat server, encrypted like a
/// message, to all devices of both accounts:
/// - `call` with an offer, by the one who calls
/// - `ring`: this device rings
/// - `answer`, by the device that picks up. The others stop ringing.
/// - `end` with the reason. With `for` it is meant for that device only.
///
/// `by` is the device that writes.
class Calls extends ChangeNotifier {
  Calls({required this._client, required this._media, required this._ringer, required this._system}) {
    _client.onCall = _heard;
    _system.onOpened = () => unawaited(_opened());
    unawaited(_opened());
  }

  final ChatClient _client;
  final CallMedia Function() _media;
  final Ringer _ringer;
  final CallSystem _system;

  /// This device, until the app closes.
  final _me = const Uuid().v4();

  Call? _call;
  Call? get call => _call;

  CallMedia? _sound;
  String? _offer;

  /// The device at the other end, once known.
  String? _peer;
  Timer? _patience, _goodbye, _again;

  /// Calls that are over here. A late copy must not ring again.
  final _past = <String>{};
  bool _disposed = false;

  /// One after the other: an end must not overtake the call.
  Future<void> _sending = Future.value();

  static const patience = Duration(seconds: 60);

  /// Said again this often, for a device where the app was opened just now,
  /// from the notification.
  static const again = Duration(seconds: 5);

  bool get busy => _call != null && !_call!.isOver;

  Future<bool> _tell(Call call, String what, [Map<String, String> more = const {}, bool rings = false]) => _say(call.chat, call.id, what, more, rings);

  Future<bool> _say(String chat, String id, String what, [Map<String, String> more = const {}, bool rings = false]) {
    final sent = _sending.then((_) => _client.sendCall(chat, {
          'id': id,
          'what': what,
          'by': _me,
          'at': DateTime.now().toUtc().toIso8601String(),
          ...more,
        }, rings: rings));
    _sending = sent;
    return sent;
  }

  Call _begin(String id, String chat, CallPhase phase) {
    _goodbye?.cancel();
    _peer = null;
    _offer = null;
    unawaited(_system.awake(true));
    return _call = Call._(id, chat, phase);
  }

  CallMedia _openSound(Call call) {
    final sound = _sound = _media();
    sound.onState = (state) {
      if (!_is(call)) return;
      switch (state) {
        case MediaState.connected:
          _patience?.cancel();
          if (call.since == null) {
            unawaited(_system.awake(false));
            unawaited(_system.talking(_client.person(call.chat)?.title ?? call.chat));
            unawaited(_system.near(!call.speaker));
          }
          call
            ..phase = CallPhase.talking
            ..interrupted = false
            ..since ??= DateTime.now();
        case MediaState.interrupted:
          call.interrupted = true;
        case MediaState.failed:
          return _finish(call, call.since == null ? _noWay : 'The connection was lost', tell: 'lost');
      }
      notifyListeners();
    };
    return sound;
  }

  static const _noWay = 'Couldn\'t connect. For now, both devices must be on the same network.';

  bool _is(Call call) => !_disposed && identical(_call, call) && !call.isOver;

  Future<void> start(String chat) async {
    if (_disposed || busy) return;
    final call = _begin(const Uuid().v4(), chat, CallPhase.calling);
    _patience = Timer(patience, () => _finish(call, 'No answer', tell: 'missed'));
    notifyListeners();
    final String offer;
    try {
      offer = await _openSound(call).offer();
    } on NoMicrophone {
      return _finish(call, _noMicrophone);
    } catch (_) {
      return _finish(call, 'This device can\'t make the call');
    }
    if (!_is(call)) return;
    _sound?.mute(call.muted);
    // From here on it may ring there.
    call._went = true;
    if (await _tell(call, 'call', {'sdp': offer}, true)) {
      if (!_is(call)) return;
      _again = Timer.periodic(again, (timer) {
        if (!_is(call) || call.phase != CallPhase.calling) return timer.cancel();
        unawaited(_tell(call, 'call', {'sdp': offer}));
      });
      return;
    }
    call._went = false;
    _finish(call, 'The call didn\'t get through');
  }

  static const _noMicrophone = 'Dispatch may not use the microphone. You can allow it in the device\'s settings.';

  /// The phone opened the app for a call. It is said again every few seconds,
  /// so it comes in once the chat server is reached.
  Future<void> _opened() async {
    final it = await _system.take();
    if (it == null || _disposed) return;
    final now = _call;
    if (now != null && now.id == it.id && !now.isOver) {
      now.locked = it.locked;
      notifyListeners();
      if (it.answer) await pickUp();
      return;
    }
    if (busy) return;
    if (_past.contains(it.id)) return _system.over();
    final call = _begin(it.id, it.chat, CallPhase.arriving)
      ..locked = it.locked
      .._answer = it.answer;
    _patience = Timer(const Duration(seconds: 20), () => _finish(call, 'The call is over'));
    notifyListeners();
  }

  Future<void> pickUp() async {
    final call = _call;
    final offer = _offer;
    if (call == null || call.phase != CallPhase.ringing || offer == null) return;
    call.phase = CallPhase.connecting;
    _connectSoon(call);
    notifyListeners();
    await _ringer.stop();
    if (!_is(call)) return;
    final String answer;
    try {
      answer = await _openSound(call).answer(offer);
    } on NoMicrophone {
      return _finish(call, _noMicrophone, tell: 'declined');
    } catch (_) {
      return _finish(call, 'This device can\'t take the call', tell: 'declined');
    }
    if (!_is(call)) return;
    _sound?.mute(call.muted);
    if (!await _tell(call, 'answer', {'sdp': answer})) _finish(call, 'The connection was lost');
  }

  void _connectSoon(Call call) {
    _patience?.cancel();
    _patience = Timer(const Duration(seconds: 20), () => _finish(call, _noWay, tell: 'lost'));
  }

  /// Hangs up, declines, or gives up calling.
  void end() {
    final call = _call;
    if (call == null) return;
    if (call.isOver) return unawaited(_close());
    _finish(call, null, tell: switch (call.phase) {
      CallPhase.ringing || CallPhase.arriving => 'declined',
      CallPhase.calling => 'missed',
      _ => 'over',
    });
  }

  /// Instead of the call. Whoever shows this records it.
  void leaveMessage() {
    final call = _call;
    if (call == null || !call.canLeave) return;
    _goodbye?.cancel();
    call.leaving = true;
    notifyListeners();
  }

  void toggleMute() {
    final call = _call;
    if (call == null || call.isOver) return;
    call.muted = !call.muted;
    _sound?.mute(call.muted);
    notifyListeners();
  }

  void toggleSpeaker() {
    final call = _call;
    if (call == null || call.isOver) return;
    call.speaker = !call.speaker;
    unawaited(_sound?.speaker(call.speaker));
    if (call.since != null) unawaited(_system.near(!call.speaker));
    notifyListeners();
  }

  /// Without [why] there is nothing to explain, and it is gone at once.
  void _finish(Call call, String? why, {String? tell}) {
    if (!_is(call)) return;
    // The account's other devices stop ringing too when it is declined.
    if (tell != null) unawaited(_tell(call, 'end', {'why': tell, if (tell != 'declined') 'for': ?_peer}));
    if (call._went) {
      final since = call.since;
      _client.sendAside(
          call.chat,
          CallNote(
            since != null
                ? CallOutcome.talked
                : call._declined
                    ? CallOutcome.declined
                    : call.phase == CallPhase.connecting
                        ? CallOutcome.failed
                        : CallOutcome.missed,
            since == null ? Duration.zero : DateTime.now().difference(since),
          ).message,
          // For the notification, which can't say what the message does.
          id: 'callend-${call.since == null && !call._declined ? 'missed-' : ''}${call.id}');
    }
    _patience?.cancel();
    _again?.cancel();
    _past.add(call.id);
    call
      ..canLeave = call._went && call.since == null && call.phase == CallPhase.calling && why != null && call.chat != _client.account
      ..phase = CallPhase.over
      ..why = why;
    _release();
    if (why == null) return unawaited(_close());
    _goodbye = Timer(Duration(seconds: call.canLeave ? 30 : 6), _close);
    notifyListeners();
  }

  void _release() {
    unawaited(_ringer.stop());
    unawaited(_sound?.close());
    _sound = null;
    unawaited(_system.awake(false));
  }

  Future<void> _close() async {
    _goodbye?.cancel();
    if (_disposed) return;
    final call = _call;
    if (call?.locked ?? false) {
      // First the lock screen, or the app could be seen.
      await _system.over();
      if (_disposed || !identical(_call, call)) return;
    } else {
      unawaited(_system.over());
    }
    _call = null;
    notifyListeners();
  }

  /// [mine]: written by a device of this account.
  void _heard(String chat, bool mine, Map<String, Object?> said) {
    if (_disposed) return;
    if (said case {'id': final String id, 'what': final String what, 'by': final String by}) {
      if (by == _me) return;
      final toSelf = chat == _client.account;
      final call = _call;
      if (what == 'call') {
        final at = DateTime.tryParse('${said['at']}');
        // Kept by the server while this device was away. Clocks differ a bit.
        final late = at == null || DateTime.now().difference(at).abs() > const Duration(minutes: 1);
        final expected = id == call?.id && call?.phase == CallPhase.arriving;
        if (mine && !toSelf || late || id == call?.id && !expected || _past.contains(id)) return;
        if (said['sdp'] case final String offer) _ring(id, chat, by, offer, expected ? call : null);
        return;
      }
      if (call == null || call.isOver || call.id != id || call.chat != chat) return;
      switch ((what, call.phase)) {
        case ('ring', CallPhase.calling) when !mine || toSelf:
          call.rings = true;
          notifyListeners();
        case ('answer', CallPhase.calling) when !mine || toSelf:
          if (said['sdp'] case final String answer) {
            _peer = by;
            call.phase = CallPhase.connecting;
            _connectSoon(call);
            notifyListeners();
            unawaited(_accept(call, answer));
          }
        // A second device picked up just after the first.
        case ('answer', CallPhase.connecting || CallPhase.talking) when _sound != null && by != _peer && (!mine || toSelf):
          unawaited(_tell(call, 'end', {'why': 'elsewhere', 'for': by}));
        case ('answer', CallPhase.ringing):
          _finish(call, 'Answered on another device');
        case ('end', final phase):
          final to = said['for'];
          if (to != null && to != _me) return;
          // Another device can decline for all, until it is picked up.
          if (_peer != null && by != _peer && phase != CallPhase.ringing) return;
          call._declined = said['why'] == 'declined';
          _finish(call, switch (said['why']) {
            _ when phase == CallPhase.ringing || phase == CallPhase.arriving => null,
            'declined' => 'Declined',
            'busy' => 'They are on another call',
            'elsewhere' => 'Answered on another device',
            'lost' => call.since == null ? _noWay : 'The connection was lost',
            _ => 'Call ended',
          });
      }
    }
  }

  /// [expected]: the app was opened for it.
  void _ring(String id, String chat, String by, String offer, [Call? expected]) {
    if (busy && expected == null) {
      _past.add(id);
      // For all: the account's other devices need not ring either.
      unawaited(_say(chat, id, 'end', {'why': 'busy'}));
      return;
    }
    _patience?.cancel();
    final call = _begin(id, chat, CallPhase.ringing)..locked = expected?.locked ?? false;
    _peer = by;
    _offer = offer;
    // In case the end of it never comes.
    _patience = Timer(patience + const Duration(seconds: 10), () => _finish(call, null));
    unawaited(_tell(call, 'ring'));
    if (expected?._answer ?? false) {
      unawaited(pickUp());
    } else {
      unawaited(_ringer.start());
    }
    notifyListeners();
  }

  Future<void> _accept(Call call, String answer) async {
    try {
      await _sound?.accept(answer);
    } catch (_) {
      _finish(call, 'The connection failed', tell: 'lost');
    }
  }

  @override
  void dispose() {
    if (busy) {
      unawaited(_tell(_call!, 'end', {'why': 'over', 'for': ?_peer}));
      _release();
    }
    _patience?.cancel();
    _again?.cancel();
    _goodbye?.cancel();
    _client.onCall = null;
    _system.onOpened = null;
    _disposed = true;
    super.dispose();
  }
}

/// Null without chats.
final callsProvider = Provider<Calls?>((ref) {
  final client = ref.watch(chatProvider);
  if (client == null) return null;
  final calls = Calls(
    client: client,
    media: ref.watch(callMediaProvider),
    ringer: ref.watch(ringerProvider),
    system: ref.watch(callSystemProvider),
  );
  ref.onDispose(calls.dispose);
  return calls;
});
