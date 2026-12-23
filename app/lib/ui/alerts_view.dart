import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../state.dart';
import 'board_view.dart';
import 'chat_screen.dart';
import 'theme.dart';
import 'words.dart';

/// What is firing now, worst first.
class AlertsView extends ConsumerWidget {
  const AlertsView({super.key, required this.board});
  final Board board;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(serverNowProvider);
    final source = board.alertsSource;
    // Who to ask about an alert.
    final helpers = [
      if (board.chatDomain.isNotEmpty)
        for (final name in ['general', 'home']) ...board.sessions.where((s) => s.name == name),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        SourceNote(source: source, now: now),
        for (final a in board.alerts)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _AlertCard(
              a,
              now,
              key: ValueKey(a.id),
              helpers: helpers,
              onAsk: (s) => openChat(context, ref, s, draft: _question(a)),
            ),
          ),
        // "Nothing is firing" only when that was really read.
        if (board.alerts.isEmpty && source.error == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Text(
              source.pending ? 'Reading the alerts…' : 'Nothing is firing.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
      ],
    );
  }
}

/// The start of a message about an alert, to be finished by hand.
String _question(Alert a) => [
      'About the alert ${a.name}',
      if (a.namespace.isNotEmpty) ' in ${a.namespace}',
      if (a.summary.isNotEmpty) ' (${a.summary})',
      ': ',
    ].join();

class _AlertCard extends StatefulWidget {
  const _AlertCard(this.alert, this.now, {super.key, required this.helpers, required this.onAsk});
  final Alert alert;
  final DateTime now;
  final List<Session> helpers;
  final void Function(Session) onAsk;

  @override
  State<_AlertCard> createState() => _AlertCardState();
}

class _AlertCardState extends State<_AlertCard> {
  bool _open = false;

  Future<void> _copy() async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: widget.alert.name));
    messenger.showSnackBar(SnackBar(content: Text('Copied ${widget.alert.name}')));
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.alert;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final details = a.description.isNotEmpty && a.description != a.summary;
    final facts = [
      a.severity == 'none' ? 'No severity' : a.severity[0].toUpperCase() + a.severity.substring(1),
      if (a.since != null) 'for ${span(widget.now.difference(a.since!))}',
      if (a.namespace.isNotEmpty) 'in ${a.namespace}',
    ];
    return Card(
      color: theme.colorScheme.surfaceContainer,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                a.severity == 'critical' ? Icons.error : Icons.warning_amber_rounded,
                color: severityColor(context, a.severity),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(a.name, style: theme.textTheme.titleMedium),
                    Text(facts.join(' '), style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                    if (a.summary.isNotEmpty) ...[const SizedBox(height: 6), Text(a.summary)],
                    if (_open) ...[
                      if (details) ...[
                        const SizedBox(height: 8),
                        SelectableText(a.description, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                      ],
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          for (final s in widget.helpers)
                            FilledButton.tonal(onPressed: () => widget.onAsk(s), child: Text('Ask ${s.title}')),
                          OutlinedButton.icon(
                            onPressed: _copy,
                            icon: const Icon(Icons.copy, size: 18),
                            label: const Text('Copy name'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Icon(_open ? Icons.expand_less : Icons.expand_more,
                  color: muted, semanticLabel: _open ? 'Show less' : 'Show more'),
            ],
          ),
        ),
      ),
    );
  }
}
