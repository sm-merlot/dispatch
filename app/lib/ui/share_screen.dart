import 'package:file_selector/file_selector.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../chat/peer.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import '../share/share.dart';
import '../state.dart';
import 'people_view.dart';
import 'session_icon.dart';
import 'words.dart';
import '../words/tr.dart';

/// Who to send what was shared. Pops with the chosen [Peer].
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
    final client = ref.watch(chatProvider), withAgents = ref.watch(agentChatProvider);
    final now = ref.watch(serverNowProvider);
    final shared = ref.watch(sharedProvider);
    final all = board?.sessions ?? const <Session>[];
    bool matches(String text) => text.toLowerCase().contains(_search.trim().toLowerCase());
    final people = [for (final p in [...?client?.people, ?client?.me, if (withAgents != client) ...?withAgents?.people.where((p) => withAgents.isBot(p.address))]) if (matches('${p.title} ${p.address}')) p]
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    final agents = [
      ...all.where((s) => s.isGeneral),
      for (final state in SessionState.values) ...all.where((s) => !s.isGeneral && s.state == state),
    ].where((s) => matches('${s.title} ${s.name}'));
    Widget agent(Session s) => ListTile(
          leading: SessionIcon(session: s, client: withAgents),
          title: Text(s.title),
          subtitle: Text(stateWords(s, now)),
          onTap: () => Navigator.of(context).pop<Peer>(AgentPeer(s)),
        );
    Widget person(Contact p) => ListTile(
          leading: PersonIcon(p, client: ref.read(chatsWith(p.address))!),
          title: Text(p.title),
          subtitle: Text(personWords(p)),
          onTap: () => Navigator.of(context).pop<Peer>(PersonPeer(p)),
        );
    final what = [
      for (final f in shared?.files ?? const <XFile>[]) f.name,
      if (shared?.text case final text? when text.isNotEmpty) text,
    ].join(', ');
    return Scaffold(
      appBar: AppBar(leading: const CloseButton(), title: Text(tr('Send to'))),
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
                    decoration: InputDecoration(hintText: tr('Search'), prefixIcon: Icon(Icons.search)),
                  ),
                ),
                Expanded(
                  child: (ref.watch(aloneProvider) || client != withAgents ? client == null : board == null || board.chatDomain.isEmpty)
                      ? Center(child: CircularProgressIndicator(semanticsLabel: tr('Connecting')))
                      : ListView(children: [...people.map(person), ...agents.map(agent)]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
