import 'package:client/chat/history_sync.dart';
import 'package:client/ui/backup_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_link.dart';
import 'ui_test.dart' as ui;

void main() {
  testWidgets('a new device is asked about once, and a setting does without', (t) async {
    final link = FakeLink();
    await ui.open(t, store: ui.MemoryStore(), account: ui.MemoryAccount(ui.signedIn), link: link, size: const Size(390, 844));
    link.online();
    await t.pumpAndSettle();
    final client = ui.clientOf(t);
    final AskingDevice ipad = (id: 7, name: 'iPad', at: DateTime.utc(2027, 1, 2));
    client.history.asking = [ipad];
    client.notifyListeners();
    await t.pumpAndSettle();
    expect(find.text('Send your messages to iPad?'), findsOneWidget);
    await ui.look(t, 'history-ask');
    await t.tap(find.text('Don\'t send'));
    await t.pumpAndSettle();
    expect((find.byType(AlertDialog).evaluate().length, client.store.historyAnswer(7)?.yes), (0, false));
    // Tapped beside: not again for now.
    client.history.asking = [(id: 8, name: '', at: DateTime.utc(2027, 1, 2))];
    client.notifyListeners();
    await t.pumpAndSettle();
    expect(find.text('Send your messages to your new device?'), findsOneWidget);
    await t.tapAt(const Offset(20, 20));
    client.notifyListeners();
    await t.pumpAndSettle();
    expect((find.byType(AlertDialog).evaluate().length, client.store.historyAnswer(8)), (0, null));

    Navigator.of(t.element(find.byType(Scaffold).first), rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => ProviderScope(child: BackupScreen(client))));
    await t.pumpAndSettle();
    await ui.look(t, 'history-backup');
    await t.tap(find.text('Ask me first'));
    await t.pumpAndSettle();
    await t.tap(find.text('Automatically').last);
    await t.pumpAndSettle();
    expect((client.store.givesHistory, find.text('Automatically').evaluate().length), (true, 1));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
