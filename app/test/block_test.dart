import 'package:client/chat/client.dart';
import 'package:client/chat/store.dart';
import 'package:client/ui/blocked_screen.dart';
import 'package:client/ui/people_view.dart';
import 'package:client/xmpp/link.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'fake_link.dart';

void main() {
  late FakeLink link;
  late ChatClient client;
  setUp(() {
    link = FakeLink();
    client = ChatClient(account: 'me@example.org', domain: 'agents.example.org', link: link, store: ChatStore(sqlite3.openInMemory()));
  });
  tearDown(() => client.dispose());

  test('a contact is taken off the list and blocked', () async {
    await client.addPerson('mal@there.test');
    await client.block('mal@there.test');
    expect(link.roster, isEmpty);
    expect(client.person('mal@there.test'), isNull);
    expect(await client.blocked(), ['mal@there.test']);
    await client.unblock('mal@there.test');
    expect(await client.blocked(), isEmpty);
  });

  testWidgets('from a request, and undone in the settings', (t) async {
    client
      ..onState(LinkState.online)
      ..onAsked('mal@there.test', 'subscribe');
    Future<void> show(Widget w) => t.pumpWidget(ProviderScope(child: MaterialApp(home: Scaffold(body: w))));
    await show(ContactRequest('mal@there.test', client: client));
    await t.tap(find.text('Block'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect((link.blocked.length, client.asking.length), (0, 1));
    await t.tap(find.text('Block'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Block'));
    await t.pumpAndSettle();
    expect(link.blocked, {'mal@there.test'});
    expect(client.asking, isEmpty);

    await show(BlockedScreen(client));
    await t.pumpAndSettle();
    await t.tap(find.text('Unblock'));
    await t.pumpAndSettle();
    expect(find.text('Nobody is blocked.'), findsOneWidget);
    expect(link.blocked, isEmpty);
  });
}
