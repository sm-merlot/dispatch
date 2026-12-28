import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import '../state.dart';
import 'board_view.dart';
import 'bots.dart';
import 'theme.dart';
import 'words.dart';

String _name(SessionState s) => switch (s) {
      SessionState.busy => 'busy',
      SessionState.idle => 'idle',
      SessionState.offline => 'off',
    };

class StateIcon extends StatelessWidget {
  const StateIcon(this.state, {super.key});
  final SessionState state;

  @override
  Widget build(BuildContext context) => Icon(
        // A shape as well as a colour for each state.
        switch (state) {
          SessionState.busy => Icons.circle,
          SessionState.idle => Icons.pause_circle_filled,
          SessionState.offline => Icons.circle_outlined,
        },
        size: 14,
        color: stateColor(context, state),
      );
}

/// How many sessions are busy, idle and off, and Claude's usage. Opens the
/// list of them all.
class StatusSummary extends StatelessWidget {
  const StatusSummary({super.key, required this.board, required this.sessions, required this.onOpen});
  final Board board;

  /// Those on the board, and the bots.
  final List<Session> sessions;

  /// Opens a session's chat; null when there are no chats.
  final void Function(Session)? onOpen;

  Future<void> _show(BuildContext context) async {
    final session = await showModalBottomSheet<Session>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => StatusSheet(canOpen: onOpen != null),
    );
    if (session != null && context.mounted) onOpen?.call(session);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainer,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _show(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Wrap(
                spacing: 14,
                children: [
                  for (final state in SessionState.values)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 5,
                      children: [
                        StateIcon(state),
                        Text('${sessions.where((s) => s.state == state).length} ${_name(state)}'),
                      ],
                    ),
                ],
              ),
              if (board.usage.isNotEmpty)
                Text(
                  board.usage.replaceAll('🤖 ', ''),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every session at a glance, by state, with how long it has been in it.
/// Stays live while it is open. Gives back the session that was tapped.
class StatusSheet extends ConsumerWidget {
  const StatusSheet({super.key, required this.canOpen});
  final bool canOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(agentChatProvider);
    return client == null
        ? _sheet(context, ref, null)
        : ListenableBuilder(listenable: client, builder: (context, _) => _sheet(context, ref, client));
  }

  Widget _sheet(BuildContext context, WidgetRef ref, ChatClient? client) {
    final board = ref.watch(boardProvider).board;
    if (board == null) return const SizedBox.shrink();
    final now = ref.watch(serverNowProvider);
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SourceNote(source: board.sessionsSource, now: now),
          for (final state in SessionState.values)
            if (inState(withBots(board.sessions, client), state) case final sessions when sessions.isNotEmpty) ...[
              Semantics(
                header: true,
                child: Text('${sessions.length} ${_name(state)}', style: theme.textTheme.titleSmall),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 12),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final s in sessions)
                      ActionChip(
                        avatar: StateIcon(state),
                        label: Text.rich(TextSpan(text: s.title, children: [
                          if (s.since != null)
                            TextSpan(
                              text: '  ${shortSpan(now.difference(s.since!))}',
                              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                            ),
                        ])),
                        onPressed: canOpen ? () => Navigator.of(context).pop(s) : null,
                      ),
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }
}
