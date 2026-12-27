import 'dart:io';

import 'package:client/chat/client.dart';
import 'package:client/chat/picture_menu.dart';
import 'package:client/emoji/data.dart' show emojiCategories;
import 'package:client/emoji/emoji.dart';
import 'package:client/games/battleships.dart';
import 'package:client/games/game.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/questions.dart';
import 'package:client/games/questions_told.dart';
import 'package:client/games/rent.dart';
import 'package:client/ui/changes_screen.dart';
import 'package:client/ui/looks.dart';
import 'package:client/words/french.dart';
import 'package:client/words/german.dart';
import 'package:client/words/platt.dart';
import 'package:client/words/tr.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxxmpp/moxxmpp.dart';

import 'fake_link.dart';
import 'ui_test.dart' as ui;

const _quoted = r'''(?:'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")''';

String _read(String literals) => [
      for (final m in RegExp(_quoted).allMatches(literals))
        m[0]!.substring(1, m[0]!.length - 1).replaceAll(r'\n', '\n').replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!),
    ].join();

void main() {
  setUp(() => language = Language.french);
  tearDown(() {
    language = null;
    untranslated.clear();
  });

  final files = [for (final f in Directory('lib').listSync(recursive: true)) if (f is File && f.path.endsWith('.dart')) f];

  test('every text has French, with the same places in it', () {
    final all = <String>{};
    for (final f in files) {
      final text = f.readAsStringSync();
      for (final m in RegExp('(?<![A-Za-z])tr\\(\\s*((?:(?:$_quoted)\\s*)+)').allMatches(text)) {
        if (!m[1]!.contains(r'${')) all.add(_read(m[1]!));
      }
      for (final m in RegExp('(?<![A-Za-z])tr\\(\\w+ \\? ($_quoted) : ($_quoted)').allMatches(text)) {
        all.addAll([_read(m[1]!), _read(m[2]!)]);
      }
    }
    expect(all.length, greaterThan(850));
    expect(all.where((t) => !inFrench.containsKey(t)), isEmpty);
    List<String> places(String t) => [for (final m in RegExp(r'\{\d\}').allMatches(t)) m[0]!]..sort();
    expect([for (final MapEntry(:key, :value) in inFrench.entries) if ('${places(key)}' != '${places(value)}') key], isEmpty);
  });

  test('Platt has the same places, nothing that is gone, and French for the rest', () {
    expect(inPlatt.keys.where((t) => !inFrench.containsKey(t)), isEmpty);
    List<String> places(String t) => [for (final m in RegExp(r'\{\d\}').allMatches(t)) m[0]!]..sort();
    expect([for (final MapEntry(:key, :value) in inPlatt.entries) if ('${places(key)}' != '${places(value)}') key], isEmpty);
    language = Language.platt;
    expect(tr('No answer'), 'Kènni Òntwòrt');
    // There may be some that nobody has said in Platt yet.
    for (final missing in inFrench.keys.where((t) => !inPlatt.containsKey(t) && places(t).isEmpty)) {
      expect(tr(missing), inFrench[missing]);
    }
    expect(untranslated, isEmpty);
  });

  test('German has all that French has, with the same places in it', () {
    expect(inGerman.keys.toSet(), inFrench.keys.toSet());
    List<String> places(String t) => [for (final m in RegExp(r'\{\d\}').allMatches(t)) m[0]!]..sort();
    expect([for (final MapEntry(:key, :value) in inGerman.entries) if ('${places(key)}' != '${places(value)}') key], isEmpty);
    language = Language.german;
    expect(tr('No answer'), 'Keine Antwort');
  });

  for (final speaks in [Language.french, Language.german]) {
    test('names of things that are kept in English are in ${speaks.name}', () {
      language = speaks;
      [
        for (final k in GameKind.values) k.title,
        for (final k in ShipKind.values) k.title,
        for (final s in RentDay.squares) tr(s.english),
        for (final a in Answer.values) a.label,
        for (final r in Repeat.values) r.label,
        for (final p in Part.values) p.title,
        for (final l in Look.values) l.title,
        for (final t in Tint.values) t.title,
        for (final s in Scene.values) s.title,
        for (final l in Lettering.values) l.title,
        for (final p in Pattern.values) p.title,
        for (final s in Shape.values) s.title,
        ...thingsToDraw.values.expand((w) => w).map(tr),
        ...emojiCategories.map(tr),
        for (final side in ['white', 'black']) for (final piece in ['pawn', 'knight', 'bishop', 'rook', 'queen', 'king']) tr('$side $piece'),
        for (final how in ['checkmate', 'stalemate', 'the board is full', 'fifty moves without a capture', 'the same position three times', 'too few pieces are left']) tr(how),
        for (final part in ['Bubbles', 'Shape', 'Background', 'Pattern', 'Font', 'Buttons and bars']) tr(part),
        for (final group in PictureLora.groups) tr(group == 'Light' ? 'Lighting' : group),
        for (final ink in ['Red', 'Yellow', 'Green', 'Blue', 'White', 'Black', 'Crop', 'Pen', 'Arrow', 'Text']) tr(ink),
      ];
      expect(untranslated, isEmpty);
    });
  }

  test('no text is written where it is shown without tr', () {
    final bare = RegExp("(?:\\bText\\(\\s*|\\b(?:tooltip|label|labelText|hintText|semanticLabel|semanticsLabel|title): )'[A-Z][a-z]+[ '…]");
    const fine = ["Text('Ana'", "Text('Aa'"];
    expect([
      for (final f in files)
        for (final m in bare.allMatches(f.readAsStringSync()))
          if (!fine.contains(m[0])) '${f.path}: ${m[0]}',
    ], isEmpty);
  });

  test('the quiz: each reads the same questions in their own language', () {
    for (final speaks in [Language.german, Language.french]) {
      language = speaks;
      for (final set in questionSets) {
        expect(trQuestion(set.title), isNot(set.title));
        for (final q in set.questions) {
          expect(trQuestion(q.ask), isNot(q.ask));
          final options = q.options.map(trQuestion);
          expect(options.toSet(), hasLength(q.options.length), reason: q.ask);
        }
      }
    }
    expect(trQuestion('Who hogs the blanket?'), 'Qui prend toute la couette\u00A0?');
    expect(trQuestion('Our own question?'), 'Our own question?');
  });

  test('messages go out in English and are read in French', () {
    final start = const GameMessage(kind: GameKind.fourInARow, id: '01020304').text();
    expect(start, startsWith('🎮 Four in a row, who dares?\n'));
    String? said(String words) => GameMessage.saidIn(words);
    expect(said(start.split('\n').first), '🎮 Puissance 4, qui joue\u00A0?');
    expect(said('🎮 Hangman: it was cat'), '🎮 Pendu: c’était cat');
    expect(said('🎮 Hangman: I got it, it\'s cat! 🎉'), '🎮 Pendu: trouvé, c’est cat\u00A0! 🎉');
    expect(said('🎮 Chess: I give up'), '🎮 Échecs: j’abandonne');
    expect(said('Chess'), null);
    expect([shownQuote('🎤 Voice message'), shownQuote('3 files'), shownQuote('Hello')], ['🎤 Message vocal', '3 fichiers', 'Hello']);
    language = Language.english;
    expect(said('🎮 Chess: I give up'), '🎮 Chess: I give up');
  });

  test('emojis are found by French words, with or without accents', () {
    expect(findEmojis('forêt').isEmpty, isFalse);
    expect(findEmojis('coeur').map((e) => e.text), contains('❤️'));
    expect(findEmojis('epouvantail'), isEmpty);
    expect(emojiName('😀'), 'visage rieur');
    language = Language.german;
    expect(findEmojis('baeren').isEmpty && findEmojis('bär').isNotEmpty, isTrue);
    expect(emojiName('😀'), 'grinsendes Gesicht');
    language = Language.english;
    expect(emojiName('😀'), 'grinning face');
  });

  testWidgets('screens in French', (t) async {
    final link = FakeLink();
    await ui.open(t, store: ui.MemoryStore(), account: ui.MemoryAccount(ui.signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    await t.pumpAndSettle();
    await ui.look(t, 'fr-chats');
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Emoji'));
    await t.pumpAndSettle();
    await ui.look(t, 'fr-emoji');
    await t.tap(find.byTooltip('Clavier').first);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Joindre'));
    await t.pumpAndSettle();
    await ui.look(t, 'fr-attach');
    GameKind.showAll = true;
    addTearDown(() => GameKind.showAll = false);
    await t.tap(find.text('Jeu'));
    await t.pumpAndSettle();
    await ui.look(t, 'fr-games');
    await ui.pickGame(t, tr('How well do you know me?'));
    expect(find.text('Notre quotidien'), findsOneWidget);
    await ui.look(t, 'fr-quiz');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Réglages'));
    await t.pumpAndSettle();
    await ui.look(t, 'fr-settings');
    await t.tap(find.text(tr('Appearance')));
    await t.pumpAndSettle();
    await t.tap(find.textContaining('(Language)'));
    await t.pumpAndSettle();
    await ui.look(t, 'fr-language');
    await t.tap(find.text('English'));
    await t.pumpAndSettle();
    // At once, where it was.
    expect((find.text('Appearance').evaluate().length, find.text('Apparence').evaluate().length), (1, 0));
    await t.pageBack();
    await t.pumpAndSettle();
    expect((find.text('Settings').evaluate().length, find.text('Réglages').evaluate().length), (1, 0));
    await ui.close(t);
  });

  for (final speaks in [Language.platt, Language.german]) {
    testWidgets('screens in ${speaks.name}', (t) async {
      language = speaks;
      final link = FakeLink();
      await ui.open(t, store: ui.MemoryStore(), account: ui.MemoryAccount(ui.signedIn), link: link);
      link.online();
      await t.pumpAndSettle();
      link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
      await t.pumpAndSettle();
      await t.tap(find.text('Ana'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip(tr('Attach')));
      await t.pumpAndSettle();
      await ui.look(t, '${speaks.code}-attach');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip(tr('Settings')));
      await t.pumpAndSettle();
      expect(find.text(tr('Settings')), findsOneWidget);
      await ui.look(t, '${speaks.code}-settings');
      expect(t.takeException(), null);
      await ui.close(t);
    });
  }
}
