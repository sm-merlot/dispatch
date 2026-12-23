import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import '../state.dart';
import 'chat_screen.dart';
import 'session_icon.dart';
import 'theme.dart';
import 'words.dart';

/// General on a large card, the running sessions below it, then the offline
/// ones as a plain list.
class SessionsView extends ConsumerWidget {
  const SessionsView({super.key, required this.board});
  final Board board;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(chatProvider);
    return client == null
        ? _board(context, ref, null)
        : ListenableBuilder(listenable: client, builder: (context, _) => _board(context, ref, client));
  }

  Widget _board(BuildContext context, WidgetRef ref, ChatClient? client) {
    final now = ref.watch(serverNowProvider);
    final unread = client?.store.unread() ?? const <String, int>{};
    SessionCard card(Session s, {bool large = false}) => SessionCard(
          session: s,
          now: now,
          large: large,
          icon: SessionIcon(session: s, client: client, size: large ? 48 : 36),
          unread: unread[client?.address(s.name)] ?? 0,
          onTap: board.chatDomain.isEmpty ? null : () => openChat(context, ref, s),
        );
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
            if (general != null) card(general, large: true),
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
                            ? card(running[row * columns + c])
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
            itemBuilder: (_, i) => _OfflineRow(
              offline[i],
              now,
              icon: SessionIcon(session: offline[i], client: client, size: 28),
              unread: unread[client?.address(offline[i].name)] ?? 0,
              onTap: board.chatDomain.isEmpty ? null : () => openChat(context, ref, offline[i]),
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class SessionCard extends StatelessWidget {
  const SessionCard({
    super.key,
    required this.session,
    required this.now,
    required this.icon,
    this.large = false,
    this.unread = 0,
    this.onTap,
  });
  final Session session;
  final DateTime now;
  final Widget icon;
  final bool large;
  final int unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final packUp = packUpWords(session, now);
    return Card(
      color: large ? scheme.primaryContainer : scheme.surfaceContainer,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(large ? 20 : 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  icon,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(session.title, style: large ? theme.textTheme.headlineSmall : theme.textTheme.titleMedium),
                  ),
                  if (unread > 0) _Unread(unread),
                ],
              ),
              const SizedBox(height: 8),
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
      ),
    );
  }
}

class _Unread extends StatelessWidget {
  const _Unread(this.count);
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
        label: count == 1 ? '1 unread message' : '$count unread messages',
        excludeSemantics: true,
        child: Badge.count(
          count: count,
          backgroundColor: Theme.of(context).colorScheme.primary,
          textColor: Theme.of(context).colorScheme.onPrimary,
        ),
      );
}

class _OfflineRow extends StatelessWidget {
  const _OfflineRow(this.session, this.now, {required this.icon, required this.unread, this.onTap});
  final Session session;
  final DateTime now;
  final Widget icon;
  final int unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            icon,
            const SizedBox(width: 12),
            Expanded(child: Text(session.title)),
            if (unread > 0) Padding(padding: const EdgeInsets.only(right: 12), child: _Unread(unread)),
            if (session.since != null)
              Text(span(now.difference(session.since!)),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted)),
          ],
        ),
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
