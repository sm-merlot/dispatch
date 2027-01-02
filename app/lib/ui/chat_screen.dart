import 'dart:async';
import 'dart:io' show File;
import 'dart:math';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/models.dart';
import '../calls/calls.dart';
import '../calls/note.dart';
import '../chat/client.dart';
import '../chat/mentions.dart';
import '../chat/peer.dart';
import '../chat/picture_job.dart';
import '../chat/picture_menu.dart' show PictureMenu, PictureOptions, PicturePrompt, Repeat;
import '../chat/poll.dart';
import '../chat/previews.dart' show LinkPreview;
import '../chat/shared_theme.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import '../computer.dart';
import '../emoji/big.dart';
import '../emoji/emoji.dart';
import '../games/game.dart' show GameMessage;
import '../games/invite.dart' show Invite;
import '../games/score.dart' show Score;
import '../games/solo_result.dart';
import '../gifs/gifs.dart';
import '../omemo/files.dart';
import '../files/kept.dart';
import '../files/shrink.dart';
import '../location/live.dart';
import '../location/location.dart';
import '../voice/voice.dart' show isSound, isVideo, playingProvider, isSticker, recordingName;
import '../share/drops.dart';
import '../state.dart';
import '../xmpp/link.dart';
import '../xmpp/message.dart' show Quote, Secrecy;
import 'account_screen.dart';
import 'big_emoji.dart';
import 'bots.dart';
import 'backup_screen.dart';
import 'board_view.dart';
import 'celebration.dart';
import 'chat_options.dart';
import 'code.dart';
import 'emoji_panel.dart';
import 'gif_view.dart';
import 'emoji_picker.dart';
import 'encryption_screen.dart';
import 'looks.dart';
import 'map_view.dart';
import 'people_view.dart';
import 'form_card.dart';
import 'forward_screen.dart';
import 'games/game_panel.dart';
import 'games/new_game.dart';
import 'fast/live.dart';
import 'group_call_view.dart';
import 'group_screen.dart';
import 'host_window.dart';
import 'location_view.dart';
import 'look_screen.dart';
import 'media_screen.dart';
import 'marks.dart';
import 'patience.dart';
import 'extend_sheet.dart';
import 'mask_page.dart';
import 'picture_job_view.dart';
import 'look_over.dart';
import 'message_details.dart';
import 'message_menu.dart';
import 'picture_options.dart';
import 'preview_card.dart';
import 'pictures.dart';
import 'video_view.dart';
import 'voice_view.dart';
import 'poll_view.dart';
import 'project_screen.dart';
import 'request_card.dart';
import 'sealed_file.dart';
import 'session_icon.dart';
import 'solo/solo.dart' show SoloCard;
import 'stickers.dart';
import 'steps_view.dart';
import 'found.dart';
import 'search_screen.dart' show jumpProvider;
import 'brawl/score_view.dart';
import 'report.dart';
import 'theme_card.dart';
import 'theme.dart';
import 'words.dart';
import '../usage/usage.dart';
import '../tailnet.dart';
import '../words/tr.dart';

/// Opens a chat, after the account's sign-in where there is none.
Future<void> openChat(BuildContext context, WidgetRef ref, Peer peer) async {
  final open = ref.read(openChatProvider.notifier);
  if ((await ref.read(accountsProvider.future)).isEmpty) {
    if (!context.mounted) return;
    final signedIn = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const AccountScreen()));
    if (signedIn != true) return;
  }
  open.open(peer);
}

class ChatScreen extends ConsumerWidget {
  const ChatScreen({super.key, required this.peer, this.onClose});

  /// Closes the chat where it has no page of its own to go back from.
  final VoidCallback? onClose;

  final Peer peer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = switch (peer) {
      AgentPeer(:final session) =>
        ref.watch(boardProvider.select((v) => v.board?.sessions.where((s) => s.name == session.name).firstOrNull)),
      PersonPeer() => null,
    };
    final client = ref.watch(chatsWith(peer.key));
    if (client == null) {
      return Scaffold(
          appBar: AppBar(leading: _close(onClose), title: Text(peer.title)),
          body: const Center(child: CircularProgressIndicator()));
    }
    return ListenableBuilder(
      listenable: client,
      builder: (context, _) => _Chat(
        key: ObjectKey(client),
        peer: switch (peer) {
          AgentPeer() => session == null ? peer : AgentPeer(session),
          PersonPeer(:final contact) => PersonPeer(client.person(contact.address) ?? contact),
        },
        client: client,
        onClose: onClose,
      ),
    );
  }
}

Widget? _close(VoidCallback? onClose) =>
    onClose == null ? null : IconButton(onPressed: onClose, tooltip: tr('Close chat'), icon: const Icon(Icons.close));

/// The chat in which something is looked for: going back ends that first.
final findingProvider = NotifierProvider<Finding, String?>(Finding.new);

class Finding extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? chat) => state = chat;
}

class _Chat extends ConsumerStatefulWidget {
  const _Chat({super.key, required this.peer, required this.client, this.onClose});
  final VoidCallback? onClose;
  final Peer peer;
  final ChatClient client;

  @override
  ConsumerState<_Chat> createState() => _ChatState();
}

class _ChatState extends ConsumerState<_Chat> with WidgetsBindingObserver {
  static const _step = 60;
  final _scroll = ScrollController();
  int _limit = _step;
  LinkState? _seen;

  /// The message a tapped quote leads to, lit up for a moment.
  final _target = GlobalKey();
  (bool, String)? _goal;
  Timer? _dim;

  /// Where the goal is in the list, and a row that is on the screen.
  int _goalRow = 0, _someRow = 0;
  int _trips = 0;

  bool _finding = false;
  final _find = TextEditingController();
  Timer? _findSoon;

  /// Each place found, newest first. Without [nth] it is not in the text
  /// itself, but in a poll, say.
  List<({ChatMessage message, int? nth})> _hits = const [];
  int _hit = 0;

  void _startFind() {
    setState(() => _finding = true);
    ref.read(findingProvider.notifier).set(chat);
  }

  void _endFind() {
    _findSoon?.cancel();
    setState(() {
      _finding = false;
      _hits = const [];
      _goal = null;
      _find.clear();
    });
    // Not now: who else hears of the same step back must still see it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(findingProvider.notifier).set(null);
    });
  }

  String get _words => _finding && _find.text.trim().length > 1 ? _find.text.trim().toLowerCase() : '';

  void _onFind() {
    final words = _words, agent = widget.peer is AgentPeer;
    final asks = agent || client.isBot(chat);
    final names = client.mentions(chat);
    setState(() {
      _hit = 0;
      _hits = [
        if (words.isNotEmpty)
          for (final f in client.store.search(words, {chat}, most: 1000))
            ...switch (_placesIn(f.message, words, agent: agent, asks: asks, names: names)) {
              0 => [(message: f.message, nth: null)],
              final n => [for (var i = n - 1; i >= 0; i--) (message: f.message, nth: i)],
            },
      ];
    });
    // Once the typing stops.
    _findSoon?.cancel();
    if (_hits.isNotEmpty) _findSoon = Timer(const Duration(milliseconds: 250), () => _toHit(0));
  }

  void _toHit(int i) {
    _findSoon?.cancel();
    setState(() => _hit = i);
    final m = _hits[i].message;
    unawaited(_goTo(Quote(id: m.id, mine: m.mine), word: _hits[i].nth != null));
  }

  ChatClient get client => widget.client;
  late final String chat = widget.peer.address(client);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addObserver(this);
    client.addListener(_onChange);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onChange());
    // Found by a search. The chat may be on the screen already.
    ref.listenManual(jumpProvider, (_, found) {
      if (found == null || found.chat != chat) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_finding) _endFind();
        ref.read(jumpProvider.notifier).to(null);
        unawaited(_goTo(Quote(id: found.message.id, mine: found.message.mine)));
      });
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _dim?.cancel();
    _findSoon?.cancel();
    _find.dispose();
    client.removeListener(_onChange);
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _onChange();

  void _onChange() {
    if (!mounted) return;
    // Read only when someone can be looking at it.
    final life = WidgetsBinding.instance.lifecycleState;
    if (life == null || life == AppLifecycleState.resumed) client.markRead(chat);
    if (_seen != client.state) {
      _seen = client.state;
      client.look(chat);
      if (client.state == LinkState.online && client.store.count(chat) < _step) unawaited(client.loadOlder(chat));
    }
  }

  /// Scrolls to a message that was quoted or found, fetching older ones if
  /// need be. A [word] in it comes into view by itself (FoundText).
  Future<void> _goTo(Quote quote, {bool word = false}) async {
    final trip = ++_trips;
    int? place() => client.store.newerThan(chat, quote.id, mine: quote.mine);
    for (var i = 0; i < 10 && place() == null; i++) {
      final had = client.store.count(chat);
      await client.loadOlder(chat);
      if (!mounted || trip != _trips) return;
      if (client.store.count(chat) == had) break;
    }
    final at = place();
    if (at == null) {
      ScaffoldMessenger.of(context).showSnackBar(_notice(Text(tr('Can\'t find that message.'))));
      return;
    }
    _dim?.cancel();
    setState(() {
      _limit = max(_limit, at + _step);
      _goal = (quote.mine, quote.id);
    });
    await WidgetsBinding.instance.endOfFrame;
    // The list only knows how tall its rows are once it has shown them.
    while (mounted && trip == _trips && _target.currentContext == null) {
      final p = _scroll.position;
      final older = _goalRow > _someRow;
      if ((older ? p.extentAfter : p.extentBefore) <= 0) break;
      _scroll.jumpTo((p.pixels + p.viewportDimension * (older ? 0.8 : -0.8)).clamp(p.minScrollExtent, p.maxScrollExtent));
      await WidgetsBinding.instance.endOfFrame;
    }
    final row = _target.currentContext;
    if (trip != _trips || word || row == null || !row.mounted) return;
    await Scrollable.ensureVisible(row, alignment: 0.5, duration: const Duration(milliseconds: 250));
    if (!mounted || trip != _trips) return;
    _dim = Timer(const Duration(seconds: 2), () => setState(() => _goal = null));
  }

  void _onScroll() {
    if (_scroll.position.extentAfter > 600) return;
    final have = client.store.count(chat);
    if (have > _limit) {
      setState(() => _limit += _step);
    } else {
      unawaited(client.loadOlder(chat));
    }
  }

  /// Shows what the agent does, or hides it: beside the chat where there is
  /// room, or can be.
  /// To have only a part of the bot's picture in [m] changed.
  Future<void> _watch(BuildContext context, Session agent) async {
    final navigator = Navigator.of(context);
    final watched = ref.read(watchedProvider.notifier);
    if (widget.onClose != null && ref.read(watchedProvider)?.agent == agent.name) return watched.close();
    var beside = widget.onClose != null;
    if (ref.read(hostWindowProvider) case final window?) {
      final height = MediaQuery.sizeOf(context).height;
      final width = await window.widen(stepsWindow);
      beside = beside || roomy(Size(width, height));
    }
    if (!beside) {
      if (!navigator.mounted) return;
      await navigator.push(MaterialPageRoute<void>(builder: (_) => StepsPage(agent.name, title: agent.title)));
      return;
    }
    watched.show(agent.name);
  }

  /// The agent saves its notes and closes, once its turn is over.
  Future<void> _wrapUp(Session agent) async {
    final messenger = ScaffoldMessenger.of(context);
    final server = ref.read(configProvider).value;
    if (server == null) return;
    final why = await ref.read(wrapUpProvider)(server, agent.name);
    if (!messenger.mounted) return;
    messenger.showSnackBar(_notice(Text(wrapUpWords([(agent, why)]))));
  }

  void _answer(ChatMessage prompt, Answer a) {
    if (client.answer(chat, prompt, a)) return;
    ScaffoldMessenger.of(context).showSnackBar(_notice(Text(tr('Not connected. Answer not sent.'))));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final peer = widget.peer;
    final agent = peer is AgentPeer;
    final state = switch (peer) {
      AgentPeer(:final session) => session,
      PersonPeer(:final contact) => client.isBot(chat) ? botSession(client, contact) : null,
    };
    final messages = client.store.messages(chat, limit: _limit, moves: false, others: client.othersIn(chat));
    // Quinn asks as the agents do. It takes any answer, so one closes it.
    final asks = agent || state != null;
    final open = asks ? openPrompt(messages) : null;
    final prompt = agent || identical(open, messages.firstOrNull) ? open : null;
    final added = switch (peer) {
      PersonPeer(:final contact) when !contact.isMe && contact is! Group => client.store.keys.added(chat),
      _ => const <DateTime>[],
    };
    final complete = client.store.olderFrom(chat).complete;
    final since = agent ? null : client.store.keys.since;
    final rows = groupMessages(messages, since: since, games: !client.takesOptions(chat));
    final names = client.mentions(chat), colours = personColours(client.groups[chat]?.members.keys ?? const []);
    // Those share one row, so there may be nothing to scroll for older ones.
    if (messages.any((m) => isFromBefore(m, since))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) _onScroll();
      });
    }
    if (_goal case final goal?) {
      _goalRow = rows.indexWhere((row) => row.any((m) => goal == (m.mine, m.id)));
    }
    final watch = agent && ref.watch(boardProvider.select((v) => v.board?.canWatch ?? false));
    final words = _words;
    final hit = _hit < _hits.length ? _hits[_hit] : null;
    // Next to the list, that sees to it (home_screen).
    final emojis = ref.watch(emojiPlaceProvider) == EmojiPlace.open && widget.onClose == null;
    return PopScope(
      canPop: !_finding && !emojis,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        if (_finding) return _endFind();
        if (emojis) ref.read(emojiPlaceProvider.notifier).close();
      },
      child: Scaffold(
      appBar: _finding ? FindBar(
        text: _find,
        at: _hit + 1,
        of: _hits.length,
        onChanged: _onFind,
        onOlder: _hit + 1 < _hits.length ? () => _toHit(_hit + 1) : null,
        onNewer: _hit > 0 ? () => _toHit(_hit - 1) : null,
        onClose: _endFind,
      ) : AppBar(
        leading: _close(widget.onClose),
        titleSpacing: 0,
        title: Row(
          children: [
            switch (peer) {
              AgentPeer(:final session) => SessionIcon(session: session, client: client, size: 36),
              PersonPeer(:final contact) => PersonIcon(contact, client: client, size: 36),
            },
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(peer.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                  Text(
                    switch (peer) {
                      _ when state != null && client.isTyping(chat) => tr('Working on your message…'),
                      _ when state != null => stateWords(state, ref.watch(serverNowProvider)),
                      AgentPeer(:final session) => session.title,
                      PersonPeer() when client.isTyping(chat) => tr('Typing…'),
                      PersonPeer(contact: final Group group) => groupWords(client, group),
                      PersonPeer() when client.isOnline(chat) => tr('Online'),
                      PersonPeer(:final contact) => personWords(contact),
                    },
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: state == null ? null : stateColor(context, state.state)),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (client.canCall(chat))
            IconButton(
              onPressed: client.state == LinkState.online ? () => unawaited(ref.read(callsProvider)?.start(chat, video: true)) : null,
              tooltip: tr('Video call'),
              icon: const Icon(Icons.videocam_outlined),
            ),
          if (client.canCall(chat))
            IconButton(
              onPressed: client.state == LinkState.online ? () => unawaited(ref.read(callsProvider)?.start(chat)) : null,
              tooltip: tr('Call'),
              icon: const Icon(Icons.call_outlined),
            ),
          if (peer case AgentPeer(:final session)) _ProjectOf(session),
          if (peer case PersonPeer(:final contact) when client.person(contact.address) != null)
            PersonMenu(contact, client: client, onSearch: _startFind)
          else
            IconButton(onPressed: _startFind, tooltip: tr('Search'), icon: const Icon(Icons.search)),
          if (agent)
            PopupMenuButton<void>(
              tooltip: tr('More'),
              itemBuilder: (_) => [
                if (watch)
                  PopupMenuItem(onTap: () => _watch(context, state!), child: Text(tr('Details'))),
                for (final site in state?.sites ?? const <Uri>[])
                  PopupMenuItem(onTap: () => openLink('$site'), child: Text(tr('Open {0}', [siteName(site)]))),
                PopupMenuItem(
                  onTap: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MediaScreen(client: client, chat: chat, title: peer.title)))),
                  child: Text(tr('Media, files and links')),
                ),
                PopupMenuItem(
                  onTap: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LookScreen(chat: (key: peer.key, title: peer.title))))),
                  child: Text(tr('Theme')),
                ),
                PopupMenuItem(onTap: () => unawaited(clearChat(context, client, chat, peer.title)), child: Text(tr('Clear chat'))),
                if (ref.read(boardProvider).board?.canWrapUp ?? false)
                  PopupMenuItem(
                    enabled: state!.canBeWrappedUp,
                    onTap: () => unawaited(_wrapUp(state)),
                    child: Text(tr('Wrap up')),
                  ),
              ],
            ),
        ],
      ),
      body: ChatBackground(child: _DropZone(
        onFiles: (files) => addFiles(ScaffoldMessenger.of(context), client, chat, files),
        child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              children: [
                LinkNotice(client),
                GoingCall(client: client, chat: chat),
                LiveDock(client, chat),
                if (!client.takesOptions(chat))
                  GameDock(
                    client: client,
                    chat: chat,
                    beside: widget.onClose != null,
                    folded: emojis || MediaQuery.viewInsetsOf(context).bottom > 0,
                  ),
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      messages.isEmpty
                      ? Center(child: Text(complete ? tr('No messages yet.') : ''))
                      : ListView.builder(
                          controller: _scroll,
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                          itemCount: rows.length,
                          // A new message moves the others: they stay as they are.
                          findChildIndexCallback: (key) => switch (rows.indexWhere((r) => ValueKey((r.last.mine, r.last.id)) == key)) { -1 => null, final i => i },
                          itemBuilder: (context, i) {
                            _someRow = i;
                            final m = rows[i].first;
                            final first = rows[i].last;
                            if (isFromBefore(m, since)) return _FromBefore(key: ValueKey((first.mine, first.id)), client: client);
                            final gone = [for (final p in rows[i]) if (client.canDelete(chat, p)) p];
                            final before = i + 1 < rows.length ? rows[i + 1].first : null;
                            final after = i > 0 ? rows[i - 1].last : null;
                            final goal = _goal != null && rows[i].any((m) => _goal == (m.mine, m.id));
                            final here = goal && hit != null && rows[i].any((m) => m.mine == hit.message.mine && m.id == hit.message.id);
                            final canReact = !(m.mine || m.retracted || !agent && Poll.parse(m.body) != null || asks && promptText(m.body) != null);
                            void react(String? emoji) {
                              if (client.react(chat, m.id, emoji) || !context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(_notice(Text(tr('Not connected. Reaction not sent.'))));
                            }

                            return Column(
                              // Keeps its place when another picture joins it.
                              key: ValueKey((first.mine, first.id)),
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (before == null || !_sameDay(before.at, first.at)) _Day(first.at),
                                if (added.where((a) => a.isBefore(m.at) && (before == null ? complete : !a.isBefore(before.at))).length
                                    case final n when n > 0)
                                  _Added((peer as PersonPeer).contact, n),
                                if (CallNote.parse(m.body) case final note? when !agent && !m.retracted)
                                  _CallLine(
                                    note,
                                    key: goal ? _target : null,
                                    mine: m.mine,
                                    toSelf: chat == client.account || client.groups.has(chat) && note.outcome == CallOutcome.talked,
                                    at: m.at,
                                    onTap: client.canCall(chat) && client.state == LinkState.online
                                        ? () => unawaited(ref.read(callsProvider)?.start(chat))
                                        : null,
                                    onDelete: () => _delete(context, client, chat, peer.title, rows[i], gone),
                                  )
                                else if (!client.takesOptions(chat) && isOfGame(m))
                                  GameTile(
                                    [...rows[i].reversed],
                                    key: goal ? _target : null,
                                    client: client,
                                    chat: chat,
                                    newest: i == 0,
                                    onDelete: () => _delete(context, client, chat, peer.title, rows[i], gone),
                                  )
                                // A word that was found is shown in its message.
                                else if (asks && words.isEmpty && !m.mine && !m.retracted && promptText(m.body) != null && (agent || m.secrecy == Secrecy.encrypted))
                                  RequestCard(
                                    m,
                                    key: goal ? _target : null,
                                    lit: goal,
                                    time: _timeOf(context, m.at),
                                    open: identical(m, prompt),
                                    given: _answerTo(m, messages),
                                    taken: m.reactions.isNotEmpty || !agent && _answerTo(m, messages) != null,
                                    onAnswer: (a) => _answer(m, a),
                                    more: agent
                                        ? null
                                        : _MoreButton(
                                            _options(onDelete: () => _delete(context, client, chat, peer.title, rows[i], gone)),
                                            color: theme.colorScheme.outline,
                                          ),
                                  )
                                else _Bubble(
                                  key: goal ? _target : null,
                                  // A word that was found stands out itself.
                                  lit: goal && !(here && hit.nth != null),
                                  find: words.isEmpty ? null : (words: words, current: here ? hit.nth : null),
                                  message: merged(rows[i]),
                                  session: peer.title,
                                  agent: agent,
                                  asks: asks,
                                  options: client.takesOptions(chat),
                                  marked: (m) => client.pictureToChange(chat, m),
                                  menu: client.pictureMenu(chat),
                                  nameOf: (address) => nameOf(client, address),
                                  colours: colours,
                                  names: names,
                                  onQuote: _goTo,
                                  onPlace: (place) => openPlace(context, client, chat, m, place),
                                  // Not a prompt: it has its own answers.
                                  onReply: m.retracted || asks && promptText(m.body) != null ? null : () => client.answerTo(chat, m),
                                  close: before != null && _together(before, first),
                                  last: after == null || !_together(m, after),
                                  onRetry: () => client.retry(chat, m.id),
                                  onEdit: rows[i].length == 1 && client.canEdit(chat, m, busy: state?.state == SessionState.busy) ? () => client.startEdit(chat, m) : null,
                                  onDelete: agent ? null : () => _delete(context, client, chat, peer.title, rows[i], gone),
                                  onDetails: rows[i].last.mine && !m.retracted && rows[i].last.delivery.index >= Delivery.sent.index && rows[i].last.delivery != Delivery.failed && client.groups.has(chat)
                                      ? () => showDetails(context, client, chat, rows[i].last)
                                      : null,
                                  onReport: agent || client.isBot(chat) || rows[i].first.mine || m.retracted || m.secrecy == Secrecy.unreadable
                                      ? null
                                      : () => unawaited(reportPerson(context, client, m.sender ?? chat, m.sender == null ? peer.title : nameOf(client, m.sender!),
                                          said: [for (final m in rows[i].reversed) m.body].join('\n'))),
                                  // A shared place that moves on belongs to its chat.
                                  onForward: asks && promptText(m.body) != null || m.retracted || m.secrecy == Secrecy.unreadable || Place.parse(m.body)?.until != null
                                      ? null
                                      : () => forward(context, client, [...rows[i].reversed], from: peer.title, among: asks, agents: [
                                          if (identical(client, ref.read(agentChatProvider)))
                                            for (final s in ref.read(boardProvider).board?.sessions ?? const <Session>[])
                                              if (client.address(s.name) != chat) s,
                                        ]),
                                  picture: !client.takesOptions(chat) || m.mine || m.retracted
                                      ? null
                                      : switch (PictureJob.parse(m.body)) {
                                          null => null,
                                          final job => (ink) => PictureJobView(m, job, client: client, chat: chat, color: ink),
                                        },
                                  game: client.takesOptions(chat) || m.retracted ? null : switch (Score.parse(m.body)) {
                                    final score? => (ink) => ScoreCard(score, client: client, chat: chat, color: ink),
                                    null => switch (GameMessage.ofUnknown(m.body)) {
                                      final line? => (ink) => Text(line, style: TextStyle(color: ink, fontSize: 15, height: 1.35)),
                                      null => switch (SoloResult.parse(textWithoutFiles(m))) { final solo? => (ink) => SoloCard(solo, client: client, color: ink), null => null },
                                    },
                                  },
                                  preview: client.previewOf(chat, m),
                                  onBare: () => client.removePreview(chat, m),
                                  onStar: agent || m.retracted || m.secrecy == Secrecy.unreadable ? null : () => client.star(chat, rows[i], !rows[i].any((m) => m.starred)),
                                  starred: rows[i].any((m) => m.starred),
                                  onVote: (emoji) {
                                    if (client.react(chat, m.id, emoji) || !context.mounted) return;
                                    ScaffoldMessenger.of(context)
                                        .showSnackBar(_notice(Text(tr('Not connected. Vote not sent.'))));
                                  },
                                  // A prompt is answered with its buttons, a
                                  // poll with its answers.
                                  onReact: canReact ? react : null,
                                  onReactions: () => _whoReacted(context, client, chat, peer.title, [for (final m in rows[i]) m.id], canReact ? () => react(null) : null),
                                ),
                                if (identical(m, prompt) && (words.isNotEmpty || !agent && m.secrecy != Secrecy.encrypted))
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: AnswerButtons(m, given: _answerTo(m, messages), onAnswer: (a) => _answer(m, a)),
                                  ),
                                if (rows[i].length == 1 && client.canRepeat(chat, m)) _Repeats((how) => client.repeat(chat, m, how),
                                    onUpscale: client.canUpscale(chat) ? (times) => client.upscale(chat, ChatClient.quoteOf(m), times) : null,
                                    onExtend: client.canExtend(chat) ? () => _extend(context, client.pictureIn(m)!, (sides, percent, scene) => client.extend(chat, ChatClient.quoteOf(m), sides, percent, scene)) : null),
                                if (peer case AgentPeer(session: Session(:final wrapped?)))
                                  if (!wrapped.at.isBefore(m.at) && (after == null || wrapped.at.isBefore(after.at))) _WrappedLine(wrapped),
                                if (i == 0)
                                  if (added.where((a) => !a.isBefore(m.at)).length case final n when n > 0)
                                    _Added((peer as PersonPeer).contact, n),
                              ],
                            );
                          },
                        ),
                      Celebration(
                        newest: switch (messages.firstOrNull) {
                          final m? when !m.retracted => (id: m.id, text: m.body, at: m.at),
                          _ => null,
                        },
                      ),
                      if (!client.takesOptions(chat)) GameButton(client: client, chat: chat),
                    ],
                  ),
                ),
                if (peer case PersonPeer(:final contact) when !contact.isMe && client.omemo.leftOut(chat).isNotEmpty)
                  _LeftOut(contact),
                LiveNotice(chat: chat),
                if (state?.asking case final asking? when watch)
                  FormCard(state!.name, asking, title: peer.title)
                else if (peer case AgentPeer(:final session) when watch && StepsLine.has(session))
                  StepsLine(session, onTap: () => _watch(context, session)),
                _Composer(client: client, chat: chat, session: peer.title, agent: agent),
              ],
            ),
          ),
        ),
      ),
      )),
      ),
    );
  }
}

String _timeOf(BuildContext context, DateTime at) => MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(at.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// How [prompt] was answered from here: an agent gets a reaction, a bot a reply.
Answer? _answerTo(ChatMessage prompt, List<ChatMessage> messages) =>
    Answer.values.where((a) => a.emoji == prompt.myReaction).firstOrNull ??
    [
      for (final m in messages)
        if (m.mine && !m.retracted && m.quote?.id == prompt.id) ...Answer.values.where((a) => a.text.toLowerCase() == m.body.trim().toLowerCase()),
    ].firstOrNull;

/// What a message shows as text.
String _textOf(ChatMessage m, bool asks) => (asks ? promptText(m.body) : null) ?? textWithoutFiles(m);

/// How often [words] are in what a message shows.
int _placesIn(ChatMessage m, String words, {required bool agent, required bool asks, Mentions? names}) {
  final text = _textOf(m, asks && !m.mine);
  if (Place.parse(text) != null || SharedTheme.parse(text) != null || GameMessage.parse(text) != null || GameMessage.ofUnknown(text) != null || Score.parse(text) != null || SoloResult.parse(text) != null || Invite.parse(text) != null || !agent && (Poll.parse(text) != null || Gif.parse(m.body) != null)) return 0;
  return [for (final p in pieces(text)) placesOf(words, p.isCode ? p.text : shownText(p.text, agent: agent, names: names)).length].fold(0, (a, b) => a + b);
}

/// In place of all messages from before this device had its keys.
class _FromBefore extends StatelessWidget {
  const _FromBefore({super.key, required this.client});
  final ChatClient client;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        child: Column(
          children: [
            Icon(Icons.lock_clock_outlined, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(height: 4),
            Text(
              client.history.taking
                  ? tr('Getting your messages from your other device…')
                  : client.history.waits
                      ? tr('This device can\'t read messages from before it was added. To get them, open Dispatch on another device and allow it there.')
                      : tr('This device can\'t read messages from before it was added. To see them, get them from your other devices or restore a backup.'),
              textAlign: TextAlign.center,
            ),
            if (!client.history.waits) TextButton(onPressed: client.history.ask, child: Text(tr('Ask my other devices'))),
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BackupScreen(client))),
              child: Text(tr('Restore backup')),
            ),
          ],
        ),
      );
}

/// A device that is switched off doesn't get what is written.
class _LeftOut extends StatelessWidget {
  const _LeftOut(this.person);
  final Contact person;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Row(
          children: [
            const Icon(Icons.gpp_maybe_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('You switched off some of {0}\'s devices. They can\'t read your messages.', [person.title]))),
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => EncryptionScreen.of(person.address, name: person.title, compare: true))),
              child: Text(tr('Devices')),
            ),
          ],
        ),
      );
}

/// Adds files to the next message, and shows pictures and videos large. Says which ones it can't take.
Future<void> addFiles(ScaffoldMessengerState messenger, ChatClient client, String chat, List<XFile> files) async {
  final max = files.isEmpty ? null : await client.maxFileSize();
  final refused = <String>[];
  var large = false;
  for (final f in files) {
    // What comes from the keyboard has no name.
    final name = f.name.isEmpty ? 'image.${extensionFromMime(f.mimeType ?? '') ?? 'png'}' : f.name;
    try {
      final mime = f.mimeType ?? lookupMimeType(name);
      final video = mime?.startsWith('video/') ?? false;
      final size = await f.length();
      if (max != null && size > max) {
        // One for a person can still be cut, and is made smaller as it goes.
        if (!video || client.isAgent(chat)) {
          refused.add(tr('{0} is too big ({1}). The limit is {2}.', [name, megabytes(size), megabytes(max)]));
          continue;
        }
      }
      if (video) {
        client.attach(chat, Attachment.video(name: name, video: await WaitingVideo.keep(f, name), mime: mime!));
        large = true;
        continue;
      }
      final bytes = await f.readAsBytes();
      final file = Attachment(name: name, bytes: bytes, mime: mime ?? lookupMimeType(name, headerBytes: bytes.take(16).toList()) ?? 'application/octet-stream');
      client.attach(chat, file);
      // A GIF can't be changed: it would stand still.
      large = large || file.isPicture && file.mime != 'image/gif';
    } on Exception {
      // A folder, for one.
      refused.add(tr('Can\'t read {0}.', [name]));
    }
  }
  // The picture bot has tools of its own, beside the files.
  if (large && !client.takesOptions(chat)) return client.lookOver(chat, note: refused.isEmpty ? null : refused.join('\n'));
  if (refused.isNotEmpty && messenger.mounted) {
    messenger.showSnackBar(_notice(Text(refused.join('\n')), seconds: 8));
  }
}

/// Above the message field, so that Send stays within reach.
SnackBar _notice(Text text, {int seconds = 4}) => SnackBar(
      content: text,
      duration: Duration(seconds: seconds),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 100),
    );

/// Takes files dragged in from elsewhere, on a Mac or an Android tablet.
class _DropZone extends StatefulWidget {
  const _DropZone({required this.onFiles, required this.child});
  final void Function(List<XFile>) onFiles;
  final Widget child;

  @override
  State<_DropZone> createState() => _DropZoneState();
}

class _DropZoneState extends State<_DropZone> {
  bool _over = false;
  StreamSubscription<FileDrag>? _drags;

  @override
  void initState() {
    super.initState();
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    _drags = drags.listen((drag) {
      if (!mounted || !(ModalRoute.isCurrentOf(context) ?? true)) return;
      setState(() => _over = drag.over);
      if (drag.files.isNotEmpty) widget.onFiles(drag.files);
    });
  }

  @override
  void dispose() {
    unawaited(_drags?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DropTarget(
      // It would take them under another page as well.
      enable: ModalRoute.isCurrentOf(context) ?? true,
      onDragEntered: (_) => setState(() => _over = true),
      onDragExited: (_) => setState(() => _over = false),
      onDragDone: (drop) => widget.onFiles(drop.files),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_over)
            IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.9),
                  border: Border.all(color: scheme.primary, width: 2),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(tr('Drop to attach'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(color: scheme.onPrimaryContainer)),
              ),
            ),
        ],
      ),
    );
  }
}

/// The files' addresses are lines of the text, for other apps.
String get unreadableText => tr('This message can\'t be read on this device.');

String textWithoutFiles(ChatMessage m) =>
    m.urls.isEmpty ? m.body : m.body.split('\n').where((l) => !m.urls.contains(l.trim())).join('\n').trim();

bool _sameDay(DateTime a, DateTime b) => DateUtils.isSameDay(a.toLocal(), b.toLocal());

/// A call that is over. Tapped, it calls again.
class _CallLine extends StatelessWidget {
  const _CallLine(this.note, {super.key, required this.mine, required this.toSelf, required this.at, required this.onTap, required this.onDelete});
  final CallNote note;
  final bool mine, toSelf;
  final DateTime at;
  final VoidCallback? onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final missed = !mine && note.outcome == CallOutcome.missed;
    final color = missed ? theme.colorScheme.error : theme.colorScheme.onSurfaceVariant;
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(at.toLocal()), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Material(
          color: theme.colorScheme.surfaceContainerHigh,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            onLongPress: onDelete,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Icon(
                    switch (note.outcome) {
                      CallOutcome.talked when toSelf => Icons.call,
                      CallOutcome.talked => mine ? Icons.call_made : Icons.call_received,
                      _ => mine ? Icons.call_missed_outgoing : Icons.call_missed,
                    },
                    size: 16,
                    color: color,
                  ),
                  Flexible(child: Text(note.words(mine: mine, toSelf: toSelf), style: theme.textTheme.bodyMedium?.copyWith(color: color))),
                  Text(time, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where an agent packed up, and what it said about it.
class _WrappedLine extends StatelessWidget {
  const _WrappedLine(this.wrapped);
  final Wrapped wrapped;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(wrapped.at.toLocal()), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        // Only to be seen on a background: it is no message.
        decoration: BoxDecoration(color: theme.colorScheme.surface.withValues(alpha: 0.8), borderRadius: BorderRadius.circular(16)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Icon(Icons.inventory_2_outlined, size: 16, color: color),
            Flexible(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${wrapped.stays ? tr('Stays open') : tr('Wrapped up')} $time', style: const TextStyle(fontWeight: FontWeight.w600)),
                  TextSpan(text: ' · ${wrapped.note}'),
                ]),
                style: theme.textTheme.bodySmall?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// They have more devices than before, which get what is written too.
class _Added extends StatelessWidget {
  const _Added(this.person, this.count);
  final Contact person;
  final int count;

  @override
  Widget build(BuildContext context) => Center(
        child: TextButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => EncryptionScreen.of(person.address, name: person.title, compare: true))),
          icon: const Icon(Icons.devices_outlined, size: 16),
          label: Text(tr('{0} added {1}', [person.title, count == 1 ? tr('another device') : tr('{0} devices', [count])])),
        ),
      );
}

/// Whether [b] came right after [a], from the same side.
bool _together(ChatMessage a, ChatMessage b) =>
    a.mine == b.mine && a.sender == b.sender && b.at.difference(a.at).inMinutes < 3 && !isOfGame(a) && !isOfGame(b);

class _Day extends StatelessWidget {
  const _Day(this.at);
  final DateTime at;

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    final now = DateTime.now();
    final day = at.toLocal();
    final text = DateUtils.isSameDay(day, now)
        ? tr('Today')
        : DateUtils.isSameDay(day, DateUtils.addDaysToDate(now, -1))
            ? tr('Yesterday')
            : words.formatMediumDate(day);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelMedium),
    );
  }
}

/// How the project of an agent is doing.
class _ProjectOf extends ConsumerWidget {
  const _ProjectOf(this.session);
  final Session session;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      switch (ref.watch(boardProvider.select((v) => v.board?.projectOf(session)))) {
        null => const SizedBox.shrink(),
        final project => ProjectPill(project, wide: MediaQuery.sizeOf(context).width >= 600),
      };
}

class LinkNotice extends StatelessWidget {
  const LinkNotice(this.client, {super.key});
  final ChatClient client;

  @override
  Widget build(BuildContext context) {
    final (String text, String label, VoidCallback act)? note = switch (client.state) {
      // It stays while the next try goes on.
      LinkState.lost || LinkState.connecting when client.cutOff => (
          inTailnet(client.account.split('@').last)
              ? tr('Not connected. Is Tailscale on? Messages will be sent later.')
              : tr('Not connected. Messages will be sent later.'),
          tr('Try now'),
          client.wake
        ),
      LinkState.online || LinkState.connecting || LinkState.lost => null,
      LinkState.refused => (
          tr('Couldn\'t sign in to the chat server.'),
          tr('Sign in'),
          () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const AccountScreen())),
        ),
    };
    final notice = note == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            child: Notice(note.$1, action: TextButton(onPressed: note.$3, child: Text(note.$2))),
          );
    // What only the user can put right is said at once.
    if (client.state == LinkState.refused) return notice;
    return Patience(wrong: client.state != LinkState.online, child: notice);
  }
}

class _Bubble extends ConsumerStatefulWidget {
  const _Bubble({
    super.key,
    required this.message,
    required this.session,
    required this.agent,
    required this.asks,
    required this.close,
    required this.last,
    required this.lit,
    this.find,
    required this.onRetry,
    required this.onQuote,
    required this.onPlace,
    required this.onVote,
    required this.onReactions,
    this.onReact,
    this.onReply,
    this.onEdit,
    this.onDelete,
    this.onReport,
    this.onDetails,
    this.onForward,
    this.onStar,
    this.preview,
    this.game,
    this.picture,
    this.marked,
    this.onBare,
    this.starred = false,
    this.options = false,
    this.menu,
    required this.nameOf,
    this.colours = const {},
    this.names,
  });

  /// What to call who wrote something in a group.
  final String Function(String address) nameOf;

  /// See [personColours]. Who left the group has none any more.
  final Map<String, int> colours;

  /// The people in a group, for the @.
  final Mentions? names;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onReport;

  /// Shows whom it reached.
  final VoidCallback? onDetails;
  final VoidCallback? onForward;
  final VoidCallback? onStar;

  /// About a link in it, and how to take that away.
  final LinkPreview? preview;

  /// The game the message is about, in the colour of its text.
  final Widget Function(Color ink)? game;

  /// The picture that a prompt answers, to show the part of it that is to change.
  final String? Function(ChatMessage)? marked;

  /// Of a picture that the bot is making.
  final Widget Function(Color ink)? picture;
  final VoidCallback? onBare;
  final bool starred;
  final String session;

  /// Our own server and agents see everything anyway. With people, a message
  /// that is not encrypted says so.
  final bool agent;

  /// Its questions have buttons, so how to answer them is left out.
  final bool asks;

  /// With the picture bot: what a prompt ends with is shown one by one.
  final bool options;

  /// That of the bot, for the user's own names.
  final PictureMenu? menu;
  final bool lit;
  final Find? find;
  final void Function(Quote) onQuote;
  final void Function(Place) onPlace;
  final VoidCallback? onReply;
  final ChatMessage message;

  /// Right after another one from the same side.
  final bool close;

  /// None from the same side comes right after it.
  final bool last;
  final VoidCallback onRetry;

  /// Sets the reaction, or takes it away with null.
  final void Function(String? emoji) onVote;
  final void Function(String? emoji)? onReact;
  final VoidCallback onReactions;

  @override
  ConsumerState<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends ConsumerState<_Bubble> {
  static const _far = 56.0;

  /// Opens where the message is pressed.
  final _menu = MenuController();
  final _anchor = GlobalKey();
  Pressed? _pressed;
  final _focus = FocusNode();

  /// Around the first choice of the menu.
  final _first = FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void dispose() {
    _focus.dispose();
    _first.dispose();
    super.dispose();
  }

  /// Opens the menu without a mouse. A Mac has no key for it, so Enter does it
  /// too, unless it is for something in the message.
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent || _menu.isOpen) return KeyEventResult.ignored;
    final asked = switch (e.logicalKey) {
      LogicalKeyboardKey.contextMenu => true,
      LogicalKeyboardKey.f10 => HardwareKeyboard.instance.isShiftPressed,
      LogicalKeyboardKey.enter || LogicalKeyboardKey.space => node.hasPrimaryFocus,
      _ => false,
    };
    if (!asked) return KeyEventResult.ignored;
    _openInMiddle();
    WidgetsBinding.instance.addPostFrameCallback((_) => _first.traversalDescendants.firstOrNull?.requestFocus());
    return KeyEventResult.handled;
  }

  void _open(Pressed pressed) {
    if (_anchor.currentContext?.findRenderObject() case final RenderBox box) {
      // It is no swipe any more.
      _down = null;
      setState(() {
        _pulled = 0;
        _pressed = pressed;
      });
      _menu.open(position: box.globalToLocal(pressed.at));
    }
  }

  /// Where a finger went down that may swipe, and how far it has come.
  Offset? _down;
  double _pulled = 0;
  bool _onCode = false;

  /// Reactions that came while it was on the screen.
  final _landed = <String>{};

  @override
  void didUpdateWidget(_Bubble old) {
    super.didUpdateWidget(old);
    List<String> all(ChatMessage m) => [...m.reactions, ?m.myReaction];
    final (was, now) = (all(old.message), all(widget.message));
    _landed
      ..removeWhere((r) => !now.contains(r))
      ..addAll(now.where((r) => !was.contains(r)));
  }

  // By the raw touches: text that can be selected takes the swipes for itself.
  void _onDown(PointerDownEvent e) {
    final code = _onCode;
    _onCode = false;
    _down = code || widget.onReply == null || e.kind != PointerDeviceKind.touch ? null : e.position;
  }

  void _onMove(PointerMoveEvent e) {
    final down = _down;
    if (down == null) return;
    final d = e.position - down;
    if (_pulled == 0) {
      if (d.dy.abs() > 14 || d.dx < -14) _down = null; // scrolling
      if (_down == null || d.dx < 18) return;
    }
    final pulled = (d.dx - 18).clamp(0.01, _far + 16);
    if (_pulled < _far && pulled >= _far) unawaited(HapticFeedback.selectionClick());
    setState(() => _pulled = pulled);
  }

  void _onUp(PointerEvent e) {
    final reply = _pulled >= _far && e is PointerUpEvent;
    _down = null;
    if (_pulled > 0) setState(() => _pulled = 0);
    if (reply) widget.onReply?.call();
  }

  void _openInMiddle() {
    if (_anchor.currentContext?.findRenderObject() case final RenderBox box) {
      _open((at: box.localToGlobal(box.size.center(Offset.zero)), link: null, selected: null));
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: _onDown,
        onPointerMove: _onMove,
        onPointerUp: _onUp,
        onPointerCancel: _onUp,
        child: Semantics(
          customSemanticsActions: {
            CustomSemanticsAction(label: tr('Reply')): ?widget.onReply,
            CustomSemanticsAction(label: tr('Message options')): _openInMiddle,
          },
          child: Stack(
            alignment: Alignment.centerLeft,
            children: [
              if (_pulled > 0)
                Opacity(
                  opacity: min(1, _pulled / _far),
                  child: Icon(Icons.reply, color: Theme.of(context).colorScheme.primary),
                ),
              Transform.translate(offset: Offset(_pulled, 0), child: _bubble(context)),
            ],
          ),
        ),
      );

  Widget _bubble(BuildContext context) {
    final (:message, :close, :onRetry, :onReact) =
        (message: widget.message, close: widget.close, onRetry: widget.onRetry, onReact: widget.onReact);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = message;
    final plain = ChatLook.of(context), colour = m.mine ? null : widget.colours[m.sender];
    final look = colour == null ? plain : plain.byPerson(colour);
    final big = m.retracted || m.urls.isNotEmpty || m.quote != null || m.secrecy == Secrecy.unreadable || widget.find != null
        ? null
        : BigEmoji.parse(m.body);
    // It has no bubble.
    final ink = big != null ? scheme.onSurface : look.ink(mine: m.mine);
    final small = theme.textTheme.labelSmall?.copyWith(color: ink.withValues(alpha: 0.75));
    final time = _timeOf(context, m.at);
    // It changes all the time, which is not worth a word.
    final live = Place.parse(m.body)?.until != null;
    final written = _textOf(m, widget.asks && !m.mine);
    // What is searched for could be in them.
    final prompt = widget.options && m.mine && !m.retracted && widget.find == null ? PicturePrompt.parse(written) : null;
    final text = prompt?.prompt ?? written;
    // What is looked for in each piece: the place is counted over all of them.
    final parts = <(Piece, Find?)>[];
    var before = 0;
    for (final p in pieces(text)) {
      final find = widget.find;
      if (find == null) {
        parts.add((p, null));
        continue;
      }
      final n = placesOf(find.words, p.isCode ? p.text : shownText(p.text, agent: widget.agent, names: widget.names)).length;
      final at = (find.current ?? -1) - before;
      parts.add((p, (words: find.words, current: at >= 0 && at < n ? at : null)));
      before += n;
    }
    final pictures = m.urls.where(isPicture).toList();
    final poll = widget.agent || m.retracted ? null : Poll.parse(text);
    // Without encryption it is one of the files too.
    final gif = widget.agent ? null : Gif.parse(m.body);
    final sticker = !m.retracted && m.quote == null && text.isEmpty && m.urls.length == 1 && isSticker(m.urls.single);
    final reactions = [for (final r in [...m.reactions, ?m.myReaction]) if (poll?.voted(r) == null) r];
    final react = onReact;
    final options = _options(
      onEdit: widget.onEdit,
      onDelete: widget.onDelete,
      onReport: widget.onReport,
      onDetails: widget.onDetails,
      onForward: widget.onForward,
      onStar: widget.onStar,
      starred: widget.starred,
    );
    // What can be read in it, without what draws something else.
    final words = m.retracted || sticker || gif != null || poll != null || Place.parse(text) != null || SharedTheme.parse(text) != null || widget.picture != null || widget.game != null
        ? ''
        : [for (final p in pieces(text)) p.isCode ? p.text : shownText(p.text, agent: widget.agent, names: widget.names)].join('\n').trim();
    final pressed = _pressed;
    final choices = [
      if (react != null) _EmojiRow(current: m.myReaction, onReact: react, onAnother: () => unawaited(_anotherEmoji(context, ref, react))),
      if (widget.onReply case final reply?)
        MenuItemButton(leadingIcon: const Icon(Icons.reply), onPressed: reply, child: Text(tr('Reply'))),
      if (pressed?.link case final link?)
        MenuItemButton(leadingIcon: const Icon(Icons.link), onPressed: () => copyText(context, link), child: Text(tr('Copy link'))),
      if (words.isNotEmpty) ...[
        MenuItemButton(leadingIcon: const Icon(Icons.copy), onPressed: () => copyText(context, pressed?.selected ?? words), child: Text(tr('Copy'))),
        // With a mouse it can be selected where it is.
        if (!onComputer)
          MenuItemButton(leadingIcon: const Icon(Icons.text_fields), onPressed: () => selectText(context, words), child: Text(tr('Select text'))),
      ],
      ...options,
    ];
    return Align(
      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: LayoutBuilder(
        builder: (context, box) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            MenuAnchor(
              controller: _menu,
              childFocusNode: _focus,
              menuChildren: [
                for (final (i, choice) in choices.indexed) i == 0 ? Focus(focusNode: _first, child: choice) : choice,
              ],
              child: Focus(
                focusNode: _focus,
                canRequestFocus: onComputer && choices.isNotEmpty,
                onKeyEvent: choices.isEmpty ? null : _onKey,
                onFocusChange: (_) => setState(() {}),
                child: PressArea(
                key: _anchor,
                onPressed: choices.isEmpty ? (_) {} : _open,
                child: Container(
              margin: EdgeInsets.only(top: close ? 3 : 10),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.86),
              // Never null: what is inside would be made anew, and lose what is selected.
              foregroundDecoration: _focus.hasPrimaryFocus && FocusManager.instance.highlightMode == FocusHighlightMode.traditional
                  ? BoxDecoration(border: Border.all(color: scheme.primary, width: 2), borderRadius: BorderRadius.circular(8))
                  : const BoxDecoration(),
              decoration: big == null && !sticker || widget.lit
                  ? look.bubble(mine: m.mine, last: widget.last, lit: widget.lit ? scheme.primary : null)
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (m.sender case final sender? when !close)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Text(widget.nameOf(sender),
                          style: theme.textTheme.labelMedium?.copyWith(color: look.accent, fontWeight: FontWeight.w600)),
                    ),
                  if (m.quote case final quote? when !m.retracted)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: InkWell(
                        onTap: () => widget.onQuote(quote),
                        child: _QuoteView(quote, session: quote.sender == null ? widget.session : widget.nameOf(quote.sender!), color: ink,
                            who: switch (widget.colours[quote.sender]) { final c? when !quote.mine => personInk(c, m.mine ? look.mine.first : look.theirs), _ => null }, agent: widget.agent, names: widget.names),
                      ),
                    ),
                  if (m.retracted)
                    Text(tr('Message deleted'), style: TextStyle(color: ink, fontStyle: FontStyle.italic))
                  else ...[
                    if (pictures.length > 1) PictureGrid(pictures),
                    if (sticker) StickerView(m.urls.single),
                    for (final url in gif == null && !sticker ? m.urls : const <String>[])
                      if (isSound(url))
                        VoiceView(url, color: ink)
                      else if (isVideo(url))
                        VideoTile(url)
                      else if (pictures.length < 2 || !isPicture(url))
                        FileView(url),
                    if (m.secrecy == Secrecy.unreadable)
                      Text(unreadableText, style: TextStyle(color: ink, fontStyle: FontStyle.italic)),
                    if (big != null)
                      BigEmojiView(big, fresh: DateTime.now().difference(m.at).inSeconds.abs() < 10)
                    else if (Place.parse(text) case final place?)
                      PlaceCard(place, color: ink, mine: m.mine, onTap: () => widget.onPlace(place))
                    else if (SharedTheme.parse(text) case final shared?)
                      ThemeCard(shared, color: ink, mine: m.mine)
                    else if (widget.picture case final picture? when widget.find == null)
                      picture(ink)
                    else if (widget.game case final game?)
                      game(ink)
                    else if (gif != null)
                      GifView(gif)
                    else if (poll != null)
                      PollCard(poll, votes: m.reactions, mine: m.myReaction, color: ink, onVote: widget.onVote)
                    else if (text.isNotEmpty)
                      for (final (piece, find) in parts)
                        piece.isCode
                            // It scrolls sideways itself.
                            ? Listener(onPointerDown: (_) => _onCode = true, child: CodeBlock(piece.text, piece.language!, find: find))
                            : _Linked(piece.text, look.text(ink), agent: widget.agent, find: find, names: widget.names),
                    if (widget.preview case final preview?) LinkArea((_) => preview.url, child: PreviewCard(preview, color: ink, onRemove: widget.onBare!)),
                    if (prompt?.mask case final mask? when isSealedFile(mask))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: MarkedPicture(mask: mask, picture: widget.marked?.call(m) ?? m.urls.where(isPicture).firstOrNull),
                      ),
                    if (prompt != null && prompt.words(widget.menu).isNotEmpty) SentOptions(prompt.words(widget.menu), color: ink),
                  ],
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (widget.starred) Icon(Icons.star, size: 11, color: small?.color, semanticLabel: tr('Starred')),
                      Text(m.edited && !m.retracted && !live ? tr('{0}, edited', [time]) : time, style: small),
                      if (!widget.agent && (m.secrecy == Secrecy.plain || m.secrecy == Secrecy.unverified))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 3,
                          children: [
                            Icon(m.secrecy == Secrecy.plain ? Icons.lock_open : Icons.gpp_maybe_outlined, size: 11, color: small?.color),
                            Text(m.secrecy == Secrecy.plain ? tr('Not encrypted') : tr('From a device you switched off'), style: small),
                          ],
                        ),
                      if (m.mine && (!m.retracted || m.delivery == Delivery.waiting)) _Tick(live && m.edited && m.delivery == Delivery.waiting ? Delivery.sent : m.delivery, small?.color),
                    ],
                  ),
                  if (m.delivery == Delivery.failed && !m.retracted)
                    TextButton(onPressed: onRetry, child: Text(tr('{0}. Send again', [m.error ?? tr('Not sent')]))),
                ],
              ),
            ),
              ),
              ),
            ),
            if (reactions.isNotEmpty)
              _Reactions(
                reactions,
                landed: _landed,
                mine: m.myReaction,
                onTap: widget.onReactions,
                width: box.maxWidth * 0.86,
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _delete(BuildContext context, ChatClient client, String chat, String name, List<ChatMessage> row, List<ChatMessage> gone) async {
  // True: for both sides.
  final all = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(row.length == 1 ? tr('Delete this message?') : tr('Delete {0} messages?', [row.length])),
      content: Text(gone.isEmpty
          ? tr('Only removed from this device.')
          : tr('“Delete for me” only affects this device. With “Delete for everyone”, {0} may already have seen it, and some apps keep it.', [name])),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Delete for me'))),
        if (gone.isNotEmpty)
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Delete for everyone'))),
      ],
    ),
  );
  if (all == null) return;
  if (!all) return client.deleteHere(chat, row);
  for (final m in gone) {
    client.delete(chat, m);
  }
}

/// Who reacted with what. [onTake] takes back one's own.
void _whoReacted(BuildContext context, ChatClient client, String chat, String other, List<String> ids, VoidCallback? onTake) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 480),
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final r in client.store.whoReacted(chat, ids))
              ListTile(
                title: Text(r.mine ? tr('You') : r.sender == null ? other : nameOf(client, r.sender!)),
                subtitle: r.mine && onTake != null ? Text(tr('Tap to remove')) : null,
                trailing: Text(r.emoji, style: const TextStyle(fontSize: 24)),
                onTap: !r.mine || onTake == null
                    ? null
                    : () {
                        Navigator.of(context).pop();
                        onTake();
                      },
              ),
          ],
        ),
      ),
    );

/// Below a message, half over its edge: a small bubble for each emoji.
class _Reactions extends StatelessWidget {
  const _Reactions(this.emojis, {required this.landed, required this.mine, required this.onTap, required this.width});
  final List<String> emojis;

  /// Those that just came.
  final Set<String> landed;

  /// The one given here.
  final String? mine;

  /// Shows who gave them.
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final count = <String, int>{};
    for (final e in emojis) {
      count[e] = (count[e] ?? 0) + 1;
    }
    return Transform.translate(
      offset: const Offset(0, -5),
      child: Container(
        constraints: BoxConstraints(maxWidth: width),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final MapEntry(key: emoji, value: n) in count.entries)
              Pop(
                key: ValueKey(emoji),
                fresh: landed.contains(emoji),
                count: n,
                child: Semantics(
                button: true,
                hint: tr('Who reacted'),
                child: Material(
                  color: emoji == mine ? scheme.secondaryContainer : scheme.surfaceContainerHighest,
                  // In the colour behind it, which cuts it out of the message.
                  shape: StadiumBorder(side: BorderSide(color: scheme.surface, width: 2)),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          Text(emoji, style: const TextStyle(fontSize: 14, height: 1.2)),
                          if (n > 1)
                            Text('$n',
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: emoji == mine ? scheme.onSecondaryContainer : scheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              ),
          ],
        ),
      ),
    );
  }
}

/// What can be done with a message, as far as it is given.
List<Widget> _options({VoidCallback? onEdit, VoidCallback? onDelete, VoidCallback? onForward, VoidCallback? onStar, VoidCallback? onReport, VoidCallback? onDetails, bool starred = false}) => [
      if (onForward != null)
        MenuItemButton(leadingIcon: const Icon(Icons.forward), onPressed: onForward, child: Text(tr('Forward'))),
      if (onStar != null)
        MenuItemButton(
            leadingIcon: Icon(starred ? Icons.star : Icons.star_border), onPressed: onStar, child: Text(starred ? tr('Unstar') : tr('Star'))),
      if (onEdit != null)
        MenuItemButton(leadingIcon: const Icon(Icons.edit_outlined), onPressed: onEdit, child: Text(tr('Edit'))),
      if (onDetails != null)
        MenuItemButton(leadingIcon: const Icon(Icons.info_outline), onPressed: onDetails, child: Text(tr('Message details'))),
      if (onDelete != null)
        MenuItemButton(leadingIcon: const Icon(Icons.delete_outline), onPressed: onDelete, child: Text(tr('Delete'))),
      if (onReport != null)
        MenuItemButton(leadingIcon: const Icon(Icons.flag_outlined), onPressed: onReport, child: Text(tr('Report'))),
    ];

/// On a card, which has no menu of its own to press for.
class _MoreButton extends StatelessWidget {
  const _MoreButton(this.options, {required this.color});
  final List<Widget> options;
  final Color color;

  @override
  Widget build(BuildContext context) => MenuAnchor(
        menuChildren: options,
        builder: (_, menu, _) => IconButton(
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          tooltip: tr('Message options'),
          icon: Icon(Icons.more_horiz, size: 17, color: color),
        ),
      );
}

/// A few lines of the message that is answered.
class _QuoteView extends StatelessWidget {
  const _QuoteView(this.quote, {required this.session, required this.color, required this.agent, this.who, this.names});

  /// The colour of the person quoted.
  final Color? who;
  final Mentions? names;
  final bool agent;
  final Quote quote;
  final String session;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(8, 1, 0, 1),
        decoration: BoxDecoration(border: Border(left: BorderSide(color: who ?? color.withValues(alpha: 0.5), width: 3))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(quote.mine ? tr('You') : session,
                style: TextStyle(color: who ?? color, fontSize: 12.5, fontWeight: FontWeight.w600)),
            Text(
              quote.text.isEmpty ? tr('An earlier message') : shownText(shownQuote(quote.text), agent: agent, names: names).replaceAll(RegExp(r'\s+'), ' '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color.withValues(alpha: 0.8), fontSize: 13),
            ),
          ],
        ),
      );
}

Future<void> _anotherEmoji(BuildContext context, WidgetRef ref, void Function(String) onReact) async {
  // The message can be off the screen by the time one is chosen.
  final recent = ref.read(recentEmojisProvider.notifier);
  final emoji = await pickEmoji(context);
  if (emoji == null) return;
  unawaited(recent.used(emoji));
  onReact(emoji);
}

/// In a menu: the usual emojis to react with, and a way to all others.
class _EmojiRow extends StatelessWidget {
  const _EmojiRow({required this.current, required this.onReact, required this.onAnother});
  static const _choices = ['👍', '❤️', '😂', '🎉', '🤔', '👎'];
  final String? current;
  final void Function(String?) onReact;
  final VoidCallback onAnother;

  /// The usual ones, with the one given in front when it is another.
  List<String> get _shown => switch (current) {
        final given? when !_choices.contains(given) => [given, ..._choices.take(_choices.length - 1)],
        _ => _choices,
      };

  @override
  Widget build(BuildContext context) {
    void choose(VoidCallback then) {
      MenuController.maybeOf(context)?.close();
      then();
    }

    final style = IconButton.styleFrom(
      fixedSize: const Size.square(44),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          for (final e in _shown)
            IconButton(
              isSelected: e == current,
              style: e == current
                  ? style.copyWith(backgroundColor: WidgetStatePropertyAll(Theme.of(context).colorScheme.secondaryContainer))
                  : style,
              tooltip: e == current ? tr('Remove {0}', [e]) : tr('React with {0}', [e]),
              onPressed: () => choose(() => onReact(e == current ? null : e)),
              icon: Text(e, style: const TextStyle(fontSize: 22)),
            ),
          IconButton(style: style, tooltip: tr('Another emoji'), onPressed: () => choose(onAnother), icon: const Icon(Icons.add)),
        ],
      ),
    );
  }
}

class _Tick extends StatelessWidget {
  const _Tick(this.delivery, this.color);
  final Delivery delivery;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (delivery) {
      Delivery.waiting => (Icons.schedule, tr('Waiting to be sent')),
      Delivery.sent => (Icons.done, tr('Sent')),
      Delivery.delivered => (Icons.done_all, tr('Delivered')),
      Delivery.read => (Icons.done_all, tr('Read')),
      Delivery.failed => (Icons.error_outline, tr('Not sent')),
    };
    return Icon(
      icon,
      size: 15,
      semanticLabel: label,
      color: switch (delivery) {
        Delivery.read => stateColor(context, SessionState.busy),
        Delivery.failed => Theme.of(context).colorScheme.error,
        _ => color,
      },
    );
  }
}

/// Text that can be selected, with its Markdown shown. Web addresses are links,
/// and a tap on `code` copies it.
class _Linked extends StatefulWidget {
  const _Linked(this.text, this.style, {required this.agent, this.find, this.names});
  final Mentions? names;
  final Find? find;

  /// Written in an agent's chat.
  final bool agent;
  final String text;
  final TextStyle style;

  @override
  State<_Linked> createState() => _LinkedState();
}

class _LinkedState extends State<_Linked> {
  final _taps = <TapGestureRecognizer>[];
  late List<InlineSpan> _spans = _parse();


  /// Where the links are in the text that is shown.
  final _links = <(TextRange, String)>[];

  String? _linkAt(Offset at) {
    final text = _links.isEmpty ? null : editableIn(context);
    if (text == null) return null;
    final here = text.globalToLocal(at);
    for (final (range, url) in _links) {
      final boxes = text.getBoxesForSelection(TextSelection(baseOffset: range.start, extentOffset: range.end));
      // A finger is not that exact.
      if (boxes.any((b) => b.toRect().inflate(4).contains(here))) return url;
    }
    return null;
  }

  List<InlineSpan> _parse() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
    _links.clear();
    final spans = <InlineSpan>[];
    var at = 0;
    for (final b in bitsOf(widget.text, agent: widget.agent, names: widget.names)) {
      spans.add(_span(b));
      if (b.url case final url?) _links.add((TextRange(start: at, end: at + b.text.length), url));
      at += b.text.length;
    }
    return spans;
  }

  TextSpan _span(Bit b) {
    TapGestureRecognizer? tap;
    if (b.url != null || b.code) {
      tap = TapGestureRecognizer()..onTap = b.url == null ? () => copyText(context, b.text) : () => openLink(b.url!);
      _taps.add(tap);
    }
    final size = (widget.style.fontSize ?? 15) + switch (b.heading) { 0 => 0, 1 => 4, 2 => 2.5, _ => 1 };
    final line = [if (b.url != null) TextDecoration.underline, if (b.struck) TextDecoration.lineThrough];
    final style = (b.code ? codeStyle : const TextStyle()).copyWith(
      fontSize: b.code ? size - 1.5 : (b.heading > 0 ? size : null),
      backgroundColor: b.code || b.me ? widget.style.color?.withValues(alpha: b.me ? 0.18 : 0.12) : null,
      color: b.quiet ? widget.style.color?.withValues(alpha: 0.75) : null,
      fontWeight: b.bold || b.named ? FontWeight.w700 : null,
      fontStyle: b.italic ? FontStyle.italic : null,
      decoration: line.isEmpty ? null : TextDecoration.combine(line),
    );
    return TextSpan(text: b.text, recognizer: tap, style: style);
  }

  @override
  void didUpdateWidget(_Linked old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text || old.style != widget.style || old.agent != widget.agent || old.names?.shown(old.text) != widget.names?.shown(widget.text)) _spans = _parse();
  }

  @override
  void dispose() {
    for (final t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LinkArea(_linkAt, child: FoundText(TextSpan(children: _spans), style: widget.style, find: widget.find));
}

/// A website in few words.
String siteName(Uri site) => site.host.replaceFirst('www.', '') + (site.path.length > 1 ? site.path : '');

void openLink(String url) {
  final uri = Uri.tryParse(url);
  // Whoever writes a message picks the address: nothing but the web.
  if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) return;
  unawaited(launchUrl(uri, mode: LaunchMode.externalApplication).then<void>((_) {}, onError: (_) {}));
}

/// Copies a link or a bit of code, and says so.
void copyText(BuildContext context, String text) {
  final messenger = ScaffoldMessenger.of(context);
  unawaited(Clipboard.setData(ClipboardData(text: text)).then((_) {
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(_notice(Text(tr('Copied: {0}', [text]), maxLines: 1, overflow: TextOverflow.ellipsis), seconds: 2));
  }));
}

class FileView extends StatelessWidget {
  const FileView(this.url, {super.key});
  final String url;

  @override
  Widget build(BuildContext context) {
    final sealed = isSealedFile(url);
    final name = fileName(url);
    final picture = isPicture(url);
    if (sealed) return SealedFileView(url, name: name, picture: picture);
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [const Icon(Icons.insert_drive_file_outlined), Flexible(child: Text(name))],
    );
    return Semantics(
      button: true,
      label: picture ? tr('Picture {0}', [name]) : null,
      child: InkWell(
        onTap: () => picture ? showPictures(context, [url], 0) : openLink(url),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: picture
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320, minHeight: 48, minWidth: 48),
                    child: Image.network(url, cacheWidth: 1200, errorBuilder: (_, _, _) => row),
                  ),
                )
              : row,
        ),
      ),
    );
  }
}

/// Below a picture that the bot made: to have it made once more.
class _Repeats extends StatelessWidget {
  const _Repeats(this.onRepeat, {this.onUpscale, this.onExtend});
  final VoidCallback? onExtend;
  final void Function(int times)? onUpscale;
  final void Function(Repeat) onRepeat;

  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      textStyle: Theme.of(context).textTheme.labelMedium,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 4),
      child: Wrap(
        spacing: 6,
        children: [
          for (final how in Repeat.values)
            OutlinedButton.icon(
              onPressed: () => onRepeat(how),
              style: style,
              icon: Icon(switch (how) { Repeat.again => Icons.refresh, Repeat.seed => Icons.grass, Repeat.settings => Icons.tune }, size: 16),
              label: Text(how.label),
            ),
          if (onExtend != null)
            OutlinedButton.icon(onPressed: onExtend, style: style, icon: const Icon(Icons.open_with, size: 16), label: Text(tr('Extend'))),
          if (onUpscale case final upscale?)
            _Times(
              upscale,
              (toggle) => OutlinedButton.icon(onPressed: toggle, style: style, icon: const Icon(Icons.zoom_out_map, size: 16), label: Text(tr('Upscale'))),
            ),
        ],
      ),
    );
  }
}

Future<void> _extend(BuildContext context, String url, OnExtend onExtend) =>
    extendPicture(context, PictureView(url, fit: BoxFit.cover, width: 480), onExtend);

/// Asks how many times as large.
class _Times extends StatelessWidget {
  const _Times(this.onChosen, this.button);
  final void Function(int times) onChosen;
  final Widget Function(VoidCallback toggle) button;

  @override
  Widget build(BuildContext context) => MenuAnchor(
        menuChildren: [for (final n in [2, 3]) MenuItemButton(onPressed: () => onChosen(n), child: Text('$n×'))],
        builder: (_, menu, _) => button(() => menu.isOpen ? menu.close() : menu.open()),
      );
}

/// What the picture bot can do with one picture, as small buttons.
class _PictureTools extends StatelessWidget {
  const _PictureTools({this.onMark, this.onExtend, this.onUpscale});

  /// To say which part of it is to change.
  final VoidCallback? onMark;
  final VoidCallback? onExtend;
  final void Function(int times)? onUpscale;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onMark != null) IconButton(onPressed: onMark, tooltip: tr('Mark an area'), icon: const Icon(Icons.brush_outlined, size: 18)),
          if (onExtend != null) IconButton(onPressed: onExtend, tooltip: tr('Extend'), icon: const Icon(Icons.open_with, size: 18)),
          if (onUpscale case final upscale?)
            _Times(upscale, (toggle) => IconButton(onPressed: toggle, tooltip: tr('Upscale'), icon: const Icon(Icons.zoom_out_map, size: 18))),
        ],
      );
}

class _Composer extends ConsumerStatefulWidget {
  const _Composer({required this.client, required this.chat, required this.session, required this.agent});
  final bool agent;
  final String session;
  final ChatClient client;
  final String chat;

  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  final _overlay = OverlayPortalController()..show();
  final _aboveField = LayerLink();
  final _box = GlobalKey();
  late final _text = TextEditingController(text: widget.client.drafts[widget.chat]);
  final _focus = FocusNode();
  late Quote? _quote = widget.client.answering(widget.chat);

  /// The picture that is answered.
  late String? _answered = widget.client.pictureBehind(widget.chat, _quote);
  late String? _editing = widget.client.editing(widget.chat)?.id;

  @override
  void didUpdateWidget(_Composer old) {
    super.didUpdateWidget(old);
    _lookAsked();
    final quote = widget.client.answering(widget.chat);
    // Something was shared to this chat.
    final draft = widget.client.drafts[widget.chat] ?? '';
    if (draft != _text.text) {
      _text.value = TextEditingValue(text: draft, selection: TextSelection.collapsed(offset: draft.length));
    }
    // Chosen just now: what comes next is typing.
    final editing = widget.client.editing(widget.chat)?.id;
    if (quote != null && quote != _quote || editing != null && editing != _editing) _focus.requestFocus();
    if (quote != _quote) _answered = widget.client.pictureBehind(widget.chat, quote);
    _quote = quote;
    _editing = editing;
  }

  @override
  void initState() {
    super.initState();
    _text.addListener(_changed);
    _lookAsked();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// For the `:letters` before the cursor.
  List<Emoji> _emojis = const [];

  /// For the `@letters` there, in a group.
  List<Named> _people = const [];
  int _chosen = 0;

  /// Where the letters start that the user closed the suggestions for.
  int? _unwanted;
  String _before = '';

  void _changed() {
    final TextEditingValue(:text, :selection) = _text.value;
    widget.client
      ..drafts[widget.chat] = text
      ..typed(widget.chat, text)
      ..lookAt(widget.chat, text);
    final cursor = selection.isCollapsed ? selection.baseOffset : -1;
    final longer = text.length == _before.length + 1;
    final (before, smiley) = (_before, _smiley);
    _before = text;
    // Backspace right after a smiley became an emoji gives the smiley back.
    if (smiley != null && text != before) {
      _smiley = null;
      final (:typed, :now, :at, :emoji) = smiley;
      if (before == now && text == now.replaceRange(at, at + emoji.length, '')) {
        _text.value = TextEditingValue(text: typed, selection: TextSelection.collapsed(offset: at + typed.length - now.length + emoji.length));
        return;
      }
    }
    // Only as its last colon is typed: not when the cursor passes by.
    if (longer) {
      if (emojiFinished(text, cursor) case final done?) return _put(done.start, done.emoji.text);
      if (smileyTyped(text, cursor) case final s?) {
        final now = text.replaceRange(s.start, s.end, s.emoji);
        _text.value = TextEditingValue(text: now, selection: TextSelection.collapsed(offset: cursor + now.length - text.length));
        // With a space after it, backspace takes that first.
        if (s.end == cursor) _smiley = (typed: text, now: now, at: s.start, emoji: s.emoji);
        return;
      }
    }
    final at = mentionTyped(text, cursor);
    final typed = emojiTyped(text, cursor);
    if ((at ?? typed) == null || (at?.start ?? typed?.start) != _unwanted) _unwanted = null;
    final people = at == null || _unwanted != null ? const <Named>[] : widget.client.mentions(widget.chat)?.find(at.letters) ?? const <Named>[];
    final emojis = typed == null || _unwanted != null
        ? const <Emoji>[]
        : findEmojis(typed.letters, recent: ref.read(recentEmojisProvider), limit: EmojiSuggestions.most);
    if (emojis.isEmpty && _emojis.isEmpty && people.isEmpty && _people.isEmpty) return;
    setState(() {
      if (!listEquals(emojis, _emojis) || !listEquals(people, _people)) _chosen = 0;
      _people = people;
      _emojis = emojis;
    });
  }

  /// The smiley that just became an emoji, to undo it.
  ({String typed, String now, int at, String emoji})? _smiley;

  /// What is written, with a smiley at the very end that could still have
  /// become something else.
  String get _written {
    final text = _text.text;
    final s = smileyTyped(text, text.length, last: true);
    // One of the others was given back.
    return s == null || smileyTyped(text, text.length) != null ? text : text.replaceRange(s.start, s.end, s.emoji);
  }

  /// Puts an emoji where the cursor is, in place of what comes after [start].
  void _put(int? start, String emoji) {
    final all = _text.text;
    final at = _text.selection.isValid ? _text.selection : TextSelection.collapsed(offset: all.length);
    final from = start ?? at.start;
    _text.value = TextEditingValue(
      text: all.replaceRange(from, at.end, emoji),
      selection: TextSelection.collapsed(offset: from + emoji.length),
    );
    unawaited(ref.read(recentEmojisProvider.notifier).used(emoji));
  }

  void _named(Named who) {
    final (all, cursor) = (_text.text, _text.selection.baseOffset);
    final typed = mentionTyped(all, cursor);
    if (typed == null) return;
    // Two with the same name are told apart by their addresses.
    final same = _people.where((p) => p.name.toLowerCase() == who.name.toLowerCase()).length > 1;
    final name = '@${same ? who.short : who.name} ';
    _text.value = TextEditingValue(
      text: all.replaceRange(typed.start, cursor, name),
      selection: TextSelection.collapsed(offset: typed.start + name.length),
    );
  }

  void _suggested(Emoji emoji) {
    final typed = emojiTyped(_text.text, _text.selection.baseOffset);
    if (typed != null) _put(typed.start, emoji.text);
  }

  /// From the keyboard to the emojis, and back.
  void _switch() {
    final place = ref.read(emojiPlaceProvider.notifier);
    if (ref.read(emojiPlaceProvider) != EmojiPlace.open) {
      place.open();
      // Only the keyboard goes: the cursor stays.
      if (_focus.hasFocus) unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
      return;
    }
    place.leave();
    if (_focus.hasFocus) {
      unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.show'));
    } else {
      _focus.requestFocus();
    }
  }

  Future<void> _sticker(Uint8List bytes) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.client.sendSticker(widget.chat, bytes);
    } on LinkError {
      messenger.showSnackBar(_notice(Text(tr('Couldn\'t send the sticker. Try again in a moment.'))));
    }
  }

  void _held(BigEmoji big) {
    widget.client.send(widget.chat, big.message);
    unawaited(ref.read(recentEmojisProvider.notifier).used(big.text));
  }

  /// Takes away what is selected, or the character before the cursor.
  void _delete() {
    final TextEditingValue(:text, :selection) = _text.value;
    final at = selection.isValid ? selection : TextSelection.collapsed(offset: text.length);
    final from = at.isCollapsed ? text.substring(0, at.start).characters.skipLast(1).string.length : at.start;
    _text.value = TextEditingValue(text: text.replaceRange(from, at.end, ''), selection: TextSelection.collapsed(offset: from));
  }

  Future<void> _mark(Attachment f) async {
    final messenger = ScaffoldMessenger.of(context);
    final (:client, :chat) = (client: widget.client, chat: widget.chat);
    try {
      final mask = await markArea(context, f.bytes);
      if (mask != null && identical(f, client.toMark(chat))) client.mark(chat, mask);
    } on Exception {
      if (messenger.mounted) messenger.showSnackBar(_notice(Text(tr('Can\'t open {0}.', [f.name]))));
    }
  }

  /// Sends the picture, and the bot's [order] as an answer to it.
  Future<void> _order(Attachment f, void Function(Quote) order) async {
    final messenger = ScaffoldMessenger.of(context);
    final (:client, :chat) = (client: widget.client, chat: widget.chat);
    if (client.state != LinkState.online) {
      messenger.showSnackBar(_notice(Text(tr('Not connected. Send the files once you\'re back online.'))));
      return;
    }
    try {
      if (await client.sendPicture(chat, f) case final sent?) order(sent);
    } on LinkError catch (e) {
      if (messenger.mounted) messenger.showSnackBar(_notice(Text(e.message)));
    }
  }

  Future<void> _markAnswered(Quote quote, String url) async {
    final messenger = ScaffoldMessenger.of(context);
    final (:client, :chat) = (client: widget.client, chat: widget.chat);
    try {
      final bytes = await pictureBytes(ref, url);
      final mask = mounted ? await markArea(context, bytes) : null;
      if (mask != null && client.answering(chat) == quote) client.mark(chat, mask);
    } on Exception {
      if (messenger.mounted) messenger.showSnackBar(_notice(Text(tr('Couldn\'t load the picture.'))));
    }
  }

  bool _looking = false;

  /// Shows new files large, when that was asked.
  void _lookAsked() {
    final asked = widget.client.takeLookOver(widget.chat);
    if (asked == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_look(note: asked.note));
    });
  }

  Future<void> _look({Attachment? first, String? note}) async {
    if (_looking || widget.client.attached(widget.chat).isEmpty) return;
    _looking = true;
    _focus.unfocus();
    ref.read(emojiPlaceProvider.notifier).close();
    final (:client, :chat) = (client: widget.client, chat: widget.chat);
    final send = await lookOver(context, client, chat, first: first, note: note);
    _looking = false;
    if (!mounted) return;
    final draft = client.drafts[chat] ?? '';
    if (draft != _text.text) _text.value = TextEditingValue(text: draft, selection: TextSelection.collapsed(offset: draft.length));
    if (send) await _send();
  }

  /// A picture or GIF from the keyboard itself (Android).
  Future<void> _inserted(KeyboardInsertedContent content) async {
    final bytes = content.data;
    if (bytes == null) return;
    await addFiles(ScaffoldMessenger.of(context), widget.client, widget.chat,
        [XFile.fromData(bytes, mimeType: content.mimeType)]);
  }

  Future<void> _send() async {
    final (:client, :chat) = (client: widget.client, chat: widget.chat);
    if (client.isSending(chat)) return;
    if (client.editing(chat) != null) {
      if (_text.text.trim().isNotEmpty) client.endEdit(chat, _written);
      return;
    }
    if (client.marked(chat) != null && _text.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(_notice(Text(tr('Write what should be in the marked area.'))));
      return;
    }
    if (client.attached(chat).isEmpty && client.marked(chat) == null) {
      if (_text.text.trim().isEmpty) return;
      if (client.lacksPicture(chat, _written)) {
        ScaffoldMessenger.of(context).showSnackBar(_notice(Text(tr('Add a picture to edit, or reply to one.'))));
        return;
      }
      client.send(chat, client.withPictureOptions(chat, _written));
      _text.clear();
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    // Files go up at once, so they need the connection.
    if (client.state != LinkState.online) {
      messenger.showSnackBar(_notice(Text(tr('Not connected. Send the files once you\'re back online.'))));
      return;
    }
    try {
      final kind = client.kindOfPrompt(chat, _written);
      final options = client.takesOptions(chat) ? client.pictureOptions(chat, kind) : null;
      final sent = options?.addTo(_written) ?? _written;
      await client.sendWithFiles(chat, sent);
      // For one time only, and only now is it gone.
      if (options?.seed != null && sent != _written && PictureOptions.takesSeed(_written)) client.setPictureOptions(chat, kind, options!.withSeed(null));
      if (mounted) _text.clear();
    } on LinkError catch (e) {
      if (messenger.mounted) messenger.showSnackBar(_notice(Text(e.message)));
    }
  }

  /// Enter sends on a computer, shift+Enter starts a line. A phone's Enter always
  /// starts a line: it has the button.
  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if ((_people.isNotEmpty || _emojis.isNotEmpty) && e is! KeyUpEvent && !_text.value.isComposingRangeValid) {
      switch (e.logicalKey) {
        case LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.arrowUp:
          final step = e.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1;
          setState(() => _chosen = (_chosen + step) % (_people.isEmpty ? _emojis.length : _people.length));
          return KeyEventResult.handled;
        case LogicalKeyboardKey.enter || LogicalKeyboardKey.tab:
          _people.isEmpty ? _suggested(_emojis[_chosen]) : _named(_people[_chosen]);
          return KeyEventResult.handled;
        case LogicalKeyboardKey.escape:
          setState(() {
            final cursor = _text.selection.baseOffset;
            _unwanted = (mentionTyped(_text.text, cursor)?.start) ?? emojiTyped(_text.text, cursor)?.start;
            _people = const [];
            _emojis = const [];
          });
          return KeyEventResult.handled;
      }
    }
    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape && ref.read(emojiPlaceProvider) == EmojiPlace.open) {
      ref.read(emojiPlaceProvider.notifier).close();
      return KeyEventResult.handled;
    }
    if (!onComputer ||
        e is! KeyDownEvent ||
        e.logicalKey != LogicalKeyboardKey.enter ||
        HardwareKeyboard.instance.isShiftPressed ||
        // Enter here picks a suggestion of the input method.
        _text.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    unawaited(_send());
    return KeyEventResult.handled;
  }

  /// Goes out at once, as a message of its own: what is typed stays.
  Future<void> _locate() async {
    final (client, chat) = (widget.client, widget.chat);
    final live = ref.read(liveProvider.notifier);
    final picked = await pickLocation(context, to: widget.session, live: !widget.agent);
    if (picked == null) return;
    if (picked.time case final time?) {
      used(Feature.liveLocation);
      live.start(chat, picked.place, time);
    } else {
      used(Feature.location);
      client.send(chat, picked.place.message);
    }
  }

  Future<void> _poll() async {
    final (client, chat) = (widget.client, widget.chat);
    if (await askPoll(context) case final poll?) {
      used(Feature.poll);
      client.send(chat, poll.message);
    }
  }

  Future<void> _game() async {
    final chat = widget.chat, open = ref.read(openGameProvider.notifier);
    if (await newGame(context, widget.client, chat) case final id?) open.open(chat, id);
  }

  bool _recording = false;

  Future<void> _record() async {
    // It would be heard in the recording.
    await ref.read(playingProvider.notifier).stop();
    if (!mounted) return;
    ref.read(emojiPlaceProvider.notifier).close();
    setState(() => _recording = true);
  }

  Future<void> _recorded(Uint8List? bytes, {String? problem}) async {
    final (client, chat, messenger) = (widget.client, widget.chat, ScaffoldMessenger.of(context));
    setState(() => _recording = false);
    if (problem != null) messenger.showSnackBar(_notice(Text(problem)));
    if (bytes == null || bytes.isEmpty) return;
    client.attach(chat, Attachment(name: recordingName, bytes: bytes, mime: 'audio/mp4'));
    // If it can't go now, it stays with the message, to be sent again.
    await _send();
  }

  Future<void> _shoot(Future<XFile?> Function() camera) async {
    XFile? shot;
    await _attach(() async => [?shot = await camera()]);
    // The camera's copy: what is sent was read already.
    if (shot case final file?) File(file.path).delete().ignore();
  }

  Future<void> _attach(Future<List<XFile>> Function() pick) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await addFiles(messenger, widget.client, widget.chat, await pick());
    } on Exception {
      if (messenger.mounted) messenger.showSnackBar(_notice(Text(tr('Can\'t open the files.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final files = widget.client.attached(widget.chat);
    final sending = widget.client.isSending(widget.chat);
    final emojis = ref.watch(emojiPlaceProvider) == EmojiPlace.open;
    return Padding(
      key: _box,
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.client.editing(widget.chat) != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 0, 4),
              child: Row(
                spacing: 8,
                children: [
                  const Icon(Icons.edit_outlined, size: 18),
                  Expanded(child: Text(tr('Edit message'))),
                  IconButton(
                    onPressed: () => widget.client.endEdit(widget.chat),
                    tooltip: tr('Cancel edit'),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            )
          else if (_quote case final quote?)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
              child: Row(
                children: [
                  Expanded(
                    child: _QuoteView(quote,
                        session: quote.sender == null ? widget.session : nameOf(widget.client, quote.sender!),
                        color: Theme.of(context).colorScheme.onSurface,
                        agent: widget.agent,
                        names: widget.client.mentions(widget.chat)),
                  ),
                  if (_answered case final url? when !sending)
                    _PictureTools(
                      onMark: widget.client.canMark(widget.chat) ? () => _markAnswered(quote, url) : null,
                      onExtend: widget.client.canExtend(widget.chat)
                          ? () => _extend(context, url, (sides, percent, scene) {
                                widget.client.extend(widget.chat, quote, sides, percent, scene);
                                widget.client.answerTo(widget.chat, null);
                              })
                          : null,
                      onUpscale: widget.client.canUpscale(widget.chat)
                          ? (times) {
                              widget.client.upscale(widget.chat, quote, times);
                              widget.client.answerTo(widget.chat, null);
                            }
                          : null,
                    ),
                  IconButton(
                    onPressed: sending ? null : () => widget.client.answerTo(widget.chat, null),
                    tooltip: tr('Cancel reply'),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
          if (widget.client.newPreview(widget.chat) case final preview? when files.isEmpty && widget.client.editing(widget.chat) == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 0, 4),
              child: PreviewCard(preview,
                  color: Theme.of(context).colorScheme.onSurface, small: true, onRemove: () => widget.client.dropPreview(widget.chat)),
            ),
          if (files.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 170),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 4, 0, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in files)
                      _Attached(
                        f,
                        onRemove: sending ? null : () => widget.client.detach(widget.chat, f),
                        onOpen: sending || !(f.isPicture || f.isVideo) ? null : () => _look(first: f),
                        tools: sending || !f.isPicture
                            ? null
                            : _PictureTools(
                                onMark: widget.client.canMark(widget.chat) && identical(f, widget.client.toMark(widget.chat)) ? () => _mark(f) : null,
                                onExtend: widget.client.canExtend(widget.chat)
                                    ? () => extendPicture(context, Image.memory(f.bytes, fit: BoxFit.cover, cacheHeight: 480),
                                        (sides, percent, scene) => _order(f, (sent) => widget.client.extend(widget.chat, sent, sides, percent, scene)))
                                    : null,
                                onUpscale: widget.client.canUpscale(widget.chat)
                                    ? (times) => _order(f, (sent) => widget.client.upscale(widget.chat, sent, times))
                                    : null,
                              ),
                      ),
                  ],
                ),
              ),
            ),
          // Floats over the messages, so they stay where they are while typing.
          OverlayPortal(
            controller: _overlay,
            overlayChildBuilder: (_) => _emojis.isEmpty && _people.isEmpty || sending
                ? const SizedBox()
                : Align(
                    alignment: Alignment.topLeft,
                    child: CompositedTransformFollower(
                      link: _aboveField,
                      showWhenUnlinked: false,
                      followerAnchor: Alignment.bottomLeft,
                      child: TextFieldTapRegion(
                        child: _people.isNotEmpty
                            ? Suggestions(
                                rows: [
                                  for (final p in _people)
                                    (
                                      icon: PersonIcon(widget.client.person(p.address) ?? Contact(address: p.address, name: p.name), client: widget.client, size: 28),
                                      words: _people.where((o) => o.name.toLowerCase() == p.name.toLowerCase()).length > 1 ? '${p.name} (${p.short})' : p.name,
                                    ),
                                ],
                                chosen: _chosen,
                                onPick: (i) => _named(_people[i]),
                              )
                            : EmojiSuggestions(
                          emojis: _emojis,
                          typed: emojiTyped(_text.text, _text.selection.baseOffset)?.letters ?? '',
                          chosen: _chosen,
                          onPick: _suggested,
                        ),
                      ),
                    ),
                  ),
            child: CompositedTransformTarget(link: _aboveField, child: const SizedBox(width: double.infinity)),
          ),
          if (widget.client.takesOptions(widget.chat) && widget.client.editing(widget.chat) == null)
            ChosenOptions(client: widget.client, chat: widget.chat),
          if (sending)
            Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator(semanticsLabel: tr('Sending'))),
          if (_recording)
            RecordingBar(onDone: _recorded)
          else
            Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MenuAnchor(
                menuChildren: [
                  MenuItemButton(
                    leadingIcon: const Icon(Icons.photo_outlined),
                    onPressed: () => _attach(() => ImagePicker().pickMultipleMedia()),
                    child: Text(tr('Photos and videos')),
                  ),
                  if (!onComputer) ...[
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.photo_camera_outlined),
                      onPressed: () => _shoot(() => ImagePicker().pickImage(source: ImageSource.camera)),
                      child: Text(tr('Take a photo')),
                    ),
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.videocam_outlined),
                      onPressed: () => _shoot(() => ImagePicker().pickVideo(source: ImageSource.camera)),
                      child: Text(tr('Record a video')),
                    ),
                  ],
                  MenuItemButton(
                    leadingIcon: const Icon(Icons.insert_drive_file_outlined),
                    onPressed: () => _attach(openFiles),
                    child: Text(tr('Files')),
                  ),
                  MenuItemButton(
                    leadingIcon: const Icon(Icons.location_on_outlined),
                    onPressed: _locate,
                    child: Text(tr('Location')),
                  ),
                  if (!widget.agent && !widget.client.isBot(widget.chat))
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.poll_outlined),
                      onPressed: _poll,
                      child: Text(tr('Poll')),
                    ),
                  // Each move would cost an agent more than it is worth.
                  if (!widget.client.takesOptions(widget.chat) && !widget.client.isAgent(widget.chat))
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.sports_esports_outlined),
                      onPressed: _game,
                      child: Text(tr('Game')),
                    ),
                ],
                builder: (_, menu, _) => IconButton(
                  onPressed: !sending ? () => menu.isOpen ? menu.close() : menu.open() : null,
                  tooltip: tr('Attach'),
                  icon: const Icon(Icons.add),
                ),
              ),
              if (widget.client.takesOptions(widget.chat))
                IconButton(
                  onPressed: sending ? null : () => pickPictureOptions(context, widget.client, widget.chat),
                  tooltip: tr('Picture options'),
                  icon: const Icon(Icons.tune),
                ),
              Expanded(
                child: Focus(
                  onKeyEvent: _onKey,
                  child: TextField(
                    controller: _text,
                    focusNode: _focus,
                    readOnly: sending,
                    onTap: () {
                      if (ref.read(emojiPlaceProvider) == EmojiPlace.open) ref.read(emojiPlaceProvider.notifier).leave();
                    },
                    minLines: 1,
                    maxLines: 6,
                    textCapitalization: TextCapitalization.sentences,
                    keyboardType: TextInputType.multiline,
                    contentInsertionConfiguration: ContentInsertionConfiguration(
                      allowedMimeTypes: const ['image/gif', 'image/png', 'image/webp', 'image/jpeg'],
                      onContentInserted: _inserted,
                    ),
                    decoration: InputDecoration(
                      hintText: tr('Message'),
                      prefixIcon: widget.agent ? null : EncryptionLock(widget.client, widget.chat),
                      isDense: true,
                      filled: ChatLook.of(context).background.isNotEmpty,
                      fillColor: Theme.of(context).colorScheme.surface,
                      suffixIcon: IconButton(
                        onPressed: sending ? null : _switch,
                        tooltip: emojis ? tr('Keyboard') : tr('Emoji'),
                        icon: Icon(emojis ? Icons.keyboard_outlined : Icons.emoji_emotions_outlined),
                      ),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(22)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              ValueListenableBuilder(
                valueListenable: _text,
                builder: (_, text, _) =>
                    // An agent can't listen.
                    !widget.agent && !sending && files.isEmpty && text.text.trim().isEmpty && widget.client.editing(widget.chat) == null
                        ? IconButton.filled(
                            onPressed: _record,
                            tooltip: tr('Record a voice message'),
                            icon: const Icon(Icons.mic_none),
                          )
                        : IconButton.filled(onPressed: sending ? null : _send, tooltip: tr('Send'), icon: const Icon(Icons.arrow_upward)),
              ),
            ],
          ),
          EmojiLanding(
            above: _box,
            child: EmojiPanel(
              onPick: (emoji) => _put(null, emoji),
              onDelete: _delete,
              onKeyboard: _switch,
              // An agent gets text typed in, a picture bot a prompt.
              onHeld: widget.agent || widget.client.takesOptions(widget.chat) ? null : _held,
              onGif: widget.agent || widget.client.takesOptions(widget.chat) ? null : (gif) {
                used(Feature.gif);
                widget.client.send(widget.chat, gif.url);
              },
              onSticker: widget.agent || widget.client.takesOptions(widget.chat) ? null : _sticker,
            ),
          ),
        ],
      ),
    );
  }
}

/// A file waiting to go with the message.
class _Attached extends StatelessWidget {
  const _Attached(this.file, {required this.onRemove, required this.onOpen, this.tools});

  /// For the picture bot.
  final Widget? tools;
  final Attachment file;

  /// Shows a picture or a video large.
  final VoidCallback? onOpen;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 160),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 0, 0),
        child: Text(file.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
    );
    return Container(
      height: 64,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (file.isPicture || file.video != null)
            Semantics(
              button: onOpen != null,
              label: onOpen == null ? file.name : tr('Edit {0}', [file.name]),
              excludeSemantics: true,
              child: InkWell(onTap: onOpen, child: SizedBox(width: 64, height: 64, child: AttachmentThumb(file))),
            )
          else
            name,
          ?tools,
          IconButton(onPressed: onRemove, tooltip: tr('Remove {0}', [file.name]), icon: const Icon(Icons.close, size: 18)),
        ],
      ),
    );
  }
}
