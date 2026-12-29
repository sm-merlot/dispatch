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
  late ChatClient client;
  final all = GlobalKey();

  Future<void> show(WidgetTester t, Widget screen) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    link = FakeLink()..rooms = {};
    kept = _Kept();
    client = ChatClient(account: 'me@example.org', domain: 'agents.example.org', link: link, store: ChatStore(sqlite3.openInMemory()));
    addTearDown(client.dispose);
    await t.runAsync(() async {
      link.online();
      for (var i = 0; i < 50 && client.groups.host == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    final locked = <String>{};
    (String, String)? forGroup;
    link.accounts = (asked) {
      final user = asked.attributes['user'];
      switch (asked.tag) {
        case 'lock':
          locked.add('$user');
        case 'unlock':
          locked.remove(user);
        case 'invite' when asked.attributes['group'] != null:
          forGroup = ('${asked.attributes['group']}', '${asked.attributes['most']}');
          return "<link xmlns='$accountsNs' token='t3' url='https://example.org/invite/t3'/>";
        case 'allow':
          forGroup = (forGroup!.$1, '${asked.attributes['most']}');
        case 'invite' || 'reset':
          return "<link xmlns='$accountsNs' token='t2' url='https://example.org/invite/t2'/>";
        case 'password' when asked.attributes['old'] != 'old':
          throw const LinkError('not-authorized');
        case 'accounts':
          return "<accounts xmlns='$accountsNs'><account user='me' fixed='true' files='0' created='1790000000'/>"
              "<account user='ana' ${locked.contains('ana') ? "locked='true'" : ''} files='3400000' created='1790000000'/>"
              "<link token='t1' url='https://example.org/invite/t1' ends='1790600000'/>"
              "${forGroup == null ? '' : "<link token='t3' url='https://example.org/invite/t3' ends='1790600000' group='${forGroup!.$1}' most='${forGroup!.$2}' joined='5'/>"}</accounts>";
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
    await t.tap(find.byTooltip('Revoke link'));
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
    await choose('Password reset link');
    expect((link.asked.contains('reset ana'), find.text('Password reset for ana').evaluate().length), (true, 1));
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

  testWidgets('a group is made with one link for everyone', (t) async {
    await show(t, const AccountsScreen());
    await t.tap(find.text('Invite a group'));
    await t.pumpAndSettle();
    final make = find.widgetWithText(FilledButton, 'Create link');
    await t.enterText(find.byType(TextField).first, 'Fish people');
    await t.enterText(find.byType(TextField).last, '400');
    await t.pumpAndSettle();
    expect((find.text('From 1 to 100').evaluate().length, t.widget<FilledButton>(make).onPressed), (1, null));
    await t.enterText(find.byType(TextField).last, '8');
    await t.pumpAndSettle();
    await picture(t, 'invite-group');
    await t.tap(make);
    await t.pumpAndSettle();
    expect((find.text('https://example.org/invite/t3').evaluate().length, find.text('Invite to Fish people').evaluate().isNotEmpty), (1, true));
    await picture(t, 'invite-group-link');
    await t.tap(find.text('Copy'));
    await t.pumpAndSettle();
    // The group is there, its maker in it.
    expect(client.groups.all.map((g) => g.title), ['Fish people']);
    expect(link.asked, contains('invite ${client.groups.all.single.address} 8'));
    expect(find.textContaining('5 of 8 joined'), findsOneWidget);
    await picture(t, 'invite-group-list');

    Future<void> choose(String what) async {
      await t.tap(find.byTooltip('Options for Fish people'));
      await t.pumpAndSettle();
      await t.tap(find.text(what));
      await t.pumpAndSettle();
    }

    await choose('Change limit');
    await t.enterText(find.byType(TextField), '12');
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(find.textContaining('5 of 12 joined'), findsOneWidget);
    await choose('Revoke link');
    expect(link.asked, contains('withdraw t3'));
  });

  testWidgets('the password is changed, and kept', (t) async {
    await show(t, const PasswordScreen());
    Future<void> fill(String old, String now, String again) async {
      for (final (i, text) in [old, now, again].indexed) {
        // The first one only shows the address.
        await t.enterText(find.byType(TextField).at(i + 1), text);
      }
      await t.tap(find.byType(FilledButton));
      await t.pumpAndSettle();
    }

    await fill('old', 'short', 'short');
    expect(find.textContaining('at least 10'), findsOneWidget);
    await fill('old', 'long enough 1', 'long enough 2');
    expect(find.textContaining('don\'t match'), findsOneWidget);
    await fill('wrong', 'long enough 1', 'long enough 1');
    expect((find.textContaining('is wrong').evaluate().length, kept.all.single.password), (1, 'old'));
    await picture(t, 'password');
    Iterable<Object?> saved() => t.testTextInput.log.where((c) => c.method == 'TextInput.finishAutofillContext').map((c) => c.arguments);
    expect(saved(), isEmpty);
    expect(find.text(kept.all.single.address), findsOneWidget);
    await fill('old', 'long enough 1', 'long enough 1');
    // Password managers get to save it.
    expect(saved(), contains(true));
    expect((find.byType(PasswordScreen).evaluate().length, kept.all.single.password), (0, 'long enough 1'));
  });
}
