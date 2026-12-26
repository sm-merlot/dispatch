import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/board_client.dart';
import '../api/models.dart';
import '../state.dart';
import '../words/tr.dart';

/// What of an agent is shown beside its chat: its own steps, or those of one of
/// its subagents. Null when nothing is.
typedef Watched = ({String agent, Subagent? sub});

final watchedProvider = NotifierProvider<WatchedNotifier, Watched?>(WatchedNotifier.new);

class WatchedNotifier extends Notifier<Watched?> {
  @override
  Watched? build() => null;
  void show(String agent, [Subagent? sub]) => state = (agent: agent, sub: sub);
  void close() => state = null;

  /// Whether there was something to go back from.
  bool back() {
    final (agent: agent, sub: sub) = state ?? (agent: '', sub: null);
    if (agent.isEmpty) return false;
    state = sub == null ? null : (agent: agent, sub: null);
    return true;
  }
}

/// Room for a chat beside the list: a tablet or a Mac, not a phone on its side.
bool roomy(Size size) => size.width >= 740 && size.height >= 500;

/// How wide a window has to be for the list, a chat and the details.
const stepsWindow = 1180.0;

/// How wide the list and the details are, of [width] for them and the chat. The
/// list is [list] wide without details. It gives way to them first, and all of
/// it when there is no room for three. Then it is 0.
({double list, double steps}) stepsColumns(double width, double list) {
  const most = 360.0, chat = 340.0, least = 240.0;
  if (width < least + chat + 320) return (list: 0, steps: math.min(most, width - chat));
  final left = math.max(least, math.min(list, width - most - 420));
  return (list: left, steps: math.min(most, width - left - chat));
}

/// Above where a message is typed, while the agent works: what it does now.
class StepsLine extends StatelessWidget {
  const StepsLine(this.session, {super.key, required this.onTap});
  final Session session;
  final VoidCallback onTap;

  /// Whether there is something to tell.
  static bool has(Session s) => s.state == SessionState.busy || s.background || s.helpers > 0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final helpers = switch (session.helpers) { 0 => null, 1 => tr('1 subagent'), final n => tr('{0} subagents', [n]) };
    final now = session.doing.isNotEmpty
        ? session.doing
        : session.state == SessionState.busy
            ? tr('Working…')
            : tr('Something still runs in the background');
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              spacing: 8,
              children: [
                Icon(Icons.bolt, size: 16, color: theme.colorScheme.primary),
                Expanded(
                  child: Text(now, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: quiet)),
                ),
                if (helpers != null) Text(helpers, style: theme.textTheme.labelSmall?.copyWith(color: quiet)),
                Icon(Icons.chevron_right, size: 18, color: quiet),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The steps on a page of their own, where there is no room beside the chat.
class StepsPage extends StatefulWidget {
  const StepsPage(this.agent, {super.key, required this.title});
  final String agent, title;

  @override
  State<StepsPage> createState() => _StepsPageState();
}

class _StepsPageState extends State<StepsPage> {
  Subagent? _sub;

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _sub == null,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) setState(() => _sub = null);
        },
        child: StepsView(
          key: ValueKey(_sub?.id),
          agent: widget.agent,
          title: widget.title,
          sub: _sub,
          onSub: (s) => setState(() => _sub = s),
          onBack: () => _sub == null ? Navigator.of(context).pop() : setState(() => _sub = null),
        ),
      );
}

/// What an agent did lately, the newest first, with what still runs and its
/// subagents above. All of a step is only fetched when it is tapped, and
/// nothing is kept.
class StepsView extends ConsumerStatefulWidget {
  const StepsView({super.key, required this.agent, required this.title, required this.sub, required this.onSub, required this.onBack, this.beside = false});
  final String agent, title;
  final Subagent? sub;
  final void Function(Subagent) onSub;
  final VoidCallback onBack;

  /// Next to the chat: closed, not gone back from.
  final bool beside;

  @override
  ConsumerState<StepsView> createState() => _StepsViewState();
}

class _StepsViewState extends ConsumerState<StepsView> {
  late final Timer _clock;
  Steps? _steps;
  String? _wrong;
  bool _reading = false, _stopping = false;
  final _open = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_read());
    _clock = Timer.periodic(const Duration(seconds: 3), (t) {
      if (WidgetsBinding.instance.lifecycleState case null || AppLifecycleState.resumed) {
        // Nothing much changes while it waits.
        if (_active || t.tick % 5 == 0) unawaited(_read());
      }
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  Session? get _session => ref.read(boardProvider).board?.sessions.where((s) => s.name == widget.agent).firstOrNull;
  bool get _active => switch (_session) { null => false, final s => StepsLine.has(s) };

  Future<void> _read() async {
    final watch = ref.read(agentWatchProvider);
    if (_reading || watch == null) return;
    _reading = true;
    try {
      final steps = await watch.steps(widget.agent, sub: widget.sub?.id);
      if (!mounted) return;
      setState(() {
        _steps = steps;
        _wrong = null;
      });
    } on ServerFailure catch (e) {
      if (mounted) setState(() => _wrong = _sentence(e.message));
    } finally {
      _reading = false;
    }
  }

  Future<void> _stop() async {
    final messenger = ScaffoldMessenger.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Stop {0}?', [widget.title])),
        content: Text(tr('It leaves what it is doing now and waits for you. What runs in the background goes on.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Stop'))),
        ],
      ),
    );
    final watch = ref.read(agentWatchProvider);
    if (yes != true || !mounted || watch == null) return;
    setState(() => _stopping = true);
    final why = await watch.stop(widget.agent);
    if (messenger.mounted) {
      messenger.showSnackBar(SnackBar(content: Text(why == null ? tr('{0} was stopped.', [widget.title]) : tr('Not stopped: {0}.', [why]))));
    }
    if (!mounted) return;
    setState(() => _stopping = false);
    unawaited(_read());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = ref.watch(boardProvider.select((v) => v.board?.sessions.where((s) => s.name == widget.agent).firstOrNull?.state)) == SessionState.busy;
    final now = ref.watch(serverNowProvider);
    final steps = _steps;
    final behind = [for (final s in steps?.steps ?? const <AgentStep>[]) if (s.running && s.background) s];
    final rest = [for (final s in (steps?.steps ?? const <AgentStep>[]).reversed) if (!behind.contains(s)) s];
    final subs = steps?.subagents ?? const <Subagent>[];
    final sub = widget.sub;
    Widget row(AgentStep s) => _StepRow(
          key: ValueKey(s.id),
          step: s,
          now: now,
          open: _open.contains(s.id),
          onTap: () => setState(() => _open.remove(s.id) || _open.add(s.id)),
          agent: widget.agent,
          sub: sub?.id,
        );
    final rows = <Widget>[
      if (_wrong case final wrong?)
        ListTile(leading: const Icon(Icons.cloud_off_outlined), title: Text(wrong), dense: true),
      if (behind.isNotEmpty) ...[_Head(tr('In the background')), for (final s in behind) row(s)],
      if (subs.isNotEmpty) ...[
        _Head(tr('Subagents')),
        for (final s in subs)
          ListTile(
            dense: true,
            minLeadingWidth: 18,
            leading: s.running ? const _Busy() : const Icon(Icons.smart_toy_outlined, size: 18),
            title: Text(s.title.isEmpty ? s.kind : s.title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: s.title.isEmpty || s.kind.isEmpty ? null : Text(s.kind),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () => widget.onSub(s),
          ),
      ],
      if (rest.isNotEmpty) ...[
        if (behind.isNotEmpty || subs.isNotEmpty) _Head(tr('Steps')),
        for (final s in rest) row(s),
      ],
    ];
    return Scaffold(
      backgroundColor: widget.beside ? theme.colorScheme.surfaceContainerLow : null,
      appBar: AppBar(
        backgroundColor: widget.beside ? theme.colorScheme.surfaceContainerLow : null,
        leading: IconButton(
          onPressed: widget.onBack,
          tooltip: widget.beside && sub == null ? tr('Close') : tr('Back'),
          icon: Icon(widget.beside && sub == null ? Icons.close : Icons.arrow_back),
        ),
        titleSpacing: 0,
        title: Text(sub == null ? tr('Details') : sub.title.isEmpty ? sub.kind : sub.title,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
        actions: [
          if (busy && sub == null)
            IconButton(
              onPressed: _stopping ? null : _stop,
              tooltip: tr('Stop'),
              icon: const Icon(Icons.stop_circle_outlined),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: steps == null && _wrong == null
            ? const Center(child: CircularProgressIndicator())
            : rows.isEmpty
                ? Center(child: Text(tr('Nothing yet.')))
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 16),
                    itemCount: rows.length,
                    itemBuilder: (_, i) => rows[i],
                    findChildIndexCallback: (key) => switch (rows.indexWhere((r) => r.key == key)) { -1 => null, final i => i },
                  ),
      ),
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Semantics(
          header: true,
          child: Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.primary)),
        ),
      );
}

class _Busy extends StatelessWidget {
  const _Busy();

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 18, height: 18, child: Padding(padding: EdgeInsets.all(2), child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: tr('Running'))));
}

String _sentence(String s) => '${s[0].toUpperCase()}${s.substring(1)}.';

/// "4 s", "3 min", "2 h": how long a step took.
String took(Duration d) => d.inSeconds < 60
    ? '${d.inSeconds} s'
    : d.inMinutes < 60
        ? tr('{0} min', [d.inMinutes])
        : tr('{0} h {1} min', [d.inHours, d.inMinutes % 60]);

class _StepRow extends StatelessWidget {
  const _StepRow({super.key, required this.step, required this.now, required this.open, required this.onTap, required this.agent, required this.sub});
  final AgentStep step;
  final DateTime now;
  final bool open;
  final VoidCallback onTap;
  final String agent;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    final time = step.kind != StepKind.did ? null : step.running ? now.difference(step.at) : step.end?.difference(step.at);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          dense: true,
          minLeadingWidth: 18,
          leading: step.running
              ? const _Busy()
              : Icon(
                  switch (step.kind) {
                    StepKind.asked => Icons.person_outline,
                    StepKind.said => Icons.notes,
                    _ when step.failed => Icons.error_outline,
                    // Cut off, by a stop for example.
                    _ when step.end == null => Icons.remove_circle_outline,
                    _ => Icons.check,
                  },
                  size: 18,
                  color: step.failed ? theme.colorScheme.error : quiet,
                  semanticLabel: step.failed ? tr('Failed') : null,
                ),
          title: Text(
            step.title,
            maxLines: open ? null : step.kind == StepKind.did ? 2 : 3,
            overflow: open ? null : TextOverflow.ellipsis,
            style: step.kind == StepKind.asked ? const TextStyle(fontWeight: FontWeight.w600) : null,
          ),
          trailing: time == null || time.inSeconds < 1 ? null : Text(took(time), style: theme.textTheme.labelSmall?.copyWith(color: quiet)),
          onTap: onTap,
        ),
        if (open) _All(agent: agent, sub: sub, step: step),
      ],
    );
  }
}

/// All of a step: what it was given, and what came out.
class _All extends ConsumerStatefulWidget {
  const _All({required this.agent, required this.sub, required this.step});
  final String agent;
  final String? sub;
  final AgentStep step;

  @override
  ConsumerState<_All> createState() => _AllState();
}

class _AllState extends ConsumerState<_All> {
  StepDetail? _detail;
  String? _wrong;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  @override
  void didUpdateWidget(_All old) {
    super.didUpdateWidget(old);
    // It ended: now there is an output.
    if (old.step.running && !widget.step.running) unawaited(_read());
  }

  Future<void> _read() async {
    try {
      final detail = await ref.read(agentWatchProvider)?.step(widget.agent, widget.step.id, sub: widget.sub);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _wrong = null;
      });
    } on ServerFailure catch (e) {
      if (mounted) setState(() => _wrong = _sentence(e.message));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget box(String text, {bool code = true}) => Container(
          margin: const EdgeInsets.only(top: 4),
          constraints: const BoxConstraints(maxHeight: 320),
          decoration: BoxDecoration(color: theme.colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.all(10),
            child: SelectableText(text,
                style: code ? theme.textTheme.bodySmall?.copyWith(fontFamily: 'Menlo', fontFamilyFallback: const ['monospace', 'Courier'], height: 1.35) : theme.textTheme.bodyMedium),
          ),
        );
    final detail = _detail;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: detail == null
          ? _wrong == null
              ? const Align(alignment: AlignmentDirectional.centerStart, child: _Busy())
              : Text(_wrong!)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (detail.input.isNotEmpty) box(detail.input),
                if (detail.output.isNotEmpty) box(detail.output, code: widget.step.kind == StepKind.did),
                for (final image in detail.images)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Semantics(
                        button: true,
                        label: tr('Picture'),
                        child: GestureDetector(
                          onTap: () => showDialog<void>(context: context, useSafeArea: false, builder: (_) => _Whole(image)),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 320),
                              child: Image.memory(image, gaplessPlayback: true, errorBuilder: (_, _, _) => Text(tr('This picture can\'t be shown'))),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (detail.output.isEmpty && detail.images.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(widget.step.running ? tr('No output yet.') : tr('No output.'), style: theme.textTheme.bodySmall),
                  ),
              ],
            ),
    );
  }
}

/// A picture on all of the screen, to look closer.
class _Whole extends StatelessWidget {
  const _Whole(this.image);
  final Uint8List image;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, leading: const CloseButton()),
        body: SafeArea(child: InteractiveViewer(maxScale: 8, child: Center(child: Image.memory(image)))),
      );
}
