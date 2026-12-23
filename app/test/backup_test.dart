import 'dart:io';
import 'dart:typed_data';

import 'package:client/chat/store.dart';
import 'package:client/files/backup.dart';
import 'package:client/files/kept.dart';
import 'package:client/omemo/files.dart';
import 'package:client/xmpp/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  const me = 'me@example.org', ana = 'ana@example.net', password = 'correct horse battery';
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('backup'));
  tearDown(() => folder.deleteSync(recursive: true));
  KeptFiles files(String name) => KeptFiles(() async => Directory('${folder.path}/$name'));
  ChatStore store() {
    final s = ChatStore(sqlite3.openInMemory());
    addTearDown(s.close);
    return s;
  }

  Incoming m(String id, String body, {Secrecy secrecy = Secrecy.encrypted, bool mine = false, List<String> urls = const []}) => Incoming(
      chat: ana, mine: mine, at: DateTime.utc(2026, 1, int.parse(id)), id: id, archiveId: 'a$id', body: body, urls: urls, secrecy: secrecy);

  test('a file is fetched once, and kept encrypted', () async {
    final kept = files('old');
    final sealed = await sealFile(Uint8List.fromList([1, 2, 3]));
    final url = 'aesgcm://x.org/f.png#${sealed.key}';
    var fetched = 0;
    final web = MockClient((_) async {
      fetched++;
      return http.Response.bytes(sealed.bytes, 200);
    });
    expect(await fetchSealed(url, client: web, kept: kept), [1, 2, 3]);
    expect(await fetchSealed(url, client: web, kept: kept), [1, 2, 3]);
    expect(fetched, 1);
    expect(await kept.size(), sealed.bytes.length);
    expect(await (await kept.all()).single.readAsBytes(), sealed.bytes);
    await (await kept.all()).single.writeAsBytes([0]);
    expect(await fetchSealed(url, client: web, kept: kept), [1, 2, 3]);
    expect(fetched, 2);
    await kept.clear();
    expect(await kept.size(), 0);
  });

  test('a backup brings messages and files to a new device', () async {
    final sealed = await sealFile(Uint8List.fromList([7, 8]));
    final url = 'aesgcm://x.org/f.png#${sealed.key}';
    final old = store(), kept = files('old');
    await kept.keep(url, sealed.bytes);
    old
      ..addAll([m('1', 'the secret plan'), m('2', url, urls: [url]), m('3', '', secrecy: Secrecy.unreadable)])
      ..addWaiting(ana, 'w', 'not sent yet', DateTime.utc(2026, 2))
      ..react(ana, '1', '👍')
      ..arrange(ana, pinned: true)
      ..star(ana, old.messages(ana).last, true);
    final file = File('${folder.path}/b');
    await writeBackup(file, store: old, account: me, password: password, files: kept);
    expect(String.fromCharCodes(await file.readAsBytes()), isNot(contains('secret')));

    final fresh = store(), there = files('new');
    // The new device got it from the server, and can't read it.
    fresh.addAll([m('1', '', secrecy: Secrecy.unreadable), m('4', 'new')]);
    Future<int> read(String password, {String account = me}) =>
        readBackup(file, store: fresh, account: account, password: password, files: there);
    await expectLater(read('wrong password'), throwsA(isA<BackupError>()));
    await expectLater(read(password, account: 'other@example.org'), throwsA(isA<BackupError>()));
    expect(fresh.count(ana), 2);

    expect(await read(password), 2);
    final all = fresh.messages(ana);
    expect([for (final m in all) m.id], ['4', '2', '1']);
    expect((all.last.body, all.last.myReaction, all.last.starred, all.last.secrecy), ('the secret plan', '👍', true, Secrecy.encrypted));
    expect(fresh.settings()[ana]!.pinned, isTrue);
    expect(await fetchSealed(all[1].urls.single, client: MockClient((_) async => http.Response('', 404)), kept: there), [7, 8]);
    expect(await read(password), 0); // again changes nothing
    expect(fresh.count(ana), 3);
  });

  test('a damaged backup is refused', () async {
    final file = File('${folder.path}/b');
    Future<int> read() => readBackup(file, store: store(), account: me, password: password, files: files('new'));
    for (final bytes in [<int>[], 'DISPATCH BACKUP 1\n'.codeUnits, List.filled(200, 65), [...'DISPATCH BACKUP 1\n'.codeUnits, ...List.filled(60, 255)]]) {
      await file.writeAsBytes(bytes);
      await expectLater(read(), throwsA(isA<BackupError>()));
    }
    await writeBackup(file, store: store(), account: me, password: password, files: files('old'));
    final bytes = await file.readAsBytes();
    bytes[70] ^= 1;
    await file.writeAsBytes(bytes);
    await expectLater(read(), throwsA(isA<BackupError>()));
  });
}
