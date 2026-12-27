import 'package:client/calls/media.dart' show MediaState;
import 'package:client/games/room.dart';
import 'package:client/games/talk.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'room_test.dart' show FakeTalk;

/// Everybody in it hears what one tells.
class _Room extends ChangeNotifier implements Room {
  _Room(this.all) {
    all.add(this);
  }
  final List<_Room> all;
  static final heard = <String>[];
  @override
  void Function(String what)? onTold;
  @override
  void tells(String what) {
    heard.add(what);
    for (final r in all) {
      if (r != this) r.onTold?.call(what);
    }
  }

  @override
  Out? out;
  @override
  List<Guest> guests = const [];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  const key = '00112233445566778899aabbccddeeff';
  Future<void> settle([int ms = 60]) => Future<void>.delayed(Duration(milliseconds: ms));
  (Talk, FakeTalk) join(List<_Room> all, String who, {String key = key, Duration patience = const Duration(seconds: 20)}) {
    final media = FakeTalk();
    return (Talk(_Room(all), key, who, media: () => media, relays: () async => const [], patience: patience), media);
  }

  test('each two find each other once, whoever begins, and the server reads nothing', () async {
    _Room.heard.clear();
    final all = <_Room>[], people = [for (var i = 0; i < 5; i++) join(all, 'p$i@example.net')];
    // Some at the same time, some later.
    await Future.wait([people[0].$1.turnOn(), people[1].$1.turnOn(), people[2].$1.turnOn()]);
    await settle();
    await people[3].$1.turnOn();
    await settle();
    // The last one only looks on, and sees who talks.
    for (final (talk, media) in people.take(4)) {
      expect(media.peers, hasLength(3));
      expect(talk.talkers, hasLength(3));
    }
    final did = [for (final p in people) ...p.$2.did];
    for (final what in ['offer', 'answer', 'accept']) {
      expect(did.where((d) => d == what), hasLength(6), reason: what);
    }
    expect({for (final t in people[4].$1.talkers.values) t.who}, {for (var i = 0; i < 4; i++) 'p$i@example.net'});
    expect(_Room.heard.where((h) => h.contains('example') || h.contains('offer')), isEmpty);
    people[0].$1.turnOff();
    await settle();
    expect(people[1].$1.talkers, hasLength(2));
    expect(people[1].$2.peers, hasLength(2));
    // And back.
    await people[0].$1.turnOn();
    await settle();
    expect(people[1].$1.talkers, hasLength(3));
  });

  test('who has another key is not heard', () async {
    final all = <_Room>[];
    final (a, _) = join(all, 'a@x');
    final (b, _) = join(all, 'b@x', key: 'f' * 32);
    await a.turnOn();
    await b.turnOn();
    await settle();
    expect((a.talkers.length, b.talkers.length), (0, 0));
  });

  test('no way to each other: tried again, and then let go', () async {
    final all = <_Room>[];
    final (a, ma) = join(all, 'a@x', patience: const Duration(milliseconds: 80));
    final (b, mb) = join(all, 'b@x', patience: const Duration(milliseconds: 80));
    await a.turnOn();
    await b.turnOn();
    await settle(700);
    expect([...ma.did, ...mb.did].where((d) => d == 'offer').length, inInclusiveRange(2, 3));
    expect((a.talkers.length, b.talkers.length), (0, 0));
  });

  test('without a microphone it says so, and in the background nobody is heard', () async {
    final all = <_Room>[];
    final (a, ma) = join(all, 'a@x');
    ma.refused = true;
    await a.turnOn();
    expect((a.state, a.refused), (Talking.off, true));
    ma.refused = false;
    await a.turnOn();
    a.hidden(true);
    expect(ma.muted, true);
    a.hidden(false);
    expect(ma.muted, false);
    a.mute(true);
    a.hidden(false);
    expect(ma.muted, true);
  });

  test('who speaks', () async {
    final all = <_Room>[];
    final (a, ma) = join(all, 'a@x');
    final (b, _) = join(all, 'b@x');
    await a.turnOn();
    await b.turnOn();
    await settle();
    final by = ma.peers.single;
    ma
      ..onState(by, MediaState.connected)
      ..levelsNow = {by: 0.3, '': 0.001};
    await settle(500);
    expect((a.talkers[by]!.loud, a.loud), (true, false));
    a.turnOff();
    expect(a.talkers[by]!.loud, false);
  });
}
