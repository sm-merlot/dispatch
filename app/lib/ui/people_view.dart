import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../calls/note.dart';
import '../chat/client.dart';
import '../chat/peer.dart';
import '../chat/poll.dart';
import '../games/game.dart' show GameMessage;
import '../games/invite.dart' show Invite;
import '../games/result.dart' show Result;
import '../games/score.dart' show Score;
import '../games/solo_result.dart';
import '../games/play.dart';
import '../chat/shared_theme.dart';
import '../chat/picture_menu.dart' show PicturePrompt;
import '../chat/state.dart';
import '../chat/store.dart';
import '../gifs/gifs.dart';
import '../location/location.dart';
import '../xmpp/link.dart';
import '../xmpp/message.dart' show Secrecy;
import 'games/game_panel.dart';
import 'games/games_screen.dart';
import 'account_screen.dart';
import 'blocked_screen.dart';
import 'report.dart';
import 'chat_options.dart';
import 'chat_screen.dart';
import 'dressed_row.dart';
import 'encryption_screen.dart';
import 'group_screen.dart';
import 'hidden_chats.dart';
import 'picture_options.dart';
import 'location_view.dart' show LiveNotice;
import 'look_screen.dart';
import 'looks.dart';
import 'marks.dart';
import 'media_screen.dart';
import 'search_field.dart';
import 'search_screen.dart';
import 'session_icon.dart';
import 'unread.dart';
import '../voice/voice.dart';
import '../words/tr.dart';

/// What is typed above the chats. Stays while they are not on the screen.
final peopleSearchProvider = NotifierProvider<SearchNotifier, String>(SearchNotifier.new);

/// The chats with people, newest first, and who asks to be added. The bots are
/// with the agents (board_view).
class PeopleView extends ConsumerWidget {
  const PeopleView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountProvider);
    if (account.hasValue && account.value == null) {
      return _Empty(
        text: tr('Sign in to chat with people.'),
        label: tr('Sign in'),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<bool>(builder: (_) => const AccountScreen())),
      );
    }
    final client = ref.watch(chatProvider);
    if (client == null) return Center(child: CircularProgressIndicator(semanticsLabel: tr('Connecting')));
    return ListenableBuilder(listenable: client, builder: (context, _) => _list(context, ref, client));
  }

  Widget _list(BuildContext context, WidgetRef ref, ChatClient client) {
    final open = ref.watch(openChatProvider)?.key;
    final unread = client.unread();
    // The chat with oneself shows once there is something in it.
    final all = [...client.people.where((p) => !client.isBot(p.address)), if (client.store.hasReadable(client.account)) client.me];
    final last = {for (final p in all) p.address: client.store.messages(p.address, limit: 1).firstOrNull};
    // A group without messages counts from when this account came in, so that a
    // new one is on top. People without a message come last, by name.
    final at = {for (final p in all) p.address: last[p.address]?.at ?? (p.isGroup ? client.store.groupUpTo(p.address).since : null)};
    final people = all..sort((a, b) {
        final (x, y) = (at[a.address], at[b.address]);
        if (x != null && y != null) return y.compareTo(x);
        if (x != null || y != null) return x != null ? -1 : 1;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    final asking = [...client.asking.where((a) => !client.isBot(a))];
    final settings = client.store.settings();
    ChatSettings of(Contact p) => settings[p.address] ?? const ChatSettings();
    final archived = [for (final p in people) if (of(p).archived) p];
    final shown = [for (final p in people) if (!of(p).archived) p];
    final styles = ref.watch(lookProvider.select((l) => l.value?.chats)) ?? const {};
    Widget row(Contact p) => DressedRow(
        style: styles[p.address],
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: _PersonRow(
          p,
          client: client,
          settings: of(p),
          last: last[p.address],
          unread: unread[p.address] ?? 0,
          selected: p.address == open,
          onTap: () => ref.read(openChatProvider.notifier).open(PersonPeer(p)),
        ));
    final typed = ref.watch(peopleSearchProvider).trim(), words = typed.toLowerCase();
    // The note to oneself can be found before there is one.
    final by = {for (final p in [...client.people, client.me]) p.address: p};
    final named = [
      if (words.isNotEmpty)
        for (final p in [...people, if (!people.any((p) => p.isMe)) client.me])
          if ('${p.title} ${p.address}'.toLowerCase().contains(words)) p,
    ];
    final found = words.length < 2 ? const <FoundMessage>[] : client.store.search(words, by.keys.toSet());
    if (people.isEmpty && asking.isEmpty) {
      return Column(children: [
        LinkNotice(client),
        const LiveNotice(),
        Expanded(
          child: _Empty(
            text: tr('No chats yet. Add someone by address, or share yours: {0}', [client.account]),
            label: tr('Add contact'),
            onPressed: () => addPerson(context, ref),
          ),
        ),
      ]);
    }
    return Column(
      children: [
        LinkNotice(client),
        const LiveNotice(),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              if (people.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
                  child: Row(
                    spacing: 4,
                    children: [
                      Expanded(child: SearchField(peopleSearchProvider, tr('Search people and messages'))),
                      IconButton(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StarredScreen(client: client))),
                        tooltip: tr('Starred messages'),
                        icon: const Icon(Icons.star_border),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => GamesScreen(client: client))),
                        tooltip: tr('Your games'),
                        icon: const Icon(Icons.sports_esports_outlined),
                      ),
                    ],
                  ),
                ),
              if (words.isNotEmpty) ...[
                for (final p in named) row(p),
                if (found.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                    child: Semantics(header: true, child: Text(tr('Messages'), style: Theme.of(context).textTheme.titleSmall)),
                  ),
                for (final f in found) FoundTile(f, person: by[f.chat]!, words: words),
                if (named.isEmpty && found.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(tr('No results for “{0}”.', [typed]), textAlign: TextAlign.center),
                  ),
              ] else ...[
              for (final address in asking)
                ContactRequest(address, client: client),
              for (final p in shown) if (of(p).pinned) row(p),
              for (final p in shown) if (!of(p).pinned) row(p),
              if (archived.isNotEmpty)
                ExpansionTile(
                  leading: const Icon(Icons.archive_outlined),
                  title: Text(tr('Archived ({0})', [archived.length])),
                  subtitle: switch (archived.where((p) => (unread[p.address] ?? 0) > 0).length) {
                    0 => null,
                    1 => Text(tr('1 chat with new messages')),
                    final n => Text(tr('{0} chats with new messages', [n])),
                  },
                  shape: const Border(),
                  children: [for (final p in archived) row(p)],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class ContactRequest extends ConsumerWidget {
  const ContactRequest(this.address, {super.key, required this.client, this.margin = const EdgeInsets.fromLTRB(16, 4, 16, 8)});
  final String address;
  final ChatClient client;
  final EdgeInsets margin;

  Future<void> _accept(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await client.addPerson(address);
      if (client.person(address) case final person? when context.mounted) {
        ref.read(openChatProvider.notifier).open(PersonPeer(person));
      }
    } on LinkError {
      messenger.showSnackBar(SnackBar(content: Text(tr('Can\'t reach the chat server. Try again in a moment.'))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Card(
      margin: margin,
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(address, style: theme.textTheme.titleMedium),
            Text(tr('Wants to chat with you')),
            const SizedBox(height: 4),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: 8,
                children: [
                  if (!client.isBot(address))
                    TextButton(
                      onPressed: client.state == LinkState.online ? () => blockPerson(context, client, address, address) : null,
                      child: Text(tr('Block')),
                    ),
                  TextButton(
                    onPressed: client.state == LinkState.online ? () => client.refuse(address) : null,
                    child: Text(tr('Decline')),
                  ),
                  FilledButton(onPressed: () => _accept(context, ref), child: Text(tr('Accept'))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.text, required this.label, required this.onPressed});
  final String text;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            spacing: 16,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
              ),
              FilledButton(onPressed: onPressed, child: Text(label)),
            ],
          ),
        ),
      );
}

class _PersonRow extends StatelessWidget {
  const _PersonRow(this.person,
      {required this.client, required this.settings, required this.last, required this.unread, required this.selected, required this.onTap});
  final Contact person;
  final ChatClient client;
  final ChatSettings settings;
  final ChatMessage? last;
  final int unread;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final last = this.last;
    final games = runningGames(client.games(person.address), client.account), mine = games.any((g) => g.turnOf(client.account));
    final marks = [
      if (settings.muted) Icon(Icons.notifications_off_outlined, size: 16, color: muted?.color, semanticLabel: tr('Muted')),
      if (settings.pinned) Icon(Icons.push_pin, size: 16, color: muted?.color, semanticLabel: tr('Pinned')),
      if (games.isNotEmpty)
        Icon(
          mine ? Icons.sports_esports : Icons.sports_esports_outlined,
          size: 16,
          color: mine ? theme.colorScheme.primary : muted?.color,
          semanticLabel: mine ? tr('Game: your turn') : tr('Game in progress'),
        ),
      if (unread > 0) Unread(unread),
    ];
    void options() => showChatOptions(context, client, person);
    return GestureDetector(
      onSecondaryTap: options,
      child: ListTile(
      onLongPress: options,
      selected: selected,
      selectedColor: theme.colorScheme.onSecondaryContainer,
      selectedTileColor: theme.colorScheme.secondaryContainer,
      leading: PersonIcon(person, client: client),
      title: Text(person.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        client.isTyping(person.address) ? tr('Typing…') : last == null ? personWords(person) : '${person.isMe ? '' : last.mine && CallNote.parse(last.body) == null ? tr('You: ') : last.sender == null ? '' : '${nameOf(client, last.sender!)}: '}${previewIn(client, person.address, last)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: last == null && marks.isEmpty
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 4,
              children: [
                if (last != null) Text(_when(context, last.at), style: muted),
                if (marks.isNotEmpty) Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: marks),
              ],
            ),
      onTap: onTap,
      ),
    );
  }
}

/// Under someone's name: their address, unless they are a bot or have yet to
/// accept.
String personWords(Contact person) => switch (person) {
      Group(accepted: false) => tr('You\'re no longer in this group'),
      Group(:final members) => members.length == 1 ? tr('Only you') : tr('{0} people', [members.length]),
      Me() => tr('Only you'),
      _ when ChatClient.bots.contains(person.address) => tr('Bot'),
      _ => person.accepted ? person.address : tr('Hasn\'t accepted yet'),
    };

/// One line of a message, with the names that this device has for people.
String previewIn(ChatClient client, String chat, ChatMessage m) {
  // In a group nobody in particular was called.
  final line = CallNote.parse(m.body)?.outcome == CallOutcome.talked && client.groups.has(chat) ? '📞 ${CallNote.parse(m.body)!.words(mine: m.mine, toSelf: true)}' : preview(m);
  return client.mentions(chat)?.shown(line) ?? line;
}

/// One line of a message.
String preview(ChatMessage m) {
  if (m.retracted) return tr('Message deleted');
  if (CallNote.parse(m.body) case final call?) return '📞 ${call.words(mine: m.mine)}';
  if (Poll.parse(m.body) case final poll?) return '📊 ${poll.question}';
  if (SharedTheme.parse(m.body) case final theme?) return theme.line;
  if (Invite.parse(m.body) case final invite?) return invite.line;
  if (Score.parse(m.body) case final score?) return score.line;
  if (Result.parse(m.body) case final result?) return '🕹 ${result.kind.title}: ${tr('the game is over')}';
  if (GameMessage.parse(m.body) case final game?) return gameLine(game, m);
  if (GameMessage.ofUnknown(m.body) case final line?) return line;
  if (SoloResult.parse(textWithoutFiles(m)) case final solo?) return solo.text.replaceAll(RegExp(r'\s+'), ' ');
  final body = PicturePrompt.withoutMask(textWithoutFiles(m));
  final text = shownText(m.mine ? body : promptText(body) ?? body, agent: false).replaceAll(RegExp(r'\s+'), ' ').trim();
  if (Place.parse(text) case final place?) return place.until == null ? tr('📍 Location') : tr('📍 Live location');
  if (Gif.parse(m.body) != null) return 'GIF';
  if (text.isNotEmpty) return text;
  if (m.secrecy == Secrecy.unreadable) return unreadableText;
  if (m.urls.length == 1 && isSound(m.urls.single)) {
    final name = soundName(m.urls.single);
    return name == null ? tr('🎤 Voice message') : '🎵 $name';
  }
  if (m.urls.length == 1 && isVideo(m.urls.single)) return tr('🎬 Video');
  if (m.urls.length == 1 && isSticker(m.urls.single)) return tr('Sticker');
  if (m.urls.length == 1 && isPicture(m.urls.single)) return tr('📷 Photo');
  return m.urls.length == 1 ? tr('A file') : tr('{0} files', [m.urls.length]);
}

/// The time, for older ones the day.
String _when(BuildContext context, DateTime at) {
  final words = MaterialLocalizations.of(context);
  final day = at.toLocal(), now = DateTime.now();
  if (DateUtils.isSameDay(day, now)) {
    return words.formatTimeOfDay(TimeOfDay.fromDateTime(day),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
  }
  if (DateUtils.isSameDay(day, DateUtils.addDaysToDate(now, -1))) return tr('Yesterday');
  return day.year == now.year ? words.formatShortMonthDay(day) : words.formatCompactDate(day);
}

/// Asks for someone's address, adds them and opens the chat.
Future<void> addPerson(BuildContext context, WidgetRef ref) async {
  final client = ref.read(chatProvider);
  if (client == null) return;
  final address = await showDialog<String>(context: context, builder: (_) => _AddDialog(client));
  final person = address == null ? null : client.person(address);
  if (person != null && context.mounted) ref.read(openChatProvider.notifier).open(PersonPeer(person));
}

class _AddDialog extends StatefulWidget {
  const _AddDialog(this.client);
  final ChatClient client;

  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  final _address = TextEditingController();
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_busy) return;
    final client = widget.client;
    final address = ChatAccount.parseAddress(_address.text)?.toLowerCase();
    if (address == null) return setState(() => _error = tr('Enter the address as name@example.org.'));
    if (client.isAgent(address)) return setState(() => _error = tr('That\'s an agent. You\'ll find it on the Agents tab.'));
    if (client.person(address) == null) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        await client.addPerson(address, name: _name.text);
      } on LinkError {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = tr('Can\'t reach the chat server. Try again in a moment.');
          });
        }
        return;
      }
    }
    if (mounted) Navigator.of(context).pop(address);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Add contact')),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                TextField(
                  controller: _address,
                  autofocus: true,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: tr('Address'),
                    hintText: 'name@example.org',
                    errorText: _error,
                    errorMaxLines: 3,
                    border: const OutlineInputBorder(),
                  ),
                ),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  onSubmitted: (_) => _add(),
                  decoration: InputDecoration(labelText: tr('Name (optional)'), border: OutlineInputBorder()),
                ),
                Row(
                  children: [
                    Expanded(child: Text(tr('Your address: {0}', [widget.client.account]))),
                    IconButton(
                      onPressed: () => Clipboard.setData(ClipboardData(text: widget.client.account)),
                      tooltip: tr('Copy your address'),
                      icon: const Icon(Icons.copy_outlined, size: 20),
                    ),
                  ],
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => Navigator.of(context).pop(widget.client.account),
                    icon: const Icon(Icons.edit_note),
                    label: Text(widget.client.me.title),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
          FilledButton(onPressed: _busy ? null : _add, child: Text(_busy ? tr('Adding…') : tr('Add'))),
        ],
      );
}

/// Rename and remove, for the top of a person's chat.
class PersonMenu extends ConsumerWidget {
  const PersonMenu(this.person, {super.key, required this.client, required this.onSearch});
  final VoidCallback onSearch;
  final Contact person;
  final ChatClient client;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupMenuButton<Future<void> Function()>(
        tooltip: tr('More'),
        onSelected: (act) async {
          final messenger = ScaffoldMessenger.of(context);
          try {
            await act();
          } on LinkError {
            messenger.showSnackBar(
                SnackBar(content: Text(tr('Can\'t reach the chat server. Try again in a moment.'))));
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: () async => onSearch(),
            child: Text(tr('Search')),
          ),
          PopupMenuItem(
            value: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => StarredScreen(client: client, person: person))),
            child: Text(tr('Starred messages')),
          ),
          PopupMenuItem(
            value: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => MediaScreen(client: client, chat: person.address, title: person.title))),
            child: Text(tr('Media, files and links')),
          ),
          if (person.isGroup)
            PopupMenuItem(
              value: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => GroupScreen(client, person.address))),
              child: Text(tr('Group info')),
            )
          else
          PopupMenuItem(
            value: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => person.isMe ? const EncryptionScreen.mine() : EncryptionScreen.of(person.address, name: person.title))),
            child: Text(tr('Encryption')),
          ),
          PopupMenuItem(
            value: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => LookScreen(chat: (key: person.address, title: person.title)))),
            child: Text(tr('Theme')),
          ),
          for (final o in chatOptions(context, client, person)) PopupMenuItem(value: o.act, child: Text(o.label)),
          if (client.takesOptions(person.address))
            PopupMenuItem(value: () => showLoras(context, client, person.address), child: Text(tr('Manage LoRAs'))),
          if (client.isBot(person.address))
            PopupMenuItem(value: () => hideChat(context, ref, client, person), child: Text(tr('Hide on this device'))),
          if (client.isBot(person.address))
            PopupMenuItem(value: () => clearChat(context, client, person.address, person.title), child: Text(tr('Clear chat'))),
          if (!person.isGroup && !person.isMe) ...[
            PopupMenuItem(value: () => _rename(context), child: Text(tr('Rename'))),
            // A bot could only be added again by its address, which is shown nowhere.
            if (!client.isBot(person.address))
              ...[
                PopupMenuItem(value: () => _remove(context, ref), child: Text(tr('Remove'))),
                PopupMenuItem(
                  value: () async {
                    final open = ref.read(openChatProvider.notifier);
                    if (await blockPerson(context, client, person.address, person.title)) open.close();
                  },
                  child: Text(tr('Block')),
                ),
                PopupMenuItem(
                  value: () async {
                    final open = ref.read(openChatProvider.notifier);
                    if (await reportPerson(context, client, person.address, person.title)) open.close();
                  },
                  child: Text(tr('Report')),
                ),
              ],
          ],
        ],
      );

  Future<void> _rename(BuildContext context) async {
    final name = await showDialog<String>(context: context, builder: (_) => _NameDialog(person));
    if (name != null) await client.renamePerson(person.address, name);
  }

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Remove {0}?', [person.title])),
        content: Text(tr('You and {0} won\'t be able to message each other. Your messages come back if you add them again.', [person.address])),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Remove'))),
        ],
      ),
    );
    if (sure != true) return;
    final open = ref.read(openChatProvider.notifier);
    await client.removePerson(person.address);
    open.close();
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog(this.person);
  final Contact person;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.person.title);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Name')),
        content: TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (name) => Navigator.of(context).pop(name),
          decoration: InputDecoration(helperText: widget.person.address, border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(_name.text), child: Text(tr('Save'))),
        ],
      );
}
