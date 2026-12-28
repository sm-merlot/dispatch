import 'package:client/chat/client.dart';
import 'package:client/chat/picture_menu.dart';
import 'package:client/ui/picture_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Says of the LoRA what it is told to.
class _Bot extends Fake implements ChatClient {
  final asked = <(String, String, LoraPlace)>[];
  String text = 'Looking';
  bool answers = true, over = false, added = false;

  @override
  bool showsHiddenLoras(String chat) => true;
  @override
  PictureMenu pictureMenu(String chat) => PictureMenu(adding: [for (final a in asked) (id: a.$1, text: text, over: over, added: added)]);
  @override
  Future<bool> addLora(String chat, String id, String link, LoraPlace place) async {
    asked.add((id, link, place));
    return answers;
  }

  @override
  Future<bool> askPictureMenu(String chat, {String order = 'menu', Duration patience = const Duration(seconds: 10)}) async => answers;
}

void main() {
  testWidgets('a LoRA is added and followed until it is there', (t) async {
    final bot = _Bot();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(context: context, builder: (_) => LoraDialog(null, client: bot, chat: 'images', groups: const {'Film'})),
            child: const Text('Open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Link on Civitai'), 'https://civitai.com/models/12');
    await t.enterText(find.widgetWithText(TextField, 'Name'), 'Dusk');
    await t.tap(find.widgetWithText(ChoiceChip, 'Film'));
    await t.ensureVisible(find.text('Sensitive'));
    await t.tap(find.text('Sensitive'));
    Future<void> add() async {
      await t.tap(find.text('Add'));
      await t.pump();
      await t.pump();
    }

    // Without an answer it may have it all the same: the next try is the same one.
    bot.answers = false;
    await add();
    expect(find.text('Not added: the bot isn\'t answering.'), findsOneWidget);
    bot.answers = true;
    await add();
    expect(bot.asked[0].$1, bot.asked[1].$1);
    expect(bot.asked[1].$2, 'https://civitai.com/models/12');
    expect(bot.asked[1].$3.toJson(), {'title': 'Dusk', 'group': 'Film', 'hidden': true});
    expect(find.textContaining('Looking'), findsOneWidget);
    bot.text = 'Downloading for krea: 40%';
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(find.textContaining('40%'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
    // It didn't work, and what was written is still there.
    bot
      ..text = 'Not added. No.'
      ..over = true;
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(find.text('Not added. No.'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Dusk'), findsOneWidget);
    // Once more, as a new one.
    bot
      ..asked.clear()
      ..text = 'Looking'
      ..over = false;
    await add();
    bot
      ..text = 'Added a LoRA, for krea.'
      ..over = bot.added = true;
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    expect(find.byType(LoraDialog), findsNothing);
    // Closed on its way, nothing is asked any more.
    bot
      ..over = bot.added = false
      ..asked.clear();
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Link on Civitai'), 'https://civitai.com/models/12');
    await add();
    await t.tap(find.text('Close'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(LoraDialog), findsNothing);
  });
}
