import 'dart:typed_data';

import 'package:client/games/game.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/table.dart';
import 'package:client/games/word_by_word.dart';
import 'package:client/games/word_list.dart';
import 'package:client/ui/games/choices.dart';
import 'package:client/ui/games/table_view.dart';
import 'package:client/ui/games/word_view.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/theme.dart';
import 'package:client/words/tr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_test.dart' as ui;

void main() {
  tearDown(() => language = null);
  late List<({String who, DateTime at, String body})> said;
  final list = WordList(Uint8List.fromList('AT\nCAT\nCATS\nOPTED'.codeUnits));

  /// Seat 1 begins, with the tiles EUIVIAT; seat 0 has OODPTPG.
  void begin(String rules, {String? other = 'bob'}) => said = [
        (who: 'ana', at: DateTime(2026), body: GameMessage(kind: GameKind.words, id: 'a1', word: hideWord('seats=2;seed=12345$rules')).text()),
        if (other != null) (who: other, at: DateTime(2026), body: const GameMessage(kind: GameKind.words, id: 'a1', move: 1, play: 'join').text()),
      ];
  Game now() => Game.all(said).values.single;

  Future<void> show(WidgetTester t, String me, {Size size = const Size(390, 844)}) async {
    t.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
      child: ProviderScope(
        overrides: [for (final l in Letters.values) wordListProvider(l).overrideWith((_) async => list)],
        child: MaterialApp(
          theme: appTheme(const Style(), Brightness.light),
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: SafeArea(
              child: StatefulBuilder(
                builder: (_, set) => SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: TableView(
                    now(),
                    me: me,
                    nameOf: (a) => a,
                    onPlay: now().turnOf(me)
                        ? (move) => set(() => said.add((who: me, at: DateTime(2026), body: GameMessage(kind: GameKind.words, id: 'a1', move: now().moves + 1, play: move).text())))
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  Offset cell(WidgetTester t, int at) {
    final box = t.getRect(find.byType(WordBoard));
    return box.topLeft + Offset(at % 15 + 0.5, at ~/ 15 + 0.5) * (box.width / 15);
  }

  Finder tile(String letter) => find.byWidgetPredicate((w) => w is WordTile && w.letter == letter);
  Finder play() => find.byType(FilledButton);

  testWidgets('words are laid by tapping and by dragging, and checked', (t) async {
    begin('');
    await show(t, 'bob');
    const c = WordByWord.middle;
    // Tapped: the tile, then where it goes.
    await t.tap(tile('A'));
    await t.pumpAndSettle();
    await t.tapAt(cell(t, c));
    await t.pumpAndSettle();
    expect((tile('A').evaluate().length, t.widget<FilledButton>(play()).onPressed), (0, null));
    // Dragged: it is held above the finger.
    final drag = await t.startGesture(t.getCenter(tile('V')));
    await drag.moveBy(const Offset(0, -40));
    await drag.moveTo(cell(t, c + 1) + const Offset(0, 30));
    await t.pump();
    await drag.up();
    await t.pumpAndSettle();
    expect(find.textContaining('AV: 12 points'), findsOneWidget);
    await t.tap(play());
    await t.pumpAndSettle();
    expect((find.text('Not in the word list: AV').evaluate().length, now().moves), (1, 1));
    await ui.look(t, 'words-wrong');
    // Tapped on the board it comes back.
    await t.tapAt(cell(t, c + 1));
    await t.pumpAndSettle();
    await t.tap(tile('T'));
    await t.pumpAndSettle();
    await t.tapAt(cell(t, c + 1));
    await t.pumpAndSettle();
    expect(find.text('Play it, +4'), findsOneWidget);
    await ui.look(t, 'words-try');
    await t.tap(play());
    await t.pumpAndSettle();
    expect((now().moves, now().table!.round!.scores[1], now().table!.next), (2, 4, 'ana'));
    // Seven tiles again, to think ahead with; it can't be played.
    expect((find.byWidgetPredicate((w) => w is WordTile).evaluate().length, t.widget<FilledButton>(play()).onPressed), (7, null));

    // The other one sees it, and adds to it.
    await show(t, 'ana');
    expect(find.text('AT: 4 points'), findsOneWidget);
    await ui.look(t, 'words-other');
    await t.tap(find.byTooltip('Swap tiles'));
    await t.pumpAndSettle();
    await t.tap(tile('O').first);
    await t.tap(tile('G'));
    await t.pumpAndSettle();
    await t.tap(find.text('Swap 2'));
    await t.pumpAndSettle();
    expect((now().moves, find.text('Swapped 2').evaluate().length), (3, 1));
  });

  testWidgets('any word goes when nothing is checked, and passing asks first', (t) async {
    begin(';check=0');
    await show(t, 'bob', size: const Size(320, 568));
    for (final (i, letter) in ['V', 'U'].indexed) {
      // Upwards, where the page would scroll too.
      await t.ensureVisible(find.byTooltip('Pass'));
      await t.pumpAndSettle();
      final drag = await t.startGesture(t.getCenter(tile(letter)));
      for (var n = 0; n < 8; n++) {
        await drag.moveBy(const Offset(0, -8));
      }
      await drag.moveTo(cell(t, WordByWord.middle + i) + const Offset(0, 30));
      await drag.up();
      await t.pumpAndSettle();
    }
    await t.ensureVisible(play());
    await t.tap(play());
    await t.pumpAndSettle();
    expect(now().moves, 2);
    await show(t, 'ana', size: const Size(320, 568));
    await t.ensureVisible(find.byTooltip('Pass'));
    await t.tap(find.byTooltip('Pass'));
    await t.pumpAndSettle();
    await t.tap(find.text('Pass'));
    await t.pumpAndSettle();
    expect((now().moves, now().table!.next), (3, 'bob'));
  });

  testWidgets('who comes sees the rules, and sits down', (t) async {
    begin(';words=1;check=0;bonus=0', other: null);
    language = Language.french;
    await show(t, 'bob');
    expect(find.textContaining('Mots français'), findsOneWidget);
    await ui.look(t, 'words-lobby');
    await t.tap(find.text('Rejoindre'));
    await t.pumpAndSettle();
    expect((now().table!.seated.length, find.byType(WordBoard).evaluate().length), (2, 1));
    await ui.look(t, 'words-french');
  });

  testWidgets('the rules are chosen', (t) async {
    Setup? chosen;
    t.view
      ..physicalSize = const Size(780, 1688)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(
        theme: appTheme(const Style(), Brightness.light),
        debugShowCheckedModeBanner: false,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen = (await showDialog<ChosenRules>(context: context, builder: (_) => const RulesDialog(GameKind.words, group: true)))?.setup,
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.tap(find.text('3'));
    await t.tap(find.text('French'));
    await t.tap(find.text('Any word goes'));
    await t.pumpAndSettle();
    await ui.look(t, 'words-rules');
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect((chosen!.seats, chosen!.choices.toString()), (3, '{words: 1, check: 0, bonus: 1}'));
  });
}
