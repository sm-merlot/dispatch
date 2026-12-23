import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../chat/state.dart';
import '../push/push.dart';
import '../state.dart';
import 'account_screen.dart';
import 'alerts_view.dart';
import 'board_view.dart';
import 'chat_screen.dart';
import 'notifications_screen.dart';
import 'setup_screen.dart';
import 'status_sheet.dart';
import 'words.dart';

/// Room for a chat beside the list: a tablet or a Mac, not a phone on its side.
bool _roomy(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.width >= 720 && size.height >= 500;
}

/// Of the alerts beside the sessions.
const _alertsWidth = 380.0;

/// The list, and the open chat: beside it when there is room, else on a page
/// over it. Resizing the window moves the chat from one to the other.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    ref.listen(pushProvider, (_, _) {}); // keeps it going
    final open = ref.watch(openSessionProvider);
    final roomy = _roomy(context);
    return NavigatorPopHandler(
      onPopWithResult: (_) => _navigator.currentState?.maybePop(),
      child: Navigator(
        key: _navigator,
        pages: [
          const MaterialPage(key: ValueKey('list'), child: _ListPage()),
          if (open != null && !roomy)
            MaterialPage(key: ValueKey(open.name), name: open.name, child: ChatScreen(session: open)),
        ],
        // Back from the chat. When the window grew, the chat is still open.
        onDidRemovePage: (page) {
          if (!roomy && ref.read(openSessionProvider)?.name == page.name) {
            ref.read(openSessionProvider.notifier).close();
          }
        },
      ),
    );
  }
}

class _ListPage extends ConsumerWidget {
  const _ListPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = _roomy(context) ? ref.watch(openSessionProvider) : null;
    final width = MediaQuery.sizeOf(context).width;
    final close = ref.read(openSessionProvider.notifier).close;
    return PopScope(
      canPop: open == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) close();
      },
      child: Material(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: open == null ? width : (width * 0.4).clamp(300, 380),
              child: MediaQuery.removePadding(
                context: context,
                removeRight: open != null,
                child: _Lists(besideChat: open != null),
              ),
            ),
            if (open != null) ...[
              const VerticalDivider(width: 1),
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeLeft: true,
                  // Its own messages at the bottom, not on the list too.
                  child: ScaffoldMessenger(
                    child: ChatScreen(key: ValueKey(open.name), session: open, onClose: close),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The board and the alerts: side by side when there is room, else on tabs.
class _Lists extends ConsumerStatefulWidget {
  const _Lists({required this.besideChat});
  final bool besideChat;

  @override
  ConsumerState<_Lists> createState() => _ListsState();
}

class _ListsState extends ConsumerState<_Lists> {
  void _openSetup() => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => SetupScreen(current: ref.read(configProvider).value)),
      );

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(boardProvider);
    final tab = ref.watch(tabProvider);
    final board = view.board;
    final wide = !widget.besideChat && MediaQuery.sizeOf(context).width >= 900;
    final count = board?.alerts.length ?? 0;
    final sessions = wide || tab == 0;
    return Scaffold(
      appBar: sessions ? null : AppBar(title: const Text('Alerts'), actions: [_settings(board)]),
      body: SafeArea(
        child: Column(
          children: [
            if (sessions) _top(board, wide),
            _LinkNote(view: view, onSetup: _openSetup),
            Expanded(
              child: board == null || (board.sessionsSource.pending && board.sessions.isEmpty)
                  ? Center(child: view.link == Link.connecting || board != null ? const _Waiting() : const SizedBox())
                  : wide
                      ? _sideBySide(board)
                      : tab == 0
                          ? SessionsView(board: board)
                          : AlertsView(board: board),
            ),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: ref.read(tabProvider.notifier).show,
              destinations: [
                const NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Sessions'),
                NavigationDestination(
                  icon: Badge.count(count: count, isLabelVisible: count > 0, child: const Icon(Icons.notifications_outlined)),
                  label: 'Alerts',
                ),
              ],
            ),
    );
  }

  /// In place of a title: how the sessions are doing, and the settings.
  Widget _top(Board? board, bool wide) => AnnotatedRegion(
        value: Theme.of(context).brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: LayoutBuilder(
          builder: (context, box) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 4),
            child: Row(
              spacing: 4,
              children: [
                Expanded(
                  child: board == null || board.sessions.isEmpty
                      ? const SizedBox()
                      : Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: SizedBox(
                            width: cardWidth(wide ? box.maxWidth - _alertsWidth - 1 : box.maxWidth),
                            child: StatusSummary(
                              board: board,
                              onOpen: board.chatDomain.isEmpty ? null : (s) => openChat(context, ref, s),
                            ),
                          ),
                        ),
                ),
                _settings(board),
              ],
            ),
          ),
        ),
      );

  Widget _settings(Board? board) => MenuAnchor(
      menuChildren: [
        if (board != null && board.chatDomain.isNotEmpty)
          MenuItemButton(
            leadingIcon: const Icon(Icons.person_outline),
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute<bool>(builder: (_) => const AccountScreen())),
            child: const Text('Chat account'),
          ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.notifications_outlined),
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => const NotificationsScreen())),
          child: const Text('Notifications'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.dns_outlined),
          onPressed: _openSetup,
          child: const Text('Server'),
        ),
      ],
      builder: (_, menu, _) => IconButton(
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        tooltip: 'Settings',
        icon: const Icon(Icons.settings_outlined),
      ),
    );

  Widget _sideBySide(Board board) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: SessionsView(board: board)),
          const VerticalDivider(width: 1),
          SizedBox(
            width: _alertsWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Semantics(
                    header: true,
                    child: Text(board.alerts.isEmpty ? 'Alerts' : 'Alerts (${board.alerts.length})',
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                ),
                Expanded(child: AlertsView(board: board)),
              ],
            ),
          ),
        ],
      );
}

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) => const CircularProgressIndicator(semanticsLabel: 'Connecting');
}

/// Says when what is on screen has stopped being live.
class _LinkNote extends ConsumerWidget {
  const _LinkNote({required this.view, required this.onSetup});
  final BoardView view;
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (String text, String label, VoidCallback act)? note = switch (view.link) {
      Link.live || Link.connecting => null,
      Link.wrongToken => ('The server no longer accepts this token.', 'Change', onSetup),
      Link.lost => (
          view.receivedAt == null
              ? 'Can\'t reach the server.'
              : 'Not connected. This is from '
                  '${span(ref.watch(serverNowProvider).difference(view.receivedAt!.add(view.skew)))} ago.',
          'Try now',
          () => ref.read(boardProvider.notifier).reconnect(),
        ),
    };
    if (note == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Notice(note.$1, action: TextButton(onPressed: note.$3, child: Text(note.$2))),
    );
  }
}
