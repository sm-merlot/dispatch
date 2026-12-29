import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:client/chat/accounts.dart';
import 'package:client/chat/client.dart';
import 'package:client/chat/sign_up.dart';
import 'package:client/chat/state.dart';
import 'package:client/chat/store.dart';
import 'package:client/api/board_client.dart';
import 'package:client/files/kept.dart';
import 'package:client/games/game.dart';
import 'package:client/games/play.dart';
import 'package:client/state.dart';
import 'package:client/ui/account_screen.dart';
import 'package:client/ui/accounts_screen.dart';
import 'package:client/ui/games/new_game.dart';
import 'package:client/ui/report.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/sign_up_screen.dart';
import 'package:client/ui/theme.dart';
import 'package:client/xmpp/link.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'fake_link.dart';
import 'ui_test.dart' show fonts;

class _Kept implements AccountStore {
  _Kept(this.all);
  List<ChatAccount> all;
  @override
  Future<List<ChatAccount>> load() async => all;
  @override
  Future<void> save(List<ChatAccount> all) async => this.all = all;
}

class _NoBoard implements ConfigStore {
  @override
  Future<ServerConfig?> load(String? account) async => null;
  @override
  Future<void> save(String? account, ServerConfig config) async {}
  @override
  Future<void> remove(String? account) async {}
}

const _token = 'abcdefghij_-1234';
final _page = Uri.parse('https://files.example.org/invite/$_token');

void main() {
  final all = GlobalKey();
  late FakeLink link;
  late _Kept kept;
  late ChatClient client;
  late List<Map<String, String>> posted;
  late Map<String, Object?> Function(Map<String, String> said) answers;
  late List<ChatAccount> tried;
  Map<String, Object?> about = {};
  var rules = true;

  Future<void> show(WidgetTester t, Widget Function(ChatClient) screen, {bool signedIn = false, String? tapped}) async {
    t.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    if (Platform.environment['SHOTS'] != null) await fonts(t);
    link = FakeLink()..rooms = {};
    kept = _Kept([if (signedIn) const ChatAccount(address: 'me@example.org', password: 'pw')]);
    client = ChatClient(account: 'me@example.org', domain: 'agents.example.org', link: link, store: ChatStore(sqlite3.openInMemory()));
    addTearDown(client.dispose);
    link.online();
    posted = [];
    tried = [];
    answers = (said) => {'address': '${said['name']}@example.org'};
    final look = appTheme(const Style(), Brightness.light);
    var waiting = tapped;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('dispatch/links'), (call) async {
      final given = waiting;
      waiting = null;
      return given;
    });
    final web = MockClient((request) async {
      if (request.url.path == '/privacy') return http.Response('', rules ? 200 : 404);
      expect((request.url, request.headers['Accept']), (_page, 'application/json'));
      if (request.method == 'POST') posted.add(request.bodyFields);
      final said = request.method == 'POST' ? answers(request.bodyFields) : about;
      return http.Response(jsonEncode(said), said.containsKey('problem') ? 400 : 200);
    });
    await t.pumpWidget(RepaintBoundary(
      key: all,
      child: ProviderScope(
        overrides: [
          chatProvider.overrideWithValue(client),
          configStoreProvider.overrideWithValue(_NoBoard()),
          accountStoreProvider.overrideWithValue(kept),
          signUpProvider.overrideWithValue((link) => SignUp(link, web)),
          accountCheckProvider.overrideWithValue((account) async {
            tried.add(account);
            return account.password == 'refused password' ? 'No.' : null;
          }),
        ],
        child: MaterialApp(debugShowCheckedModeBanner: false, theme: look.copyWith(textTheme: look.textTheme.apply(fontFamilyFallback: ['Noto Color Emoji'])), home: InvitationGate(child: screen(client))),
      ),
    ));
    await t.pumpAndSettle();
  }

  Future<void> picture(WidgetTester t, String name) async {
    final folder = Platform.environment['SHOTS'];
    if (folder == null) return;
    await t.runAsync(() async {
      final image = await (all.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$folder/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  setUp(() {
    about = {'host': 'example.org', 'shortest': 10};
    SharedPreferences.setMockInitialValues({});
    keptFiles = KeptFiles(() => throw MissingPluginException());
  });

  test('an invitation is found in what people paste and what opens the app', () {
    for (final text in [
      '$_page',
      'Come and join us!\n$_page see you',
      'com.scme0.dispatch://invite?link=${Uri.encodeQueryComponent('$_page')}',
      'invite=$_page',
      'invite=${Uri.encodeComponent('$_page')}',
    ]) {
      expect(invitationIn(text), _page, reason: text);
    }
    for (final text in [
      '',
      'hello',
      'http://files.example.org/invite/$_token',
      'https://files.example.org/other/$_token',
      'https://files.example.org/invite/../$_token',
      'https://me:pw@files.example.org/invite/$_token',
      'com.scme0.dispatch://invite?link=javascript:alert(1)',
      'utm_source=google-play&utm_medium=organic',
    ]) {
      expect(invitationIn(text), isNull, reason: text);
    }
  });

  testWidgets('a tapped invitation opens the form, and one is signed in', (t) async {
    await show(t, (_) => const AccountScreen(first: true), tapped: 'com.scme0.dispatch://invite?link=${Uri.encodeQueryComponent('$_page')}');
    expect(find.byType(SignUpScreen), findsOneWidget);
    await picture(t, 'sign-up');
    await t.enterText(find.byType(TextField).first, 'ana');
    await t.enterText(find.byType(TextField).last, 'short');
    await t.tap(find.text('Create account'));
    await t.pumpAndSettle();
    expect((find.textContaining('at least 10 characters').evaluate().length, posted.length), (1, 0));
    answers = (_) => {'problem': 'This name is taken.'};
    await t.enterText(find.byType(TextField).last, 'long enough 1');
    await t.tap(find.text('Create account'));
    await t.pumpAndSettle();
    expect(find.text('This name is taken.'), findsOneWidget);
    answers = (said) => {'address': 'ana@example.org'};
    await t.tap(find.text('Create account'));
    await t.pumpAndSettle();
    expect(posted.last, {'name': 'ana', 'password': 'long enough 1', 'again': 'long enough 1'});
    expect((kept.all.single.address, kept.all.single.password), ('ana@example.org', 'long enough 1'));
    expect(find.byType(SignUpScreen), findsNothing);
  });

  testWidgets('the rules are linked only where the server has them', (t) async {
    about = {'host': 'example.org', 'shortest': 8};
    for (rules in [false, true]) {
      await show(t, (_) => const SizedBox(), tapped: 'com.scme0.dispatch://invite?link=${Uri.encodeComponent('$_page')}');
      expect(find.text('Rules and privacy policy'), rules ? findsOneWidget : findsNothing);
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('made, but not signed in: the account is not made twice', (t) async {
    await show(t, (_) => SignUpScreen(_page));
    await t.enterText(find.byType(TextField).first, 'ana');
    await t.enterText(find.byType(TextField).last, 'refused password');
    await t.tap(find.text('Create account'));
    await t.pumpAndSettle();
    expect((find.text('No.').evaluate().length, kept.all.length), (1, 0));
    await t.tap(find.text('Sign in'));
    await t.pumpAndSettle();
    expect((posted.length, tried.length), (1, 2));
  });

  testWidgets('a group is joined with the account that is here, without its password', (t) async {
    about = {...about, 'group': 'Fish people'};
    await show(t, (_) => SignUpScreen(_page), signedIn: true);
    link.accounts = (asked) => '';
    await picture(t, 'sign-up-group');
    await t.tap(find.text('Join as me@example.org'));
    await t.pumpAndSettle();
    expect((posted.length, tried.length), (0, 0));
    expect(link.asked, contains('join $_token'));
  });

  testWidgets('a new password is set, and signed in with', (t) async {
    about = {...about, 'user': 'ana'};
    await show(t, (_) => SignUpScreen(_page));
    answers = (_) => {'address': 'ana@example.org'};
    expect((find.byType(TextField).evaluate().length, find.textContaining('ana@example.org').evaluate().length), (1, 1));
    await t.enterText(find.byType(TextField), 'long enough 1');
    await t.tap(find.text('Save and sign in'));
    await t.pumpAndSettle();
    expect(kept.all.single.password, 'long enough 1');
  });

  testWidgets('the first screen takes a pasted link', (t) async {
    await show(t, (_) => const AccountScreen(first: true));
    await picture(t, 'first-screen');
    await t.tap(find.text('Paste invitation link'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'nothing');
    await t.pumpAndSettle();
    expect(find.textContaining('isn\'t a valid'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '$_page');
    await t.pumpAndSettle();
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    expect(find.byType(SignUpScreen), findsOneWidget);
  });

  testWidgets('one\'s account is deleted with the password', (t) async {
    await show(t, (_) => const AccountScreen(), signedIn: true);
    link.accounts = (asked) => asked.attributes['password'] == 'pw' ? '' : throw const LinkError('not-authorized');
    await t.tap(find.text('Delete account'));
    await t.pumpAndSettle();
    await picture(t, 'delete-account');
    await t.enterText(find.byType(TextField).last, 'bad');
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete account'));
    await t.pumpAndSettle();
    expect((find.text('Wrong password.').evaluate().length, kept.all.length), (1, 1));
    await t.enterText(find.byType(TextField).last, 'pw');
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete account'));
    await t.pumpAndSettle();
    expect(kept.all, isEmpty);
  });

  testWidgets('somebody is reported, and the admin sees it', (t) async {
    await show(t, (client) => Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => reportPerson(context, client, 'ben@example.org', 'Ben', said: 'bad words'), child: const Text('go')))), signedIn: true);
    final reports = <String>[];
    link.accounts = (asked) {
      if (asked.tag == 'report') reports.add('${asked.attributes['about']}: ${asked.firstTag('text')!.innerText()}');
      return '';
    };
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await picture(t, 'report');
    await t.enterText(find.byType(TextField), 'He is rude');
    await t.tap(find.text('Report'));
    await t.pumpAndSettle();
    expect(reports, ['ben@example.org: He is rude\n\n“bad words”']);
    expect(find.text('Block Ben?'), findsOneWidget);
  });

  testWidgets('reports are listed until they are dealt with', (t) async {
    await show(t, (_) => const Scaffold(), signedIn: true);
    var there = true;
    link.accounts = (asked) {
      if (asked.tag == 'settled') there = false;
      return asked.tag != 'accounts' ? '' : "<accounts xmlns='$accountsNs'>${there ? "<report id='r1' by='ana@example.org' about='ben@example.org' at='1790000000'>He is rude</report>" : ''}</accounts>";
    };
    t.state<NavigatorState>(find.byType(Navigator)).push(MaterialPageRoute<void>(builder: (_) => const AccountsScreen()));
    await t.pumpAndSettle();
    expect(find.text('ana@example.org about ben@example.org'), findsOneWidget);
    await picture(t, 'reports');
    await t.tap(find.byTooltip('Mark as resolved'));
    await t.pumpAndSettle();
    expect((link.asked.last.startsWith('accounts'), find.byIcon(Icons.flag_outlined).evaluate().length), (true, 0));
  });

  for (final live in [true, false]) {
    testWidgets('games to choose from${live ? '' : ', without the live ones on another server'}', (t) async {
      await show(t, (client) => Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => newGame(context, client, 'ben@example.org'), child: const Text('go')))), signedIn: true);
      link.hasMap = live;
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await picture(t, 'games-${live ? 'all' : 'elsewhere'}');
      await t.drag(find.byType(ListView), const Offset(0, -900));
      await t.pumpAndSettle();
      expect(find.text('Too many cooks'), live ? findsOneWidget : findsNothing);
      expect(find.text('Dust-up'), findsNothing);
      await picture(t, 'games-${live ? 'all' : 'elsewhere'}-2');
    });
  }

  testWidgets('with oneself, the games that need others are only shown', (t) async {
    late ChatClient mine;
    await show(t, (client) {
      mine = client;
      return Scaffold(body: Builder(builder: (context) => TextButton(onPressed: () => newGame(context, client, client.account), child: const Text('go'))));
    }, signedIn: true);
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView), const Offset(0, -900));
    await t.pumpAndSettle();
    await picture(t, 'games-self');
    // Those for several are there too, and say why they can't be chosen.
    expect(find.text('Needs other players'), findsNothing);
    await t.tap(find.text('Draw and guess'));
    await t.pumpAndSettle();
    expect((find.text('Needs other players').evaluate().length, mine.games(mine.account).length), (1, 0));
    // Not offered just now.
    for (final gone in ['Recent', 'Hangman', 'Gin rummy', 'Last card', 'Rent day', 'How well do you know me?']) {
      expect(find.text(gone), findsNothing);
    }
    // The computer sits down at a table, where one can't play both sides.
    await t.ensureVisible(find.text('Connect the dots'));
    await t.pumpAndSettle();
    await t.tap(find.text('Connect the dots'));
    await t.pumpAndSettle();
    expect((find.text('Medium').evaluate().length, find.text('None, I play both sides').evaluate().length), (1, 0));
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    final game = mine.games(mine.account).values.single;
    expect((game.level, game.table!.round != null, game.sideOf(mine.account)), (Level.medium, true, 1));
  });
}
