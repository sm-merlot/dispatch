import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_name.dart';
import '../chat/client.dart';
import '../chat/own_devices.dart';
import '../chat/state.dart';
import '../omemo/keys.dart';
import '../xmpp/link.dart';
import 'group_screen.dart' show nameOf;
import 'info_button.dart';
import 'words.dart' show span;
import '../words/tr.dart';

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
    if (client == null) return;
    client.omemo.fetchKeys(widget.person ?? client.account);
    if (widget.person == null) unawaited(_ask(client));
  }

  /// What the account's devices are called.
  Map<int, OwnDevice> _names = const {};

  Future<void> _ask(ChatClient client) async {
    try {
      await client.devices.used();
      final all = await client.devices.all();
      if (mounted) setState(() => _names = all);
    } on LinkError {
      // Their numbers do.
    }
  }

  String _nameOf(int id) => _names[id]?.name ?? tr('Device {0}', [id]);

  Future<void> _rename(ChatClient client, int id) async {
    final messenger = ScaffoldMessenger.of(context);
    final field = TextEditingController(text: _names[id]!.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Device name')),
        content: TextField(
            controller: field, autofocus: true, maxLength: 60, textCapitalization: TextCapitalization.sentences,
            onSubmitted: (name) => Navigator.of(context).pop(name)),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(field.text), child: Text(tr('Save'))),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    try {
      await client.devices.rename(id, _names[id]!, name);
      await _ask(client);
    } on LinkError {
      messenger.showSnackBar(SnackBar(content: Text(tr('Can\'t reach the chat server. Try again in a moment.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = ref.watch(chatProvider);
    return Scaffold(
      appBar: AppBar(title: Text(widget.person == null ? tr('Your devices') : tr('Encryption with {0}', [widget.name]))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: client == null
                ? Text(tr('Not connected.'))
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
      children: person == null ? _mine(client, me, devices, own == null ? null : fingerprintOf(own))
          : _theirs(client, person, devices, own == null ? null : fingerprintOf(own)),
    );
  }

  Widget _showKeys(String label) => ListTile(
        leading: const Icon(Icons.key_outlined),
        title: Text(label),
        trailing: Icon(_keys ? Icons.expand_less : Icons.expand_more),
        onTap: () => setState(() => _keys = !_keys),
      );

  /// "Last used 3 d ago", to the hour as it is known.
  String _used(int id) {
    final at = _names[id]?.at;
    if (at == null) return tr('Another app, or an old version of {0}', [appName]);
    final ago = DateTime.now().toUtc().difference(at);
    return ago.inHours < 2 ? tr('Used just now') : tr('Last used {0} ago', [span(Duration(hours: ago.inHours))]);
  }

  List<Widget> _mine(ChatClient client, int? me, List<Device> devices, String? own) => [
        _Text(tr('Messages with people are encrypted for each of these devices. Remove the ones you no longer use, so they can\'t read new messages.')),
        if (own != null)
          _Key(
            title: _names[me]?.name ?? tr('This device'),
            words: _names[me] == null ? null : tr('This device'),
            fingerprint: _keys ? own : null,
            onTap: _names[me] == null ? null : () => _rename(client, me!),
          ),
        for (final d in [...devices]..sort((a, b) => (_names[b.id]?.at ?? DateTime(0)).compareTo(_names[a.id]?.at ?? DateTime(0))))
          _Key(
            title: _nameOf(d.id),
            words: _used(d.id),
            onTap: _names[d.id] == null ? null : () => _rename(client, d.id),
            fingerprint: _keys ? d.fingerprint : null,
            action: TextButton(onPressed: () => _remove(client, [d]), child: Text(tr('Remove'))),
          ),
        if (devices.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: OutlinedButton(
              onPressed: () => _remove(client, devices),
              child: Text(tr('Remove all {0} other devices', [devices.length])),
            ),
          ),
        _showKeys(tr('Show security codes')),
      ];

  List<Widget> _theirs(ChatClient client, String person, List<Device> devices, String? own) {
    final name = widget.name;
    if (devices.isEmpty) {
      return [
        _Text(client.encryptsTo(person)
            ? tr('None of {0}\'s devices can receive encrypted messages right now. You can write again once one is back.', [name])
            : tr('This chat is not encrypted. For that, {0} needs an app with OMEMO encryption, such as {1} or Conversations.', [name, appName])),
      ];
    }
    final off = devices.where((d) => d.blocked).length;
    return [
      ListTile(
        leading: Icon(Icons.lock_outline, color: Theme.of(context).colorScheme.primary),
        title: Text(tr('End-to-end encrypted')),
      ),
      if (off > 0)
        ListTile(
          leading: const Icon(Icons.gpp_maybe_outlined),
          title: Text(off == devices.length ? tr('{0} can\'t read your messages', [name]) : tr('Some of their devices don\'t get your messages')),
          subtitle: Text(off == devices.length ? tr('You switched off all of their devices.') : tr('You switched off {0} of {1}.', [off, devices.length])),
        ),
      _showKeys(tr('Devices and security codes')),
      if (_keys) ...[
        _Text(tr('{0}\'s new devices are switched on automatically. To check that a device is really {1}\'s, compare its code with the one in their app.', [name, name])),
        SwitchListTile(
          title: InfoTitle(tr('All devices'), tr('Devices that are on can read your messages. When someone adds a device, the chat tells you.')),
          value: off == 0,
          onChanged: (on) => client.omemo.allow(devices, on),
        ),
        const Divider(),
        for (final d in devices)
          _Key(
            title: tr('Device {0}', [d.id]),
            fingerprint: d.fingerprint,
            action: Switch(value: !d.blocked, onChanged: (on) => client.omemo.allow([d], on)),
          ),
        if (own != null) ...[
          const Divider(),
          _Text(tr('Your code, for them to compare:')),
          _Key(title: tr('This device'), fingerprint: own),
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
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
            FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(yes)),
          ],
        ),
      ) ??
      false;

  Future<void> _remove(ChatClient client, List<Device> devices) async {
    final messenger = ScaffoldMessenger.of(context);
    final one = devices.length == 1;
    final sure = await _sure(
      title: one ? tr('Remove {0}?', [_nameOf(devices.single.id)]) : tr('Remove {0} devices?', [devices.length]),
      text: one
          ? tr('It won\'t be able to read new messages with people. If its app is still in use, it may add itself again.')
          : tr('Only this device will be able to read new messages with people. Apps still in use, such as {0} on another device, add themselves again when opened.', [appName]),
      yes: tr('Remove'),
    );
    if (!sure) return;
    try {
      await client.omemo.removeOwn({for (final d in devices) d.id});
      await client.devices.forget([for (final d in devices) d.id]);
    } on LinkError {
      messenger.showSnackBar(SnackBar(content: Text(tr('Can\'t reach the chat server. Try again in a moment.'))));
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
  const _Key({required this.title, required this.fingerprint, this.words, this.action, this.onTap});
  final String title;
  final String? words;
  final VoidCallback? onTap;

  /// Null to leave it out.
  final String? fingerprint;
  final Widget? action;

  @override
  Widget build(BuildContext context) => ListTile(
        title: Text(title),
        onTap: onTap,
        subtitle: words == null && fingerprint == null
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (words case final words?) Text(words),
                  if (fingerprint case final key?)
                    key.isEmpty
                        ? Text(tr('Code not available'))
                        : SelectableText(key, style: const TextStyle(fontFamily: 'Menlo', fontFamilyFallback: ['monospace', 'Courier'])),
                ],
              ),
        trailing: action,
      );
}

/// Whether what is written in a chat gets encrypted. A tap tells more.
class EncryptionLock extends StatelessWidget {
  const EncryptionLock(this.client, this.chat, {super.key});
  final ChatClient client;
  final String chat;

  @override
  Widget build(BuildContext context) {
    final locked = client.encryptsTo(chat), colors = Theme.of(context).colorScheme;
    void tell() {
      if (client.groups.has(chat)) {
        unawaited(showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(tr('End-to-end encrypted')),
            content: Text(tr('Only people in this group can read your messages.')),
            actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Close')))],
          ),
        ));
      } else {
        unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => chat == client.account ? const EncryptionScreen.mine() : EncryptionScreen.of(chat, name: nameOf(client, chat)),
        )));
      }
    }

    return IconButton(
      onPressed: tell,
      tooltip: locked ? tr('End-to-end encrypted') : tr('Not encrypted'),
      iconSize: 18,
      color: locked ? colors.onSurfaceVariant : colors.error,
      icon: Icon(locked ? Icons.lock_outline : Icons.lock_open),
    );
  }
}
