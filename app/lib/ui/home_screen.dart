import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../state.dart';
import 'account_screen.dart';
import 'alerts_view.dart';
import 'board_view.dart';
import 'setup_screen.dart';
import 'words.dart';

/// The board and the alerts: side by side when there is room, else on tabs.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;

  void _openSetup() => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => SetupScreen(current: ref.read(configProvider).value)),
      );

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(boardProvider);
    final board = view.board;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final count = board?.alerts.length ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: Text(wide || _tab == 0 ? 'Sessions' : 'Alerts'),
        actions: [
          if (board != null && board.chatDomain.isNotEmpty)
            IconButton(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<bool>(builder: (_) => const AccountScreen())),
              tooltip: 'Chat account',
              icon: const Icon(Icons.person_outline),
            ),
          IconButton(onPressed: _openSetup, tooltip: 'Server', icon: const Icon(Icons.dns_outlined)),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            _LinkNote(view: view, onSetup: _openSetup),
            Expanded(
              child: board == null || (board.sessionsSource.pending && board.sessions.isEmpty)
                  ? Center(child: view.link == Link.connecting || board != null ? const _Waiting() : const SizedBox())
                  : wide
                      ? _sideBySide(board)
                      : _tab == 0
                          ? SessionsView(board: board)
                          : AlertsView(board: board),
            ),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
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

  Widget _sideBySide(Board board) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: SessionsView(board: board)),
          const VerticalDivider(width: 1),
          SizedBox(
            width: 380,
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
