@TestOn('browser')
library;

// The connections themselves, which need a system with WebRTC:
// flutter test --platform chrome test/webrtc_browser_test.dart
// in a Chrome started with --use-fake-device-for-media-stream
// --use-fake-ui-for-media-stream --autoplay-policy=no-user-gesture-required.
import 'package:client/calls/media.dart';
import 'package:client/calls/webrtc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  SharedPreferences.setMockInitialValues({});

  Future<void> until(bool Function() done, String what, [Future<void> Function()? look]) async {
    for (var i = 0; i < 80; i++) {
      await look?.call();
      if (done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    fail('Not in 8 seconds: $what');
  }

  test('three in a group see and hear each other, each as large as they show it', () async {
    final all = [for (final _ in 'abc'.split('')) GroupOnWebRtc()..relays = Future.value(const [])];
    final up = <(int, int)>{};
    for (final (i, m) in all.indexed) {
      m.onState = (who, state) {
        if (state == MediaState.connected) up.add((i, int.parse(who)));
      };
      await m.open();
    }
    // One has the camera on before, one turns it on later.
    await all[0].camera(true);
    for (final (a, b) in [(0, 1), (0, 2), (1, 2)]) {
      final offer = await all[a].offer('$b');
      await all[a].accept('$b', await all[b].answer('$a', offer));
    }
    await until(() => up.length == 6, 'all connected, only $up');
    await all[2].camera(true);

    // What arrives at one from another.
    final width = <(int, int), int>{};
    Future<void> look() async {
      for (final at in [0, 1, 2]) {
        for (final from in [0, 1, 2]) {
          if (at != from) width[(at, from)] = await all[at].widthFrom('$from');
        }
      }
    }

    await until(() => [(1, 0), (2, 0), (0, 2), (1, 2)].every((p) => (width[p] ?? 0) > 0), 'pictures', look);
    expect([width[(0, 1)], width[(2, 1)]], [0, 0]);

    await all[0].shown({'1': (size: Shown.large, less: false), '2': (size: Shown.corner, less: false)});
    await until(() => width[(1, 0)]! > 2 * width[(2, 0)]!, 'large for one and small for the other: $width', look);
    await all[0].shown({'1': (size: Shown.hidden, less: false), '2': (size: Shown.large, less: false)});
    await until(() => width[(2, 0)]! >= 320, 'larger again', look);

    // The device's sound is a beep.
    var loud = <String, double>{};
    for (var i = 0; i < 50 && loud.values.where((v) => v > 0.01).length < 2; i++) {
      for (final MapEntry(:key, :value) in (await all[1].levels()).entries) {
        if (key != '' && value > (loud[key] ?? 0)) loud[key] = value;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(loud.keys, unorderedEquals(['0', '2']));
    expect(loud.values.every((v) => v > 0.01), true, reason: '$loud');

    // One leaves and comes back.
    await all[0].drop('1');
    await all[1].drop('0');
    up.clear();
    await all[0].accept('1', await all[1].answer('0', await all[0].offer('1')));
    await until(() => up.containsAll([(0, 1), (1, 0)]), 'again connected');
    for (final m in all) {
      await m.close();
    }
  }, timeout: const Timeout(Duration(minutes: 1)));
}
