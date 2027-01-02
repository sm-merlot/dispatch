import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../calls/calls.dart';
import '../../chat/client.dart';
import '../../chat/peer.dart';
import '../../chat/state.dart';
import '../../games/game.dart';
import '../../games/invite.dart';
import '../../games/play.dart';
import '../../games/result.dart';
import '../../words/tr.dart';
import '../fast/live.dart';
import 'game_panel.dart';
import 'new_game.dart';

/// The app's navigator. A call is shown outside of it, and a game inside.
final appNavigator = GlobalKey<NavigatorState>();

/// A game that the other one asks for in a call: an [invite] to a room, or one
/// with turns.
class AskedGame {
  const AskedGame(this.id, this.title, {this.invite});
  final String id, title;
  final Invite? invite;
}

/// What was asked last in the chat of this [call], since it began. It is a
/// message as any other, so older apps can ask too.
AskedGame? askedIn(Calls calls, ChatClient client, Call call) {
  final since = call.since;
  if (since == null || call.isOver || call.locked || calls.inGame || call.chat == client.account) return null;
  for (final m in client.store.messages(call.chat, limit: 20)) {
    if (m.at.isBefore(since)) return null;
    if (m.retracted) continue;
    final AskedGame asked;
    if (Invite.parse(m.body) case final invite?) {
      if (client.hasClosed(call.chat, invite, m)) continue;
      asked = AskedGame(invite.room, invite.kind.title, invite: invite);
    } else if (GameMessage.parse(m.body) case final game? when game.move == null && !game.over) {
      final now = client.games(call.chat)[game.id];
      if (now == null || now.over || now.moves > 0) continue;
      asked = AskedGame(game.id, game.kind.title);
    } else {
      continue;
    }
    // Who asked for another one meanwhile doesn't wait for this one.
    return m.mine || calls.answered.contains(asked.id) ? null : asked;
  }
  return null;
}

void _openTurns(WidgetRef ref, Calls calls, ChatClient client, String chat, String id) {
  final person = client.person(chat);
  if (person == null) return;
  calls.plays(id, true);
  appNavigator.currentState?.popUntil((r) => r.isFirst);
  ref.read(openGameProvider.notifier).open(chat, id);
  ref.read(openChatProvider.notifier).open(PersonPeer(person));
}

/// Says yes to it.
void joinAsked(WidgetRef ref, Calls calls, ChatClient client, Call call, AskedGame asked) {
  final invite = asked.invite;
  if (invite == null) return _openTurns(ref, calls, client, call.chat, asked.id);
  calls.answered.add(asked.id);
  ref.read(liveGameProvider).open(LiveGame(client, call.chat, invite));
}

/// Asks which game to play with the other one. False when it is none after all.
Future<bool> playInCall(WidgetRef ref, Calls calls, ChatClient client, Call call) async {
  final context = appNavigator.currentContext;
  if (context == null) return false;
  var chosen = false;
  final id = await newGame(context, client, call.chat, onChosen: () => chosen = true);
  if (id != null && appNavigator.currentContext != null) {
    _openTurns(ref, calls, client, call.chat, id);
  }
  return chosen;
}

/// "Play that?", over the call or below its bar.
class AskedCard extends StatelessWidget {
  const AskedCard(this.asked, {super.key, required this.onPlay, required this.onNo});
  final AskedGame asked;
  final VoidCallback onPlay, onNo;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Card(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(tr('Play {0}?', [asked.title]), style: Theme.of(context).textTheme.titleMedium)),
                TextButton(onPressed: onNo, child: Text(tr('Not now'))),
                FilledButton(onPressed: onPlay, child: Text(tr('Join'))),
              ],
            ),
          ),
        ),
      );
}
