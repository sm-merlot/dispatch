import 'dart:math';

import 'fast.dart';

/// Plays a [Fast] game with others. The server says what all pressed, a bit
/// late; what is shown is ahead of that by the time a press needs to get there.
/// So one's own presses count at once, and those of the others are guessed: as
/// they were last. When the guess was wrong, it is played again from the last
/// known moment, which nobody sees when it is a few frames.
class Netplay<G extends Fast> {
  Netplay(this._known, {required this.me, required this.seats, this.ready = 0}) : shown = _known.copy() as G;

  /// With all that the server said, and only that.
  final G _known;
  final int me, seats;

  /// Who has no seat looks on, through the eyes of one of the others.
  bool get watches => me >= seats;
  late int eye = watches ? 0 : me;

  /// Frames until it begins, for all to get ready.
  final int ready;

  /// What is on the screen, and its frame.
  G shown;
  int frame = 0;

  /// Frames the server has told.
  int known = 0;

  /// Frames that a press needs until everybody has it, and back.
  int lead = 6;
  static const mostLead = 24;

  /// What this side pressed in frames that the server hasn't told yet.
  final _mine = <int, int>{};
  late List<int> _last = List.filled(seats, 0);
  int _sent = 0;

  /// Those that were seen already, by whose they are, so that none comes twice
  /// when a moment is played again.
  final _heard = <(int, bool), int>{};

  /// To be shown and heard since the last frame.
  final bangs = <Bang>[];

  void _listen(G game, int at) {
    for (final b in game.bangs) {
      final before = _heard[(b.seat, b.out)];
      if (at < frame - 30 || before != null && (at - before).abs() < 9) continue;
      _heard[(b.seat, b.out)] = at;
      bangs.add(b);
    }
  }

  /// The server says what was pressed in frames from [from] on.
  void told(int from, List<List<int>> presses) {
    var wrong = false;
    final end = from + presses.length;
    for (final (i, now) in presses.indexed) {
      final at = from + i;
      if (at != known) continue;
      if (at < frame) {
        for (var s = 0; s < seats && !wrong; s++) {
          wrong = now[s] != (s == me ? _mine[at] ?? 0 : _last[s]);
        }
      }
      if (at >= ready) {
        _known.step(now);
        // Who comes late doesn't hear all of it at once.
        if (at > end - 30) _listen(_known, at);
      }
      known++;
      _mine.remove(at);
      _last = now;
    }
    // Far behind, as after a break: there is nothing to go back for.
    if (frame <= known) {
      frame = known;
      shown = _known.copy() as G;
    } else if (wrong) {
      shown = _known.copy() as G;
      for (var at = max(known, ready); at < frame; at++) {
        shown.step(_guess(at));
        _listen(shown, at);
      }
    }
  }

  List<int> _guess(int at) => [for (var s = 0; s < seats; s++) s == me ? _mine[at] ?? _sent : _last[s]];

  /// Once for each frame of the screen, with what is pressed. Returns what to
  /// tell the server, if that is something new.
  ({int frame, int press})? tick(int press) {
    if (_known.over) return null;
    // The clocks of two devices are never the same: a step more or less now and
    // then keeps it where it should be.
    final ahead = frame - known;
    if (ahead > lead + 3) return null;
    final told = _step(press);
    if (ahead < lead - 3) _step(press);
    return told;
  }

  ({int frame, int press})? _step(int press) {
    final at = frame++;
    _mine[at] = press;
    // The end is the server's to say.
    if (at >= ready && !shown.over) {
      shown.step(_guess(at));
      _listen(shown, at);
    }
    if (press == _sent) return null;
    _sent = press;
    return (frame: at, press: press);
  }

  /// Everybody knows that it is over, and how.
  bool get over => _known.over;
  G get ended => _known;

  /// After [time] for the way there and back.
  void way(Duration time) => lead = (time.inMicroseconds * Fast.perSecond / 1000000).ceil().clamp(1, mostLead - 4) + 4;
}
