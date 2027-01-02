import 'dart:async';
import 'dart:convert';

import 'package:cryptography/cryptography.dart' show AesGcm, SecretBox, SecretKey;
import 'package:flutter/foundation.dart';

import '../calls/media.dart' show MediaState, NoMicrophone;
import '../calls/talk_media.dart';
import '../xmpp/relays.dart';
import 'room.dart';

/// Somebody in the room who talks, too.
class Talker {
  Talker(this.who);

  /// Their address, as they say.
  final String who;
  bool muted = false, loud = false, connected = false;
  bool _tried = false;
  int _again = 0;
  Timer? _patience;
}

enum Talking { off, opening, on }

/// Talking with the others in a [Room], before, during and after a game. Each
/// turns it on for themselves. The sound goes straight from one to the other;
/// the play server only passes on, encrypted, how they reach each other:
///
/// - `hi`: this one talks, to all or as an answer. Of two, the one whose name is
///   less makes the `offer`, and the other one the `answer`.
/// - `bye`
/// - `call`: this one goes on in the call with this id, and the others follow.
///
/// The name is another one each time it is turned on.
class Talk extends ChangeNotifier {
  Talk(this.room, String key, this._who, {required this.media, required this.relays, this.patience = const Duration(seconds: 20)})
      : _key = SecretKey([for (var i = 0; i < 32; i += 2) int.parse(key.substring(i, i + 2), radix: 16)]) {
    room
      ..onTold = _told
      ..addListener(_changed);
  }

  final Room room;
  final String _who;
  final TalkMedia Function() media;
  final Future<List<Relay>> Function() relays;

  /// How long two may need to reach each other.
  final Duration patience;
  final SecretKey _key;
  static final _gcm = AesGcm.with128bits();

  /// Those who talk, by the name of the moment. Known also while it's off here.
  final talkers = <String, Talker>{};
  Talking state = Talking.off;
  bool muted = false, loud = false;

  /// The system doesn't give us the microphone.
  bool refused = false;

  bool get on => state == Talking.on;

  String _me = '';
  TalkMedia? _media;

  /// Once the microphone is free again.
  Future<void> closed = Future.value();

  /// Somebody who talks here wants to go on in this call.
  void Function(String id)? onCall;
  Timer? _listening;
  int _guests = 0;
  bool _gone = false, _hidden = false;

  /// One after the other, or an answer could overtake the offer.
  Future<void> _saying = Future.value(), _hearing = Future.value();

  Future<void> turnOn() async {
    if (state != Talking.off || _gone) return;
    state = Talking.opening;
    refused = muted = false;
    notifyListeners();
    final media = _media = this.media()
      ..relays = relays()
      ..onState = _onState;
    try {
      await media.open();
    } on NoMicrophone {
      if (_media != media) return;
      refused = true;
      return turnOff();
    } catch (_) {
      if (_media != media) return;
      return turnOff();
    }
    if (_media != media) return;
    _me = Room.newName();
    state = Talking.on;
    _hush();
    _hi();
    _listening = Timer.periodic(const Duration(milliseconds: 400), (_) => unawaited(_listen(media)));
    notifyListeners();
  }

  void turnOff() {
    if (state == Talking.off) return;
    if (on) _say({'bye': true});
    state = Talking.off;
    loud = false;
    _listening?.cancel();
    for (final t in talkers.values) {
      t._patience?.cancel();
      t
        ..connected = t.loud = t._tried = false
        .._again = 0;
    }
    if (_media case final media?) closed = media.close().catchError((_) {});
    _media = null;
    if (!_gone) notifyListeners();
  }

  /// Goes on in a call, and tells the others.
  void becomes(String call) {
    if (!on) return;
    _say({'call': call});
    turnOff();
  }

  void mute(bool now) {
    if (!on || muted == now) return;
    muted = now;
    _hush();
    _hi();
    notifyListeners();
  }

  /// Nobody is heard who doesn't have the app in front of them.
  void hidden(bool now) {
    _hidden = now;
    _hush();
  }

  void _hush() => _media?.mute(muted || _hidden);

  void _hi([String? to]) => _say({'hi': true, 'who': _who, 'muted': muted, 'to': ?to});

  void _say(Map<String, Object?> what) {
    final said = jsonEncode({'by': _me, ...what});
    _saying = _saying.then((_) async {
      final box = await _gcm.encrypt(utf8.encode(said), secretKey: _key);
      room.tells(base64.encode(box.concatenation()));
    }).catchError((_) {});
  }

  void _told(String what) => _hearing = _hearing.then((_) async {
        final box = SecretBox.fromConcatenation(base64.decode(what), nonceLength: 12, macLength: 16);
        final said = jsonDecode(utf8.decode(await _gcm.decrypt(box, secretKey: _key)));
        if (!_gone && said is Map<String, Object?>) _heard(said);
        // Somebody without the key, or another app: nothing for us.
      }).catchError((_) {});

  void _heard(Map<String, Object?> said) {
    final by = said['by'], to = said['to'];
    if (by is! String || by == _me || to != null && (!on || to != _me)) return;
    if (said['bye'] == true) return _forget(by);
    if (said['call'] case final String call) return on ? onCall?.call(call) : null;
    if (said['hi'] == true) {
      final t = talkers.putIfAbsent(by, () => Talker('${said['who']}'))..muted = said['muted'] == true;
      if (on && !t._tried) {
        if (_me.compareTo(by) < 0) {
          unawaited(_offer(by, t));
        } else if (to == null) {
          _hi(by);
        }
      }
      return notifyListeners();
    }
    final t = talkers[by];
    if (t == null || !on) return;
    if (said['offer'] case final String offer when by.compareTo(_me) < 0) unawaited(_answer(by, t, offer));
    if (said['answer'] case final String answer when _me.compareTo(by) < 0) unawaited(_media!.accept(by, answer).catchError((_) => _failed(by)));
  }

  void _forget(String by) {
    final t = talkers.remove(by);
    if (t == null) return;
    t._patience?.cancel();
    unawaited(_media?.drop(by));
    notifyListeners();
  }

  void _wait(String by, Talker t) {
    t._tried = true;
    t._patience?.cancel();
    t._patience = Timer(patience, () => _failed(by));
  }

  Future<void> _offer(String by, Talker t) async {
    final media = _media!;
    _wait(by, t);
    try {
      final offer = await media.offer(by);
      if (_media == media) _say({'offer': offer, 'to': by});
    } catch (_) {
      // Tried again when nothing comes of it.
    }
  }

  Future<void> _answer(String by, Talker t, String offer) async {
    final media = _media!;
    t.connected = false;
    _wait(by, t);
    try {
      final answer = await media.answer(by, offer);
      if (_media == media) _say({'answer': answer, 'to': by});
    } catch (_) {
      // They will offer again.
    }
  }

  void _onState(String by, MediaState now) {
    final t = talkers[by];
    if (t == null) return;
    switch (now) {
      case MediaState.connected:
        t._patience?.cancel();
        t
          ..connected = true
          .._again = 0;
      case MediaState.interrupted:
        t.connected = false;
      case MediaState.failed:
        return _failed(by);
    }
    notifyListeners();
  }

  /// Twice more, and then they are taken to have left.
  void _failed(String by) {
    final t = talkers[by];
    if (t == null || !on) return;
    t.connected = false;
    if (++t._again > 2) return _forget(by);
    _me.compareTo(by) < 0 ? unawaited(_offer(by, t)) : _wait(by, t);
    notifyListeners();
  }

  /// Who came later doesn't know yet who talks.
  void _changed() {
    if (room.out != null) return turnOff();
    if (on && room.guests.length > _guests) _hi();
    _guests = room.guests.length;
  }

  Future<void> _listen(TalkMedia media) async {
    final Map<String, double> levels;
    try {
      levels = await media.levels();
    } catch (_) {
      return;
    }
    if (_media != media) return;
    bool heard(String who) => (levels[who] ?? 0) > 0.03;
    var changed = loud != (loud = !muted && heard(''));
    for (final MapEntry(key: by, value: t) in talkers.entries) {
      changed |= t.loud != (t.loud = !t.muted && t.connected && heard(by));
    }
    if (changed) notifyListeners();
  }

  /// Once the others were told all, also that this one is gone.
  Future<void> get said => _saying;

  /// Before the [room] goes.
  @override
  void dispose() {
    turnOff();
    _gone = true;
    room
      ..onTold = null
      ..removeListener(_changed);
    super.dispose();
  }
}
