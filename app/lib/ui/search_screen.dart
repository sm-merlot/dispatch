import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/client.dart';
import '../chat/peer.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import 'people_view.dart' show preview;

/// A message to go to, once its chat is on the screen.
final jumpProvider = NotifierProvider<Jump, FoundMessage?>(Jump.new);

class Jump extends Notifier<FoundMessage?> {
  @override
  FoundMessage? build() => null;
  void to(FoundMessage? found) => state = found;
}

/// Finds messages in the chats with people, or in the one with [person].
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, required this.client, this.person});
  final ChatClient client;
  final Contact? person;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final person = widget.person;
    final people = {for (final p in [...widget.client.people, widget.client.me]) if (person == null || p.address == person.address) p.address: p};
    final words = _text.trim().toLowerCase();
    final named = person != null || words.isEmpty ? const <Contact>[] : [
      for (final p in people.values) if ('${p.title} ${p.address}'.toLowerCase().contains(words)) p,
    ];
    final found = words.isEmpty ? widget.client.store.starred(people.keys.toSet()) : words.length < 2 ? const <FoundMessage>[] : widget.client.store.search(words, people.keys.toSet());
    void open(Contact p, [FoundMessage? message]) {
      ref.read(jumpProvider.notifier).to(message);
      ref.read(openChatProvider.notifier).open(PersonPeer(p));
      Navigator.of(context).pop();
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          autofocus: true,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          onChanged: (text) => setState(() => _text = text),
          decoration: InputDecoration(
            hintText: person == null ? 'Search people and messages' : 'Search in the chat with ${person.title}',
            border: InputBorder.none,
          ),
        ),
      ),
      body: SafeArea(
        child: words.length < 2 && named.isEmpty && found.isEmpty
            ? const _Words('Finds messages that are on this device. Your starred messages show here too.')
            : named.isEmpty && found.isEmpty
                ? _Words('Nothing matches “${_text.trim()}” on this device.')
                : ListView(
                    children: [
                      for (final p in named)
                        ListTile(leading: const Icon(Icons.person_outline), title: Text(p.title), subtitle: Text(p.address), onTap: () => open(p)),
                      if (words.isEmpty) const ListTile(leading: Icon(Icons.star), title: Text('Starred messages')),
                      for (final f in found)
                        ListTile(
                          title: Row(
                            spacing: 8,
                            children: [
                              Expanded(
                                child: Text(f.message.mine ? 'You${person == null && !people[f.chat]!.isMe ? ' to ${people[f.chat]!.title}' : ''}' : people[f.chat]!.title,
                                    maxLines: 1, overflow: TextOverflow.ellipsis),
                              ),
                              Text(MaterialLocalizations.of(context).formatCompactDate(f.message.at.toLocal()),
                                  style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                          subtitle: _Found(preview(f.message), words),
                          onTap: () => open(people[f.chat]!, f),
                        ),
                    ],
                  ),
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(text, textAlign: TextAlign.center)));
}

/// Two lines of the message around what was looked for, which stands out.
class _Found extends StatelessWidget {
  const _Found(this.text, this.words);
  final String text, words;

  @override
  Widget build(BuildContext context) {
    final lower = text.toLowerCase();
    // Lower case can be longer, in a few languages.
    final at = words.isEmpty ? -1 : lower.length == text.length ? lower.indexOf(words) : -1;
    if (at < 0) return Text(text, maxLines: 2, overflow: TextOverflow.ellipsis);
    final from = at <= 40 ? 0 : text.indexOf(' ', at - 30).clamp(0, at);
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: '${from > 0 ? '…' : ''}${text.substring(from, at)}'),
        TextSpan(text: text.substring(at, at + words.length), style: const TextStyle(fontWeight: FontWeight.w700)),
        TextSpan(text: text.substring(at + words.length)),
      ]),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}
