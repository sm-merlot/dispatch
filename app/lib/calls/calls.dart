import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../chat/client.dart';
import '../chat/state.dart';
import '../computer.dart';
import 'less_data.dart';
import 'media.dart';
import 'note.dart';
import 'system.dart';
import '../usage/usage.dart';
import '../words/tr.dart';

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

  /// The speaker was switched by hand: pictures don't change it any more.
  bool _chose = false;
  DateTime? since;

  /// What to hear, speak and film with.
  List<CallDevice> devices = const [];

  /// Called with the camera on.
  bool video = false;

  /// One of the two wants less data to be used. Ours was told to them.
  bool _less = false, _theirLess = false;

  /// Our camera is on, and theirs.
  bool camera = false, theirCamera = false;

  /// Our screen is shown in place of the camera, and what they show is theirs.
  bool shows = false, theirScreen = false;

  /// False once it is known that their app shows no pictures.
  bool canVideo = true;

  /// What went wrong without ending the call.
  String? problem;

  bool get _pictures => camera || theirCamera || shows;

  /// Nobody picked up: a message can be left instead.
  bool canLeave = false;

  /// That message is being recorded.
  bool leaving = false;

  /// Why it is over.
  String? why;

  bool get isOver => phase == CallPhase.over;
}

/// The accounts of this device, when a call is for another than the one in front.
typedef CallAccounts = ({
  bool Function() several,
  bool Function(String address) has,
  ChatClient? Function(String address) chats,
});

/// One call at a time, with sound and maybe pictures, between two devices that have the app open.
///
/// What they tell each other goes through the chat server, encrypted like a
/// message, to all devices of both accounts:
/// - `call` with an offer, by the one who calls
/// - `ring`: this device rings
/// - `answer`, by the device that picks up. The others stop ringing.
/// - `camera`: it was turned `on` or off, or shows the `screen`
/// - `data`: whether `less` of it is to be sent to this device
/// - `end` with the reason. With `for` it is meant for that device only.
///
/// `by` is the device that writes. `sees` in a call or answer: it can show
/// pictures. `video` in a call: the camera is on.
class Calls extends ChangeNotifier {
  Calls({required this._client, required this._media, required this._ringer, required this._system, this._accounts}) {
    _client.onCall = _heard;
    _system
      ..onOpened = _onOpened
      ..onHangUp = end
      ..onMute = ((on) {
        if (on != _call?.muted) toggleMute();
      });
    lessData.addListener(_weigh);
    _system.metered.addListener(_weigh);
    unawaited(_opened());
  }

  final ChatClient _client;
  final CallMedia Function() _media;
  final Ringer _ringer;
  final CallSystem _system;

  /// Null where there is one account.
  final CallAccounts? _accounts;

  /// This device, until the app closes.
  final _me = const Uuid().v4();

  Call? _call;
  Call? get call => _call;

  CallMedia? _sound;
  String? _offer;

  /// The device at the other end, once known.
  String? _peer;
  Timer? _patience, _goodbye, _again, _limit;

  /// Calls that are over here. A late copy must not ring again.
  final _past = <String>{};
  bool _disposed = false;

  /// One after the other: an end must not overtake the call.
  Future<void> _sending = Future.value();

  static const patience = Duration(seconds: 60);

  /// One that was forgotten must not go on for days: a relay costs by the byte.
  static const longest = Duration(hours: 12);

  /// Said again this often, for a device where the app was opened just now,
  /// from the notification.
  static const again = Duration(seconds: 5);

  bool get busy => _call != null && !_call!.isOver;

  /// The games that are open here, by their id or room: with one the phone is
  /// held in both hands, not at the ear.
  final _games = <String>{};
  bool get inGame => _games.isNotEmpty;

  /// Those that need not be asked about any more.
  final answered = <String>{};

  bool playsNow(String game) => _games.contains(game);

  void plays(String game, bool on) {
    if (_disposed || !(on ? _games.add(game) : _games.remove(game))) return;
    answered.add(game);
    final call = _call;
    if (call != null && !call.isOver) _adapt(call);
    notifyListeners();
  }

  void notNow(String game) {
    answered.add(game);
    notifyListeners();
  }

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
    final sound = _sound = _media()..relays = _client.relays();
    unawaited(_system.watches(true));
    sound.onDevices = () => unawaited(_look(call));
    sound.onShown = stopShowing;
    sound.onState = (state) {
      if (!_is(call)) return;
      switch (state) {
        case MediaState.connected:
          _patience?.cancel();
          if (call.since == null) {
            _limit = Timer(longest, () => _finish(call, tr('Calls end after {0} hours', [longest.inHours]), tell: 'over'));
            unawaited(_system.talking(_client.person(call.chat)?.title ?? call.chat));
          }
          call
            ..phase = CallPhase.talking
            ..interrupted = false
            ..since ??= DateTime.now();
          _adapt(call);
          _weigh();
          unawaited(_look(call));
        case MediaState.interrupted:
          call.interrupted = true;
        case MediaState.failed:
          return _finish(call, call.since == null ? _noWay : tr('Connection lost'), tell: 'lost');
      }
      notifyListeners();
    };
    return sound;
  }

  static String get _noWay => tr('Couldn\'t connect. One of the two networks may be blocking calls.');

  bool _is(Call call) => !_disposed && identical(_call, call) && !call.isOver;

  /// With pictures or a game the phone is not at the ear: the speaker, and the
  /// screen stays on.
  void _adapt(Call call) {
    if (call.since == null) return;
    final seen = call._pictures || inGame;
    if (!call._chose && call.speaker != seen) {
      call.speaker = seen;
      unawaited(_sound?.speaker(call.speaker, unlessHeadset: true));
    }
    unawaited(_system.awake(seen));
    unawaited(_system.near(!call.speaker && !seen));
    // Not from the lock screen.
    unawaited(_system.floats((call.theirCamera || call.camera && !call.shows) && !call.locked));
  }

  /// Whether to save data, here and on the other side: half of what a call uses
  /// is what they send.
  void _weigh() {
    final call = _call;
    if (call == null || !_is(call) || call.since == null) return;
    final less = switch (lessData.value) {
      LessData.never => false,
      LessData.mobile => _system.metered.value,
      LessData.always => true,
    };
    if (less != call._less) {
      call._less = less;
      unawaited(_tell(call, 'data', {'less': '$less', 'for': ?_peer}));
    }
    unawaited(_sound?.save(less || call._theirLess));
  }

  Future<void> _look(Call call) async {
    try {
      final devices = await _sound?.devices();
      if (devices == null || !_is(call)) return;
      call.devices = devices;
      notifyListeners();
    } catch (_) {
      // Then there is nothing to choose.
    }
  }

  /// What of this [kind] is in use, as far as it is known.
  CallDevice? inUse(DeviceKind kind) {
    final call = _call;
    if (call == null) return null;
    final all = [for (final d in call.devices) if (d.kind == kind) d];
    final chosen = _sound?.chosen[kind];
    CallDevice? at(SoundPlace place) => all.where((d) => d.place == place).firstOrNull;
    return all.where((d) => d.id == chosen).firstOrNull ??
        // A headset comes before the rest, unless the speaker was turned on by hand.
        (call.speaker && call._chose ? at(SoundPlace.speaker) : null) ??
        at(SoundPlace.headset) ??
        at(call.speaker ? SoundPlace.speaker : SoundPlace.phone) ??
        all.firstOrNull;
  }

  Future<void> use(CallDevice device) async {
    final call = _call, sound = _sound;
    if (call == null || sound == null || call.isOver) return;
    call.problem = null;
    if (device.place case final place?) {
      call
        .._chose = true
        ..speaker = place == SoundPlace.speaker;
    }
    try {
      await sound.use(device);
    } catch (_) {
      if (!_is(call)) return;
      call.problem = tr('Couldn\'t use {0}.', [device.label]);
    }
    if (!_is(call)) return;
    _adapt(call);
    notifyListeners();
  }

  /// The app can't be seen, and phones don't let it film then.
  bool _hidden = false;
  void hidden(bool on) {
    if (_hidden == on) return;
    _hidden = on;
    final call = _call;
    if (call != null && call.camera && _is(call)) unawaited(_film(call));
  }

  void toggleCamera() {
    final call = _call;
    if (call == null || call.isOver || !call.canVideo) return;
    if (call.shows) {
      call.camera = true;
      return stopShowing();
    }
    unawaited(_setCamera(call, !call.camera));
  }

  /// An iPhone or iPad would need an extension of the app for it.
  static bool get canShow => onComputer || defaultTargetPlatform == TargetPlatform.android;

  /// What a computer can show. Null when the user has to allow it first.
  Future<List<Screen>?> screens() async {
    final call = _call, sound = _sound;
    if (call == null || sound == null) return const [];
    if (await sound.askForScreen()) return sound.screens();
    if (_is(call)) {
      call.problem = tr('Allow Dispatch in System Settings > Privacy & Security > Screen & System Audio Recording, then reopen Dispatch.');
      notifyListeners();
    }
    return null;
  }

  /// Shows [what], or all of a phone's screen, to the other side.
  Future<void> show(Screen? what) async {
    final call = _call, sound = _sound;
    if (call == null || sound == null || call.phase != CallPhase.talking || !call.canVideo) return;
    // Not wanting to after all is no problem.
    if (what == null && !await sound.askForScreen() || !_is(call)) return;
    call.problem = null;
    try {
      if (!await _system.shows(true)) throw NoScreen();
      if (_is(call)) await sound.show(what);
      if (!_is(call)) return;
      call.shows = true;
      used(Feature.screenShare);
      _adapt(call);
      notifyListeners();
      _tellCamera(call);
    } catch (_) {
      if (!_is(call)) return;
      call.problem = tr('Couldn\'t share the screen.');
      stopShowing();
    }
  }

  /// Back to the camera, if that was on.
  void stopShowing() {
    final call = _call;
    if (call == null || !_is(call)) return;
    call.shows = false;
    unawaited(_system.shows(false));
    _adapt(call);
    notifyListeners();
    unawaited(_film(call));
  }

  Widget picture({required bool mine, bool whole = false}) => _sound?.picture(mine: mine, whole: whole) ?? const SizedBox();

  void flip() => unawaited(_sound?.flip());

  Future<void> _setCamera(Call call, bool on) async {
    call
      ..camera = on
      ..problem = null;
    _adapt(call);
    notifyListeners();
    await _film(call);
  }

  /// Turns the camera on or off as the call has it, and tells the other side.
  Future<void> _film(Call call) async {
    final sound = _sound;
    if (sound == null || call.shows) return;
    try {
      await sound.camera(call.camera && !_hidden);
    } catch (_) {
      if (!_is(call)) return;
      call
        ..camera = false
        ..problem = tr('Couldn\'t use the camera. Check its permission in your device settings.');
      _adapt(call);
      notifyListeners();
    }
    if (_is(call)) _tellCamera(call);
  }

  void _tellCamera(Call call) {
    if (call.phase != CallPhase.connecting && call.phase != CallPhase.talking || !call.canVideo) return;
    unawaited(_tell(call, 'camera', {'on': '${call.shows || call.camera && !_hidden}', if (call.shows) 'screen': 'true', 'for': ?_peer}));
  }

  /// With [video] the camera is on from the start.
  Future<void> start(String chat, {bool video = false}) async {
    used(video ? Feature.videoCall : Feature.call);
    if (_disposed || busy) return;
    final call = _begin(const Uuid().v4(), chat, CallPhase.calling)
      ..video = video
      ..camera = video;
    // The one who is called can be another account on this device.
    unawaited(_system.ended(call.id));
    _patience = Timer(patience, () => _finish(call, tr('No answer'), tell: 'missed'));
    notifyListeners();
    final String offer;
    try {
      offer = await _openSound(call).offer();
    } on NoMicrophone {
      return _finish(call, _noMicrophone);
    } catch (_) {
      return _finish(call, tr('This device can\'t make the call'));
    }
    if (!_is(call)) return;
    _sound?.mute(call.muted);
    if (call.camera) unawaited(_film(call));
    final what = {'sdp': offer, 'sees': 'true', if (video) 'video': 'true'};
    // From here on it may ring there.
    call._went = true;
    if (await _tell(call, 'call', what, true)) {
      if (!_is(call)) return;
      _again = Timer.periodic(again, (timer) {
        if (!_is(call) || call.phase != CallPhase.calling) return timer.cancel();
        unawaited(_tell(call, 'call', what));
      });
      return;
    }
    call._went = false;
    _finish(call, tr('The call didn\'t get through'));
  }

  static String get _noMicrophone => tr('Allow Dispatch to use the microphone in your device settings.');

  /// The app was opened for a call to this account, which has to come in front:
  /// other_accounts.dart.
  String? elsewhere;

  void _onOpened() => unawaited(_opened());

  /// The phone opened the app for a call. It is said again every few seconds,
  /// so it comes in once the chat server is reached.
  Future<void> _opened() async {
    final it = await _system.take();
    if (it == null) return;
    // Another account came in front meanwhile.
    if (_disposed) return _system.putBack(it);
    final accounts = _accounts;
    final other = it.account.isNotEmpty && it.account != _client.account && accounts != null && accounts.has(it.account);
    if (it.declined) return _decline(it.id, it.chat, other ? () => accounts.chats(it.account) : () => _client);
    if (other && !busy) {
      _system.putBack(it);
      elsewhere = it.account;
      return notifyListeners();
    }
    _client.wake();
    final now = _call;
    if (now != null && now.id == it.id && !now.isOver) {
      now
        ..locked = it.locked
        .._answer = it.answer;
      notifyListeners();
      if (it.answer) await pickUp();
      return;
    }
    if (busy || _past.contains(it.id)) {
      await _system.ended(it.id);
      if (!busy) await _system.over();
      return;
    }
    final call = _begin(it.id, it.chat, CallPhase.arriving)
      ..locked = it.locked
      .._answer = it.answer;
    // A connection from before can take half a minute to turn out dead.
    _patience = Timer(const Duration(seconds: 40), () => _finish(call, tr('Call ended')));
    notifyListeners();
  }

  /// Declined on the system's screen. The chat server may not be reached yet.
  Future<void> _decline(String id, String chat, ChatClient? Function() chats) async {
    _past.add(id);
    final call = _call;
    if (call != null && call.id == id) _finish(call, null);
    for (var i = 0; i < 40 && !_disposed; i++) {
      final client = chats()?..wake();
      if (client != null && await client.declineCall(chat, id)) return;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  /// With [video] our camera goes on too.
  Future<void> pickUp({bool video = false}) async {
    final call = _call;
    final offer = _offer;
    if (call == null || call.phase != CallPhase.ringing || offer == null) return;
    call.phase = CallPhase.connecting;
    _connectSoon(call);
    notifyListeners();
    unawaited(_system.answering(call.id));
    await _ringer.stop();
    if (!_is(call)) return;
    final String answer;
    try {
      answer = await _openSound(call).answer(offer);
    } on NoMicrophone {
      return _finish(call, _noMicrophone, tell: 'declined');
    } catch (_) {
      return _finish(call, tr('This device can\'t take the call'), tell: 'declined');
    }
    if (!_is(call)) return;
    _sound?.mute(call.muted);
    if (!await _tell(call, 'answer', {'sdp': answer, 'sees': 'true'})) return _finish(call, tr('Connection lost'));
    if (video && _is(call) && call.canVideo) await _setCamera(call, true);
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
    unawaited(_system.muted(call.muted));
    notifyListeners();
  }

  void toggleSpeaker() {
    final call = _call;
    if (call == null || call.isOver) return;
    call
      .._chose = true
      ..speaker = !call.speaker;
    unawaited(_sound?.speaker(call.speaker));
    _adapt(call);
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
    unawaited(_system.ended(call.id));
    call
      ..canLeave = call._went && call.since == null && call.phase == CallPhase.calling && why != null && call.chat != _client.account
      ..phase = CallPhase.over
      ..why = why;
    _release();
    // The pictures go before what draws them.
    notifyListeners();
    if (why == null) return unawaited(_close());
    _goodbye = Timer(Duration(seconds: call.canLeave ? 30 : 6), _close);
  }

  void _release() {
    _limit?.cancel();
    unawaited(_ringer.stop());
    unawaited(_sound?.close());
    _sound = null;
    unawaited(_system.watches(false));
    unawaited(_system.awake(false));
    unawaited(_system.floats(false));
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
  /// Kept by the server while this device was away. Clocks differ a bit.
  static bool isLate(Map<String, Object?> said) {
    final at = DateTime.tryParse('${said['at']}');
    return at == null || DateTime.now().difference(at).abs() > const Duration(minutes: 1);
  }

  void _heard(String chat, bool mine, Map<String, Object?> said) {
    if (_disposed) return;
    if (said case {'id': final String id, 'what': final String what, 'by': final String by}) {
      if (by == _me) return;
      final toSelf = chat == _client.account;
      final call = _call;
      if (what == 'call') {
        final expected = id == call?.id && call?.phase == CallPhase.arriving;
        if (mine && !toSelf || isLate(said) || id == call?.id && !expected || _past.contains(id)) return;
        if (said['sdp'] case final String offer) _ring(id, chat, by, offer, sees: said['sees'] == 'true', video: said['video'] == 'true', expected: expected ? call : null);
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
            if (said['sees'] == 'true') {
              if (call.video || call.camera) _tellCamera(call);
            } else {
              call.canVideo = false;
              if (call.camera) unawaited(_setCamera(call, false));
            }
            notifyListeners();
            unawaited(_accept(call, answer));
          }
        // A second device picked up just after the first.
        case ('answer', CallPhase.connecting || CallPhase.talking) when _sound != null && by != _peer && (!mine || toSelf):
          unawaited(_tell(call, 'end', {'why': 'elsewhere', 'for': by}));
        case ('camera', CallPhase.connecting || CallPhase.talking) when by == _peer && (said['for'] ?? _me) == _me:
          call
            ..theirCamera = said['on'] == 'true'
            ..theirScreen = said['screen'] == 'true';
          _adapt(call);
          notifyListeners();
        case ('data', CallPhase.connecting || CallPhase.talking) when by == _peer && (said['for'] ?? _me) == _me:
          call._theirLess = said['less'] == 'true';
          _weigh();
        case ('answer', CallPhase.ringing):
          _finish(call, tr('Answered on another device'));
        case ('end', final phase):
          final to = said['for'];
          if (to != null && to != _me) return;
          // Another device can decline for all, until it is picked up.
          if (_peer != null && by != _peer && phase != CallPhase.ringing) return;
          call._declined = said['why'] == 'declined';
          _finish(call, switch (said['why']) {
            _ when phase == CallPhase.ringing || phase == CallPhase.arriving => null,
            'declined' => tr('Declined'),
            'busy' => tr('They\'re on another call'),
            'elsewhere' => tr('Answered on another device'),
            'lost' => call.since == null ? _noWay : tr('Connection lost'),
            _ => tr('Call ended'),
          });
      }
    }
  }

  /// [expected]: the app was opened for it.
  void _ring(String id, String chat, String by, String offer, {required bool sees, required bool video, Call? expected}) {
    if (busy && expected == null) {
      _past.add(id);
      unawaited(_system.ended(id));
      // For all: the account's other devices need not ring either.
      unawaited(_say(chat, id, 'end', {'why': 'busy'}));
      return;
    }
    _patience?.cancel();
    final call = _begin(id, chat, CallPhase.ringing)
      ..locked = expected?.locked ?? false
      ..canVideo = sees
      ..video = video
      ..theirCamera = video;
    _peer = by;
    _offer = offer;
    // In case the end of it never comes.
    _patience = Timer(patience + const Duration(seconds: 10), () => _finish(call, null));
    unawaited(_tell(call, 'ring'));
    if (expected?._answer ?? false) {
      unawaited(pickUp());
    } else {
      unawaited(_ringFor(call));
    }
    notifyListeners();
  }

  Future<void> _ringFor(Call call) async {
    final name = call.chat == _client.account ? tr('Your other device') : _client.person(call.chat)?.title ?? call.chat;
    final to = _accounts?.several() ?? false ? ' · ${_client.account}' : '';
    final rings = await _system.rings(call.id, call.chat, '$name$to', video: call.video);
    if (!rings && _is(call) && call.phase == CallPhase.ringing) await _ringer.start();
  }

  Future<void> _accept(Call call, String answer) async {
    try {
      await _sound?.accept(answer);
    } catch (_) {
      _finish(call, tr('Connection failed'), tell: 'lost');
    }
  }

  @override
  void dispose() {
    if (busy) {
      unawaited(_tell(_call!, 'end', {'why': 'over', 'for': ?_peer}));
      unawaited(_system.ended(_call!.id));
      _release();
    }
    _patience?.cancel();
    _again?.cancel();
    _goodbye?.cancel();
    lessData.removeListener(_weigh);
    _system.metered.removeListener(_weigh);
    // Unless somebody else listens there by now: other_accounts.dart.
    if (_client.onCall == _heard) _client.onCall = null;
    if (_system.onOpened == _onOpened) {
      _system
        ..onOpened = null
        ..onHangUp = null
        ..onMute = null;
    }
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
    accounts: (
      several: () => (ref.read(accountsProvider).value?.length ?? 0) > 1,
      has: (address) => ref.read(accountsProvider).value?.any((a) => a.address == address) ?? false,
      chats: (address) => ref.read(chatsProvider)[address],
    ),
  );
  ref.onDispose(calls.dispose);
  return calls;
});
