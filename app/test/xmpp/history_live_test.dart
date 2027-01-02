// A new device gets the older messages, against a private Prosody
// (dev/prosody/up.sh): XMPP_TEST=<its certificate>.

import 'package:client/chat/client.dart';
import 'package:client/chat/store.dart';
import 'package:client/files/kept.dart';
import 'package:client/omemo/files.dart';
import 'package:client/xmpp/link.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sqlite3/sqlite3.dart';

import 'client_live_test.dart' show cert, trust, until;

void main() {
  setUp(() => keptFiles = KeptFiles(() => throw MissingPluginException()));

  ChatClient device(String name) => ChatClient(
        account: 'dave@localhost',
        domain: 'agents.localhost',
        store: ChatStore(sqlite3.openInMemory()),
        link: XmppLink(const ChatAccount(address: 'dave@localhost', password: 'pw-dave'), trust: trust()),
        model: () async => name,
      )..history.fetch = (url) async {
          final at = Uri.parse(url);
          final reply = await http.get(at.removeFragment().replace(scheme: 'http'));
          expect(reply.statusCode, 200);
          return unsealFile(reply.bodyBytes, at.fragment);
        };

  test('asked, allowed, given, and the list is empty after', () async {
    final old = device('Phone');
    await until(() => old.caughtUp && old.store.keys.published, 'the old one is there');
    List<String> texts(ChatClient x) => [for (final m in x.store.messages(x.account).reversed) m.body];
    old.send(old.account, 'a note to keep');
    await until(() => old.unsent == null, 'sent');
    final fresh = device('iPad');
    await until(() => old.history.asking.isNotEmpty, 'the question arrives by itself');
    expect(old.history.asking.single.name, 'iPad');
    expect(texts(fresh), isNot(contains('a note to keep')));
    await old.history.answer(old.history.asking.single, yes: true);
    await until(() => texts(fresh).contains('a note to keep') && !fresh.history.waits, 'the messages arrive by themselves');
    await until(() => old.store.historyFilesFor.isEmpty, 'done');
    await old.history.check();
    expect(old.history.asking, isEmpty);
    await fresh.close();
    await old.close();
  }, skip: cert == null ? 'no server' : null);
}
