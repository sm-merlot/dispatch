import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/client.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import '../push/push.dart';
import '../words/tr.dart';

/// Asks, and then leaves the chat out on this device, with nothing to say that
/// there is one.
Future<void> hideChat(BuildContext context, WidgetRef ref, ChatClient client, Contact person) async {
  final open = ref.read(openChatProvider.notifier), push = ref.read(pushProvider.notifier);
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(tr('Hide {0} on this device?', [person.title])),
      content: Text(tr('Its messages are deleted here and new ones are not loaded. Nothing changes on your other devices.\n\nTo bring it back, hold the title “Settings” in the settings. It then starts empty.')),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Hide'))),
      ],
    ),
  );
  if (sure != true) return;
  open.close();
  client.hide(person.address);
  await push.hiddenChanged(client);
}

/// Those that are hidden here, to bring them back. Nothing if there are none.
void showHiddenChats(BuildContext context, WidgetRef ref) {
  final client = ref.read(agentChatProvider), push = ref.read(pushProvider.notifier);
  if (client == null || client.hiddenChats.isEmpty) return;
  unawaited(showDialog<void>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(tr('Hidden on this device')),
      children: [
        for (final MapEntry(key: chat, value: name) in client.hiddenChats.entries)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: Text(name),
            trailing: TextButton(
              onPressed: () {
                client.unhide(chat);
                unawaited(push.hiddenChanged(client));
                Navigator.of(context).pop();
              },
              child: Text(tr('Show')),
            ),
          ),
      ],
    ),
  ));
}
