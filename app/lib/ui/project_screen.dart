import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/board_client.dart';
import '../api/models.dart';
import '../chat/state.dart';
import '../state.dart';
import '../words/tr.dart';
import 'board_view.dart' show Notice;
import 'bots.dart';
import 'chat_screen.dart' show openChat, openLink, siteName;
import 'theme.dart';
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
      BuildState.running => (Icons.play_circle_filled, runningColor(context), tr('Running')),
      BuildState.failed => (Icons.cancel, badColor(context), tr('Failed')),
      BuildState.passed => (Icons.check_circle_outline, goodColor(context), tr('Build passed')),
      null => (Icons.remove_circle_outline, scheme.outline, tr('No builds')),
    };
    return Icon(icon, size: size, color: color, semanticLabel: label);
  }
}

void openProject(BuildContext context, Project project, {bool fromChat = false}) =>
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProjectScreen(project, fromChat: fromChat))));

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
/// line.
class ProjectLine extends StatelessWidget {
  const ProjectLine(this.project, {super.key, required this.now});
  final Project project;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final build = project.build;
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Row(
      children: [
        BuildIcon(build?.state),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            build == null ? tr('No builds') : '${build.name} · ${shortSpan(now.difference(build.at))}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: build?.state == BuildState.failed ? small?.copyWith(color: badColor(context)) : small,
          ),
        ),
        if (project.pulls > 0) ...[const SizedBox(width: 8), _Pulls(project.pulls)],
        if (project.versions.firstOrNull case final v?) ...[
          const SizedBox(width: 10),
          Text(v.version, style: small),
        ],
      ],
    );
  }
}

/// How many pull requests are open.
class _Pulls extends StatelessWidget {
  const _Pulls(this.count);
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), muted = theme.colorScheme.onSurfaceVariant;
    return Row(mainAxisSize: MainAxisSize.min, spacing: 2, children: [
      Icon(Icons.merge, size: 14, color: muted, semanticLabel: tr('Pull requests')),
      Text('$count', style: theme.textTheme.bodySmall?.copyWith(color: muted)),
    ]);
  }
}

/// How a project is doing, small enough for the bar above its agent's chat.
/// Opens its page.
class ProjectPill extends ConsumerStatefulWidget {
  ProjectPill(this.project, {this.wide = false}) : super(key: ValueKey(project.repo));
  final Project project;

  /// There is room for the version.
  final bool wide;

  @override
  ConsumerState<ProjectPill> createState() => _ProjectPillState();
}

class _ProjectPillState extends ConsumerState<ProjectPill> {
  /// Reads the page ahead, so that it is there when it is opened.
  @override
  void initState() {
    super.initState();
    final pages = ref.read(projectPagesProvider), repo = widget.project.repo;
    // What is wrong the page says itself.
    if (pages != null && pages.known(repo) == null) pages.read(repo).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final ProjectPill(:project, :wide) = widget;
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final failed = project.build?.state == BuildState.failed;
    return Tooltip(
      message: tr('Project'),
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => openProject(context, project, fromChat: true),
          customBorder: const StadiumBorder(),
          // Easy to hit, however small it looks.
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              widthFactor: 1,
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: ShapeDecoration(
                  color: failed ? scheme.errorContainer : scheme.surfaceContainerHighest,
                  shape: const StadiumBorder(),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                  BuildIcon(project.build?.state, size: 18),
                  if (project.pulls > 0) _Pulls(project.pulls),
                  if (project.versions.firstOrNull case final v? when wide)
                    Text(v.version, style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ]),
              ),
            ),
          ),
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

/// The pages of the projects as they were last read, to show at once.
class ProjectPages {
  ProjectPages(this._ask);
  final Future<ProjectPage> Function(String repo) _ask;
  final _known = <String, ProjectPage>{};
  final _reading = <String, Future<ProjectPage>>{};

  ProjectPage? known(String repo) => _known[repo];

  /// Reads it again. Whoever asks meanwhile gets the same answer.
  Future<ProjectPage> read(String repo) => _reading[repo] ??=
      _ask(repo).then((page) => _known[repo] = page).whenComplete(() => unawaited(_reading.remove(repo)));
}

/// Null without a server.
final projectPagesProvider = Provider<ProjectPages?>((ref) => switch (ref.watch(projectPageProvider)) {
      null => null,
      final ask => ProjectPages(ask),
    });

/// Merges a pull request. Null without a server.
final mergeProvider = Provider<Future<String?> Function(String repo, PullRequest pull)?>((ref) => switch (ref.watch(configProvider).value) {
      null => null,
      final config => (repo, pull) => mergePull(config, repo, pull),
    });

enum ProjectPart {
  pulls,
  builds,
  versions;

  String get words => switch (this) { pulls => tr('Pull requests'), builds => tr('Builds'), versions => tr('Versions') };
}

/// How many of [pulls] and [builds] to show in [rows]: half each, and what one
/// doesn't need the other gets. At least one of both.
(int, int) shareRows(int rows, int pulls, int builds) {
  final half = rows ~/ 2;
  final p = math.min(pulls, math.max(rows - half, rows - builds)), b = math.min(builds, math.max(half, rows - pulls));
  return (math.max(1, p), math.max(1, b));
}

/// A release that waits to be published comes before the others.
List<PullRequest> releaseFirst(List<PullRequest> all) => [...all.where((p) => p.release), ...all.where((p) => !p.release)];

/// First what runs, then what failed and did not pass since, then the others.
/// [all] has the newest first.
List<Build> urgentFirst(List<Build> all) {
  final seen = <(String, String)>{}, running = <Build>[], failed = <Build>[], others = <Build>[];
  for (final b in all) {
    if (b.state == BuildState.running) {
      running.add(b);
    } else {
      final last = seen.add((b.name, b.branch));
      (last && b.state == BuildState.failed ? failed : others).add(b);
    }
  }
  return [...running, ...failed, ...others];
}

/// How wide the page has to be for two and for three columns.
const _two = 740.0, _three = 1080.0;

/// What there is to know about a project: its open pull requests, its builds
/// and its versions. Stays current while it is open.
class ProjectScreen extends ConsumerStatefulWidget {
  const ProjectScreen(this.project, {super.key, this.fromChat = false});
  final Project project;

  /// Its agent's chat is where the way back leads.
  final bool fromChat;

  @override
  ConsumerState<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends ConsumerState<ProjectScreen> {
  late ProjectPage? _page = ref.read(projectPagesProvider)?.known(widget.project.repo);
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
    final pages = ref.read(projectPagesProvider);
    if (pages == null || _reading) return;
    _reading = true;
    try {
      final page = await pages.read(widget.project.repo);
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

  /// The rows of a part: all of them, or on the first page the [most]
  /// important ones, each on fewer lines.
  List<Widget> _rows(BuildContext context, ProjectPart part, ProjectPage page, DateTime now, {int? most}) {
    final theme = Theme.of(context);
    String ago(DateTime at) => tr('{0} ago', [span(now.difference(at))]);
    switch (part) {
      case ProjectPart.pulls:
        return [
          for (final p in most == null ? page.open : releaseFirst(page.open).take(most))
            ListTile(
              leading: p.release ? Icon(Icons.new_releases_outlined, color: theme.colorScheme.primary, semanticLabel: tr('Release')) : BuildIcon(p.state, size: 24),
              title: Text(p.versions.isEmpty ? p.title : '${tr('Release')} ${_allVersions(p.versions)}', maxLines: most == null ? 3 : p.release ? 2 : 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(['#${p.number}', p.author, if (p.draft) tr('Draft'), ago(p.updated)].join(' · '), maxLines: most == null ? null : 1, overflow: TextOverflow.ellipsis),
              trailing: _action(p, page.canMerge),
              onTap: () => openLink(p.url),
            ),
        ];
      case ProjectPart.builds:
        return [
          for (final b in most == null ? page.builds : urgentFirst(page.builds).take(most))
            ListTile(
              leading: BuildIcon(b.state, size: 24),
              title: Text(b.title.isEmpty ? b.name : b.title, maxLines: most == null ? 2 : 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                [
                  b.name,
                  if (b.branch.isNotEmpty) b.branch,
                  b.end == null ? tr('running for {0}', [span(now.difference(b.at))]) : ago(b.end!),
                ].join(' · '),
                maxLines: most == null ? 2 : 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => openLink(b.url),
            ),
        ];
      case ProjectPart.versions:
        String title(String name) => name.isEmpty ? '' : name[0].toUpperCase() + name.substring(1);
        Widget row(Version v, [String name = '']) => ListTile(
              dense: true,
              title: Text([if (name.isNotEmpty) title(name), v.version].join(' ')),
              trailing: v.at == null ? null : Text(ago(v.at!)),
              onTap: v.url.isEmpty ? null : () => openLink(v.url),
            );
        return [
          for (final (name, all) in _byPart(page.released))
            if (most != null)
              row(all.first, name)
            else ...[
              if (name.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Semantics(header: true, child: Text(title(name), style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary))),
                ),
              for (final v in all) row(v),
            ],
        ];
    }
  }

  /// A part on the first page, with a way to all of it when some is left out.
  List<Widget> _short(BuildContext context, ProjectPart part, ProjectPage page, DateTime now, int most) {
    final (all, shown) = switch (part) {
      ProjectPart.pulls => (page.open.length, most),
      ProjectPart.builds => (page.builds.length, most),
      ProjectPart.versions => (page.released.length, _byPart(page.released).length),
    };
    return [
      SizedBox(
        height: _header(context),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
          child: Row(
            children: [
              Expanded(child: Semantics(header: true, child: Text(part.words, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall))),
              if (all > shown) TextButton(onPressed: () => _open(part), child: Text(tr('All {0}', [all]))),
            ],
          ),
        ),
      ),
      if (all == 0) Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: Text(tr('None'))),
      ..._rows(context, part, page, now, most: most),
    ];
  }

  /// This page stays under it and goes on reading.
  void _open(ProjectPart part) => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ListenableBuilder(
          listenable: _changes,
          builder: (_, _) => Consumer(
            builder: (context, ref, _) => Scaffold(
              appBar: AppBar(title: Text(part.words)),
              body: SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        if (_wrong case final why?) _notice(why),
                        if (_page case final page?) ..._rows(context, part, page, ref.watch(serverNowProvider)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      )));

  final _changes = ValueNotifier(0);
  @override
  void setState(VoidCallback change) {
    super.setState(change);
    _changes.value++;
  }

  Widget _notice(String why) => Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Notice(tr('Can\'t read the project: {0}.', [why])));

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(serverNowProvider);
    final board = ref.watch(boardProvider).board;
    final agent = board?.sessions.where((s) => s.name == widget.project.agent).firstOrNull;
    final chats = !widget.fromChat && agent != null && board!.chatDomain.isNotEmpty;
    final sites = widget.project.sites;
    final page = _page;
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
                  if (chats || sites.isNotEmpty)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Row(
                        spacing: 8,
                        children: [
                          if (chats)
                            FilledButton.tonalIcon(
                              onPressed: () {
                                // The page goes first: a chat may be a page too.
                                final navigator = Navigator.of(context)..pop();
                                unawaited(openChat(navigator.context, ref, peerOf(agent, ref.read(agentChatProvider))));
                              },
                              icon: const Icon(Icons.chat_bubble_outline),
                              label: Text(tr('Open chat')),
                            ),
                          for (final site in sites)
                            OutlinedButton.icon(onPressed: () => openLink('$site'), icon: const Icon(Icons.language), label: Text(siteName(site))),
                        ],
                      ),
                    ),
                  if (_wrong case final why?)
                    _notice(why),
                  if (page == null && _wrong == null)
                    Padding(padding: const EdgeInsets.all(48), child: Center(child: CircularProgressIndicator(semanticsLabel: tr('Loading')))),
                  if (page != null) _columns(context, page, now, box.maxWidth, box.maxHeight - 24 - (chats || sites.isNotEmpty ? 56 : 0)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static double _larger(BuildContext context, double height) => height * math.max(1, MediaQuery.textScalerOf(context).scale(14) / 14);
  static double _header(BuildContext context) => _larger(context, 48);

  /// The three parts below one another, or side by side where there is room.
  /// Each with as much as fits on the screen.
  Widget _columns(BuildContext context, ProjectPage page, DateTime now, double width, double height) {
    final header = _header(context), row = _larger(context, 72), version = _larger(context, 48);
    final versions = header + version * math.max(1, _byPart(page.released).length);
    // A release says all that it brings, on two lines.
    final more = page.open.any((p) => p.release) ? _larger(context, 24) : 0;
    int rows(double height) => (height / row).floor();
    List<Widget> pulls(int n) => _short(context, ProjectPart.pulls, page, now, n);
    List<Widget> builds(int n) => _short(context, ProjectPart.builds, page, now, n);
    List<Widget> released() => _short(context, ProjectPart.versions, page, now, 1);
    Widget column(int flex, List<Widget> parts) => Expanded(flex: flex, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: parts));
    final alone = math.max(1, rows(height - header));
    switch (width) {
      case >= _three:
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [column(4, pulls(math.max(1, rows(height - more - header)))), column(4, builds(alone)), column(3, released())]);
      case >= _two:
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [column(1, [...pulls(math.max(1, rows(height - more - header - versions))), ...released()]), column(1, builds(alone))]);
      case _:
        final (p, b) = shareRows(rows(height - more - 2 * header - versions), page.open.length, page.builds.length);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...pulls(p), ...builds(b), ...released()]);
    }
  }
}
