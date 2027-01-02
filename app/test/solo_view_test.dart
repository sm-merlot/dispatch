import 'dart:io';
import 'dart:math';
import 'dart:ui' show instantiateImageCodec;

import 'package:client/chat/client.dart';
import 'package:client/chat/store.dart';
import 'package:client/games/daily.dart';
import 'package:client/ui/games/duel_view.dart';
import 'package:client/games/duel_words.dart';
import 'package:client/games/game.dart' show Level;
import 'package:client/games/invite.dart';
import 'package:client/games/merge.dart';
import 'package:client/games/mines.dart';
import 'package:client/games/secret.dart';
import 'package:client/games/snake.dart';
import 'package:client/games/solitaire.dart';
import 'package:client/games/solo_result.dart';
import 'package:client/games/sudoku.dart';
import 'package:client/games/word_by_word.dart';
import 'package:client/games/word_duel.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/solo/mines_screen.dart';
import 'package:client/ui/solo/result_picture.dart';
import 'package:client/ui/solo/solo.dart';
import 'package:client/ui/solo/sudoku_screen.dart';
import 'package:client/ui/theme.dart';
import 'package:client/omemo/files.dart' show fileName;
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
      child: ProviderScope(child: MaterialApp(debugShowCheckedModeBanner: false, theme: appTheme(const Style(), light), home: kind == SoloKind.sudoku ? SudokuScreen(client: client, make: (w) async => Sudoku.fresh(w.level, day: w.day).text) : kind.screen(client))),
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
    // The keys have the same shape in both languages, and the grid is in the middle.
    (Rect, Rect, Rect, double) places() => (t.getRect(find.text('M')), t.getRect(find.bySemanticsLabel('Erase')), t.getRect(find.widgetWithText(FilledButton, 'Guess')), t.getCenter(find.byType(DuelGrid)).dx);
    final english = places();
    await t.tap(find.text('French'));
    await t.pumpAndSettle();
    expect(find.text('A'), findsOneWidget);
    expect(places(), english);
    expect(english.$4, moreOrLessEquals(t.getCenter(find.byType(Scaffold).last).dx, epsilon: 1));
    await ui.look(t, 'solo-daily-french');
    await t.tap(find.text('English'));
    await t.pumpAndSettle();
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
    // The picture is drawn for real.
    await t.runAsync(() async {
      await t.tap(find.text('Me (You)'));
      for (var i = 0; i < 100 && client.store.messages(client.account).length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await t.pump(const Duration(milliseconds: 100));
      }
    });
    await t.pumpAndSettle();
    final [picture, said] = client.store.messages(client.account);
    expect((said.body, fileName(picture.body)), ('Daily word ${now.day}: 2/6\nsolo: daily', 'result.png'));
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

  testWidgets('2048 knows an old code', (t) async {
    SharedPreferences.setMockInitialValues({});
    await secret.load();
    addTearDown(() => secret.value = false);
    expect([for (final k in FastKind.values) if (k.offered) k.id], ['kitchen', 'party']);
    await show(t, SoloKind.merge);
    final board = find.byType(Swipes);
    Future<void> enter({int taps = 2}) async {
      for (final way in [Way.up, ...Secret.code]) {
        await t.drag(board, switch (way) { Way.up => const Offset(0, -90), Way.down => const Offset(0, 90), Way.left => const Offset(-90, 0), Way.right => const Offset(90, 0) });
        await t.pump();
      }
      for (var i = 0; i < taps; i++) {
        await t.tap(board);
        await t.pump(const Duration(milliseconds: 60));
      }
      await t.pumpAndSettle();
    }

    // Tapped once, and then on with the game.
    await enter(taps: 1);
    await t.drag(board, const Offset(90, 0));
    await t.tap(board);
    await t.pump();
    expect(secret.value, false);
    await enter();
    expect((secret.value, FastKind.values.every((k) => k.offered)), (true, true));
    expect(find.text('Dust-up and Studs up are back'), findsOneWidget);
    secret.value = false;
    await secret.load();
    expect(secret.value, true);
    await enter();
    expect(secret.value, false);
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

  testWidgets('solitaire: taps and drags, back, and the end by itself', (t) async {
    SharedPreferences.setMockInitialValues({'solo solitaire': '{"draws":1,"stock":[24],"waste":[],"foundations":[12,11,13,13],"columns":[[12],[],[],[],[],[],[]],"shut":[0,0,0,0,0,0,0]}'});
    await show(t, SoloKind.solitaire);
    await t.tap(find.bySemanticsLabel('Draw a card'));
    await t.pumpAndSettle();
    // The queen of hearts goes onto the king, and back again.
    await t.drag(find.bySemanticsLabel('The Queen of hearts'), t.getCenter(find.bySemanticsLabel('The King of spades')) - t.getCenter(find.bySemanticsLabel('The Queen of hearts')));
    await t.pumpAndSettle();
    expect(Solitaire.read((await SharedPreferences.getInstance()).getString('solo solitaire'))!.columns[0], [12, 24]);
    await t.tap(find.byTooltip('Undo'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('The Queen of hearts'));
    await t.pumpAndSettle();
    expect(Solitaire.read((await SharedPreferences.getInstance()).getString('solo solitaire'))!.foundations[1], 12);
    await t.tap(find.byTooltip('New game'));
    await t.pumpAndSettle();
    await t.tap(find.text('New game, turn three cards'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Draw a card'));
    await t.pumpAndSettle();
    await ui.look(t, 'solo-solitaire');
    expect(Solitaire.read((await SharedPreferences.getInstance()).getString('solo solitaire'))!.waste.length, 3);
  });

  testWidgets('solitaire: the rest goes up by itself', (t) async {
    SharedPreferences.setMockInitialValues({'solo solitaire': '{"draws":1,"stock":[],"waste":[],"foundations":[12,11,13,13],"columns":[[12,24],[25],[],[],[],[],[]],"shut":[0,0,0,0,0,0,0]}'});
    await show(t, SoloKind.solitaire);
    await t.tap(find.text('Finish'));
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect((find.text('All cards are up!').evaluate().length, find.text('Games won: 1').evaluate().length), (1, 1));
  });

  testWidgets('sudoku: the one of the day, with notes, to the end', (t) async {
    await show(t, SoloKind.sudoku);
    final game = Sudoku.fresh(Level.medium, day: Daily.dayOf(DateTime.now()));
    Finder cell(int c) => find.byKey(ValueKey(('cell', c)));
    final open = [for (var c = 0; c < 81; c++) if (game.given[c] == 0) c];
    Future<void> press(int n) async {
      await t.tap(find.widgetWithText(FilledButton, '$n'));
      await t.pump();
    }

    await t.tap(cell(open.first));
    await t.pump();
    await t.tap(find.text('Notes'));
    await t.pump();
    await press(1);
    await press(9);
    await t.tap(find.text('Notes'));
    await t.pump();
    await t.tap(cell(open[1]));
    await t.pump();
    await press(game.solution[open[1]]);
    await t.pump(const Duration(seconds: 2));
    await ui.look(t, 'solo-sudoku');
    Sudoku kept(SharedPreferences p) => Sudoku.read(p.getString('solo sudoku daily'))!;
    expect(kept(await SharedPreferences.getInstance()).notes[open.first], 1 << 1 | 1 << 9);
    for (final c in [open.first, ...open.skip(2)]) {
      await t.tap(cell(c));
      await t.pump();
      await press(game.solution[c]);
    }
    expect(find.textContaining('Solved in'), findsOneWidget);
    await ui.look(t, 'solo-sudoku-done');
    await t.pumpAndSettle();
  });

  testWidgets('pictures of the results', (t) async {
    final daily = Daily.read(Letters.english, null, DateTime.utc(2027, 1, 2)), words = duelWords(Letters.english);
    final mixed = words.where((w) => w != daily.word && WordDuel.marks(daily.word, w).toSet().length == 3).take(3);
    final lost = Mines(Level.medium, random: Random(3))..tap(0);
    lost
      ..flag(lost.mines.first)
      ..tap(lost.mines.last);
    final snake = Snake(random: Random(1));
    for (var i = 0; i < 4; i++) {
      snake.step();
    }
    final sudoku = Sudoku.fresh(Level.easy, day: 7);
    for (var c = 0; c < 81; c++) {
      if (sudoku.given[c] == 0) sudoku.put(c, sudoku.solution[c]);
    }
    if (ui.shots != null) await ui.fonts(t);
    await t.runAsync(() async {
      for (final (name, picture) in [
        ('daily', ResultPicture.daily(Daily(Letters.english, daily.day, guesses: [...mixed, daily.word]))),
        ('2048', ResultPicture.merge(Merge.read('{"cells": [2,2,4,8,16,32,64,128,256,512,1024,2048,0,4096,2,0], "score": 9000}')!)),
        ('snake', ResultPicture.snake(snake)),
        ('mines', ResultPicture.mines(lost)),
        ('sudoku', ResultPicture.sudoku(sudoku)),
        ('solitaire', ResultPicture.solitaire()),
      ]) {
        final png = await picture.png('Roboto');
        final image = (await (await instantiateImageCodec(png)).getNextFrame()).image;
        expect((name, image.width > 400, image.height > 300, png.length < 300000), (name, true, true, true));
        if (ui.shots case final to?) await File('$to/result-$name.png').writeAsBytes(png);
      }
    });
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

  test('a shared result says which game it was', () {
    SoloResult? of(String body) => SoloResult.parse(body);
    final mines = of('💣 Minesweeper, Hard: 1:20\nsolo: mines, level: hard')!;
    expect((mines.text, mines.game, mines.level), ('💣 Minesweeper, Hard: 1:20', 'mines', Level.hard));
    final daily = of('Daily word 8: 3/6\n🟩🟨\n🟩🟩\nsolo: daily')!;
    expect((daily.text, daily.game, daily.level), ('Daily word 8: 3/6\n🟩🟨\n🟩🟩', 'daily', null));
    for (final no in ['solo: mines', 'We go solo: mines', 'x\nsolo: mines\nmore', 'x\nsolo: two words']) {
      expect(of(no), isNull, reason: no);
    }
    expect(SoloResult.lineOf('sudoku', Level.easy), 'solo: sudoku, level: easy');
  });

  testWidgets('from a shared result to the same game', (t) async {
    await show(t, SoloKind.snake);
    for (final (body, level) in [('💣 Minesweeper, Hard: 1:20\nsolo: mines, level: hard', Level.hard), ('💣 Minesweeper, Easy: 💥\nsolo: mines, level: easy', Level.easy)]) {
      await t.pumpWidget(MaterialApp(key: UniqueKey(), theme: appTheme(const Style(), Brightness.light), home: Scaffold(body: SoloCard(SoloResult.parse(body)!, client: client, color: Colors.black))));
      await t.tap(find.text('Play it yourself'));
      await t.pumpAndSettle();
      expect(t.widget<MinesScreen>(find.byType(MinesScreen)).level, level);
      expect(find.textContaining('/${Mines(level).count}'), findsOneWidget);
    }
    // One that this app doesn't know yet.
    await t.pumpWidget(MaterialApp(key: UniqueKey(), home: Scaffold(body: SoloCard(SoloResult.parse('Chess puzzle: done\nsolo: puzzle')!, client: client, color: Colors.black))));
    expect((find.text('Chess puzzle: done').evaluate().length, find.byType(TextButton).evaluate().length), (1, 0));
  });
}
