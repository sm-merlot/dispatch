import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/board_client.dart';
import '../state.dart';
import 'settings_screen.dart' show isNewer;
import '../words/tr.dart';

/// What changed in one version.
typedef Release = ({String version, List<String> changes});

/// Reads CHANGELOG.md, which changesets writes: "## 0.48.0", and below it
/// "- 43bea8d: What changed.", with further lines set in.
List<Release> releasesOf(String changelog) {
  final all = <Release>[];
  for (final line in changelog.split('\n')) {
    if (line.startsWith('## ')) {
      all.add((version: line.substring(3).trim(), changes: []));
    } else if (all.isEmpty || line.trim().isEmpty || line.startsWith('#')) {
      continue;
    } else if (line.startsWith('- ')) {
      all.last.changes.add(line.substring(2).replaceFirst(RegExp(r'^[0-9a-f]{7,40}: '), '').trim());
    } else if (all.last.changes case final changes when changes.isNotEmpty) {
      changes.last += '\n${line.trim()}';
    }
  }
  return [for (final r in all) if (r.changes.isNotEmpty) r];
}

/// What has versions: the servers say themselves what changed in theirs.
enum Part {
  app('What\'s new'),
  board('Board server'),
  agents('Agent server');

  const Part(this._title);
  final String _title;
  String get title => tr(_title);
}

final releasesProvider = FutureProvider.autoDispose.family<List<Release>, Part>((ref, part) async {
  if (part == Part.app) return releasesOf(await rootBundle.loadString('CHANGELOG.md'));
  final config = ref.watch(configProvider).value;
  return config == null ? const [] : releasesOf(await serverChangelog(config, agents: part == Part.agents));
}, retry: (_, _) => null);

/// Versions of the app that are out and not on this device yet.
final newerReleasesProvider = FutureProvider.autoDispose.family<List<Release>, String>((ref, version) async {
  final config = ref.watch(configProvider).value;
  final latest = ref.watch(boardProvider.select((v) => v.board?.appLatest ?? ''));
  if (config == null || !isNewer(latest, version)) return const [];
  return [for (final r in releasesOf(await latestAppChangelog(config))) if (isNewer(r.version, version)) r];
}, retry: (_, _) => null);

/// What changed in each version, the newest first.
class ChangesScreen extends ConsumerWidget {
  const ChangesScreen(this.part, {super.key, required this.version});
  final Part part;

  /// The one that runs.
  final String version;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final releases = ref.watch(releasesProvider(part));
    final newer = part == Part.app ? ref.watch(newerReleasesProvider(version)).value ?? const <Release>[] : const <Release>[];
    final all = switch (releases.value) { null => null, final here => [...newer, ...here] };
    return Scaffold(
      appBar: AppBar(title: Text(part.title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: releases.hasError
                ? Text(tr('The server doesn\'t say. It may be too old, or away.'))
                : all == null
                ? const CircularProgressIndicator()
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: all.length,
                    itemBuilder: (_, i) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 20, bottom: 4),
                          child: Semantics(
                            header: true,
                            child: Text(
                                [
                                  all[i].version,
                                  if (i < newer.length) tr('not installed yet') else if (all[i].version == version) tr('this one'),
                                ].join(' · '),
                                style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.primary)),
                          ),
                        ),
                        for (final change in all[i].changes)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const ExcludeSemantics(child: Text('•  ')),
                                Expanded(child: Text(change)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
