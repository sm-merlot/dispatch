import 'dart:convert';
import 'dart:io';

import 'package:client/update/windows.dart';
import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> release(String tag, {String sum = 'aa', String state = 'uploaded', String name = 'Dispatch-Setup.exe', bool draft = false}) => {
      'tag_name': tag,
      'draft': draft,
      'prerelease': false,
      'assets': [
        {'name': name, 'state': state, 'digest': 'sha256:$sum', 'browser_download_url': 'https://github.com/sm-merlot/dispatch/releases/download/$tag/$name'},
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the newest release of the app with its installer counts', () {
    String? of(List<Object?> all) => WindowsUpdate.newest(all, '0.133.0')?.version;
    expect(of([release('server-v9.0.0'), release('app-v0.134.0'), release('app-v0.140.1'), release('app-v0.139.0')]), '0.140.1');
    // Not there yet, or something else.
    expect(of([release('app-v0.140.0', state: 'starter'), release('app-v0.134.0')]), '0.134.0');
    expect(of([release('app-v0.140.0', name: 'other.exe')]), isNull);
    expect(of([release('app-v0.140.0', draft: true)]), isNull);
    expect(of([release('app-v0.133.0'), release('app-v0.99.0')]), isNull);
    expect(of([{'tag_name': 'app-v1.0.0', 'draft': false, 'prerelease': false, 'assets': <Object>[]}, null, 3]), isNull);
    expect(WindowsUpdate.newest({'message': 'rate limit'}, '0.133.0'), isNull);
  });

  group('an update', () {
    late Directory folder;
    late DateTime time;
    late List<(String, List<String>)> ran;
    late int left, downloads;
    late bool busy, closed;
    late List<Object?> releases;
    final bytes = utf8.encode('the installer');
    late String sum;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      folder = Directory('${(await Directory.systemTemp.createTemp('update')).path}/in');
      (time, ran, left, downloads, busy, closed) = (DateTime(2026), [], 0, 0, false, false);
      sum = [for (final b in (await Sha256().hash(bytes)).bytes) b.toRadixString(16).padLeft(2, '0')].join();
      releases = [release('app-v0.134.0', sum: sum)];
    });
    tearDown(() => folder.parent.delete(recursive: true));

    WindowsUpdate make() => WindowsUpdate(
          version: '0.133.0',
          folder: () async => folder,
          inUse: () => busy,
          closed: () => closed,
          web: () => MockClient((r) async {
            if (r.url.host == 'api.github.com') return http.Response(jsonEncode(releases), 200);
            downloads++;
            return http.Response.bytes(bytes, 200);
          }),
          run: (file, arguments) async => ran.add((file, arguments)),
          leave: () => left++,
          now: () => time,
        );

    test('waits until the app was not used for a while', () async {
      final update = make();
      await update.start();
      addTearDown(update.stop);
      await update.get();
      await update.tick();
      expect(ran, isEmpty);
      update.left();
      time = time.add(const Duration(minutes: 9));
      await update.tick();
      expect(ran, isEmpty);
      time = time.add(const Duration(minutes: 2));
      busy = true; // a call
      await update.tick();
      expect(ran, isEmpty);
      busy = false;
      await update.tick();
      expect((ran.single.$1, left), ('${folder.path}/Dispatch-0.134.0.exe', 1));
      expect(ran.single.$2, containsAll(['/VERYSILENT', '/update=1', '/again=minimized']));
      expect(await File(ran.single.$1).readAsBytes(), bytes);
    });

    test('leaves the window closed when it was', () async {
      final update = make()..left();
      await update.start();
      addTearDown(update.stop);
      await update.get();
      closed = true;
      time = time.add(const Duration(minutes: 11));
      await update.tick();
      expect(ran.single.$2, contains('/again=hidden'));
    });

    test('comes when the app is closed, and that stays closed', () async {
      final update = make();
      await update.start();
      addTearDown(update.stop);
      await update.get();
      await update.closing();
      expect(ran.single.$2, contains('/again=no'));
      expect(left, 0);
    });

    test('is not one that differs from what was announced', () async {
      releases = [release('app-v0.134.0', sum: 'ab' * 32)];
      final update = make();
      await expectLater(update.get(), throwsA(isA<HttpException>()));
      await update.install(Again.normal);
      await update.closing();
      expect((ran.length, left), (0, 0));
    });

    test('is fetched once, and the older one goes', () async {
      await folder.create();
      await File('${folder.path}/Dispatch-0.132.0.exe').writeAsString('old');
      expect(await make().get(), isTrue);
      expect(await make().get(), isTrue);
      expect(downloads, 1);
      expect([await for (final f in folder.list()) f.uri.pathSegments.last], ['Dispatch-0.134.0.exe']);
      releases = [];
      expect(await make().get(), isFalse);
      expect(await folder.list().isEmpty, isTrue);
    });

    test('does not come by itself when that is off', () async {
      SharedPreferences.setMockInitialValues({'windows_update': false});
      final update = make();
      expect(await update.start(), isFalse);
      addTearDown(update.stop);
      update.left();
      time = time.add(const Duration(hours: 1));
      await update.tick();
      await update.closing();
      expect((downloads, ran.length), (0, 0));
      // But when asked for.
      expect(await update.get(), isTrue);
      await update.install(Again.normal);
      expect((ran.single.$2.last, left), ('/again=normal', 1));
    });
  });
}
