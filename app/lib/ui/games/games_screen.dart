import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../chat/client.dart';
import '../../chat/peer.dart';
import '../../chat/state.dart';
import '../../chat/store.dart';
import '../../games/game.dart';
import '../../games/play.dart';
import '../../words/tr.dart';
import '../group_screen.dart' show nameOf;
import 'cabinet_screen.dart';
import 'game_panel.dart';
import 'new_game.dart';

/// The games that go on in all chats, those that wait for the user first.
class GamesScreen extends ConsumerWidget {
  const GamesScreen({super.key, required this.client});
  final ChatClient client;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(
          title: Text(tr('Your games')),
          actions: [
            IconButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CabinetScreen(client: client))),
              tooltip: tr('Trophy cabinet'),
              icon: const Icon(Icons.emoji_events_outlined),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(onPressed: () => _alone(context, ref), icon: const Icon(Icons.add), label: Text(tr('Play alone'))),
        body: SafeArea(
          child: ListenableBuilder(
            listenable: client,
            builder: (context, _) {
              final me = client.account;
              final all = [
                for (final chat in {for (final p in [...client.people, client.me]) p.address: p}.values)
                  for (final game in runningGames(client.games(chat.address), me)) (chat: chat, game: game),
              ]..sort((a, b) => b.game.at.compareTo(a.game.at));
              if (all.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(tr('No games yet. To play with someone, open their chat and tap +.'), textAlign: TextAlign.center),
                  ),
                );
              }
              return ListView(
                // Below the button.
                padding: const EdgeInsets.only(bottom: 88),
                children: [
                  for (final (title, waits) in [(tr('Your turn'), true), (tr('Waiting for the others'), false)])
                    if (all.where((g) => g.game.turnOf(me) == waits).toList() case final some when some.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                        child: Semantics(header: true, child: Text(title, style: Theme.of(context).textTheme.titleSmall)),
                      ),
                      for (final g in some) _tile(context, ref, g.chat, g.game),
                    ],
                ],
              );
            },
          ),
        ),
      );

  /// It is kept in the chat with oneself.
  Future<void> _alone(BuildContext context, WidgetRef ref) async {
    final id = await newGame(context, client, client.account);
    if (id != null && context.mounted) _open(context, ref, client.me, id);
  }

  void _open(BuildContext context, WidgetRef ref, Contact chat, String game) {
    ref.read(openGameProvider.notifier).open(chat.address, game);
    ref.read(openChatProvider.notifier).open(PersonPeer(chat));
    Navigator.of(context).pop();
  }

  Widget _tile(BuildContext context, WidgetRef ref, Contact chat, Game game) => ListTile(
        leading: Icon(Icons.sports_esports_outlined, color: game.turnOf(client.account) ? Theme.of(context).colorScheme.primary : null),
        title: Text('${game.kind.title} · ${game.level != null ? tr('The computer') : chat.isMe ? tr('You') : chat.title}', maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(gameWords(game, client.account, (a) => nameOf(client, a)), maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Text(MaterialLocalizations.of(context).formatCompactDate(game.at.toLocal()), style: Theme.of(context).textTheme.bodySmall),
        onTap: () => _open(context, ref, chat, game.id),
      );
}
