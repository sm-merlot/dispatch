import 'dart:io';

import 'package:client/games/brawl.dart';
import 'package:client/games/football.dart';
import 'package:client/games/kitchen.dart';
import 'package:client/games/party.dart';
import 'package:client/sound/ears.dart';
import 'package:client/sound/sounds.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'kitchen_test.dart' show Robot;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final heard = <String, int>{};
  var loaded = 0, loudest = 0.0;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    heard.clear();
    loudest = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(Sounds.channel, (call) async {
      if (call.method == 'load') loaded = (call.arguments as Map).length;
      if (call.method == 'play') {
        final [name as String, loud as double, side as double] = call.arguments as List;
        expect((loud >= 0 && loud <= 1, side >= -1 && side <= 1), (true, true));
        loudest = loud > loudest ? loud : loudest;
        heard[name] = (heard[name] ?? 0) + 1;
      }
      return null;
    });
    await sounds.load();
    expect(await sounds.prepare(), true);
  });

  test('every sound has its files, and every file its sound', () {
    final files = {for (final f in Directory('assets/sounds').listSync()) f.uri.pathSegments.last};
    expect({for (final s in Sfx.values) for (final f in s.files) '$f.wav'}, files);
    expect(loaded, files.length);
  });

  test('can be turned off, and stays off', () async {
    await sounds.turn(false);
    sounds.play(Sfx.win);
    await pumpEventQueue();
    expect(heard, isEmpty);
    await sounds.load();
    expect(sounds.value, false);
    await sounds.turn(true);
    await pumpEventQueue();
    expect(heard.keys, ['good']);
  });

  test('softer while people talk, and the same one not twice at once', () async {
    sounds.quiet = true;
    sounds
      ..play(Sfx.out)
      ..play(Sfx.out);
    sounds.quiet = false;
    await pumpEventQueue();
    expect(heard['out'], 1);
    expect(loudest, lessThan(0.5));
  });

  /// All that is heard in a game. Time stands still here, so only once each.
  Future<Set<String>> listen(Fast game, List<int> Function(int time) presses, {int frames = 11000}) async {
    final all = <String>{}, ear = Ear.of(game)!;
    for (var t = 0; t < frames && !game.over; t++) {
      game.step(presses(t));
      ear.hear(game, game.bangs, 0);
      if (t % 200 == 0) await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    await pumpEventQueue();
    all.addAll(heard.keys.map((k) => k.replaceAll(RegExp(r'\d'), '')));
    ear.won(game, 0);
    return all;
  }

  test('in a fight', () async {
    final fight = Brawl([Fighter.dot, Fighter.brick], seed: 1), both = [for (var i = 0; i < 2; i++) Rival(i, skill: 2, seed: i)];
    final got = await listen(fight, (_) => [for (final r in both) r.press(fight)]);
    expect(got, containsAll(['jump', 'land', 'swing', 'special', 'hit', 'out']));
  });

  test('on the pitch', () async {
    final got = await listen(Football([(fighter: Fighter.dot, team: 0)], skill: 2, seed: 3), (t) => [t % 90 == 0 ? 32 : 2]);
    expect(got, containsAll(['whistle', 'kick', 'hit', 'cheer']));
  });

  test('in the kitchen', () async {
    final k = Kitchen(Kitchen.diner, [Fighter.dot], seed: 1), robot = Robot(0);
    final got = await listen(k, (_) => [robot.press(k)]);
    expect(got, containsAll(['pick', 'chop', 'sizzle', 'ready', 'serve', 'wash']));
  });

  test('at a party', () async {
    final got = await listen(Party([Fighter.dot], rounds: 6, skill: 1, seed: 2), (t) => [t % 60 == 0 ? 32 : 2]);
    expect(got, containsAll(['go', 'hit', 'swing', 'coin']));
  });
}
