import 'package:client/chat/client.dart';
import 'package:client/chat/store.dart';
import 'package:client/games/daily.dart';
import 'package:client/games/duel_words.dart';
import 'package:client/games/merge.dart';
import 'package:client/games/word_by_word.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/solo/solo.dart';
import 'package:client/ui/theme.dart';
import 'package:client/words/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'fake_link.dart';
import 'ui_test.dart' as ui;

void main() {
  late ChatClient client;

  Future<void> show(WidgetTester t, SoloKind kind, {Size size = const Size(390, 760), Brightness light = Brightness.light}) async {
    t.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    client = ChatClient(account: 'me@example.org', domain: 'agents.example.org', link: FakeLink(), store: ChatStore(sqlite3.openInMemory()));
    addTearDown(client.dispose);
    await t.pumpWidget(RepaintBoundary(
      child: ProviderScope(child: MaterialApp(debugShowCheckedModeBanner: false, theme: appTheme(const Style(), light), home: kind.screen(client))),
    ));
    await t.pumpAndSettle();
  }

  tearDown(() => language = null);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> type(WidgetTester t, String word) async {
    for (final l in word.split('')) {
      await t.tap(find.text(l).last);
    }
    await t.pump();
    await t.tap(find.text('Guess'));
    await t.pumpAndSettle();
  }

  testWidgets('the word of the day: guessed, kept and shared without giving it away', (t) async {
    await show(t, SoloKind.daily);
    final now = Daily.read(Letters.english, null, DateTime.now()), word = now.word;
    final other = duelWords(Letters.english).firstWhere((w) => w.split('').toSet().intersection(word.split('').toSet()).length == 2 && w != word);
    await type(t, other);
    await ui.look(t, 'solo-daily');
    // Closed and opened again, it goes on.
    await t.pumpWidget(const SizedBox());
    await show(t, SoloKind.daily);
    await type(t, word);
    expect((find.text('You got it').evaluate().length, find.text('Next word tomorrow').evaluate().length, find.text('Guess').evaluate().length), (1, 1, 0));
    await ui.look(t, 'solo-daily-done');
    await t.tap(find.text('Share'));
    await t.pumpAndSettle();
    await t.tap(find.text('Note to self'));
    await t.pumpAndSettle();
    final said = client.store.messages(client.account).first.body;
    expect(said, startsWith('Daily word ${now.day}: 2/6\n'));
    expect((said.endsWith('\n🟩🟩🟩🟩🟩'), said.toUpperCase().contains(word)), (true, false));
    // The other language has a word of its own.
    await t.tap(find.text('French'));
    await t.pumpAndSettle();
    expect(find.text('Guess'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('minesweeper: opens, flags and starts again', (t) async {
    await show(t, SoloKind.mines);
    Finder cell(int n) => find.byWidgetPredicate((w) => w is GestureDetector && w.onSecondaryTap != null).at(n);
    await t.tap(cell(44));
    await t.pump();
    expect(find.text('🚩 0/10   ⏱ 0:00'), findsOneWidget);
    final shut = find.bySemanticsLabel(RegExp('Closed'));
    expect(shut.evaluate().length, lessThan(79));
    await t.longPress(shut.first);
    await t.pump();
    expect((find.text('🚩').evaluate().length, find.textContaining('1/10').evaluate().length), (1, 1));
    expect(t.widget<Text>(find.text('🚩')).style!.color!.a, 1); // an emoji is as transparent as its colour
    await ui.look(t, 'solo-mines');
    // One after the other, until one hits a mine or has them all.
    for (var n = 0; n < 80 && find.text('New game').evaluate().isEmpty; n++) {
      await t.tap(cell(n));
      await t.pump();
    }
    await t.pumpAndSettle();
    await ui.look(t, 'solo-mines-over');
    await t.tap(find.text('New game'));
    await t.pumpAndSettle();
    expect(find.text('🚩 0/10   ⏱ 0:00'), findsOneWidget);
    await t.tap(find.text('Hard'));
    await t.pumpAndSettle();
    expect((find.textContaining('0/42').evaluate().length, t.takeException()), (1, null));
    await ui.look(t, 'solo-mines-hard');
  });

  testWidgets('2048: swipes and arrows move, one step back, and it is kept', (t) async {
    SharedPreferences.setMockInitialValues({'solo 2048': '{"cells": [2,2,4,8,16,32,64,128,256,512,1024,0,0,0,0,0], "score": 9000}', 'solo best 2048': 9002});
    await show(t, SoloKind.merge);
    expect(find.text('Points: 9000   Best: 9002'), findsOneWidget);
    await ui.look(t, 'solo-2048');
    await t.fling(find.text('1024'), const Offset(-200, 0), 800);
    await t.pumpAndSettle();
    expect(find.text('Points: 9004   Best: 9004'), findsOneWidget);
    expect(Merge.read((await SharedPreferences.getInstance()).getString('solo 2048'))!.score, 9004);
    await t.tap(find.byTooltip('Undo'));
    await t.pumpAndSettle();
    expect(find.textContaining('Points: 9000'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(find.byTooltip('Undo').evaluate(), isNotEmpty);
    await t.tap(find.byTooltip('New game'));
    await t.pumpAndSettle();
    expect(find.textContaining('Points: 0 '), findsOneWidget);
  });

  testWidgets('snake: a swipe starts it, it can wait, and it ends at the wall', (t) async {
    await show(t, SoloKind.snake);
    expect(find.text('Swipe to steer'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(find.text('Game over'), findsNothing);
    await t.fling(find.byType(CustomPaint).last, const Offset(0, -120), 800);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Swipe to steer'), findsNothing);
    await ui.look(t, 'solo-snake');
    await t.tap(find.byTooltip('Pause'));
    await t.pump(const Duration(seconds: 9));
    expect(find.text('Game over'), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    for (var n = 0; n < 40; n++) {
      await t.pump(const Duration(milliseconds: 190));
    }
    expect(find.text('Game over'), findsOneWidget);
    await ui.look(t, 'solo-snake-over');
    await t.tap(find.text('New game'));
    await t.pumpAndSettle();
    expect(find.text('Swipe to steer'), findsOneWidget);
  });

  testWidgets('all fit a small phone with large words, in German and dark', (t) async {
    language = Language.german;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    for (final kind in SoloKind.values) {
      await show(t, kind, size: const Size(320, 568), light: Brightness.dark);
      expect(t.takeException(), isNull, reason: kind.name);
      await ui.look(t, 'solo-small-${kind.name}');
      await t.pumpWidget(const SizedBox());
    }
  });
}
