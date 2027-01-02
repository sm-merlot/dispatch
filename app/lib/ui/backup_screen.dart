import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../chat/client.dart';
import '../computer.dart';
import '../files/backup.dart';
import '../files/kept.dart';
import '../words/tr.dart';
import 'info_button.dart';

/// Makes a file of the messages and pictures on this device, and takes one in.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen(this.client, {super.key});
  final ChatClient client;

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  String? _busy;
  late Future<int> _size = keptFiles.size();

  Future<void> _during(String words, Future<String?> Function() work) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = words);
    String? said;
    try {
      said = await work();
    } on BackupError catch (e) {
      said = e.message;
    } on FileSystemException {
      said = tr('Couldn\'t read or write the file. Is there enough space?');
    } finally {
      if (mounted) {
        setState(() {
          _busy = null;
          _size = keptFiles.size();
        });
      }
    }
    if (said != null) messenger.showSnackBar(SnackBar(content: Text(said)));
  }

  Future<void> _make(BuildContext button) async {
    final password = await showDialog<String>(context: context, builder: (_) => const PasswordDialog(isNew: true));
    if (password == null || !mounted) return;
    final box = button.mounted ? button.findRenderObject() as RenderBox? : null;
    final from = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final name = 'dispatch-$day.backup';
    Future<void> write(File to) => writeBackup(to,
        store: widget.client.store, account: widget.client.account, password: password, files: keptFiles);
    if (onComputer) {
      final where = await getSaveLocation(suggestedName: name);
      if (where == null) return;
      return _during(tr('Creating backup…'), () async {
        await write(File(where.path));
        return tr('Backup saved.');
      });
    }
    await _during(tr('Creating backup…'), () async {
      final folder = await (await getTemporaryDirectory()).createTemp('backup');
      final file = File(p.join(folder.path, name));
      try {
        await write(file);
        await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], sharePositionOrigin: from));
      } finally {
        // Whoever got it may still be copying.
        Timer(const Duration(minutes: 10), () => folder.delete(recursive: true).ignore());
      }
      return null;
    });
  }

  Future<void> _restore() async {
    final file = await openFile();
    if (file == null || !mounted) return;
    final password = await showDialog<String>(context: context, builder: (_) => const PasswordDialog(isNew: false));
    if (password == null || !mounted) return;
    await _during(tr('Restoring backup…'), () async {
      final n = await widget.client.restore(File(file.path), password);
      return n == 0 ? tr('Nothing new in this backup.') : n == 1 ? tr('1 message added.') : tr('{0} messages added.', [n]);
    });
  }

  Future<void> _clear() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Remove the files from this device?')),
        content: Text(tr('Your messages stay. Files from the last 30 days can be downloaded again. Older ones are gone, unless you have a backup.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Remove'))),
        ],
      ),
    );
    if (sure != true) return;
    await _during(tr('Removing…'), () async {
      await keptFiles.clear();
      if (!widget.client.closed) widget.client.store.filesRemoved = DateTime.now();
      return null;
    });
  }

  /// What the account's devices give each other.
  Widget _others(BuildContext context) {
    final client = widget.client, history = client.history;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('A new device gets your messages from your other devices. Sign in there, then open Dispatch here.')),
        const SizedBox(height: 16),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: InfoTitle(tr('Send my messages to new devices'), tr('This setting is only for this device. With "Automatically", anyone who signs in with your password also gets your older messages.')),
          subtitle: Text(client.store.givesHistory ? tr('Automatically') : tr('Ask me first')),
          onTap: () => _choose(client),
        ),
        const SizedBox(height: 8),
        if (history.giving || history.taking || history.waits)
          Semantics(
            liveRegion: true,
            child: Row(spacing: 12, children: [
              const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              Expanded(child: Text(history.giving
                  ? tr('Sending your messages to your other device…')
                  : history.taking
                      ? tr('Getting your messages from your other device…')
                      : tr('Open Dispatch on another device and allow it there.'))),
            ]),
          )
        else
          OutlinedButton(onPressed: history.ask, child: Text(tr('Get messages from my other devices'))),
        if (client.store.historyPeers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(tr('Once a day, your approved devices send each other what one of them is missing.'), style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }

  Future<void> _choose(ChatClient client) async {
    final chosen = await showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(tr('Send my messages to new devices')),
        children: [
          for (final on in const [false, true])
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              title: Text(on ? tr('Automatically') : tr('Ask me first')),
              trailing: on == client.store.givesHistory ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(context).pop(on),
            ),
        ],
      ),
    );
    if (chosen == null || client.closed || !mounted) return;
    setState(() => client.store.givesHistory = chosen);
    unawaited(client.history.check());
  }

  @override
  Widget build(BuildContext context) {
    final busy = _busy != null;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Backup and storage'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                ListenableBuilder(listenable: widget.client, builder: (context, _) => _others(context)),
                const Divider(height: 48),
                Row(
                  children: [
                    Expanded(child: Text(tr('A backup is a file with your messages, for when you lose all your devices.'))),
                    InfoButton(tr('Backup'), tr('Keep the file and its password somewhere safe.')),
                  ],
                ),
                const SizedBox(height: 24),
                Builder(
                  builder: (button) => FilledButton(onPressed: busy ? null : () => _make(button), child: Text(tr('Create backup'))),
                ),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: busy ? null : _restore, child: Text(tr('Restore backup'))),
                if (_busy case final words?) ...[
                  const SizedBox(height: 24),
                  Semantics(
                    liveRegion: true,
                    child: Row(spacing: 12, children: [
                      const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                      Expanded(child: Text(words)),
                    ]),
                  ),
                ],
                const SizedBox(height: 32),
                FutureBuilder(
                  future: _size,
                  builder: (_, size) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Files on this device')),
                    subtitle: Text(switch (size.data) {
                      null => '',
                      0 => tr('None yet'),
                      final n => tr('{0} used', [sizeWords(n)]),
                    }),
                    trailing: (size.data ?? 0) == 0 ? null : TextButton(onPressed: busy ? null : _clear, child: Text(tr('Remove'))),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PasswordDialog extends StatefulWidget {
  const PasswordDialog({super.key, required this.isNew});
  final bool isNew;

  @override
  State<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<PasswordDialog> {
  final _first = TextEditingController(), _again = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _first.dispose();
    _again.dispose();
    super.dispose();
  }

  void _done() {
    if (widget.isNew && _first.text.length < 10) return setState(() => _error = tr('At least 10 characters.'));
    if (widget.isNew && _first.text != _again.text) return setState(() => _error = tr('The passwords don\'t match.'));
    if (_first.text.isNotEmpty) Navigator.of(context).pop(_first.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.isNew ? tr('Backup password') : tr('Backup password')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              if (widget.isNew)
                Text(tr('You\'ll need it to restore the backup. It can\'t be reset.')),
              TextField(
                controller: _first,
                autofocus: true,
                obscureText: true,
                textInputAction: widget.isNew ? TextInputAction.next : TextInputAction.done,
                onSubmitted: widget.isNew ? null : (_) => _done(),
                decoration: InputDecoration(labelText: tr('Password'), errorText: _error),
              ),
              if (widget.isNew)
                TextField(
                  controller: _again,
                  obscureText: true,
                  onSubmitted: (_) => _done(),
                  decoration: InputDecoration(labelText: tr('Repeat password')),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
          FilledButton(onPressed: _done, child: Text(tr('Continue'))),
        ],
      );
}
