import 'package:flutter/material.dart';

import '../api/models.dart';
import '../chat/client.dart';
import '../chat/store.dart';
import 'people_view.dart' show personWords;
import 'session_icon.dart';
import '../words/tr.dart';

/// Asks who to send [messages] on to, and does it. [from] is whose chat they
/// are in, which only an agent is told. [agents] come first [among] agents.
Future<void> forward(BuildContext context, ChatClient client, List<ChatMessage> messages,
    {required String from, List<Session> agents = const [], bool among = false}) async {
  final messenger = ScaffoldMessenger.of(context);
  final to = await choosePerson(context, client, tr('Forward to'), agents: agents, agentsFirst: among);
  if (to == null) return;
  final sent = await client.forward(to.address, messages, from: from);
  messenger.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    content: Text(sent
        ? tr('Forwarded to {0}', [to.title])
        : tr('Not forwarded: the message is encrypted, but the chat with {0} isn\'t.', [to.title])),
  ));
}

/// Asks for one of the people and groups, the note to oneself, or one of
/// [agents].
Future<Contact?> choosePerson(BuildContext context, ChatClient client, String title, {List<Session> agents = const [], bool agentsFirst = false}) =>
    Navigator.of(context, rootNavigator: true).push<Contact>(
        MaterialPageRoute(fullscreenDialog: true, builder: (_) => _ChooseScreen(client, title, agents: agents, agentsFirst: agentsFirst)));

class _ChooseScreen extends StatefulWidget {
  const _ChooseScreen(this.client, this.title, {required this.agents, required this.agentsFirst});
  final ChatClient client;
  final String title;
  final List<Session> agents;
  final bool agentsFirst;

  @override
  State<_ChooseScreen> createState() => _ChooseScreenState();
}

class _ChooseScreenState extends State<_ChooseScreen> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final words = _search.trim().toLowerCase();
    final people = [
      for (final p in [...widget.client.people, widget.client.me])
        if (p.accepted && '${p.title} ${p.address}'.toLowerCase().contains(words)) p,
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final agents = [
      for (final s in widget.agents)
        if ('${s.title} ${s.name}'.toLowerCase().contains(words)) s,
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final agentTiles = [
      for (final s in agents)
        ListTile(
          leading: SessionIcon(session: s, client: widget.client),
          title: Text(s.title),
          subtitle: Text(tr('Agent')),
          onTap: () => Navigator.of(context).pop(Contact(address: widget.client.address(s.name), name: s.title)),
        ),
    ];
    return Scaffold(
      appBar: AppBar(leading: const CloseButton(), title: Text(widget.title)),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                onChanged: (text) => setState(() => _search = text),
                decoration: InputDecoration(hintText: tr('Search'), prefixIcon: Icon(Icons.search)),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  if (widget.agentsFirst) ...agentTiles,
                  for (final p in people)
                    ListTile(
                      leading: PersonIcon(p, client: widget.client),
                      title: Text(p.title),
                      subtitle: Text(p.isMe || ChatClient.bots.contains(p.address) ? personWords(p) : p.address),
                      onTap: () => Navigator.of(context).pop(p),
                    ),
                  if (!widget.agentsFirst) ...agentTiles,
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
