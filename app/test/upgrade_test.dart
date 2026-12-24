// Chats kept by earlier versions of the app, as they wrote them. When the
// database changes again, add one of the version before: make.dart.txt
// in old/ says how.
import 'dart:io';

import 'package:client/chat/store.dart';
import 'package:client/xmpp/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

const ana = 'ana@example.net', home = 'home@agents.example.org';

void main() {
  final files = Directory('test/old').listSync().whereType<File>().where((f) => f.path.endsWith('.sql')).toList()..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    test('nothing is lost when ${file.uri.pathSegments.last} is updated', () async {
      final db = sqlite3.openInMemory()..execute(file.readAsStringSync());
      Map<String, List<Map<String, Object?>>> all() => {
            for (final t in db.select("SELECT name FROM sqlite_master WHERE type = 'table'"))
              t['name'] as String: [for (final r in db.select('SELECT * FROM ${t['name']}')) {...r}],
          };
      final before = all();
      final store = ChatStore(db);
      addTearDown(store.close);
      final after = all();
      for (final MapEntry(key: table, value: rows) in before.entries) {
        expect(after[table], hasLength(rows.length), reason: table);
        for (final (i, row) in rows.indexed) {
          expect({for (final c in row.keys) c: after[table]![i][c]}, row, reason: table);
        }
      }

      expect([for (final m in store.messages(ana).reversed) m.id], ['one', 'two', 'file', 'lost', 'wait']);
      ChatMessage of(String id) => store.messages(ana).firstWhere((m) => m.id == id);
      expect((of('one').myReaction, of('one').sender), ('❤️', null));
      expect(of('two').reactions, ['👍', '🎉']);
      expect((of('two').body, of('two').quote!.text, of('two').delivery), ('two, better', 'one', Delivery.waiting)); // its edit is
      expect(of('file').urls, hasLength(1));
      expect(of('lost').secrecy, Secrecy.unreadable);
      expect(store.contacts().single.title, 'Ana');
      expect(store.caughtUpTo, 'A9');
      expect(store.waiting().map((m) => (m.id, m.timer)), [('wait', null)]);
      expect(store.changes().map((c) => (c.id, c.timer)), [('c1', null)]);
      expect(store.settings(), isEmpty);
      expect(store.nextVanishes, isNull);
      expect(store.keys.preKeys(), hasLength(3));
      expect(await store.keys.containsPreKey(1), isTrue);
      expect(store.keys.devices(ana), hasLength(2));

      // And it goes on.
      final t = DateTime.utc(2026, 12, 24);
      store.addAll([
        Incoming(chat: ana, mine: false, id: 'new', at: t, body: 'new', timer: 60),
        Incoming(chat: ana, mine: false, at: t, reactsTo: 'two', reactions: const ['👎']),
      ]);
      expect(of('two').reactions, ['👎']);
      store.sweep(t.add(const Duration(minutes: 2)));
      expect(store.messages(ana), hasLength(5));
      store.arrange(ana, pinned: true);
      expect(store.settings()[ana]!.pinned, isTrue);

      // Opened again, it stays as it is.
      final now = all();
      ChatStore(db);
      expect(all(), now);
    });
  }

  test('times of arrival are corrected, and what was read stays read', () {
    final db = sqlite3.openInMemory()..execute(File('test/old/0.27.sql').readAsStringSync());
    int ms(String id) => Incoming.timeOfId(id)!.millisecondsSinceEpoch;
    const q = '01a2a8a1-87af-73b0-915e-15408552da65', a = '01a2a8a1-d0e6-73b0-915e-15408552da65';
    void add(String id, int mine, String archive, int at) => db.execute(
        "INSERT INTO messages(chat, mine, id, archive_id, at, body, delivery, secrecy) VALUES('$home', $mine, '$id', '$archive', $at, 'x', 1, 0)");
    add('a', 0, a, ms(a) - 3000); // a clock that was behind
    add('q', 1, q, ms(a) + 9000); // the phone slept
    db.execute("INSERT INTO chats(chat, read_at) VALUES('$home', ${ms(a) - 3000}) ON CONFLICT DO UPDATE SET read_at = excluded.read_at");
    final store = ChatStore(db);
    addTearDown(store.close);
    expect(store.messages(home, limit: 2).map((m) => m.id), ['a', 'q']);
    expect(store.unread()[home], isNull);
  });
}
