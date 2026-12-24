import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_name.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import '../omemo/keys.dart';
import '../xmpp/link.dart';

/// Someone's devices and their keys, which the user knows as codes: a person's,
/// to compare and switch off, or the account's own.
class EncryptionScreen extends ConsumerStatefulWidget {
  const EncryptionScreen.of(String this.person, {super.key, required this.name, this.compare = false});
  const EncryptionScreen.mine({super.key})
      : person = null,
        name = '',
        compare = false;

  /// Their address. Null for the account's own devices.
  final String? person;
  final String name;

  /// Starts with the keys, which are otherwise a tap away.
  final bool compare;

  @override
  ConsumerState<EncryptionScreen> createState() => _EncryptionScreenState();
}

class _EncryptionScreenState extends ConsumerState<EncryptionScreen> {
  late bool _keys = widget.compare;

  @override
  void initState() {
    super.initState();
    final client = ref.read(chatProvider);
    if (client != null) client.omemo.fetchKeys(widget.person ?? client.account);
  }

  @override
  Widget build(BuildContext context) {
    final client = ref.watch(chatProvider);
    return Scaffold(
      appBar: AppBar(title: Text(widget.person == null ? 'Your devices' : 'Encryption with ${widget.name}')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: client == null
                ? const Text('Not connected.')
                : ListenableBuilder(listenable: client, builder: (context, _) => _list(context, client)),
          ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, ChatClient client) {
    final person = widget.person;
    final me = client.store.keys.id;
    final own = client.store.keys.ownKey;
    final devices = [
      for (final d in client.store.keys.devices(person ?? client.account))
        if (d.listed && (person != null || d.id != me)) d,
    ];
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: person == null ? _mine(client, devices, own == null ? null : fingerprintOf(own))
          : _theirs(client, person, devices, own == null ? null : fingerprintOf(own)),
    );
  }

  Widget _showKeys(String label) => ListTile(
        leading: const Icon(Icons.key_outlined),
        title: Text(label),
        trailing: Icon(_keys ? Icons.expand_less : Icons.expand_more),
        onTap: () => setState(() => _keys = !_keys),
      );

  List<Widget> _mine(ChatClient client, List<Device> devices, String? own) => [
        const _Text('Messages with people are encrypted for each of these devices. Remove those you no longer use: '
            'they then can\'t read what is written from now on.'),
        if (own != null) _Key(title: 'This device', fingerprint: _keys ? own : null),
        for (final d in devices)
          _Key(
            title: 'Device ${d.id}',
            fingerprint: _keys ? d.fingerprint : null,
            action: TextButton(onPressed: () => _remove(client, [d]), child: const Text('Remove')),
          ),
        if (devices.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: OutlinedButton(
              onPressed: () => _remove(client, devices),
              child: Text('Remove all ${devices.length} others'),
            ),
          ),
        _showKeys('Show codes'),
      ];

  List<Widget> _theirs(ChatClient client, String person, List<Device> devices, String? own) {
    final name = widget.name;
    if (devices.isEmpty) {
      return [
        _Text(client.encryptsTo(person)
            ? 'This chat is encrypted, but $name has no device at the moment that can decrypt messages. '
                'You can write again as soon as one of theirs is back.'
            : '$name has no device that can decrypt messages, so this chat is not encrypted. '
                'It is as soon as they use an app with OMEMO encryption, such as $appName or Conversations.'),
      ];
    }
    final off = devices.where((d) => d.blocked).length;
    return [
      ListTile(
        leading: Icon(Icons.lock_outline, color: Theme.of(context).colorScheme.primary),
        title: const Text('What you write is encrypted'),
        subtitle: Text('Only you and $name can read it. There is nothing you need to do.'),
      ),
      if (off > 0)
        ListTile(
          leading: const Icon(Icons.gpp_maybe_outlined),
          title: Text(off == devices.length ? '$name can\'t read what you write' : 'Not all of their devices get your messages'),
          subtitle: Text(off == devices.length ? 'All of their devices are switched off.' : '$off of ${devices.length} are switched off.'),
        ),
      _showKeys('Devices and codes'),
      if (_keys) ...[
        _Text('A device that is on can read what you write. New devices of $name are on by themselves, and the chat '
            'tells you about them. To be sure that a device really is $name\'s, compare its code with the one in their app.'),
        SwitchListTile(
          title: const Text('All devices'),
          value: off == 0,
          onChanged: (on) => client.omemo.allow(devices, on),
        ),
        const Divider(),
        for (final d in devices)
          _Key(
            title: 'Device ${d.id}',
            fingerprint: d.fingerprint,
            action: Switch(value: !d.blocked, onChanged: (on) => client.omemo.allow([d], on)),
          ),
        if (own != null) ...[
          const Divider(),
          const _Text('Your code on this device, for them to compare:'),
          _Key(title: 'This device', fingerprint: own),
        ],
      ],
    ];
  }

  Future<bool> _sure({required String title, required String text, required String yes}) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(yes)),
          ],
        ),
      ) ??
      false;

  Future<void> _remove(ChatClient client, List<Device> devices) async {
    final messenger = ScaffoldMessenger.of(context);
    final one = devices.length == 1;
    final sure = await _sure(
      title: one ? 'Remove device ${devices.single.id}?' : 'Remove ${devices.length} devices?',
      text: one
          ? 'It can\'t read messages with people that are written from now on. '
              'If its app is still in use, it may add itself again.'
          : 'Only this device can then read messages with people that are written from now on. '
              'Apps still in use, such as $appName on another device, add themselves again when they are next opened.',
      yes: 'Remove',
    );
    if (!sure) return;
    try {
      await client.omemo.removeOwn({for (final d in devices) d.id});
    } on LinkError {
      messenger.showSnackBar(const SnackBar(content: Text('Can\'t reach the chat server. Try again in a moment.')));
    }
  }
}

class _Text extends StatelessWidget {
  const _Text(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: Text(text));
}

class _Key extends StatelessWidget {
  const _Key({required this.title, required this.fingerprint, this.action});
  final String title;

  /// Null to leave it out.
  final String? fingerprint;
  final Widget? action;

  @override
  Widget build(BuildContext context) => ListTile(
        title: Text(title),
        subtitle: switch (fingerprint) {
          null => null,
          '' => const Text('Its code can\'t be fetched'),
          final key => SelectableText(key,
              style: const TextStyle(fontFamily: 'Menlo', fontFamilyFallback: ['monospace', 'Courier'])),
        },
        trailing: action,
      );
}
