import 'dart:io';
import 'dart:ui' as ui;

import 'package:client/chat/accounts.dart';
import 'package:client/chat/client.dart';
import 'package:client/chat/state.dart';
import 'package:client/chat/store.dart';
import 'package:client/ui/accounts_screen.dart';
import 'package:client/xmpp/link.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'fake_link.dart';

class _Kept implements AccountStore {
  var all = [const ChatAccount(address: 'me@example.org', password: 'old')];
  @override
  Future<List<ChatAccount>> load() async => all;
  @override
  Future<void> save(List<ChatAccount> all) async => this.all = all;
}

void main() {
  late FakeLink link;
  late _Kept kept;
  final all = GlobalKey();

  Future<void> show(WidgetTester t, Widget screen) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    link = FakeLink();
    kept = _Kept();
    final client = ChatClient(account: 'me@example.org', domain: 'agents.example.org', link: link, store: ChatStore(sqlite3.openInMemory()));
    addTearDown(client.dispose);
    final locked = <String>{};
    link.accounts = (asked) {
      final user = asked.attributes['user'];
      switch (asked.tag) {
        case 'lock':
          locked.add('$user');
        case 'unlock':
          locked.remove(user);
        case 'invite' || 'reset':
          return "<link xmlns='$accountsNs' token='t2' url='https://example.org/invite/t2'/>";
        case 'password' when asked.attributes['old'] != 'old':
          throw const LinkError('not-authorized');
        case 'accounts':
          return "<accounts xmlns='$accountsNs'><account user='me' fixed='true' files='0' created='1790000000'/>"
              "<account user='ana' ${locked.contains('ana') ? "locked='true'" : ''} files='3400000' created='1790000000'/>"
              "<link token='t1' url='https://example.org/invite/t1' ends='1790600000'/></accounts>";
      }
      return '';
    };
    await t.pumpWidget(RepaintBoundary(
      key: all,
      child: ProviderScope(
        overrides: [chatProvider.overrideWithValue(client), accountStoreProvider.overrideWithValue(kept)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Consumer(builder: (context, ref, _) {
            ref.watch(accountProvider);
            return Scaffold(body: TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)), child: const Text('open')));
          }),
        ),
      ),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  Future<void> picture(WidgetTester t, String name) async {
    final folder = Platform.environment['SHOTS'];
    if (folder == null) return;
    await t.runAsync(() async {
      final image = await (all.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  testWidgets('accounts are listed, invited, locked and deleted', (t) async {
    await show(t, const AccountsScreen());
    expect((find.text('ana').evaluate().length, find.text('me').evaluate().length, find.text('Invite').evaluate().length), (1, 1, 2));
    expect(find.textContaining('3.4 MB'), findsOneWidget);
    // Nothing to do about the admin.
    expect(find.byTooltip('Options for me'), findsNothing);
    await picture(t, 'accounts');

    await t.tap(find.byType(FloatingActionButton));
    await t.pumpAndSettle();
    expect(find.text('https://example.org/invite/t2'), findsOneWidget);
    await picture(t, 'accounts-invite');
    await t.tap(find.text('Copy'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Withdraw'));
    await t.pumpAndSettle();
    expect(link.asked.last, 'accounts');
    expect(link.asked, contains('withdraw t1'));

    Future<void> choose(String what) async {
      await t.tap(find.byTooltip('Options for ana'));
      await t.pumpAndSettle();
      await t.tap(find.text(what));
      await t.pumpAndSettle();
    }

    await choose('Lock');
    expect(find.textContaining('Locked'), findsOneWidget);
    await choose('Unlock');
    expect(find.textContaining('Locked'), findsNothing);
    await choose('Link for a new password');
    expect((link.asked.contains('reset ana'), find.text('New password for ana').evaluate().length), (true, 1));
    await t.tap(find.text('Copy'));
    await t.pumpAndSettle();
    await choose('Delete…');
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(link.asked, isNot(contains('delete ana')));
    await choose('Delete…');
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(link.asked, contains('delete ana'));
  });

  testWidgets('the password is changed, and kept', (t) async {
    await show(t, const PasswordScreen());
    Future<void> fill(String old, String now, String again) async {
      for (final (i, text) in [old, now, again].indexed) {
        await t.enterText(find.byType(TextField).at(i), text);
      }
      await t.tap(find.byType(FilledButton));
      await t.pumpAndSettle();
    }

    await fill('old', 'short', 'short');
    expect(find.textContaining('at least 10'), findsOneWidget);
    await fill('old', 'long enough 1', 'long enough 2');
    expect(find.textContaining('not the same'), findsOneWidget);
    await fill('wrong', 'long enough 1', 'long enough 1');
    expect((find.textContaining('not right').evaluate().length, kept.all.single.password), (1, 'old'));
    await picture(t, 'password');
    await fill('old', 'long enough 1', 'long enough 1');
    expect((find.byType(PasswordScreen).evaluate().length, kept.all.single.password), (0, 'long enough 1'));
  });
}
