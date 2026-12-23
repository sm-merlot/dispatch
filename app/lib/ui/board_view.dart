import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../state.dart';
import 'theme.dart';
import 'words.dart';

/// General on a large card, the running sessions below it, then the offline
/// ones as a plain list.
class SessionsView extends ConsumerWidget {
  const SessionsView({super.key, required this.board});
  final Board board;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(serverNowProvider);
    final general = board.sessions.where((s) => s.isGeneral).firstOrNull;
    final others = board.sessions.where((s) => !s.isGeneral);
    final running = [...others.where((s) => s.state != SessionState.offline)];
    final offline = [...others.where((s) => s.state == SessionState.offline)];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverList.list(children: [
            SourceNote(source: board.sessionsSource, now: now),
            if (general != null) SessionCard(session: general, now: now, large: true),
            if (board.usage.isNotEmpty) _Usage(board.usage),
          ]),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          sliver: SliverLayoutBuilder(builder: (context, box) {
            // Cards of a row share a height, and grow with the text size.
            final columns = (box.crossAxisExtent / 340).floor().clamp(1, 4);
            final rows = (running.length / columns).ceil();
            return SliverList.separated(
              itemCount: rows,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (_, row) => IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    for (var c = 0; c < columns; c++)
                      Expanded(
                        child: row * columns + c < running.length
                            ? SessionCard(session: running[row * columns + c], now: now)
                            : const SizedBox(),
                      ),
                  ],
                ),
              ),
            );
          }),
        ),
        if (offline.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
              child: Semantics(
                header: true,
                child: Text('Offline', style: Theme.of(context).textTheme.titleSmall),
              ),
            ),
          ),
          SliverList.builder(
            itemCount: offline.length,
            itemBuilder: (_, i) => _OfflineRow(offline[i], now),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class SessionCard extends StatelessWidget {
  const SessionCard({super.key, required this.session, required this.now, this.large = false});
  final Session session;
  final DateTime now;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final packUp = packUpWords(session, now);
    return Card(
      color: large ? scheme.primaryContainer : scheme.surfaceContainer,
      child: Padding(
        padding: EdgeInsets.all(large ? 20 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(session.title, style: large ? theme.textTheme.headlineSmall : theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Row(
              children: [
                Icon(
                  // A shape as well as a colour for each state.
                  switch (session.state) {
                    SessionState.busy => Icons.circle,
                    SessionState.idle => Icons.pause_circle_filled,
                    SessionState.offline => Icons.circle_outlined,
                  },
                  size: 14,
                  color: stateColor(context, session.state),
                ),
                const SizedBox(width: 6),
                Expanded(child: Text(stateWords(session, now), style: theme.textTheme.bodyMedium)),
              ],
            ),
            if (packUp != null) Text(packUp, style: theme.textTheme.bodyMedium),
            if (session.status.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                session.status,
                maxLines: large ? 4 : 2,
                overflow: TextOverflow.ellipsis,
                style: (large ? theme.textTheme.bodyLarge : theme.textTheme.bodyMedium)
                    ?.copyWith(color: large ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _OfflineRow extends StatelessWidget {
  const _OfflineRow(this.session, this.now);
  final Session session;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(child: Text(session.title)),
          if (session.since != null)
            Text(span(now.difference(session.since!)),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted)),
        ],
      ),
    );
  }
}

class _Usage extends StatelessWidget {
  const _Usage(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
        child: Text(
          text.replaceAll('🤖 ', ''),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
}

/// Shown when the server can't read this part of the board: what follows is
/// the last it knew.
class SourceNote extends StatelessWidget {
  const SourceNote({super.key, required this.source, required this.now});
  final Source source;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final error = source.error;
    if (error == null) return const SizedBox.shrink();
    final at = source.at;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Notice(at == null ? '$error.' : '$error. This is from ${span(now.difference(at))} ago.'),
    );
  }
}

/// A line of bad news across the top of what it is about.
class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.action});
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            Expanded(child: Text(text, style: TextStyle(color: scheme.onErrorContainer))),
            ?action,
          ],
        ),
      ),
    );
  }
}
