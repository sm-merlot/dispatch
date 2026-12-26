import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/client.dart';
import '../chat/peer.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import 'people_view.dart' show preview;
import '../words/tr.dart';

/// A message to go to, once its chat is on the screen.
final jumpProvider = NotifierProvider<Jump, FoundMessage?>(Jump.new);

class Jump extends Notifier<FoundMessage?> {
  @override
  FoundMessage? build() => null;
  void to(FoundMessage? found) => state = found;
}

void _open(WidgetRef ref, Contact person, FoundMessage message) {
  ref.read(jumpProvider.notifier).to(message);
  ref.read(openChatProvider.notifier).open(PersonPeer(person));
}

/// A message in a list of them. Tapping it goes there.
class FoundTile extends ConsumerWidget {
  const FoundTile(this.found, {super.key, required this.person, this.words = '', this.alone = false, this.onTap});
  final FoundMessage found;
  final Contact person;

  /// What was looked for, in lower case.
  final String words;

  /// All are from this one chat.
  final bool alone;

  /// Before it goes there.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
        title: Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(found.message.mine ? tr('You{0}', [!alone && !person.isMe ? tr(' to {0}', [person.title]) : '']) : person.title,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            Text(MaterialLocalizations.of(context).formatCompactDate(found.message.at.toLocal()), style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        subtitle: _Found(preview(found.message), words),
        onTap: () {
          onTap?.call();
          _open(ref, person, found);
        },
      );
}

/// The starred messages of the chats with people, or of the one with [person].
class StarredScreen extends StatelessWidget {
  const StarredScreen({super.key, required this.client, this.person});
  final ChatClient client;
  final Contact? person;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Starred messages'))),
        body: SafeArea(
          child: ListenableBuilder(
            listenable: client,
            builder: (context, _) {
              final people = {for (final p in [...client.people, client.me]) if (person == null || p.address == person!.address) p.address: p};
              final starred = client.store.starred(people.keys.toSet());
              if (starred.isEmpty) {
                return Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(tr('Messages you star show here. The star is with the three dots beside a message.'), textAlign: TextAlign.center),
                  ),
                );
              }
              return ListView(
                children: [
                  for (final f in starred)
                    FoundTile(f, person: people[f.chat]!, alone: person != null, onTap: () => Navigator.of(context).pop()),
                ],
              );
            },
          ),
        ),
      );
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
