import '../api/models.dart';
import '../chat/client.dart';
import '../chat/peer.dart';
import '../chat/store.dart';
import 'people_view.dart' show preview;

/// How long a bot shows as idle after its work: it is done, come and look.
const botIdle = Duration(minutes: 10);

/// A bot as the agents are shown: busy while it says it is writing, idle for a
/// while after that, then offline. Its name is its address.
Session botSession(ChatClient client, Contact bot) {
  final messages = client.store.messages(bot.address, limit: 10);
  final last = messages.firstOrNull;
  final busy = client.typingSince(bot.address);
  // A cleared chat still tells when it was last at work.
  final said = messages.where((m) => !m.mine).firstOrNull?.at ?? client.store.lastCleared(bot.address);
  final typed = client.typedUntil(bot.address);
  final done = said == null || typed != null && typed.isAfter(said) ? typed : said;
  final idle = done != null && DateTime.now().difference(done) < botIdle;
  return Session(
    name: bot.address,
    title: bot.title,
    state: busy != null ? SessionState.busy : idle ? SessionState.idle : SessionState.offline,
    since: busy ?? done ?? last?.at ?? client.store.clearedAt(bot.address),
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
