import 'package:client/chat/client.dart';
import 'package:client/chat/state.dart';
import 'package:client/chat/store.dart';
import 'package:client/gifs/gifs.dart';
import 'package:client/ui/gif_key_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'fake_link.dart';

void main() {
  testWidgets('no key, the server\'s, and one\'s own', (t) async {
    SharedPreferences.setMockInitialValues({});
    final link = FakeLink();
    final client = ChatClient(account: 'me@example.org', domain: 'agents.example.org', link: link, store: ChatStore(sqlite3.openInMemory()));
    addTearDown(client.dispose);
    Future<void> show() async {
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(ProviderScope(
        overrides: [chatProvider.overrideWithValue(client)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => Column(children: [
                Text('key: ${ref.watch(gifKeyProvider)}'),
                TextButton(onPressed: () => showDialog<void>(context: context, builder: (_) => const GifKeyDialog()), child: const Text('open')),
              ]),
            ),
          ),
        ),
      ));
      await t.pumpAndSettle();
    }

    await show();
    expect(find.text('key: '), findsOneWidget);
    // Tests run as Android.
    link.gifKeys = {'ios': 'i', 'android': 'a'};
    await show();
    expect(find.text('key: a'), findsOneWidget);

    Future<void> enter(String key) async {
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), key);
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
    }

    await enter(' mine ');
    expect(find.text('key: mine'), findsOneWidget);
    await show();
    expect(find.text('key: mine'), findsOneWidget);
    await enter('');
    expect(find.text('key: a'), findsOneWidget);
  });
}
