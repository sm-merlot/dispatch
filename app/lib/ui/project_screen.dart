import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/board_client.dart';
import '../api/models.dart';
import '../chat/state.dart';
import '../state.dart';
import '../words/tr.dart';
import 'board_view.dart' show Notice;
import 'bots.dart';
import 'chat_screen.dart' show openChat, openLink;
import 'words.dart';

/// How a build is doing: a shape as well as a colour.
class BuildIcon extends StatelessWidget {
  const BuildIcon(this.state, {super.key, this.size = 16});

  /// Null: nothing is known.
  final BuildState? state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color, label) = switch (state) {
      BuildState.running => (Icons.play_circle_outline, scheme.primary, tr('Running')),
      BuildState.failed => (Icons.cancel, scheme.error, tr('Failed')),
      BuildState.passed => (Icons.check_circle_outline, scheme.onSurfaceVariant, tr('Build passed')),
      null => (Icons.remove_circle_outline, scheme.outline, tr('No builds')),
    };
    return Icon(icon, size: size, color: color, semanticLabel: label);
  }
}

void openProject(BuildContext context, Project project) =>
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProjectScreen(project))));

String _versionWords(Version v) => v.name.isEmpty ? v.version : '${v.name} ${v.version}';

/// The app and its server have versions of their own. The app is first.
List<(String, List<Version>)> _byPart(List<Version> all) {
  final parts = <String, List<Version>>{};
  for (final v in all) {
    (parts[v.name] ??= []).add(v);
  }
  return [
    for (final first in ['app', '']) if (parts.remove(first) case final found?) (first, found),
    for (final MapEntry(:key, :value) in parts.entries) (key, value),
  ];
}

String _allVersions(List<Version> all) => all.map(_versionWords).join(', ');

/// The last build of a project, its open pull requests and its version, on one
/// line that opens its page.
class ProjectLine extends StatelessWidget {
  const ProjectLine(this.project, {super.key, required this.now, this.onTap, this.padding = EdgeInsets.zero});
  final Project project;
  final DateTime now;
  final VoidCallback? onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final build = project.build;
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: padding,
        child: Row(
          children: [
            BuildIcon(build?.state),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                build == null ? tr('No builds') : '${build.name} · ${shortSpan(now.difference(build.at))}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: build?.state == BuildState.failed ? small?.copyWith(color: theme.colorScheme.error) : small,
              ),
            ),
            if (project.pulls > 0) ...[
              const SizedBox(width: 8),
              Icon(Icons.merge, size: 14, color: muted, semanticLabel: tr('Pull requests')),
              const SizedBox(width: 2),
              Text('${project.pulls}', style: small),
            ],
            if (project.versions.firstOrNull case final v?) ...[
              const SizedBox(width: 10),
              Text(v.version, style: small),
            ],
            if (onTap != null) Icon(Icons.chevron_right, size: 16, color: muted),
          ],
        ),
      ),
    );
  }
}

/// Reads the page of a project. To replace in tests. Null without a server.
final projectPageProvider = Provider<Future<ProjectPage> Function(String repo)?>((ref) => switch (ref.watch(configProvider).value) {
      null => null,
      final config => (repo) => projectPage(config, repo),
    });

/// Merges a pull request. Null without a server.
final mergeProvider = Provider<Future<String?> Function(String repo, PullRequest pull)?>((ref) => switch (ref.watch(configProvider).value) {
      null => null,
      final config => (repo, pull) => mergePull(config, repo, pull),
    });

/// How wide the page has to be for two and for three columns.
const _two = 740.0, _three = 1080.0;

/// What there is to know about a project: its open pull requests, its builds
/// and its versions. Stays current while it is open.
class ProjectScreen extends ConsumerStatefulWidget {
  const ProjectScreen(this.project, {super.key});
  final Project project;

  @override
  ConsumerState<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends ConsumerState<ProjectScreen> {
  ProjectPage? _page;
  String? _wrong;
  bool _reading = false;

  /// Those being merged, by number.
  final _merging = <int>{};

  /// The commits whose release was asked for here. The page says so only later.
  final _asked = <String>{};
  Timer? _again;
  late final AppLifecycleListener _life;

  static const _every = Duration(seconds: 20);

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _start, onPause: () => _again?.cancel());
    _start();
  }

  @override
  void dispose() {
    _life.dispose();
    _again?.cancel();
    super.dispose();
  }

  void _start() {
    _again?.cancel();
    _again = Timer.periodic(_every, (_) => unawaited(_read()));
    unawaited(_read());
  }

  Future<void> _read() async {
    final read = ref.read(projectPageProvider);
    if (read == null || _reading) return;
    _reading = true;
    try {
      final page = await read(widget.project.repo);
      if (mounted) {
        setState(() {
          _page = page;
          _wrong = null;
        });
      }
    } on ServerFailure catch (e) {
      if (mounted) setState(() => _wrong = e.message);
    } finally {
      _reading = false;
    }
  }

  Future<void> _merge(PullRequest pull) async {
    final merge = ref.read(mergeProvider);
    if (merge == null) return;
    final (question, about, yes) = pull.release
        ? (pull.versions.isEmpty ? tr('Publish this release?') : tr('Publish {0}?', [_allVersions(pull.versions)]), tr('The new version goes out by itself. Where a project has a full test run, that comes first.'), tr('Publish'))
        : (tr('Merge #{0}?', [pull.number]), pull.state == null ? '${pull.title}\n\n${tr('No builds ran for it.')}' : pull.title, tr('Merge'));
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(question),
        content: Text(about),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(yes)),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _merging.add(pull.number));
    final why = await merge(widget.project.repo, pull);
    if (messenger.mounted) {
      messenger.showSnackBar(SnackBar(
          content: Text(switch ((why, pull.release)) {
        (null, false) => tr('Merged #{0}.', [pull.number]),
        (null, true) => tr('The release is on its way.'),
        (final why?, false) => tr('Can\'t merge #{0}: {1}.', [pull.number, why]),
        (final why?, true) => tr('Can\'t publish the release: {0}.', [why]),
      })));
    }
    if (why == null && pull.release) _asked.add(pull.sha);
    if (!mounted) return;
    await _read();
    if (mounted) setState(() => _merging.remove(pull.number));
  }

  Widget? _action(PullRequest p, bool canMerge) {
    if (_merging.contains(p.number)) return const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2));
    if (p.release && (p.releasing || _asked.contains(p.sha))) return const BuildIcon(BuildState.running, size: 24);
    if (!canMerge) return p.release ? BuildIcon(p.state, size: 24) : null;
    if (p.release) return FilledButton(onPressed: () => unawaited(_merge(p)), child: Text(tr('Publish')));
    if (p.canBeMerged) return FilledButton.tonal(onPressed: () => unawaited(_merge(p)), child: Text(tr('Merge')));
    if (p.workflows) return IconButton(onPressed: () => openLink(p.url), tooltip: tr('Merge on GitHub'), icon: const Icon(Icons.open_in_new));
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(serverNowProvider);
    final board = ref.watch(boardProvider).board;
    final agent = board?.sessions.where((s) => s.name == widget.project.agent).firstOrNull;
    final page = _page;
    final theme = Theme.of(context);
    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Semantics(header: true, child: Text(text, style: theme.textTheme.titleSmall)),
        );
    Widget none() => Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: Text(tr('None')));
    String ago(DateTime at) => tr('{0} ago', [span(now.difference(at))]);
    List<Widget> pulls(ProjectPage page) => [
          header(tr('Pull requests')),
          if (page.open.isEmpty) none(),
          for (final p in page.open)
            ListTile(
              leading: p.release ? Icon(Icons.new_releases_outlined, color: theme.colorScheme.primary, semanticLabel: tr('Release')) : BuildIcon(p.state, size: 24),
              title: Text(p.versions.isEmpty ? p.title : '${tr('Release')} ${_allVersions(p.versions)}', maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(['#${p.number}', p.author, if (p.draft) tr('Draft'), ago(p.updated)].join(' · ')),
              trailing: _action(p, page.canMerge),
              onTap: () => openLink(p.url),
            ),
        ];
    List<Widget> builds(ProjectPage page) => [
          header(tr('Builds')),
          if (page.builds.isEmpty) none(),
          for (final b in page.builds)
            ListTile(
              leading: BuildIcon(b.state, size: 24),
              title: Text(b.title.isEmpty ? b.name : b.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                [
                  b.name,
                  if (b.branch.isNotEmpty) b.branch,
                  b.end == null ? tr('running for {0}', [span(now.difference(b.at))]) : ago(b.end!),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => openLink(b.url),
            ),
        ];
    List<Widget> versions(ProjectPage page) => [
          header(tr('Versions')),
          if (page.released.isEmpty) none(),
          for (final (name, all) in _byPart(page.released)) ...[
            if (name.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Semantics(
                  header: true,
                  child: Text(name[0].toUpperCase() + name.substring(1), style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
                ),
              ),
            for (final v in all)
              ListTile(
                dense: true,
                title: Text(v.version),
                trailing: v.at == null ? null : Text(ago(v.at!)),
                onTap: v.url.isEmpty ? null : () => openLink(v.url),
              ),
          ],
        ];
    return Scaffold(
      appBar: AppBar(
        title: Text(agent?.title ?? widget.project.repo),
        actions: [
          IconButton(onPressed: () => openLink(widget.project.url), tooltip: tr('Open on GitHub'), icon: const Icon(Icons.open_in_new)),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth < _two ? 720 : 1400),
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  if (agent != null && board!.chatDomain.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FilledButton.tonalIcon(
                          onPressed: () {
                            // The page goes first: a chat may be a page too.
                            final navigator = Navigator.of(context)..pop();
                            unawaited(openChat(navigator.context, ref, peerOf(agent, ref.read(agentChatProvider))));
                          },
                          icon: const Icon(Icons.chat_bubble_outline),
                          label: Text(tr('Open chat')),
                        ),
                      ),
                    ),
                  if (_wrong case final why?)
                    Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Notice(tr('Can\'t read the project: {0}.', [why]))),
                  if (page == null && _wrong == null)
                    Padding(padding: const EdgeInsets.all(48), child: Center(child: CircularProgressIndicator(semanticsLabel: tr('Loading')))),
                  if (page != null) _columns(box.maxWidth, pulls(page), builds(page), versions(page)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The three parts below one another, or side by side where there is room.
  Widget _columns(double width, List<Widget> pulls, List<Widget> builds, List<Widget> versions) {
    Widget column(int flex, List<Widget> parts) => Expanded(flex: flex, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: parts));
    return switch (width) {
      >= _three => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [column(4, pulls), column(4, builds), column(3, versions)]),
      >= _two => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [column(1, [...pulls, ...versions]), column(1, builds)]),
      _ => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...pulls, ...builds, ...versions]),
    };
  }
}
