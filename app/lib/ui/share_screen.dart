import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../chat/state.dart';
import '../share/share.dart';
import '../state.dart';
import 'session_icon.dart';
import 'words.dart';

/// Who to send what was shared. Pops with the chosen one.
class ShareScreen extends ConsumerStatefulWidget {
  const ShareScreen({super.key});

  @override
  ConsumerState<ShareScreen> createState() => _ShareScreenState();
}

class _ShareScreenState extends ConsumerState<ShareScreen> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final board = ref.watch(boardProvider).board;
    final client = ref.watch(chatProvider);
    final now = ref.watch(serverNowProvider);
    final shared = ref.watch(sharedProvider);
    final all = board?.sessions ?? const <Session>[];
    final found = [
      ...all.where((s) => s.isGeneral),
      for (final state in SessionState.values) ...all.where((s) => !s.isGeneral && s.state == state),
    ].where((s) => '${s.title} ${s.name}'.toLowerCase().contains(_search.trim().toLowerCase())).toList();
    final what = [
      for (final f in shared?.files ?? const <XFile>[]) f.name,
      if (shared?.text case final text? when text.isNotEmpty) text,
    ].join(', ');
    return Scaffold(
      appBar: AppBar(leading: const CloseButton(), title: const Text('Send to')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(what, maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    onChanged: (text) => setState(() => _search = text),
                    decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search)),
                  ),
                ),
                Expanded(
                  child: board == null || board.chatDomain.isEmpty
                      ? const Center(child: CircularProgressIndicator(semanticsLabel: 'Connecting'))
                      : ListView.builder(
                          itemCount: found.length,
                          itemBuilder: (context, i) => ListTile(
                            leading: SessionIcon(session: found[i], client: client),
                            title: Text(found[i].title),
                            subtitle: Text(stateWords(found[i], now)),
                            onTap: () => Navigator.of(context).pop(found[i]),
                          ),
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
