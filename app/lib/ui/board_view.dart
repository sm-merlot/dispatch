import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../chat/client.dart';
import '../chat/peer.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import '../state.dart';
import 'chat_screen.dart';
import 'people_view.dart' show ContactRequest, PersonRow;
import 'search_field.dart';
import 'session_icon.dart';
import 'status_sheet.dart' show StateIcon, StatusSummary;
import 'unread.dart';
import 'words.dart';

const _gap = 12.0;

/// What is typed in the search field. Stays while the list is not on screen.
final searchProvider = NotifierProvider<SearchNotifier, String>(SearchNotifier.new);

/// Every word is in the name or the last message.
bool _matches(Session s, String search) {
  return _found('${s.title} ${s.name} ${s.status}', search);
}

bool _found(String where, String search) {
  final text = where.toLowerCase();
  return search.toLowerCase().split(RegExp(r'\s+')).every(text.contains);
}

/// General first, then the bots, the busy sessions, then the idle ones, then the offline
/// ones as a plain list. With room for two columns the busy ones are on the
/// left and the idle ones on the right, with General above them.
class SessionsView extends ConsumerWidget {
  const SessionsView({super.key, required this.board, this.settings});
  final Board board;

  /// The button for them, where it has no better place.
  final Widget? settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(chatProvider);
    return LayoutBuilder(builder: (context, box) {
      final two = box.maxWidth >= 2 * 308 + _gap + 2 * 16;
      return client == null
          ? _board(context, ref, null, two)
          : ListenableBuilder(listenable: client, builder: (context, _) => _board(context, ref, client, two));
    });
  }

  Widget _board(BuildContext context, WidgetRef ref, ChatClient? client, bool two) {
    final now = ref.watch(serverNowProvider);
    final open = ref.watch(openChatProvider)?.key;
    final unread = client?.unread() ?? const <String, int>{};
    SessionCard card(Session s) => SessionCard(
          session: s,
          now: now,
          selected: s.name == open,
          icon: SessionIcon(session: s, client: client, size: 36),
          unread: unread[client?.address(s.name)] ?? 0,
          onTap: board.chatDomain.isEmpty ? null : () => openChat(context, ref, AgentPeer(s)),
        );
    // In two columns the icons are in line with the cards above, and the times
    // stay clear of the next agent.
    Widget offlineRow(Session s, {double left = 16, double right = 16}) => _OfflineRow(
          s,
          now,
          padding: EdgeInsets.fromLTRB(left, 8, right, 8),
          selected: s.name == open,
          icon: SessionIcon(session: s, client: client, size: 28),
          unread: unread[client?.address(s.name)] ?? 0,
          onTap: board.chatDomain.isEmpty ? null : () => openChat(context, ref, AgentPeer(s)),
        );
    final search = ref.watch(searchProvider).trim();
    final general = board.sessions.where((s) => s.isGeneral).firstOrNull;
    final others = board.sessions.where((s) => !s.isGeneral && _matches(s, search));
    List<Session> those(SessionState state) => [...others.where((s) => s.state == state)];
    final (busy, idle, offline) = (those(SessionState.busy), those(SessionState.idle), those(SessionState.offline));
    // Not on the board, so with a row of their own.
    final arranged = client?.store.settings() ?? const {};
    final bots = [
      for (final p in client?.people ?? const <Contact>[])
        if (client!.isBot(p.address) && _found('${p.title} ${p.address}', search)) p,
    ];
    final rows = <Widget>[
      if (client != null) ...[
        for (final address in client.asking)
          if (client.isBot(address)) ContactRequest(address, client: client, margin: EdgeInsets.zero),
        for (final p in bots)
          Card(
            color: Theme.of(context).colorScheme.surfaceContainer,
            clipBehavior: Clip.antiAlias,
            child: PersonRow(
              p,
              client: client,
              settings: arranged[p.address] ?? const ChatSettings(),
              last: client.store.messages(p.address, limit: 1).firstOrNull,
              unread: unread[p.address] ?? 0,
              selected: p.address == open,
              onTap: () => ref.read(openChatProvider.notifier).open(PersonPeer(p)),
            ),
          ),
      ],
    ];
    final generalFound = general != null && _matches(general, search);
    final status = StatusSummary(
      board: board,
      onOpen: board.chatDomain.isEmpty ? null : (s) => openChat(context, ref, AgentPeer(s)),
    );
    Widget above(Widget row) => SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, _gap),
          sliver: SliverToBoxAdapter(child: row),
        );
    return Column(
      children: [
        if (board.sessions.isEmpty)
          Align(alignment: AlignmentDirectional.centerEnd, child: settings)
        else
          Padding(
            padding: EdgeInsets.fromLTRB(16, 8, two || settings == null ? 16 : 4, _gap),
            child: two
                // Both sides end at the same height, whichever needs more.
                ? IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: _gap,
                            children: [
                              Expanded(child: status),
                              // Here it leaves the two columns in line with those below.
                              Row(spacing: 4, children: [Expanded(child: SearchField(searchProvider, 'Search agents')), ?settings]),
                            ],
                          ),
                        ),
                        const SizedBox(width: _gap),
                        Expanded(child: general == null ? const SizedBox() : card(general)),
                      ],
                    ),
                  )
                : Row(spacing: 4, children: [Expanded(child: status), ?settings]),
          ),
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverToBoxAdapter(child: SourceNote(source: board.sessionsSource, now: now)),
              ),
              if (!two && board.sessions.isNotEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, _gap),
                  sliver: SliverToBoxAdapter(child: SearchField(searchProvider, 'Search agents')),
                ),
              if (search.isNotEmpty && others.isEmpty && bots.isEmpty && !generalFound)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('No agents match “$search”.', textAlign: TextAlign.center),
                  ),
                ),
              if (!two && generalFound) above(card(general)),
              for (final row in rows) above(row),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: two
                    ? SliverCrossAxisGroup(
                        slivers: [
                          SliverCrossAxisExpanded(flex: 1, sliver: _column('Active', busy, card)),
                          const SliverConstrainedCrossAxis(
                              maxExtent: _gap, sliver: SliverToBoxAdapter(child: SizedBox(width: _gap))),
                          SliverCrossAxisExpanded(flex: 1, sliver: _column('Idle', idle, card)),
                        ],
                      )
                    : _cards([...busy, ...idle], card),
              ),
              if (offline.isNotEmpty) ...[
                const SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 24, 16, 4),
                  sliver: SliverToBoxAdapter(child: _Header('Offline')),
                ),
                SliverList.builder(
                  itemCount: two ? (offline.length / 2).ceil() : offline.length,
                  itemBuilder: (_, i) => two
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: offlineRow(offline[2 * i], right: 28)),
                            Expanded(
                              child: 2 * i + 1 < offline.length
                                  ? offlineRow(offline[2 * i + 1], left: _gap / 2, right: 38)
                                  : const SizedBox(),
                            ),
                          ],
                        )
                      : offlineRow(offline[i]),
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cards(List<Session> sessions, SessionCard Function(Session) card) => SliverList.separated(
        itemCount: sessions.length,
        separatorBuilder: (_, _) => const SizedBox(height: _gap),
        itemBuilder: (_, i) => card(sessions[i]),
      );

  Widget _column(String title, List<Session> sessions, SessionCard Function(Session) card) => SliverMainAxisGroup(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
            sliver: SliverToBoxAdapter(child: _Header(title)),
          ),
          if (sessions.isEmpty) const SliverToBoxAdapter(child: Text('None')) else _cards(sessions, card),
        ],
      );
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleSmall));
}

class SessionCard extends StatelessWidget {
  const SessionCard({
    super.key,
    required this.session,
    required this.now,
    required this.icon,
    this.selected = false,
    this.unread = 0,
    this.onTap,
  });
  final Session session;
  final DateTime now;
  final Widget icon;

  /// Its chat is open.
  final bool selected;
  final int unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      color: session.isGeneral ? scheme.primaryContainer : scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: selected ? BorderSide(color: scheme.primary, width: 2) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  icon,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      session.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (unread > 0) Unread(unread),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  StateIcon(session.state),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      cardWords(session, now),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // Also when empty: all cards are the same height.
              Text(
                session.status.isEmpty ? ' ' : session.status,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: session.isGeneral ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OfflineRow extends StatelessWidget {
  const _OfflineRow(this.session, this.now, {required this.padding, required this.icon, required this.unread, required this.selected, this.onTap});
  final EdgeInsets padding;
  final bool selected;
  final Session session;
  final DateTime now;
  final Widget icon;
  final int unread;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Material(
      color: selected ? Theme.of(context).colorScheme.secondaryContainer : Colors.transparent,
      child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: padding,
        child: Row(
          children: [
            icon,
            const SizedBox(width: 12),
            Expanded(child: Text(session.title)),
            if (unread > 0) Padding(padding: const EdgeInsets.only(right: 12), child: Unread(unread)),
            if (session.since != null)
              Text(span(now.difference(session.since!)),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted)),
          ],
        ),
      ),
      ),
    );
  }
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
