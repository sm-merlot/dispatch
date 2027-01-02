import 'dart:math';

import 'package:client/games/dots.dart';
import 'package:client/games/game.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/signs.dart';
import 'package:client/games/word_duel.dart';
import 'package:client/games/word_list.dart';
import 'package:client/games/word_by_word.dart';
import 'package:client/ui/games/dots_view.dart';
import 'package:client/ui/games/duel_view.dart';
import 'package:client/ui/games/table_view.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' as ui;

void main() {
  late List<({String who, DateTime at, String body})> said;
  late StateSetter set;
  late String me;
  late GameKind kind;
  Game now() => Game.all(said).values.single;
  void say(String who, String play) => said.add((who: who, at: DateTime(2026), body: GameMessage(kind: kind, id: 'a1', move: now().moves + 1, play: play).text()));

  Future<void> show(WidgetTester t, GameKind what, String setup, {List<String> others = const ['bob', 'cat'], Size size = const Size(390, 844)}) async {
    t.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    kind = what;
    me = 'ana';
    said = [(who: 'ana', at: DateTime(2026), body: GameMessage(kind: kind, id: 'a1', rules: kind.rules, word: hideWord(setup)).text())];
    for (final who in others) {
      say(who, 'join');
    }
    await t.pumpWidget(ProviderScope(
      overrides: [wordListProvider(Letters.english).overrideWith((_) => WordList(Uint8List.fromList('CRANE\nSTONE\n'.codeUnits)))],
      child: RepaintBoundary(
        child: MaterialApp(
          theme: appTheme(const Style(), Brightness.light),
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SafeArea(
              child: StatefulBuilder(builder: (_, s) {
                set = s;
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: TableView(now(), key: ValueKey(me), me: me, nameOf: (a) => a, onPlay: now().turnOf(me) ? (move) => set(() => say(me, move)) : null),
                );
              }),
            ),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  Future<void> as(WidgetTester t, String who) async {
    set(() => me = who);
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('connect the dots: a tap draws the nearest line', (t) async {
    await show(t, GameKind.dots, 'seats=3;seed=4;size=5');
    Dots round() => now().table!.round! as Dots;
    final dice = Random(4);
    while (round().end == null) {
      await as(t, now().table!.seated[round().turn]);
      final free = [for (final (i, w) in round().lines.indexed) if (w == null) i];
      final line = free[dice.nextInt(free.length)];
      final at = t.getRect(find.byType(DotsView)), cell = at.width / 5.32, n = 5;
      final middle = line < 30 ? Offset(line % n + 0.5, (line ~/ n).toDouble()) : Offset(((line - 30) % 6).toDouble(), (line - 30) ~/ 6 + 0.5);
      // Not quite on it.
      await t.tapAt(at.topLeft + (middle + const Offset(0.16, 0.16)) * cell + const Offset(5, -4));
      await t.pumpAndSettle();
      expect(round().last, line);
      if (free.length == 22) await ui.look(t, 'dots-on');
    }
    expect(now().over, isTrue);
    await ui.look(t, 'dots-over');
  });

  testWidgets('rock, paper, scissors for a whole group', (t) async {
    await show(t, GameKind.signs, 'seats=9;seed=4', others: ['Bob', 'Cat', 'Dora', 'Emil', 'Fay', 'Gus', 'Hugo with a long name', 'Ida']);
    expect(find.text('First to 24 points wins'), findsOneWidget);
    for (final (i, who) in ['ana', 'Bob', 'Cat', 'Dora', 'Emil', 'Fay', 'Gus', 'Hugo with a long name', 'Ida'].indexed) {
      await as(t, who);
      await tap(t, find.text(const ['rock', 'paper', 'scissors'][i % 3]));
    }
    await t.pumpAndSettle();
    expect((find.text('3 points for you!').evaluate().length, find.text('Bob +3').evaluate().length), (1, 1));
    await ui.look(t, 'signs-many');
  });

  testWidgets('rock, paper, scissors: nothing shows before all have thrown', (t) async {
    await show(t, GameKind.signs, 'seats=3;seed=4;five=1;target=1');
    await tap(t, find.text('rock'));
    expect((find.textContaining('can\'t see it yet').evaluate().length, find.textContaining(': choose').evaluate().length), (1, 0));
    await as(t, 'bob');
    expect(find.textContaining('can\'t see it yet'), findsNothing);
    await tap(t, find.text('scissors'));
    await as(t, 'cat');
    await ui.look(t, 'signs-on');
    await t.tap(find.text('alien'));
    await t.pump(const Duration(milliseconds: 100));
    // Still shaking.
    expect(t.widget<Opacity>(find.ancestor(of: find.text('2 points for you!'), matching: find.byType(Opacity)).first).opacity, 0);
    await t.pumpAndSettle();
    expect(((now().table!.round! as Signs).end?.winner, find.text('2 points for you!').evaluate().length), (2, 1));
    await ui.look(t, 'signs-over');
  });

  testWidgets('word duel: typed, refused, guessed, and shown at the end', (t) async {
    await show(t, GameKind.duel, 'seats=2;seed=4;count=3', others: ['bob'], size: const Size(360, 740));
    WordDuel round() => now().table!.round! as WordDuel;
    Future<void> type(String word) async {
      for (final l in word.split('')) {
        await tap(t, find.widgetWithText(InkWell, l));
      }
      await tap(t, find.text('Guess'));
    }

    String typed() => t.widget<DuelGrid>(find.byType(DuelGrid).first).typed!;
    // Not yet, with letters missing.
    await type('ABC');
    expect((typed(), t.widget<FilledButton>(find.ancestor(of: find.text('Guess'), matching: find.bySubtype<FilledButton>())).onPressed), ('ABC  ', null));
    // A tap takes one out, and the next one goes there.
    await tap(t, find.descendant(of: find.byType(DuelGrid).first, matching: find.text('B')));
    expect(typed(), 'A C  ');
    await tap(t, find.widgetWithText(InkWell, 'B'));
    expect(typed(), 'ABC  ');
    await tap(t, find.byIcon(Icons.backspace_outlined));
    await type('XYZ');
    expect((find.text('Not in the word list: ABXYZ').evaluate().length, now().moves), (1, 1));
    for (var i = 0; i < 5; i++) {
      await tap(t, find.byIcon(Icons.backspace_outlined));
    }
    await type('CRANE');
    expect(round().guesses[0], ['CRANE']);
    await type('CRANE');
    expect(find.text('Already tried'), findsOneWidget);
    for (var i = 0; i < 5; i++) {
      await tap(t, find.byIcon(Icons.backspace_outlined));
    }
    // With real keys too.
    await t.tap(find.byType(DuelGrid).first, warnIfMissed: false);
    await t.pump();
    for (final k in [LogicalKeyboardKey.keyS, LogicalKeyboardKey.keyT, LogicalKeyboardKey.keyO, LogicalKeyboardKey.keyN, LogicalKeyboardKey.keyE, LogicalKeyboardKey.enter]) {
      await t.sendKeyEvent(k);
    }
    await t.pumpAndSettle();
    expect(round().guesses[0], ['CRANE', 'STONE']);
    say('bob', round().says('STONE'));
    await as(t, 'ana');
    await ui.look(t, 'duel-on');
    // Bob sees how close she is, but no letters of hers.
    await as(t, 'bob');
    expect([for (final g in t.widgetList<DuelGrid>(find.byType(DuelGrid))) g.letters], [true, false]);
    final word = round().word;
    set(() {
      say('bob', round().says(word));
      say('ana', round().says(word));
    });
    await t.pumpAndSettle();
    expect([find.text('It was $word').evaluate().length, round().scores], [1, [4, 5]]);
    await ui.look(t, 'duel-word');
    await tap(t, find.text('Next word'));
    expect((find.text('Word 2 of 3').evaluate().length, find.text('Guess').evaluate().length), (1, 1));
    for (var i = 0; i < 2; i++) {
      set(() {
        final next = round().word;
        say('bob', round().says(next));
        say('ana', round().says(next));
      });
      await t.pumpAndSettle();
    }
    // Six on a phone, with all keys in the room that a game has above a chat.
    await show(t, GameKind.duel, 'seats=6;seed=4', others: ['Bob', 'Cat', 'Dora with a long name', 'Emil', 'Fay']);
    expect(t.getRect(find.text('Guess')).bottom, lessThan(480));
    await ui.look(t, 'duel-six');
  });

  testWidgets('word duel: over', (t) async {
    await show(t, GameKind.duel, 'seats=2;seed=4', others: ['bob']);
    set(() {
      final round = now().table!.round! as WordDuel, word = round.word;
      say('bob', round.says(word));
      say('ana', round.says('CRANE'));
      say('ana', round.says(word));
    });
    await t.pumpAndSettle();
    expect((now().ending?.winner, find.text('Next word').evaluate().length), ('bob', 0));
  });
}
