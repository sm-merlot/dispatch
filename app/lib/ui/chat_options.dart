import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../chat/client.dart';
import '../chat/store.dart';
import '../push/muted.dart';
import '../xmpp/link.dart' show LinkError;

/// Android's notifications are shown by the app, which can leave them out. On
/// Apple's devices only the server could.
bool get canMute => defaultTargetPlatform == TargetPlatform.android;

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
      label: now.pinned ? 'Unpin' : 'Pin',
      act: () async => client.arrange(chat, pinned: !now.pinned),
    ),
    if (canMute && !person.isMe)
      (
        icon: now.muted ? Icons.notifications_outlined : Icons.notifications_off_outlined,
        label: now.muted ? 'Unmute' : 'Mute',
        act: () async {
          final until = now.muted ? DateTime.fromMillisecondsSinceEpoch(0) : await _askHowLong(context, person);
          if (until == null) return;
          client.arrange(chat, mutedUntil: until);
          await noteMuted(client.store);
        },
      ),
    if (person.accepted)
      (
        icon: Icons.timer_outlined,
        label: 'Disappearing messages',
        act: () async {
          if (await _askVanish(context, person, now.vanishAfter) case final time?) client.setVanishAfter(chat, time);
        },
      ),
    if (arranged) (
      icon: now.archived ? Icons.unarchive_outlined : Icons.archive_outlined,
      label: now.archived ? 'Unarchive' : 'Archive',
      act: () async => client.arrange(chat, archived: !now.archived),
    ),
  ];
}

/// '7 days'.
String vanishWords(Duration time) => switch (time) {
      Duration(inHours: 1) => '1 hour',
      Duration(inHours: < 1) => time.inMinutes < 2 ? '1 minute' : '${time.inMinutes} minutes',
      Duration(inDays: < 2) => '${time.inHours} hours',
      _ => '${time.inDays} days',
    };

Future<Duration?> _askVanish(BuildContext context, Contact person, Duration now) => showDialog<Duration>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Disappearing messages'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('New messages in this chat disappear for everyone this long after they were sent. '
                'The others need the latest Dispatch, and can still keep a copy.'),
          ),
          for (final time in const [Duration.zero, Duration(days: 1), Duration(days: 7), Duration(days: 90)])
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Icon(time == now ? Icons.radio_button_checked : Icons.radio_button_unchecked),
              selected: time == now,
              title: Text(time == Duration.zero ? 'Off' : vanishWords(time)),
              onTap: () => Navigator.of(context).pop(time),
            ),
        ],
      ),
    );

Future<DateTime?> _askHowLong(BuildContext context, Contact person) => showDialog<DateTime>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Mute ${person.title}'),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('No notifications from this chat on this device.'),
          ),
          for (final (label, until) in [
            ('8 hours', () => DateTime.now().add(const Duration(hours: 8))),
            ('1 week', () => DateTime.now().add(const Duration(days: 7))),
            ('Always', () => DateTime.utc(9999)),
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
      title: Text('Clear the chat with $title?'),
      content: Text('All messages and files in it are deleted from the server and from all your devices, starred ones too. '
          'This can\'t be undone.\n\n$title may still know what was said.'),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Clear')),
      ],
    ),
  );
  if (sure != true) return;
  try {
    await client.clearChat(chat);
  } on LinkError catch (e) {
    messenger.showSnackBar(SnackBar(
      content: Text(switch (e.message) {
        'service-unavailable' || 'feature-not-implemented' => 'Not cleared: the chat server can\'t do this yet.',
        _ => 'Can\'t tell whether the chat was cleared. Try again in a moment.',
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
