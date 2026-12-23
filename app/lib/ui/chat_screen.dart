import 'dart:async';
import 'dart:math';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/models.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import '../state.dart';
import '../xmpp/link.dart';
import 'account_screen.dart';
import 'board_view.dart';
import 'session_icon.dart';
import 'theme.dart';
import 'words.dart';

/// Opens a session's chat, after the account's sign-in where there is none.
/// [draft] is put in the message field, not sent.
Future<void> openChat(BuildContext context, WidgetRef ref, Session session, {String draft = ''}) async {
  final navigator = Navigator.of(context);
  if (await ref.read(accountProvider.future) == null) {
    if (!context.mounted) return;
    final signedIn = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const AccountScreen()));
    if (signedIn != true) return;
  }
  await navigator.push(MaterialPageRoute<void>(builder: (_) => ChatScreen(session: session, draft: draft)));
}

class ChatScreen extends ConsumerWidget {
  const ChatScreen({super.key, required this.session, this.draft = ''});
  final String draft;

  /// As it was when the chat was opened.
  final Session session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(boardProvider.select((v) => v.board?.sessions.where((s) => s.name == session.name).firstOrNull));
    final client = ref.watch(chatProvider);
    if (client == null) {
      return Scaffold(appBar: AppBar(title: Text(session.title)), body: const Center(child: CircularProgressIndicator()));
    }
    return ListenableBuilder(
      listenable: client,
      builder: (context, _) => _Chat(key: ObjectKey(client), session: now ?? session, client: client, draft: draft),
    );
  }
}

class _Chat extends ConsumerStatefulWidget {
  const _Chat({super.key, required this.session, required this.client, required this.draft});
  final String draft;
  final Session session;
  final ChatClient client;

  @override
  ConsumerState<_Chat> createState() => _ChatState();
}

class _ChatState extends ConsumerState<_Chat> with WidgetsBindingObserver {
  static const _step = 60;
  final _scroll = ScrollController();
  int _limit = _step;
  LinkState? _seen;

  ChatClient get client => widget.client;
  late final String chat = client.address(widget.session.name);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addObserver(this);
    client.addListener(_onChange);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onChange());
  }

  @override
  void dispose() {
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
      if (client.state == LinkState.online && client.store.count(chat) < _step) unawaited(client.loadOlder(chat));
    }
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = widget.session;
    final messages = client.store.messages(chat, limit: _limit);
    final prompt = openPrompt(messages);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            SessionIcon(session: session, client: client, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(session.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                  Text(
                    client.isTyping(chat) ? 'Working on your message…' : stateWords(session, ref.watch(serverNowProvider)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: stateColor(context, session.state)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              children: [
                _LinkNotice(client),
                Expanded(
                  child: messages.isEmpty
                      ? Center(child: Text(client.store.olderFrom(chat).complete ? 'No messages yet.' : ''))
                      : ListView.builder(
                          controller: _scroll,
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                          itemCount: messages.length,
                          itemBuilder: (context, i) {
                            final m = messages[i];
                            final before = i + 1 < messages.length ? messages[i + 1] : null;
                            return Column(
                              key: ValueKey((m.mine, m.id)),
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (before == null || !_sameDay(before.at, m.at)) _Day(m.at),
                                _Bubble(
                                  message: m,
                                  close: before != null && before.mine == m.mine && m.at.difference(before.at).inMinutes < 3,
                                  onRetry: () => client.retry(chat, m.id),
                                  // A prompt is answered with its buttons.
                                  onReact: m.mine || m.retracted || promptText(m.body) != null
                                      ? null
                                      : (emoji) {
                                          if (client.react(chat, m.id, emoji)) return;
                                          ScaffoldMessenger.of(context).showSnackBar(
                                              const SnackBar(content: Text('Not connected, so the reaction was not sent.')));
                                        },
                                ),
                                if (identical(m, prompt)) _Answers(client: client, chat: chat, prompt: m),
                              ],
                            );
                          },
                        ),
                ),
                _Composer(client: client, chat: chat, draft: widget.draft),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

bool _sameDay(DateTime a, DateTime b) => DateUtils.isSameDay(a.toLocal(), b.toLocal());

class _Day extends StatelessWidget {
  const _Day(this.at);
  final DateTime at;

  @override
  Widget build(BuildContext context) {
    final words = MaterialLocalizations.of(context);
    final now = DateTime.now();
    final day = at.toLocal();
    final text = DateUtils.isSameDay(day, now)
        ? 'Today'
        : DateUtils.isSameDay(day, DateUtils.addDaysToDate(now, -1))
            ? 'Yesterday'
            : words.formatMediumDate(day);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelMedium),
    );
  }
}

class _LinkNotice extends StatelessWidget {
  const _LinkNotice(this.client);
  final ChatClient client;

  @override
  Widget build(BuildContext context) {
    final (String text, String label, VoidCallback act)? note = switch (client.state) {
      LinkState.online || LinkState.connecting => null,
      LinkState.lost => ('Not connected. What you write is sent later.', 'Try now', client.wake),
      LinkState.refused => (
          'The chat server refused your account.',
          'Account',
          () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const AccountScreen())),
        ),
    };
    if (note == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Notice(note.$1, action: TextButton(onPressed: note.$3, child: Text(note.$2))),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.close, required this.onRetry, this.onReact});
  final ChatMessage message;

  /// Right after another one from the same side.
  final bool close;
  final VoidCallback onRetry;

  /// Sets the reaction, or takes it away with null.
  final void Function(String? emoji)? onReact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = message;
    final ink = m.mine ? scheme.onPrimaryContainer : scheme.onSurface;
    final small = theme.textTheme.labelSmall?.copyWith(color: ink.withValues(alpha: 0.75));
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(m.at.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final url = m.url;
    // A file's text is its address, unless something was written with it.
    final text = promptText(m.body) ?? (url != null && m.body.trim() == url ? '' : m.body);
    final reactions = [...m.reactions, ?m.myReaction];
    final react = onReact;
    return Align(
      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: LayoutBuilder(
        builder: (context, box) => Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Container(
              margin: EdgeInsets.only(top: close ? 3 : 10),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              constraints: BoxConstraints(maxWidth: react == null ? box.maxWidth * 0.86 : min(box.maxWidth * 0.86, box.maxWidth - 48)),
              decoration: BoxDecoration(
                color: m.mine ? scheme.primaryContainer : scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (m.retracted)
                    Text('Message deleted', style: TextStyle(color: ink, fontStyle: FontStyle.italic))
                  else ...[
                    if (url != null) _File(url),
                    if (text.isNotEmpty) _Linked(text, TextStyle(color: ink, fontSize: 15, height: 1.35)),
                  ],
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (reactions.isNotEmpty) Text(reactions.join(' '), style: const TextStyle(fontSize: 13)),
                      Text(m.edited && !m.retracted ? '$time, edited' : time, style: small),
                      if (m.mine) _Tick(m.delivery, small?.color),
                    ],
                  ),
                  if (m.delivery == Delivery.failed)
                    TextButton(onPressed: onRetry, child: Text('${m.error ?? 'Not sent'}. Send again')),
                ],
              ),
            ),
            // Beside the bubble, so that it adds no height.
            if (react != null) _ReactButton(current: m.myReaction, onReact: react, color: scheme.outline),
          ],
        ),
      ),
    );
  }
}

class _ReactButton extends StatelessWidget {
  const _ReactButton({required this.current, required this.onReact, required this.color});
  static const _choices = ['👍', '❤️', '😂', '🎉', '🤔', '👎'];
  final String? current;
  final void Function(String?) onReact;
  final Color? color;

  @override
  Widget build(BuildContext context) => MenuAnchor(
        menuChildren: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                for (final e in _choices)
                  Builder(
                    builder: (context) => IconButton(
                      isSelected: e == current,
                      style: IconButton.styleFrom(
                        backgroundColor: e == current ? Theme.of(context).colorScheme.secondaryContainer : null,
                      ),
                      tooltip: e == current ? 'Take $e away' : 'React with $e',
                      onPressed: () {
                        MenuController.maybeOf(context)?.close();
                        onReact(e == current ? null : e);
                      },
                      icon: Text(e, style: const TextStyle(fontSize: 22)),
                    ),
                  ),
              ],
            ),
          ),
        ],
        builder: (_, menu, _) => IconButton(
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          tooltip: 'React',
          icon: Icon(Icons.add_reaction_outlined, size: 17, color: color),
        ),
      );
}

class _Tick extends StatelessWidget {
  const _Tick(this.delivery, this.color);
  final Delivery delivery;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (delivery) {
      Delivery.waiting => (Icons.schedule, 'Waiting to be sent'),
      Delivery.sent => (Icons.done, 'Sent'),
      Delivery.delivered => (Icons.done_all, 'Delivered'),
      Delivery.read => (Icons.done_all, 'Read'),
      Delivery.failed => (Icons.error_outline, 'Not sent'),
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

/// Text that can be selected, with its web addresses as links.
class _Linked extends StatefulWidget {
  const _Linked(this.text, this.style);
  final String text;
  final TextStyle style;

  @override
  State<_Linked> createState() => _LinkedState();
}

class _LinkedState extends State<_Linked> {
  static final _address = RegExp(r'https?://[^\s<>"]*[^\s<>".,;:!?)\]}\x27]');
  final _taps = <TapGestureRecognizer>[];
  late List<InlineSpan> _spans = _parse();

  List<InlineSpan> _parse() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
    final spans = <InlineSpan>[];
    var at = 0;
    for (final match in _address.allMatches(widget.text)) {
      final tap = TapGestureRecognizer()..onTap = () => _open(match[0]!);
      _taps.add(tap);
      spans
        ..add(TextSpan(text: widget.text.substring(at, match.start)))
        ..add(TextSpan(
          text: match[0],
          recognizer: tap,
          style: const TextStyle(decoration: TextDecoration.underline),
        ));
      at = match.end;
    }
    return spans..add(TextSpan(text: widget.text.substring(at)));
  }

  @override
  void didUpdateWidget(_Linked old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _spans = _parse();
  }

  @override
  void dispose() {
    for (final t in _taps) {
      t.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectableText.rich(TextSpan(children: _spans), style: widget.style);
}

void _open(String url) {
  final uri = Uri.tryParse(url);
  // Whoever writes a message picks the address: nothing but the web.
  if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) return;
  unawaited(launchUrl(uri, mode: LaunchMode.externalApplication).then<void>((_) {}, onError: (_) {}));
}

class _File extends StatelessWidget {
  const _File(this.url);
  final String url;

  @override
  Widget build(BuildContext context) {
    final uri = Uri.tryParse(url);
    final name = uri == null || uri.pathSegments.isEmpty ? url : uri.pathSegments.last;
    final picture = uri != null && uri.isScheme('https') && RegExp(r'\.(png|jpe?g|gif|webp)$', caseSensitive: false).hasMatch(name);
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [const Icon(Icons.insert_drive_file_outlined), Flexible(child: Text(name))],
    );
    return Semantics(
      button: true,
      label: picture ? 'Picture $name' : null,
      child: InkWell(
        onTap: () => _open(url),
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

/// The answers to a permission prompt.
class _Answers extends StatelessWidget {
  const _Answers({required this.client, required this.chat, required this.prompt});
  final ChatClient client;
  final String chat;
  final ChatMessage prompt;

  void _answer(BuildContext context, Answer a) {
    if (client.answer(chat, prompt.id, a)) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Not connected, so the answer was not sent.')));
  }

  @override
  Widget build(BuildContext context) {
    final given = Answer.values.where((a) => a.emoji == prompt.myReaction).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final a in Answer.values)
                FilledButton(
                  style: answerStyle(context, a),
                  onPressed: () => _answer(context, a),
                  child: Text(a.label),
                ),
            ],
          ),
          if (given != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Sent "${given.label}". Waiting for the session to take it.',
                  style: Theme.of(context).textTheme.bodySmall),
            ),
        ],
      ),
    );
  }
}

class _Composer extends StatefulWidget {
  const _Composer({required this.client, required this.chat, required this.draft});
  final String draft;
  final ChatClient client;
  final String chat;

  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  late final _text = TextEditingController(text: widget.draft);
  String? _sending;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    if (_text.text.trim().isEmpty) return;
    widget.client.send(widget.chat, _text.text);
    _text.clear();
  }

  /// Enter sends on a Mac, shift+Enter starts a line. A phone's Enter always
  /// starts a line: it has the button.
  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (defaultTargetPlatform != TargetPlatform.macOS ||
        e is! KeyDownEvent ||
        e.logicalKey != LogicalKeyboardKey.enter ||
        HardwareKeyboard.instance.isShiftPressed ||
        // Enter here picks a suggestion of the input method.
        _text.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    _send();
    return KeyEventResult.handled;
  }

  Future<void> _attach(Future<XFile?> Function() pick) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final file = await pick();
      if (file == null || !mounted) return;
      setState(() => _sending = file.name);
      final Uint8List bytes = await file.readAsBytes();
      await widget.client.sendFile(
          widget.chat, file.name, bytes, file.mimeType ?? lookupMimeType(file.name) ?? 'application/octet-stream');
    } on LinkError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on Exception {
      messenger.showSnackBar(const SnackBar(content: Text('Can\'t read that file.')));
    } finally {
      if (mounted) setState(() => _sending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = widget.client.state == LinkState.online;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_sending != null) ...[
            Text('Sending $_sending…', maxLines: 1, overflow: TextOverflow.ellipsis),
            const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator()),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              MenuAnchor(
                menuChildren: [
                  MenuItemButton(
                    leadingIcon: const Icon(Icons.photo_outlined),
                    onPressed: () => _attach(() => ImagePicker().pickImage(source: ImageSource.gallery)),
                    child: const Text('Photo'),
                  ),
                  MenuItemButton(
                    leadingIcon: const Icon(Icons.insert_drive_file_outlined),
                    onPressed: () => _attach(openFile),
                    child: const Text('File'),
                  ),
                ],
                builder: (_, menu, _) => IconButton(
                  // A file goes up at once, so it needs the connection.
                  onPressed: online && _sending == null ? () => menu.isOpen ? menu.close() : menu.open() : null,
                  tooltip: 'Attach',
                  icon: const Icon(Icons.add),
                ),
              ),
              Expanded(
                child: Focus(
                  onKeyEvent: _onKey,
                  child: TextField(
                    controller: _text,
                    autofocus: widget.draft.isNotEmpty,
                    minLines: 1,
                    maxLines: 6,
                    textCapitalization: TextCapitalization.sentences,
                    keyboardType: TextInputType.multiline,
                    decoration: InputDecoration(
                      hintText: 'Message',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(22)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton.filled(onPressed: _send, tooltip: 'Send', icon: const Icon(Icons.arrow_upward)),
            ],
          ),
        ],
      ),
    );
  }
}
