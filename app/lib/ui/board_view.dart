import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import '../state.dart';
import 'chat_screen.dart';
import 'session_icon.dart';
import 'status_sheet.dart' show StateIcon;
import 'words.dart';

const _gap = 12.0;

/// What is typed in the search field. Stays while the list is not on screen.
class SearchNotifier extends Notifier<String> {
  @override
  String build() => '';
  void set(String text) => state = text;
}

final searchProvider = NotifierProvider<SearchNotifier, String>(SearchNotifier.new);

/// Every word is in the name or the last message.
bool _matches(Session s, String search) {
  final text = '${s.title} ${s.name} ${s.status}'.toLowerCase();
  return search.toLowerCase().split(RegExp(r'\s+')).every(text.contains);
}

int _columns(double width) => (width / 340).floor().clamp(1, 4);

/// How wide a session's card is in a list this wide.
double cardWidth(double list) {
  final width = list - 2 * 16;
  final columns = _columns(width);
  return (width - (columns - 1) * _gap) / columns;
}

/// General first, then the busy sessions, then the idle ones, then the offline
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
    final open = ref.watch(openSessionProvider)?.name;
    final unread = client?.store.unread() ?? const <String, int>{};
    SessionCard card(Session s) => SessionCard(
          session: s,
          now: now,
          selected: s.name == open,
          icon: SessionIcon(session: s, client: client, size: 36),
          unread: unread[client?.address(s.name)] ?? 0,
          onTap: board.chatDomain.isEmpty ? null : () => openChat(context, ref, s),
        );
    final search = ref.watch(searchProvider).trim();
    final sessions = board.sessions.where((s) => _matches(s, search));
    final general = sessions.where((s) => s.isGeneral).firstOrNull;
    final others = sessions.where((s) => !s.isGeneral);
    Iterable<Session> those(SessionState state) => others.where((s) => s.state == state);
    final cards = [?general, ...those(SessionState.busy), ...those(SessionState.idle)];
    final offline = [...those(SessionState.offline)];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverToBoxAdapter(child: SourceNote(source: board.sessionsSource, now: now)),
        ),
        if (board.sessions.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, _gap),
            sliver: SliverLayoutBuilder(
              builder: (context, box) => SliverToBoxAdapter(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SizedBox(width: cardWidth(box.crossAxisExtent + 2 * 16), child: const _Search()),
                ),
              ),
            ),
          ),
        if (search.isNotEmpty && sessions.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text('No agents match “$search”.', textAlign: TextAlign.center),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverLayoutBuilder(builder: (context, box) {
            // Cards of a row share a height, and grow with the text size.
            final columns = _columns(box.crossAxisExtent);
            final rows = (cards.length / columns).ceil();
            return SliverList.separated(
              itemCount: rows,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (_, row) => IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: _gap,
                  children: [
                    for (var c = 0; c < columns; c++)
                      Expanded(
                        child: row * columns + c < cards.length
                            ? card(cards[row * columns + c])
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
              selected: offline[i].name == open,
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

class _Search extends ConsumerStatefulWidget {
  const _Search();

  @override
  ConsumerState<_Search> createState() => _SearchState();
}

class _SearchState extends ConsumerState<_Search> {
  late final _text = TextEditingController(text: ref.read(searchProvider));

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _clear() {
    _text.clear();
    ref.read(searchProvider.notifier).set('');
  }

  @override
  Widget build(BuildContext context) {
    final empty = ref.watch(searchProvider).isEmpty;
    return TextField(
      controller: _text,
      onChanged: ref.read(searchProvider.notifier).set,
      onTapOutside: (_) => FocusScope.of(context).unfocus(),
      textInputAction: TextInputAction.search,
      autocorrect: false,
      decoration: InputDecoration(
        hintText: 'Search agents',
        isDense: true,
        filled: true,
        fillColor: Theme.of(context).colorScheme.surfaceContainer,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
        prefixIcon: const Icon(Icons.search),
        suffixIcon: empty ? null : IconButton(onPressed: _clear, tooltip: 'Clear', icon: const Icon(Icons.close)),
      ),
    );
  }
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
    final packUp = packUpWords(session, now);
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
                    child: Text(session.title, style: theme.textTheme.titleMedium),
                  ),
                  if (unread > 0) _Unread(unread),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  StateIcon(session.state),
                  const SizedBox(width: 6),
                  Expanded(child: Text(stateWords(session, now), style: theme.textTheme.bodyMedium)),
                ],
              ),
              if (packUp != null) Text(packUp, style: theme.textTheme.bodyMedium),
              if (session.status.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  session.status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: session.isGeneral ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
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
  const _OfflineRow(this.session, this.now, {required this.icon, required this.unread, required this.selected, this.onTap});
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
