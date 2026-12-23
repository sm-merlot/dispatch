import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_name.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import '../omemo/keys.dart';
import '../xmpp/link.dart';

/// Someone's devices and their keys: a person's, to compare and verify, or the
/// account's own.
class EncryptionScreen extends ConsumerStatefulWidget {
  const EncryptionScreen.of(String this.person, {super.key, required this.name});
  const EncryptionScreen.mine({super.key})
      : person = null,
        name = '';

  /// Their address. Null for the account's own devices.
  final String? person;
  final String name;

  @override
  ConsumerState<EncryptionScreen> createState() => _EncryptionScreenState();
}

class _EncryptionScreenState extends ConsumerState<EncryptionScreen> {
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
      children: [
        if (person == null) ...[
          const _Text('Messages with people are encrypted for each of these devices. Remove one you no longer use: '
              'it then can\'t read what is written from now on.'),
          if (own != null) _Key(title: 'This device', fingerprint: fingerprintOf(own)),
        ] else if (devices.isEmpty && client.encryptsTo(person))
          _Text('This chat is encrypted, but ${widget.name} has no device at the moment that can decrypt messages. '
              'You can write again as soon as one of theirs is back.')
        else if (devices.isEmpty)
          _Text('${widget.name} has no device that can decrypt messages, so this chat is not encrypted. '
              'It is as soon as they use an app with OMEMO encryption, such as $appName or Conversations.')
        else ...[
          _Text('Messages are encrypted for each of these devices. To be sure that they really are '
              '${widget.name}\'s, compare the keys with the ones in their app, side by side or in a call.\n\n'
              'Once you mark one as verified, devices that aren\'t can no longer read what you write.'),
        ],
        for (final d in devices)
          person == null
              ? _Key(
                  title: 'Device ${d.id}',
                  fingerprint: d.fingerprint,
                  action: TextButton(onPressed: () => _remove(client, d), child: const Text('Remove')),
                )
              : _Key(
                  title: d.verified ? 'Verified' : 'Not verified',
                  fingerprint: d.fingerprint,
                  action: Switch(
                    value: d.verified,
                    onChanged: d.key == null ? null : (on) => client.omemo.verify(d, verified: on),
                  ),
                ),
        if (person != null && own != null) ...[
          const _Text('Your key on this device, for them to compare:'),
          _Key(title: 'This device', fingerprint: fingerprintOf(own)),
        ],
      ],
    );
  }

  Future<void> _remove(ChatClient client, Device device) async {
    final messenger = ScaffoldMessenger.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove device ${device.id}?'),
        content: const Text('It can\'t read messages with people that are written from now on. '
            'If its app is still in use, it may add itself again.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Remove')),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await client.omemo.removeOwn(device);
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
  final String fingerprint;
  final Widget? action;

  @override
  Widget build(BuildContext context) => ListTile(
        title: Text(title),
        subtitle: SelectableText(
          fingerprint.isEmpty ? 'Its key can\'t be fetched' : fingerprint,
          style: fingerprint.isEmpty ? null : const TextStyle(fontFamily: 'Menlo', fontFamilyFallback: ['monospace', 'Courier']),
        ),
        trailing: action,
      );
}
