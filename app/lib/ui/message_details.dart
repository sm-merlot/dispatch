import 'package:flutter/material.dart';

import '../chat/client.dart';
import '../chat/store.dart';
import '../words/tr.dart';
import 'group_screen.dart';
import 'session_icon.dart';

/// Whom a message in a group reached, and who read it.
Future<void> showDetails(BuildContext context, ChatClient client, String chat, ChatMessage message) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 480),
      // It goes on while this is open.
      builder: (context) => ListenableBuilder(listenable: client, builder: (context, _) => _Details(client, chat, message)),
    );

class _Details extends StatelessWidget {
  const _Details(this.client, this.chat, this.message);
  final ChatClient client;
  final String chat;
  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    final style = Theme.of(context).textTheme;
    final saw = client.store.whoSaw(chat, message.at);
    final all = [...?client.othersIn(chat)]..sort((a, b) => nameOf(client, a).toLowerCase().compareTo(nameOf(client, b).toLowerCase()));
    final read = [for (final a in all) if (saw[a]?.read != null) a];
    final got = [for (final a in all) if (saw[a] != null && saw[a]!.read == null) a];
    final rest = [for (final a in all) if (saw[a] == null) a];

    String time(DateTime at) {
      final here = at.toLocal();
      final clock = words.formatTimeOfDay(TimeOfDay.fromDateTime(here), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
      return DateUtils.isSameDay(here, DateTime.now()) ? clock : '${words.formatShortMonthDay(here)}, $clock';
    }

    Widget person(String a, [String? when]) => ListTile(
          leading: PersonIcon(client.person(a) ?? Contact(address: a), client: client, size: 36),
          title: Text(nameOf(client, a)),
          subtitle: when == null ? null : Text(when),
        );
    Widget head(IconData icon, String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Row(spacing: 8, children: [Icon(icon, size: 18), Expanded(child: Text(text, style: style.titleSmall))]),
        );

    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          if (read.isNotEmpty) ...[
            head(Icons.done_all, tr('Read by {0}', ['${read.length}/${all.length}'])),
            for (final a in read)
              person(
                a,
                [
                  '${tr('Read')} ${time(saw[a]!.read!)}',
                  if (saw[a]!.got case final at? when at != saw[a]!.read) '${tr('Delivered')} ${time(at)}',
                ].join(' · '),
              ),
          ],
          if (got.isNotEmpty) ...[
            head(Icons.done_all, tr('Delivered to {0}', ['${got.length}/${all.length}'])),
            for (final a in got) person(a, '${tr('Delivered')} ${time(saw[a]!.got!)}'),
          ],
          if (rest.isNotEmpty) ...[
            head(Icons.schedule, tr('Not known yet')),
            for (final a in rest) person(a),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Text(tr('They may be offline, have an older version of Dispatch, or have read receipts off.'), style: style.bodySmall),
            ),
          ],
        ],
      ),
    );
  }
}
