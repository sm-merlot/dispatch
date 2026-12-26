import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../chat/client.dart';
import '../files/backup.dart';
import '../files/kept.dart';
import '../words/tr.dart';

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
      said = tr('The file can\'t be read or written. Is there enough space?');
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
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      final where = await getSaveLocation(suggestedName: name);
      if (where == null) return;
      return _during(tr('Making the backup…'), () async {
        await write(File(where.path));
        return tr('Backup saved.');
      });
    }
    await _during(tr('Making the backup…'), () async {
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
    await _during(tr('Reading the backup…'), () async {
      final n = await widget.client.restore(File(file.path), password);
      return n == 0 ? tr('All of it was here already.') : n == 1 ? tr('1 message added.') : tr('{0} messages added.', [n]);
    });
  }

  Future<void> _clear() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Remove the files from this device?')),
        content: Text(tr('The messages stay. Pictures, videos and voice messages from the last 30 days can be ' 'fetched again. Older ones are gone, unless you have a backup.')),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(tr('Remove'))),
        ],
      ),
    );
    if (sure != true) return;
    await _during(tr('Removing…'), () async {
      await keptFiles.clear();
      return null;
    });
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
                Text(tr('A new phone can\'t read old encrypted messages by itself. A backup brings them over: ' 'make one here, keep the file somewhere safe, and open it on the new phone after signing in. ' 'To a device you use already, you can also send it in “Note to self”.')),
                const SizedBox(height: 24),
                Builder(
                  builder: (button) => FilledButton(onPressed: busy ? null : () => _make(button), child: Text(tr('Make a backup'))),
                ),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: busy ? null : _restore, child: Text(tr('Add messages from a backup'))),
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
                      0 => tr('None yet. Pictures and videos from encrypted chats stay here once you have seen them.'),
                      final n => tr('{0} of pictures, videos and voice messages', [sizeWords(n)]),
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
    if (widget.isNew && _first.text != _again.text) return setState(() => _error = tr('The two are not the same.'));
    if (_first.text.isNotEmpty) Navigator.of(context).pop(_first.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.isNew ? tr('A password for the backup') : tr('The backup\'s password')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              if (widget.isNew)
                Text(tr('The file is locked with it. Without it nobody can open the backup, and it can\'t be reset.')),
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
                  decoration: InputDecoration(labelText: tr('Again')),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Cancel'))),
          FilledButton(onPressed: _done, child: Text(tr('Go on'))),
        ],
      );
}
