import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import '../push/push.dart' show tabProvider;
import '../state.dart';
import 'bots.dart';
import 'chat_screen.dart';
import 'dressed_row.dart';
import 'looks.dart';
import 'people_view.dart' show ContactRequest;
import 'search_field.dart';
import 'session_icon.dart';
import 'status_sheet.dart' show StateIcon, StatusSummary;
import 'unread.dart';
import 'words.dart';
import '../words/tr.dart';

const _gap = 12.0;

/// How wide the list has to be for two columns.
const twoColumns = 2 * 308 + _gap + 2 * 16;

/// How faint those are that can't be picked, while others are.
const _notToPick = 0.4;

/// What is typed in the search field. Stays while the list is not on screen.
final searchProvider = NotifierProvider<SearchNotifier, String>(SearchNotifier.new);

/// The agents picked in the list, by name, to wrap up together. None: a tap
/// opens the chat. Another tab ends it.
final pickedProvider = NotifierProvider<PickedNotifier, Set<String>>(PickedNotifier.new);

class PickedNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(tabProvider);
    return const {};
  }

  void set(Set<String> names) => state = names;
  void clear() => state = const {};
}

/// Every word is in the name, the last message or what it said when it closed.
bool _matches(Session s, String search) {
  final text = '${s.title} ${s.name} ${s.status} ${s.closingNote ?? ''}'.toLowerCase();
  return search.toLowerCase().split(RegExp(r'\s+')).every(text.contains);
}

/// General first, then the busy sessions, then the idle ones, then the offline
/// ones as a plain list, the last to close on top. The bots are among them.
/// With room for two columns the busy ones are on the left and the idle ones on
/// the right, with General above them.
class SessionsView extends ConsumerWidget {
  const SessionsView({super.key, required this.board, this.settings});
  final Board board;

  /// The button for them, where it has no better place.
  final Widget? settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(chatProvider);
    return LayoutBuilder(builder: (context, box) {
      final two = box.maxWidth >= twoColumns;
      return client == null
          ? _board(context, ref, null, two)
          : ListenableBuilder(listenable: client, builder: (context, _) => _board(context, ref, client, two));
    });
  }

  Widget _board(BuildContext context, WidgetRef ref, ChatClient? client, bool two) {
    final now = ref.watch(serverNowProvider);
    final open = ref.watch(openChatProvider)?.key;
    final unread = client?.unread() ?? const <String, int>{};
    final can = {if (board.canWrapUp) for (final s in board.sessions) if (s.canBeWrappedUp) s.name};
    final picked = ref.watch(pickedProvider).intersection(can);
    // From those shown as picked: one that closed meanwhile is out for good.
    void toggle(String name) {
      final now = ref.read(pickedProvider).intersection(can);
      ref.read(pickedProvider.notifier).set(now.contains(name) ? now.difference({name}) : {...now, name});
    }

    VoidCallback? onTap(Session s) => picked.isNotEmpty
        ? (can.contains(s.name) ? () => toggle(s.name) : null)
        : board.chatDomain.isEmpty
            ? null
            : () => openChat(context, ref, peerOf(s, client));
    final styles = ref.watch(lookProvider.select((l) => l.value?.chats)) ?? const {};
    Widget card(Session s) => DressedRow(
        style: styles[s.name],
        child: SessionCard(
          dressed: styles.containsKey(s.name),
          session: s,
          now: now,
          selected: s.name == open,
          icon: SessionIcon(session: s, client: client, size: 36),
          unread: unread[client?.address(s.name)] ?? 0,
          picked: picked.isEmpty ? null : picked.contains(s.name),
          onTap: onTap(s),
          onPick: can.contains(s.name) ? () => toggle(s.name) : null,
        ));
    // In two columns the icons are in line with the cards above, and the times
    // stay clear of the next agent.
    Widget offlineRow(Session s, {double left = 16, double right = 16}) => Opacity(
        opacity: picked.isEmpty ? 1 : _notToPick,
        child: DressedRow(style: styles[s.name], child: _OfflineRow(
          s,
          now,
          padding: EdgeInsets.fromLTRB(left, 8, right, 8),
          selected: s.name == open,
          icon: SessionIcon(session: s, client: client, size: 28),
          unread: unread[client?.address(s.name)] ?? 0,
          onTap: onTap(s),
        )));
    final search = ref.watch(searchProvider).trim();
    final general = board.sessions.where((s) => s.isGeneral).firstOrNull;
    final all = withBots(board.sessions, client);
    final others = all.where((s) => !s.isGeneral && _matches(s, search));
    List<Session> those(SessionState state) => inState(others, state);
    final (busy, idle, offline) = (those(SessionState.busy), those(SessionState.idle), those(SessionState.offline));
    final generalFound = general != null && _matches(general, search);
    final summary = StatusSummary(
      board: board,
      sessions: all,
      onOpen: board.chatDomain.isEmpty ? null : (s) => openChat(context, ref, peerOf(s, client)),
    );
    // In its place, at its size: the list must not move under the finger.
    final status = picked.isEmpty
        ? summary
        : Stack(children: [
            Visibility(visible: false, maintainSize: true, maintainAnimation: true, maintainState: true, child: summary),
            Positioned.fill(child: _PickedBar([for (final s in board.sessions) if (picked.contains(s.name)) s])),
          ]);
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
                              Row(spacing: 4, children: [Expanded(child: SearchField(searchProvider, tr('Search agents'))), ?settings]),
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
                  sliver: SliverToBoxAdapter(child: SearchField(searchProvider, tr('Search agents'))),
                ),
              if (search.isNotEmpty && others.isEmpty && !generalFound)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(tr('No agents match “{0}”.', [search]), textAlign: TextAlign.center),
                  ),
                ),
              if (client != null)
                for (final address in client.asking)
                  if (client.isBot(address)) above(ContactRequest(address, client: client, margin: EdgeInsets.zero)),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: two
                    ? SliverCrossAxisGroup(
                        slivers: [
                          SliverCrossAxisExpanded(flex: 1, sliver: _column(tr('Active'), busy, card)),
                          const SliverConstrainedCrossAxis(
                              maxExtent: _gap, sliver: SliverToBoxAdapter(child: SizedBox(width: _gap))),
                          SliverCrossAxisExpanded(flex: 1, sliver: _column(tr('Idle'), idle, card)),
                        ],
                      )
                    : _cards([if (generalFound) general, ...busy, ...idle], card),
              ),
              if (offline.isNotEmpty) ...[
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(16, 24, 16, 4),
                  sliver: SliverToBoxAdapter(child: _Header(tr('Offline'))),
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

  Widget _cards(List<Session> sessions, Widget Function(Session) card) => SliverList.separated(
        itemCount: sessions.length,
        separatorBuilder: (_, _) => const SizedBox(height: _gap),
        itemBuilder: (_, i) => card(sessions[i]),
      );

  Widget _column(String title, List<Session> sessions, Widget Function(Session) card) => SliverMainAxisGroup(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
            sliver: SliverToBoxAdapter(child: _Header(title)),
          ),
          if (sessions.isEmpty) SliverToBoxAdapter(child: Text(tr('None'))) else _cards(sessions, card),
        ],
      );
}

/// How many are picked, and what to do with them.
class _PickedBar extends ConsumerWidget {
  const _PickedBar(this.agents);
  final List<Session> agents;

  Future<void> _wrapUp(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final server = ref.read(configProvider).value;
    if (server == null) return;
    final ask = ref.read(wrapUpProvider);
    ref.read(pickedProvider.notifier).clear();
    final asked = await Future.wait([for (final s in agents) ask(server, s.name).then((why) => (s, why))]);
    if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(wrapUpWords(asked))));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(
        children: [
          IconButton(
            onPressed: ref.read(pickedProvider.notifier).clear,
            tooltip: tr('Stop selecting'),
            icon: const Icon(Icons.close),
          ),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(tr('{0} selected', [agents.length]),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
          FilledButton(onPressed: () => unawaited(_wrapUp(context, ref)), child: Text(tr('Wrap up'))),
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
    this.dressed = false,
    this.unread = 0,
    this.picked,
    this.onTap,
    this.onPick,
  });
  final Session session;
  final DateTime now;
  final Widget icon;

  /// Its chat is open.
  final bool selected;

  /// The background of its own theme is behind it.
  final bool dressed;
  final int unread;

  /// Whether it is among the picked ones; null while none are.
  final bool? picked;
  final VoidCallback? onTap;

  /// Null when it can't be picked.
  final VoidCallback? onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final card = Card(
      color: picked ?? false ? scheme.secondaryContainer : dressed ? Colors.transparent : scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: selected ? BorderSide(color: scheme.primary, width: 2) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onPick,
        onSecondaryTap: onPick,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (picked ?? false)
                    SizedBox.square(dimension: 36, child: Icon(Icons.check_circle, size: 32, color: scheme.primary))
                  else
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
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return card;
    return Semantics(selected: picked, child: onPick == null ? Opacity(opacity: _notToPick, child: card) : card);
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
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(session.title),
                  if (session.closingNote case final note?)
                    Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted)),
                ],
              ),
            ),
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
      child: Notice(at == null ? '$error.' : tr('{0}. This is from {1} ago.', [error, span(now.difference(at))])),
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
