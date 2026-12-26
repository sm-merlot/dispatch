import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../state.dart';
import 'board_view.dart';
import 'theme.dart';
import 'words.dart';
import '../words/tr.dart';

/// What is firing now, worst first.
class AlertsView extends ConsumerWidget {
  const AlertsView({super.key, required this.board});
  final Board board;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(serverNowProvider);
    final source = board.alertsSource;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        SourceNote(source: source, now: now),
        for (final a in board.alerts)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: _AlertCard(a, now, key: ValueKey(a.id))),
        // "Nothing is firing" only when that was really read.
        if (board.alerts.isEmpty && source.error == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Text(
              source.pending ? tr('Reading the alerts…') : tr('Nothing is firing.'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
      ],
    );
  }
}

/// A tap copies the alert's name, to ask a session about it.
class _AlertCard extends StatefulWidget {
  const _AlertCard(this.alert, this.now, {super.key});
  final Alert alert;
  final DateTime now;

  @override
  State<_AlertCard> createState() => _AlertCardState();
}

class _AlertCardState extends State<_AlertCard> {
  bool _open = false;

  Future<void> _copy() async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: widget.alert.name));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('Copied {0}', [widget.alert.name]))));
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.alert;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final details = a.description.isNotEmpty && a.description != a.summary;
    final facts = [
      a.severity == 'none' ? tr('No severity') : a.severity[0].toUpperCase() + a.severity.substring(1),
      if (a.since != null) tr('for {0}', [span(widget.now.difference(a.since!))]),
      if (a.namespace.isNotEmpty) tr('in {0}', [a.namespace]),
    ];
    return Card(
      color: theme.colorScheme.surfaceContainer,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _copy,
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
                    if (details && _open) ...[
                      const SizedBox(height: 8),
                      SelectableText(a.description, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                    ],
                  ],
                ),
              ),
              if (details)
                IconButton(
                  onPressed: () => setState(() => _open = !_open),
                  tooltip: _open ? tr('Hide details') : tr('Show details'),
                  icon: Icon(_open ? Icons.expand_less : Icons.expand_more, color: muted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
