import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/board_client.dart';
import '../api/models.dart';
import '../state.dart';
import '../words/tr.dart';

/// Opens the reminders.
class RemindersButton extends StatelessWidget {
  const RemindersButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RemindersScreen())),
        tooltip: tr('Reminders'),
        icon: const Icon(Icons.alarm),
      );
}

String _often(Every e) => switch (e) {
      Every.once => tr('Once'),
      Every.day => tr('Every day'),
      Every.week => tr('Every week'),
      Every.month => tr('Every month'),
    };

/// "Mon, Jan 11, 2027, 10:00", where it is now. The year only when it is
/// another one.
String _when(BuildContext context, DateTime at, DateTime now) {
  final words = MaterialLocalizations.of(context);
  final here = at.toLocal();
  final day = here.year == now.toLocal().year ? words.formatMediumDate(here) : words.formatFullDate(here);
  return '$day, ${_time(context, here)}';
}

String _time(BuildContext context, DateTime here) => MaterialLocalizations.of(context)
    .formatTimeOfDay(TimeOfDay.fromDateTime(here), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));

/// Everything that agents and the user want to be reminded of, the next one
/// first.
class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  List<Reminder>? _all;
  String? _wrong;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _show(List<Reminder> all) => setState(() {
        _all = all;
        _wrong = null;
      });

  Future<void> _load() async {
    final list = ref.read(remindersProvider);
    if (list == null) return;
    try {
      final all = await list.read();
      if (mounted) _show(all);
    } on ServerFailure catch (e) {
      if (mounted) setState(() => _wrong = e.message);
    }
  }

  /// Has the server change something. False when it won't.
  Future<bool> _do(Future<List<Reminder>> Function(ReminderList) change) async {
    final list = ref.read(remindersProvider);
    if (list == null) return false;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final all = await change(list);
      if (mounted) _show(all);
      return true;
    } on ServerFailure catch (e) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(tr('Not saved: {0}.', [e.message]))));
      return false;
    }
  }

  Future<void> _edit([Reminder? r]) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        useSafeArea: true,
        constraints: const BoxConstraints(maxWidth: 640),
        builder: (_) => _ReminderSheet(r, change: _do),
      );

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(serverNowProvider);
    final sessions = ref.watch(boardProvider.select((v) => v.board?.sessions)) ?? const <Session>[];
    String title(String agent) => sessions.where((s) => s.name == agent).firstOrNull?.title ?? agent;
    final theme = Theme.of(context);
    final all = _all;
    final done = [...?all?.where((r) => r.done)];
    Widget card(Reminder r) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _ReminderCard(r, key: ValueKey(r.id), now: now, title: title, onTap: () => _edit(r), onSwitch: (to) => _do((l) => l.put(to))),
        );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Reminders'))),
      floatingActionButton: all == null
          ? null
          : FloatingActionButton.extended(onPressed: _edit, icon: const Icon(Icons.add_alarm), label: Text(tr('New reminder'))),
      body: all == null
          ? Center(
              child: _wrong == null
                  ? CircularProgressIndicator(semanticsLabel: tr('Reminders'))
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
                        Text(_wrong!, textAlign: TextAlign.center),
                        FilledButton(onPressed: _load, child: Text(tr('Try again'))),
                      ]),
                    ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView(
                    // The last one stays clear of the button.
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      if (done.length == all.length)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 8),
                          child: Text(tr('No reminders. Agents can set some too: just ask them.'), textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
                        ),
                      for (final r in all) if (!r.done) card(r),
                      if (done.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 12, bottom: 8),
                          child: Semantics(header: true, child: Text(tr('Past'), style: theme.textTheme.titleSmall)),
                        ),
                        for (final r in done) card(r),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard(this.reminder, {super.key, required this.now, required this.title, required this.onTap, required this.onSwitch});
  final Reminder reminder;
  final DateTime now;
  final String Function(String agent) title;
  final VoidCallback onTap;
  final void Function(Reminder) onSwitch;

  @override
  Widget build(BuildContext context) {
    final r = reminder;
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainer,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              Text(_when(context, r.done ? r.last ?? r.at : r.at, now), style: r.done ? small : theme.textTheme.titleSmall),
              Text(r.text, maxLines: 4, overflow: TextOverflow.ellipsis),
              if (r.agent.isNotEmpty || r.by.isNotEmpty || r.every != Every.once) Text(
                [
                  if (r.agent.isNotEmpty) title(r.agent),
                  if (r.every != Every.once) _often(r.every),
                  if (r.by.isNotEmpty) tr('set by {0}', [title(r.by)]),
                ].join(' · '),
                style: small,
              ),
              if (r.trouble.isNotEmpty) Text(tr('Not delivered yet: {0}', [r.trouble]), style: small?.copyWith(color: theme.colorScheme.error)),
              // One of them stays on, or it would do nothing.
              if (!r.done)
                Wrap(spacing: 8, children: [
                  if (r.agent.isNotEmpty)
                    FilterChip(
                      label: Text(tr('Start the agent')),
                      selected: r.start,
                      onSelected: r.start && !r.notify ? null : (on) => onSwitch(r.copyWith(start: on)),
                    ),
                  FilterChip(
                    label: Text(tr('Notify me')),
                    selected: r.notify,
                    onSelected: r.notify && !r.start ? null : (on) => onSwitch(r.copyWith(notify: on)),
                  ),
                ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sets a new reminder, or changes one.
class _ReminderSheet extends ConsumerStatefulWidget {
  const _ReminderSheet(this.was, {required this.change});
  final Reminder? was;
  final Future<bool> Function(Future<List<Reminder>> Function(ReminderList)) change;

  @override
  ConsumerState<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends ConsumerState<_ReminderSheet> {
  late final _text = TextEditingController(text: widget.was?.text)..addListener(() => setState(() {}));
  late DateTime _at = _first();
  late Every _every = widget.was?.every ?? Every.once;
  late String _agent = widget.was?.agent ?? '';
  late bool _start = widget.was?.start ?? false;
  late bool _notify = widget.was?.notify ?? true;
  bool _busy = false;

  /// Its own time, or tomorrow at nine. One that is over comes tomorrow at
  /// the same time.
  DateTime _first() {
    final was = widget.was?.at.toLocal();
    if (was != null && was.isAfter(DateTime.now())) return was;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + 1, was?.hour ?? 9, was?.minute ?? 0);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final day = await showDatePicker(context: context, initialDate: _at, firstDate: _at.isBefore(now) ? _at : now, lastDate: DateTime(now.year + 10));
    if (day != null && mounted) setState(() => _at = DateTime(day.year, day.month, day.day, _at.hour, _at.minute));
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (time != null && mounted) setState(() => _at = DateTime(_at.year, _at.month, _at.day, time.hour, time.minute));
  }

  Future<void> _do(Future<List<Reminder>> Function(ReminderList) change) async {
    setState(() => _busy = true);
    final fine = await widget.change(change);
    if (!mounted) return;
    if (fine) {
      Navigator.of(context).pop();
    } else {
      setState(() => _busy = false);
    }
  }

  Reminder get _made => Reminder(
      id: widget.was?.id ?? 0, text: _text.text.trim(), agent: _agent, at: _at, every: _every, start: _start && _agent.isNotEmpty, notify: _notify || _agent.isEmpty);

  @override
  Widget build(BuildContext context) {
    final sessions = [...?ref.watch(boardProvider).board?.sessions]..sort((a, b) => a.title.compareTo(b.title));
    final words = MaterialLocalizations.of(context);
    final over = !_at.isAfter(DateTime.now());
    final was = widget.was;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          TextField(
            controller: _text,
            autofocus: was == null,
            minLines: 2,
            maxLines: 6,
            maxLength: 4000,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: tr('What about?'), border: const OutlineInputBorder(), counterText: ''),
          ),
          Row(spacing: 8, children: [
            Expanded(flex: 3, child: OutlinedButton.icon(onPressed: _pickDay, icon: const Icon(Icons.event), label: Text(_at.year == DateTime.now().year ? words.formatMediumDate(_at) : words.formatShortDate(_at)))),
            Expanded(flex: 2, child: OutlinedButton.icon(onPressed: _pickTime, icon: const Icon(Icons.schedule), label: Text(_time(context, _at)))),
          ]),
          if (over) Text(tr('That time is over.'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          DropdownButtonFormField<Every>(
            initialValue: _every,
            decoration: InputDecoration(labelText: tr('How often?'), border: const OutlineInputBorder()),
            items: [for (final e in Every.values) DropdownMenuItem(value: e, child: Text(_often(e)))],
            onChanged: (e) => setState(() => _every = e!),
          ),
          DropdownButtonFormField<String>(
            initialValue: _agent,
            isExpanded: true,
            decoration: InputDecoration(labelText: tr('Agent'), border: const OutlineInputBorder()),
            items: [
              DropdownMenuItem(value: '', child: Text(tr('None, only for me'))),
              // It may have left the board.
              if (_agent.isNotEmpty && !sessions.any((s) => s.name == _agent)) DropdownMenuItem(value: _agent, child: Text(_agent)),
              for (final s in sessions) DropdownMenuItem(value: s.name, child: Text(s.title, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (a) => setState(() {
              if (_agent.isEmpty && a!.isNotEmpty) _start = true;
              _agent = a!;
            }),
          ),
          if (_agent.isNotEmpty) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _start,
              title: Text(tr('Start the agent')),
              subtitle: Text(tr('It gets the text and sets to work.')),
              onChanged: _start && !_notify ? null : (on) => setState(() => _start = on),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _notify,
              title: Text(tr('Notify me')),
              subtitle: Text(tr('With a message in its chat.')),
              onChanged: _notify && !_start ? null : (on) => setState(() => _notify = on),
            ),
          ],
          Row(spacing: 8, children: [
            if (was != null)
              TextButton.icon(
                onPressed: _busy ? null : () => _do((l) => l.delete(was.id)),
                icon: const Icon(Icons.delete_outline),
                label: Text(tr('Delete')),
              ),
            const Spacer(),
            FilledButton(onPressed: _busy || over || _text.text.trim().isEmpty ? null : () => _do((l) => l.put(_made)), child: Text(tr('Save'))),
          ]),
        ],
      ),
    );
  }
}
