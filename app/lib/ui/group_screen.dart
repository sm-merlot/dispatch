import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../chat/client.dart';
import '../chat/peer.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import '../xmpp/link.dart' show LinkError;
import 'encryption_screen.dart';
import 'own_picture.dart';
import 'session_icon.dart';

/// What to call someone in a group, who may not be a contact.
String nameOf(ChatClient client, String address) =>
    address == client.account ? 'You' : client.person(address)?.title ?? address.split('@').first;

/// Who is in it, for under its name.
String groupWords(ChatClient client, Group group) => !group.accepted
    ? 'You are no longer in this group'
    : ([for (final m in group.members.keys) if (m != client.account) nameOf(client, m)]..sort()).followedBy(['you']).join(', ');

/// Contacts to choose from. Null when it was closed.
class _Choose extends StatelessWidget {
  const _Choose({required this.people, required this.chosen, required this.client, required this.onChanged});
  final List<Contact> people;
  final Set<String> chosen;
  final ChatClient client;
  final void Function(String address, bool on) onChanged;

  @override
  Widget build(BuildContext context) => ListView(
        children: [
          for (final p in people)
            CheckboxListTile(
              value: chosen.contains(p.address),
              onChanged: (on) => onChanged(p.address, on!),
              secondary: PersonIcon(p, client: client),
              title: Text(p.title),
              subtitle: Text(p.address),
            ),
        ],
      );
}

/// Makes a group, or with [group] adds people to it.
class NewGroupScreen extends ConsumerStatefulWidget {
  const NewGroupScreen(this.client, {super.key, this.group});
  final ChatClient client;
  final Group? group;

  @override
  ConsumerState<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends ConsumerState<NewGroupScreen> {
  final _name = TextEditingController();
  final _chosen = <String>{};
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    final messenger = ScaffoldMessenger.of(context), navigator = Navigator.of(context);
    final client = widget.client, group = widget.group;
    setState(() => _busy = true);
    try {
      if (group != null) {
        await client.groups.add(group.address, _chosen);
      } else {
        final room = await client.groups.create(_name.text, _chosen);
        if (client.person(room) case final made? when mounted) ref.read(openChatProvider.notifier).open(PersonPeer(made));
      }
      navigator.pop();
    } on LinkError {
      messenger.showSnackBar(const SnackBar(content: Text('That didn\'t work. Check the connection and try again.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final people = [
      for (final p in widget.client.people)
        if (!p.isGroup && p.accepted && !(group?.members.containsKey(p.address) ?? false)) p,
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final ready = !_busy && _chosen.isNotEmpty && (group != null || _name.text.trim().isNotEmpty);
    return Scaffold(
      appBar: AppBar(
        title: Text(group == null ? 'New group' : 'Add to ${group.title}'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: ready ? _done : null, child: Text(_busy ? 'One moment…' : group == null ? 'Create' : 'Add')),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (group == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: TextField(
                  controller: _name,
                  autofocus: true,
                  maxLength: 60,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Name of the group', border: OutlineInputBorder()),
                ),
              ),
            Expanded(
              child: people.isEmpty
                  ? const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Everyone you chat with is in it.')))
                  : _Choose(
                      people: people,
                      chosen: _chosen,
                      client: widget.client,
                      onChanged: (address, on) => setState(() => on ? _chosen.add(address) : _chosen.remove(address)),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Who is in a group, and what can be done with it.
class GroupScreen extends ConsumerWidget {
  const GroupScreen(this.client, this.address, {super.key});
  final ChatClient client;
  final String address;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
        listenable: client,
        builder: (context, _) {
          final group = client.groups[address];
          if (group == null) return const Scaffold();
          final manages = group.manages(client.account);
          final members = group.members.keys.toList()
            ..sort((a, b) => a == client.account ? -1 : b == client.account ? 1 : nameOf(client, a).toLowerCase().compareTo(nameOf(client, b).toLowerCase()));
          void go(Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
          return Scaffold(
            appBar: AppBar(title: Text(group.title)),
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: ListView(
                    children: [
                      if (!group.accepted) const ListTile(title: Text('You are no longer in this group.')),
                      if (client.groups.canPicture(address))
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: ChangePicture(group,
                              client: client,
                              words: 'The group\'s picture. Everyone in it sees it.',
                              onSet: (png) => client.setGroupPicture(address, png)),
                        ),
                      if (manages) ...[
                        ListTile(
                          leading: const Icon(Icons.edit_outlined),
                          title: const Text('Rename'),
                          onTap: () => _rename(context, group),
                        ),
                        ListTile(
                          leading: const Icon(Icons.person_add_outlined),
                          title: const Text('Add people'),
                          subtitle: const Text('They can read what is written from then on'),
                          onTap: () => go(NewGroupScreen(client, group: group)),
                        ),
                      ],
                      for (final m in members)
                        ListTile(
                          leading: PersonIcon(client.person(m) ?? Contact(address: m), client: client),
                          title: Text(nameOf(client, m)),
                          subtitle: Text([
                            if (group.members[m] == 'owner') 'Admin',
                            if (m != client.account) m,
                          ].join(' · ')),
                          onTap: m == client.account ? null : () => go(EncryptionScreen.of(m, name: nameOf(client, m))),
                          trailing: !manages || m == client.account
                              ? null
                              : IconButton(
                                  onPressed: () => _sure(context, 'Remove ${nameOf(client, m)}?',
                                      'They get nothing more from this group. What they have stays with them.', 'Remove',
                                      () => client.groups.remove(address, m)),
                                  tooltip: 'Remove ${nameOf(client, m)}',
                                  icon: const Icon(Icons.person_remove_outlined),
                                ),
                        ),
                      ListTile(
                        leading: const Icon(Icons.logout),
                        title: Text(group.accepted ? 'Leave the group' : 'Remove from the list'),
                        onTap: () => _sure(
                            context,
                            group.accepted ? 'Leave ${group.title}?' : 'Remove ${group.title}?',
                            group.accepted ? 'The others see that you left.' : 'It goes from all your devices.',
                            group.accepted ? 'Leave' : 'Remove', () async {
                          await client.groups.leave(address);
                          ref.read(openChatProvider.notifier).close();
                          if (context.mounted) Navigator.of(context).pop();
                        }),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );

  Future<void> _rename(BuildContext context, Group group) async {
    final field = TextEditingController(text: group.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Name of the group'),
        content: TextField(controller: field, autofocus: true, maxLength: 60, onSubmitted: (name) => Navigator.of(context).pop(name)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(field.text), child: const Text('Save')),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty || !context.mounted) return;
    await _try(context, () => client.groups.rename(address, name));
  }

  Future<void> _sure(BuildContext context, String title, String what, String yes, Future<void> Function() act) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(what),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(yes)),
        ],
      ),
    );
    if (sure == true && context.mounted) await _try(context, act);
  }

  Future<void> _try(BuildContext context, Future<void> Function() act) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await act();
    } on LinkError {
      messenger.showSnackBar(const SnackBar(content: Text('That didn\'t work. Check the connection and try again.')));
    }
  }
}
