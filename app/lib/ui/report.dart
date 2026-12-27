import 'package:flutter/material.dart';

import '../chat/accounts.dart';
import '../chat/client.dart';
import '../words/tr.dart';
import '../xmpp/link.dart' show LinkError;
import 'blocked_screen.dart';

/// Tells those who run the chat server about [who], with [said] when it is about
/// something they wrote: only this device can read it, so it sends it along.
/// Offers to block them too. Whether they are blocked now.
Future<bool> reportPerson(BuildContext context, ChatClient client, String who, String title, {String? said}) async {
  final messenger = ScaffoldMessenger.of(context);
  final why = await showDialog<String>(context: context, builder: (_) => _ReportDialog(title, said));
  if (why == null) return false;
  try {
    await AccountsAdmin(client).report(who, [if (why.isNotEmpty) why, if (said != null) '“$said”'].join('\n\n'));
  } on LinkError catch (e) {
    messenger.showSnackBar(SnackBar(
        content: Text(switch (e.message) {
      'service-unavailable' || 'feature-not-implemented' => tr('Your chat server doesn\'t accept reports. Tell whoever runs it, or block this person.'),
      'resource-constraint' => tr('You\'ve reached today\'s report limit. Try again tomorrow.'),
      _ => tr('Can\'t reach the chat server. Try again in a moment.'),
    })));
    return false;
  }
  messenger.showSnackBar(SnackBar(content: Text(tr('Reported. Thank you.'))));
  return context.mounted && await blockPerson(context, client, who, title);
}

class _ReportDialog extends StatefulWidget {
  const _ReportDialog(this.title, this.said);
  final String title;
  final String? said;

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  final _why = TextEditingController();

  @override
  void dispose() {
    _why.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Report {0}?', [widget.title])),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Text(widget.said == null
                  ? tr('This goes to whoever runs the chat server. {0} won\'t be told.', [widget.title])
                  : tr('Whoever runs the chat server will be able to read this message. {0} won\'t be told.', [widget.title])),
              TextField(
                controller: _why,
                maxLines: 3,
                minLines: 1,
                maxLength: 1000,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: tr('What\'s wrong? (optional)'), counterText: '', border: const OutlineInputBorder()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(_why.text.trim()), child: Text(tr('Report'))),
        ],
      );
}
