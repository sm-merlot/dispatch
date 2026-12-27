import 'package:flutter/material.dart';

import '../chat/client.dart';
import '../xmpp/link.dart' show LinkError;
import '../words/tr.dart';

/// What to say when the server didn't do it.
String _why(LinkError e) => switch (e.message) {
      'service-unavailable' || 'feature-not-implemented' => tr('Your chat server can\'t block people.'),
      _ => tr('Can\'t reach the chat server. Try again in a moment.'),
    };

/// Asks, and then blocks. Whether it was done.
Future<bool> blockPerson(BuildContext context, ChatClient client, String address, String title) async {
  final messenger = ScaffoldMessenger.of(context);
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Block {0}?', [title])),
      content: Text(tr('{0} won\'t be able to message or call you, or ask to be your contact. They won\'t be told.\n\nYou\'ll still see each other in shared groups. You can unblock them in Settings.', [address])),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Block'))),
      ],
    ),
  );
  if (sure != true) return false;
  try {
    await client.block(address);
    return true;
  } on LinkError catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(_why(e))));
    return false;
  }
}

/// Who is blocked, to let them write again.
class BlockedScreen extends StatefulWidget {
  const BlockedScreen(this.client, {super.key});
  final ChatClient client;

  @override
  State<BlockedScreen> createState() => _BlockedScreenState();
}

class _BlockedScreenState extends State<BlockedScreen> {
  List<String>? _blocked;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final blocked = await widget.client.blocked();
      if (!mounted) return;
      setState(() {
        _blocked = blocked;
        _error = null;
      });
    } on LinkError catch (e) {
      if (mounted) setState(() => _error = _why(e));
    }
  }

  Future<void> _unblock(String address) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.client.unblock(address);
      await _load();
    } on LinkError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_why(e))));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Blocked contacts'))),
        body: switch ((_blocked, _error)) {
          (final blocked?, _) when blocked.isNotEmpty => ListView(
              children: [
                for (final b in blocked)
                  ListTile(title: Text(b), trailing: TextButton(onPressed: () => _unblock(b), child: Text(tr('Unblock')))),
              ],
            ),
          (null, null) => const Center(child: CircularProgressIndicator()),
          (_, final error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error ?? tr('Nobody is blocked.'), textAlign: TextAlign.center),
                    if (error != null) TextButton(onPressed: _load, child: Text(tr('Try again'))),
                  ],
                ),
              ),
            ),
        },
      );
}
