import 'package:flutter/material.dart';

import '../chat/client.dart';
import '../chat/store.dart';
import 'people_view.dart' show personWords;
import 'session_icon.dart';

/// Asks who to send [messages] on to, and does it.
Future<void> forward(BuildContext context, ChatClient client, List<ChatMessage> messages) async {
  final messenger = ScaffoldMessenger.of(context);
  final to = await Navigator.of(context, rootNavigator: true)
      .push<Contact>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => _ForwardScreen(client)));
  if (to == null) return;
  final sent = await client.forward(to.address, messages);
  messenger.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    content: Text(sent
        ? 'Forwarded to ${to.title}'
        : 'Not forwarded: this message was encrypted, and the chat with ${to.title} is not.'),
  ));
}

class _ForwardScreen extends StatefulWidget {
  const _ForwardScreen(this.client);
  final ChatClient client;

  @override
  State<_ForwardScreen> createState() => _ForwardScreenState();
}

class _ForwardScreenState extends State<_ForwardScreen> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final words = _search.trim().toLowerCase();
    final people = [
      for (final p in [...widget.client.people, widget.client.me])
        if (p.accepted && '${p.title} ${p.address}'.toLowerCase().contains(words)) p,
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return Scaffold(
      appBar: AppBar(leading: const CloseButton(), title: const Text('Forward to')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                onChanged: (text) => setState(() => _search = text),
                decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search)),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final p in people)
                    ListTile(
                      leading: PersonIcon(p, client: widget.client),
                      title: Text(p.title),
                      subtitle: Text(p.isMe || ChatClient.bots.contains(p.address) ? personWords(p) : p.address),
                      onTap: () => Navigator.of(context).pop(p),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
