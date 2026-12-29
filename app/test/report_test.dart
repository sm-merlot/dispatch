import 'dart:io';

import 'package:client/report/log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory folder;
  setUp(() async => folder = await Directory.systemTemp.createTemp('log'));
  tearDown(() => folder.delete(recursive: true));
  AppLog log() => AppLog(now: () => DateTime(2026, 12, 29, 10, 36, 12, 5));

  test('it is there after a restart, with what came before the file', () async {
    final file = File('${folder.path}/log.txt');
    final first = log()..add('one');
    await first.open(file);
    first
      ..add('two')
      ..add('three');
    await first.flush();
    final second = log();
    await second.open(file);
    second.add('four');
    expect(await second.text(), [for (final l in ['one', 'two', 'three', 'four']) '2026-12-29 10:36:12.005 $l\n'].join());
  });

  test('a long one loses its older half', () async {
    final file = File('${folder.path}/log.txt');
    await file.writeAsString([for (var i = 0; i < 30000; i++) 'line $i\n'].join());
    final it = log();
    await it.open(file);
    final lines = (await it.text()).trim().split('\n');
    expect((lines.last, lines.length < 16000, RegExp(r'^line \d+$').hasMatch(lines.first)), ('line 29999', true, true));
  });

  test('neither addresses nor the words of an error', () {
    final it = log();
    expect([it.account('ana@example.org'), it.account('bo@example.org'), it.account('ana@example.org')], ['account 1', 'account 2', 'account 1']);
    expect(errorLine(const FormatException('Hi Ana', 'my secret'), StackTrace.fromString('#0      f (package:client/a.dart:1:2)\n#1      g (dart:core)')),
        'error FormatException < f (package:client/a.dart:1:2)');
  });
}
