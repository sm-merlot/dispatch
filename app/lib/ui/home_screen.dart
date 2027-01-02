import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/models.dart';
import '../chat/client.dart';
import '../chat/peer.dart';
import '../chat/state.dart';
import '../computer.dart';
import '../location/live.dart';
import '../push/push.dart';
import '../share/share.dart';
import '../state.dart';
import 'accounts.dart';
import 'alerts_view.dart';
import 'board_view.dart';
import 'chat_screen.dart';
import 'emoji_panel.dart';
import 'looks.dart';
import 'patience.dart';
import 'group_screen.dart';
import 'history_asks.dart';
import 'host_window.dart';
import 'reminders_screen.dart';
import 'people_view.dart';
import 'settings_screen.dart';
import 'setup_screen.dart';
import '../games/play.dart';
import 'games/game_panel.dart';
import 'steps_view.dart';
import 'share_screen.dart';
import 'theme.dart';
import 'words.dart';
import '../tailnet.dart';
import '../words/tr.dart';

bool _roomy(BuildContext context) => roomy(MediaQuery.sizeOf(context));

/// Of the bar on the left, where there is room for one.
const _barWidth = 80.0;

/// The list, and the open chat: beside it when there is room, else on a page
/// over it. Resizing the window moves the chat from one to the other.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _navigator = GlobalKey<NavigatorState>();
  bool _choosing = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(frontProvider, (_, _) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      // The lists and the chat are pages; settings, dialogs and menus are not.
      _navigator.currentState?.popUntil((route) => route.settings is Page);
    });
    // The details are those of the open chat.
    ref.listenManual(openChatProvider, (_, open) {
      final watched = ref.read(watchedProvider);
      if (watched == null) return;
      final show = ref.read(watchedProvider.notifier);
      switch (open) {
        case AgentPeer(:final session) when session.state != SessionState.offline:
          if (session.name != watched.agent) show.show(session.name);
        default:
          show.close();
      }
    });
    ref.listenManual(watchedProvider, (before, now) {
      if (before != null && now == null) unawaited(ref.read(hostWindowProvider)?.restore());
    });
    ref.listenManual(sharedProvider, fireImmediately: true, (_, shared) {
      if (shared == null || _choosing) return;
      _choosing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_share()));
    });
  }

  /// Asks who gets what was shared, and puts it in the message to them.
  Future<void> _share() async {
    if (!mounted) return;
    final peer = await Navigator.of(context)
        .push<Peer>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const ShareScreen()));
    _choosing = false;
    if (!mounted) return;
    final shared = ref.read(sharedProvider.notifier).take();
    if (shared == null) return;
    try {
      if (peer == null) return;
      // Settings may be open: a backup is shared from there.
      Navigator.of(context).popUntil((route) => route.isFirst);
      await openChat(context, ref, peer);
      if (!mounted || ref.read(openChatProvider)?.key != peer.key) return;
      final client = await _client(peer);
      if (client == null || !mounted) return;
      final chat = peer.address(client);
      if (shared.text.isNotEmpty) client.write(chat, shared.text);
      await addFiles(ScaffoldMessenger.of(context), client, chat, shared.files);
    } finally {
      await shared.delete();
    }
  }

  /// The chats, which may still be opening: sharing may have started the app.
  Future<ChatClient?> _client(Peer peer) async {
    final ready = Completer<ChatClient?>();
    final wait = ref.listenManual(chatsWith(peer.key), fireImmediately: true, (_, client) {
      if (client != null && !ready.isCompleted) ready.complete(client);
    });
    try {
      return await ready.future.timeout(const Duration(seconds: 20), onTimeout: () => null);
    } finally {
      wait.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(pushProvider, (_, _) {}); // keeps it going
    ref.listen(liveProvider, (_, _) {});
    final open = ref.watch(openChatProvider);
    final roomy = _roomy(context);
    return HistoryAsks(child: NavigatorPopHandler(
      onPopWithResult: (_) => _navigator.currentState?.maybePop(),
      child: Navigator(
        key: _navigator,
        pages: [
          const MaterialPage(key: ValueKey('list'), child: _ListPage()),
          if (open != null && !roomy)
            MaterialPage(key: ValueKey(open.key), name: open.key, child: _Dressed(open, child: ChatScreen(peer: open))),
        ],
        // Back from the chat. When the window grew, the chat is still open.
        onDidRemovePage: (page) {
          if (!roomy && ref.read(openChatProvider)?.key == page.name) {
            ref.read(openChatProvider.notifier).close();
          }
        },
      ),
    ));
  }
}

/// A chat in its own look, where it has one.
class _Dressed extends ConsumerWidget {
  const _Dressed(this.peer, {required this.child});
  final Peer peer;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(lookProvider.select((l) => l.value?.chats[peer.key]));
    final theme = Theme.of(context);
    return Theme(data: style == null ? theme : appTheme(style, theme.brightness), child: child);
  }
}

/// How wide the list beside a chat was made; null until then. Kept on this
/// device.
class ListWidth extends Notifier<double?> {
  static const _key = 'list_width';

  @override
  double? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    final saved = (await SharedPreferences.getInstance()).getDouble(_key);
    if (ref.mounted && state == null) state = saved;
  }

  void set(double width) => state = width;

  Future<void> save() async {
    if (state case final width?) await (await SharedPreferences.getInstance()).setDouble(_key, width);
  }
}

final listWidthProvider = NotifierProvider<ListWidth, double?>(ListWidth.new);

/// Lies over the line between the list and the chat: drag it to move the line.
class _Divider extends ConsumerWidget {
  const _Divider({required this.at, required this.min, required this.max, required this.edge});

  /// The list is as wide as [at], and starts at [edge].
  final double at, min, max, edge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = ref.read(listWidthProvider.notifier);
    void move(double by) {
      width.set((at + by).clamp(min, max));
      width.save();
    }

    return Semantics(
      label: tr('Width of the list'),
      value: '${at.round()}',
      increasedValue: '${(at + 40).clamp(min, max).round()}',
      decreasedValue: '${(at - 40).clamp(min, max).round()}',
      onIncrease: () => move(40),
      onDecrease: () => move(-40),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        opaque: false,
        child: GestureDetector(
          // Taps go to what is below.
          behavior: HitTestBehavior.translucent,
          onHorizontalDragUpdate: (d) => width.set((d.globalPosition.dx - edge).clamp(min, max)),
          onHorizontalDragEnd: (_) => width.save(),
        ),
      ),
    );
  }
}

class _ListPage extends ConsumerWidget {
  const _ListPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roomy = _roomy(context);
    final bar = roomy && !ref.watch(aloneProvider);
    final open = roomy ? ref.watch(openChatProvider) : null;
    final edge = bar ? _barWidth + 1 + MediaQuery.paddingOf(context).left : 0.0;
    final width = MediaQuery.sizeOf(context).width - edge;
    final close = ref.read(openChatProvider.notifier).close;
    // Both keep the room they need, also when the window gets smaller.
    const least = 300.0;
    final most = math.max(least, width - 360);
    // A computer's window has any size, so the line can be dragged there. Elsewhere
    // the agents have both columns where a chat fits beside them.
    final drags = onComputer;
    final both = !drags && bar && ref.watch(tabProvider) == HomeTab.agents && width >= twoColumns + 380;
    final alone = both
        ? twoColumns
        : ((drags ? ref.watch(listWidthProvider) : null) ?? (width * 0.4).clamp(least, 380.0)).clamp(least, most);
    final watched = ref.watch(watchedProvider);
    final watching = switch (open) { AgentPeer(:final session) when session.name == watched?.agent => watched, _ => null };
    // Follows the chat, which has something to do with every move.
    final client = ref.watch(open == null ? chatProvider : chatsWith(open.key));
    final playing = ref.watch(openGameProvider);
    final game = client != null && open != null && playing?.chat == open.address(client) ? playing : null;
    final steps = game == null ? watching : null;
    final (list: list, steps: side) = steps == null && game == null ? (list: alone, steps: 0.0) : stepsColumns(width, math.min(alone, drags ? alone : 360));
    return PopScope(
      canPop: open == null && ref.watch(pickedProvider).isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && ref.read(pickedProvider).isNotEmpty) return ref.read(pickedProvider.notifier).clear();
        if (!popped && ref.read(emojiPlaceProvider) == EmojiPlace.open) return ref.read(emojiPlaceProvider.notifier).close();
        // A search in the chat ends first (chat_screen).
        if (popped || ref.read(findingProvider) != null) return;
        if (game != null) return ref.read(openGameProvider.notifier).close();
        if (!ref.read(watchedProvider.notifier).back()) close();
      },
      child: Material(
        child: Stack(children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (bar) ...[
                SizedBox(width: edge - 1, child: const _Bar()),
                const VerticalDivider(width: 1),
              ],
              Visibility(
                visible: list > 0,
                maintainState: true,
                child: SizedBox(
                  width: open == null ? width : list,
                  child: MediaQuery.removePadding(
                    context: context,
                    removeLeft: bar,
                    removeRight: open != null,
                    child: const _Lists(),
                  ),
                ),
              ),
              if (open != null) ...[
                if (list > 0) const VerticalDivider(width: 1),
                Expanded(
                  child: MediaQuery.removePadding(
                    context: context,
                    removeLeft: true,
                    removeRight: steps != null || game != null,
                    // Its own messages at the bottom, not on the list too.
                    child: _Dressed(open, child: ScaffoldMessenger(child: ChatScreen(key: ValueKey(open.key), peer: open, onClose: close))),
                  ),
                ),
                if (game != null) ...[
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: side,
                    child: MediaQuery.removePadding(
                      context: context,
                      removeLeft: true,
                      child: SafeArea(
                        child: _Dressed(
                          open,
                          child: ListenableBuilder(
                            listenable: client!,
                            builder: (_, _) => switch (openGame(client.games(game.chat), game)) {
                              final now? => GamePanel(client: client, chat: game.chat, game: now),
                              null => const SizedBox(),
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (steps != null) ...[
                  const VerticalDivider(width: 1),
                  SizedBox(
                    width: side,
                    child: MediaQuery.removePadding(
                      context: context,
                      removeLeft: true,
                      child: ScaffoldMessenger(
                        child: StepsView(
                          key: ValueKey(steps),
                          agent: steps.agent,
                          title: open.title,
                          sub: steps.sub,
                          beside: true,
                          onSub: (s) => ref.read(watchedProvider.notifier).show(steps.agent, s),
                          onBack: ref.read(watchedProvider.notifier).back,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
          // Mostly on the side of the chat, clear of the list's scroll bar.
          if (drags && open != null && steps == null && game == null)
            Positioned(
              left: edge + list - 4,
              width: 20,
              top: 0,
              bottom: 0,
              child: _Divider(at: list, min: least, max: most, edge: edge),
            ),
        ]),
      ),
    );
  }
}

/// The lists to choose from, with how much is new in each.
List<({HomeTab tab, IconData icon, String label, int count})> _tabs(WidgetRef ref) {
  final front = ref.watch(chatProvider), client = ref.watch(agentChatProvider);
  var agents = 0, people = 0;
  for (final c in {?front, ?client}) {
    for (final address in c.asking) {
      if (c.isBot(address)) {
        if (c == client) agents++;
      } else if (c == front) {
        people++;
      }
    }
  }
  final board = ref.watch(boardProvider.select((v) => v.board?.sessions));
  // Only agents with a card, and bots: the number must lead to something to open.
  final cards = {if (client != null) for (final s in board ?? const <Session>[]) client.address(s.name)};
  for (final c in {?front, ?client}) {
    c.unread().forEach((key, value) {
      if (c.isBot(key) || cards.contains(key)) {
        if (c == client) agents += value;
      } else if (c == front && !c.isAgent(key)) {
        people += value;
      }
    });
  }
  final alerts = ref.watch(boardProvider.select((v) => v.board?.alerts.length ?? 0));
  return [
    ref.watch(boardProvider.select((v) => v.board?.projects.isNotEmpty ?? false))
        ? (tab: HomeTab.agents, icon: Icons.folder_outlined, label: tr('Projects'), count: agents)
        : (tab: HomeTab.agents, icon: Icons.smart_toy_outlined, label: tr('Agents'), count: agents),
    (tab: HomeTab.chats, icon: Icons.chat_bubble_outline, label: tr('Chats'), count: people),
    if (ref.watch(hasAlertsProvider)) (tab: HomeTab.alerts, icon: Icons.notifications_outlined, label: tr('Alerts'), count: alerts),
  ];
}

Widget _tabIcon(IconData icon, int count) =>
    Badge.count(count: count, isLabelVisible: count > 0, child: Icon(icon));

/// Follows the chats, once there are any.
Widget _withClients(WidgetRef ref, Widget Function() build) => ListenableBuilder(
    listenable: Listenable.merge({?ref.watch(chatProvider), ?ref.watch(agentChatProvider)}), builder: (_, _) => build());

/// The place of the chosen tab, the first when it is not there.
int _place(List<({HomeTab tab, IconData icon, String label, int count})> tabs, HomeTab tab) => math.max(0, tabs.indexWhere((t) => t.tab == tab));

/// The tabs down the left side, and the settings below them.
class _Bar extends ConsumerWidget {
  const _Bar();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _withClients(ref, () {
        final tabs = _tabs(ref);
        return NavigationRail(
          minWidth: _barWidth,
          labelType: NavigationRailLabelType.all,
          // Large text has to fit the bar.
          scrollable: true,
          selectedIndex: _place(tabs, ref.watch(tabProvider)),
          onDestinationSelected: (i) {
            ref.read(tabProvider.notifier).show(tabs[i].tab);
            // The details may be where the list goes.
            final width = MediaQuery.sizeOf(context).width - _barWidth - 1 - MediaQuery.paddingOf(context).left;
            if (stepsColumns(width, 300).list == 0) ref.read(watchedProvider.notifier).close();
          },
          destinations: [
            for (final t in tabs)
              NavigationRailDestination(icon: _tabIcon(t.icon, t.count), label: Text(t.label)),
          ],
          trailingAtBottom: true,
          trailing: const Padding(padding: EdgeInsets.only(bottom: 12), child: _SettingsButton()),
        );
      });
}

/// Where the server has groups.
class _NewGroupButton extends ConsumerWidget {
  const _NewGroupButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(chatProvider);
    if (client == null) return const SizedBox();
    return ListenableBuilder(
      listenable: client,
      builder: (context, _) => client.groups.host == null
          ? const SizedBox()
          : IconButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NewGroupScreen(client))),
              tooltip: tr('New group'),
              icon: const Icon(Icons.group_add_outlined),
            ),
    );
  }
}

/// Says how much is new in the other accounts. Held, it goes to the next.
class _SettingsButton extends ConsumerWidget {
  const _SettingsButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final others = otherAccounts(ref);
    return ListenableBuilder(
      listenable: Listenable.merge([for (final o in others) ?o.client]),
      builder: (context, _) {
        final count = others.fold(0, (n, o) => n + newIn(o));
        return Semantics(
          hint: count == 0 ? null : tr('{0} new in your other account', [count]),
          child: IconButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
            onLongPress: others.isEmpty ? null : () => unawaited(switchAccount(context, ref, others.first.address)),
            tooltip: tr('Settings'),
            icon: Badge.count(count: count, isLabelVisible: count > 0, child: const Icon(Icons.settings_outlined)),
          ),
        );
      },
    );
  }
}

/// The list of the chosen tab. The tabs are below it where they are not on
/// the side.
class _Lists extends ConsumerWidget {
  const _Lists();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(boardProvider);
    // Without a board there is one list, and nothing to choose from.
    final alone = ref.watch(aloneProvider);
    final chosen = ref.watch(tabProvider);
    final tab = alone ? HomeTab.chats : chosen == HomeTab.alerts && !ref.watch(hasAlertsProvider) ? HomeTab.agents : chosen;
    final board = view.board;
    final side = _roomy(context) && !alone;
    final settings = side ? null : const _SettingsButton();
    final ready = board != null && !(board.sessionsSource.pending && board.sessions.isEmpty);
    final signedIn = ref.watch(accountProvider).value != null;
    return Scaffold(
      appBar: switch (tab) {
        HomeTab.agents => null,
        HomeTab.chats => AppBar(title: Text(tr('Chats')), actions: [
            if (signedIn) const _NewGroupButton(),
            if (signedIn)
              IconButton(
                onPressed: () => addPerson(context, ref),
                tooltip: tr('Add contact'),
                icon: const Icon(Icons.person_add_outlined),
              ),
            ?settings,
          ]),
        HomeTab.alerts => AppBar(title: Text(tr('Alerts')), actions: [?settings]),
      },
      // No bar here to set it.
      body: AnnotatedRegion(
        value: Theme.of(context).brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: SafeArea(
          child: Column(
            children: [
              if (tab == HomeTab.agents && !ready)
                Align(alignment: AlignmentDirectional.centerEnd, child: settings),
              if (tab != HomeTab.chats || board == null)
                _LinkNote(
                  view: view,
                  onSetup: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => SetupScreen(current: ref.read(configProvider).value))),
                ),
              Expanded(
                child: switch (tab) {
                  HomeTab.chats => const PeopleView(),
                  _ when !ready =>
                    Center(child: view.link == Link.connecting || board != null ? const _Waiting() : const SizedBox()),
                  HomeTab.agents => SessionsView(
                      board: board,
                      settings: board.canRemind ? Row(mainAxisSize: MainAxisSize.min, children: [const RemindersButton(), ?settings]) : settings,
                    ),
                  HomeTab.alerts => AlertsView(board: board),
                },
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: side || alone
          ? null
          : _withClients(ref, () {
              final tabs = _tabs(ref);
              return NavigationBar(
                selectedIndex: _place(tabs, tab),
                onDestinationSelected: (i) => ref.read(tabProvider.notifier).show(tabs[i].tab),
                destinations: [
                  for (final t in tabs) NavigationDestination(icon: _tabIcon(t.icon, t.count), label: t.label),
                ],
              );
            }),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) => CircularProgressIndicator(semanticsLabel: tr('Connecting'));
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
      Link.wrongToken => (tr('The server no longer accepts this token.'), tr('Change'), onSetup),
      Link.lost => (
          (view.receivedAt == null
              ? tr('Can\'t reach the server.')
              : tr('Not connected. Last updated {0} ago.', [span(ref.watch(serverNowProvider).difference(view.receivedAt!.add(view.skew)))])) +
              (inTailnet(ref.watch(configProvider).value?.url.host ?? '') ? ' ${tr('Is Tailscale on?')}' : ''),
          tr('Try now'),
          () => ref.read(boardProvider.notifier).reconnect(),
        ),
    };
    final notice = note == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Notice(note.$1, action: TextButton(onPressed: note.$3, child: Text(note.$2))),
          );
    // What only the user can put right is said at once.
    if (view.link == Link.wrongToken) return notice;
    return Patience(wrong: view.link != Link.live, child: notice);
  }
}
