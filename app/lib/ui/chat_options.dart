import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../chat/client.dart';
import '../chat/store.dart';
import '../push/muted.dart';
import '../xmpp/link.dart' show LinkError;
import '../words/tr.dart';

/// Android's and Windows' notifications are shown by the app, which can leave
/// them out. On Apple's devices only the server could.
bool get canMute => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.windows;

typedef ChatOption = ({IconData icon, String label, Future<void> Function() act});

/// What can be done with a chat in the list: pin, mute, archive.
List<ChatOption> chatOptions(BuildContext context, ChatClient client, Contact person) {
  final chat = person.address;
  final now = client.store.settings()[chat] ?? const ChatSettings();
  // The agents are not pinned or archived.
  final arranged = !client.isBot(chat);
  return [
    if (arranged) (
      icon: now.pinned ? Icons.push_pin : Icons.push_pin_outlined,
      label: now.pinned ? tr('Unpin') : tr('Pin'),
      act: () async => client.arrange(chat, pinned: !now.pinned),
    ),
    if (canMute && !person.isMe)
      (
        icon: now.muted ? Icons.notifications_outlined : Icons.notifications_off_outlined,
        label: now.muted ? tr('Unmute') : tr('Mute'),
        act: () async {
          final until = now.muted ? DateTime.fromMillisecondsSinceEpoch(0) : await _askHowLong(context, person);
          if (until == null) return;
          client.arrange(chat, mutedUntil: until);
          await noteMuted(client.account, client.store);
        },
      ),
    if (arranged) (
      icon: now.archived ? Icons.unarchive_outlined : Icons.archive_outlined,
      label: now.archived ? tr('Unarchive') : tr('Archive'),
      act: () async => client.arrange(chat, archived: !now.archived),
    ),
  ];
}

Future<DateTime?> _askHowLong(BuildContext context, Contact person) => showDialog<DateTime>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(tr('Mute {0}', [person.title])),
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(tr('On this device only')),
          ),
          for (final (label, until) in [
            (tr('8 hours'), () => DateTime.now().add(const Duration(hours: 8))),
            (tr('1 week'), () => DateTime.now().add(const Duration(days: 7))),
            (tr('Always'), () => DateTime.utc(9999)),
          ])
            SimpleDialogOption(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              onPressed: () => Navigator.of(context).pop(until()),
              child: Text(label),
            ),
        ],
      ),
    );

/// Asks, and then empties the chat on the server and on all devices.
Future<void> clearChat(BuildContext context, ChatClient client, String chat, String title) async {
  final messenger = ScaffoldMessenger.of(context);
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr('Clear the chat with {0}?', [title])),
      content: Text(tr('This deletes all messages and files, starred ones too, from the server and all your devices. It can\'t be undone.\n\n{0} may still remember what was said.', [title])),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Clear'))),
      ],
    ),
  );
  if (sure != true) return;
  try {
    await client.clearChat(chat);
  } on LinkError catch (e) {
    messenger.showSnackBar(SnackBar(
      content: Text(switch (e.message) {
        'service-unavailable' || 'feature-not-implemented' => tr('Not cleared: the chat server can\'t do this yet.'),
        _ => tr('The chat may not have been cleared. Try again in a moment.'),
      }),
    ));
  }
}

/// The options from the bottom, for a long press on a chat.
Future<void> showChatOptions(BuildContext context, ChatClient client, Contact person) async {
  final options = chatOptions(context, client, person);
  final chosen = await showModalBottomSheet<ChatOption>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final o in options)
            ListTile(leading: Icon(o.icon), title: Text(o.label), onTap: () => Navigator.of(context).pop(o)),
        ],
      ),
    ),
  );
  await chosen?.act();
}
