import '../api/models.dart';
import '../chat/client.dart';
import '../chat/peer.dart';
import '../chat/store.dart';
import 'people_view.dart' show preview;

/// A bot as the agents are shown: busy while it says it is writing, else
/// offline since its last message. Its name is its address.
Session botSession(ChatClient client, Contact bot) {
  final last = client.store.messages(bot.address, limit: 1).firstOrNull;
  final busy = client.typingSince(bot.address);
  return Session(
    name: bot.address,
    title: bot.title,
    state: busy != null ? SessionState.busy : SessionState.offline,
    since: busy ?? last?.at,
    status: last == null ? '' : preview(last),
  );
}

/// The agents on the board, and the bots, which are not on it.
List<Session> withBots(List<Session> sessions, ChatClient? client) => [
      ...sessions,
      if (client != null)
        for (final p in client.people)
          if (client.isBot(p.address)) botSession(client, p),
    ];

/// Who the chat is with. A bot is a contact, with encrypted messages.
Peer peerOf(Session session, ChatClient? client) => switch (client?.person(session.name)) {
      final bot? when client!.isBot(session.name) => PersonPeer(bot),
      _ => AgentPeer(session),
    };
