import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../state.dart';

/// The questions that an agent waits with, above where a message is typed: one
/// at a time, and out of the way when that is wanted.
class FormCard extends ConsumerStatefulWidget {
  FormCard(this.agent, this.asking, {required this.title}) : super(key: ValueKey(asking.id));
  final String agent, title;
  final Asking asking;

  @override
  ConsumerState<FormCard> createState() => _FormCardState();
}

class _FormCardState extends ConsumerState<FormCard> {
  late final List<Question> _all = widget.asking.questions;
  late final _chosen = [for (final _ in _all) <String>{}];
  late final _own = [for (final _ in _all) TextEditingController()];
  final _scroll = ScrollController();
  int _at = 0;
  bool _folded = false, _busy = false, _sent = false;
  String? _wrong;

  @override
  void dispose() {
    for (final c in _own) {
      c.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  String _answer(int i) => [
        // In the order they were offered.
        for (final o in _all[i].options)
          if (_chosen[i].contains(o.label)) o.label,
        if (_own[i].text.trim() case final own when own.isNotEmpty) own,
      ].join(', ');

  void _choose(String label) => setState(() {
        final chosen = _chosen[_at];
        if (_all[_at].many) {
          if (!chosen.remove(label)) chosen.add(label);
          return;
        }
        chosen
          ..clear()
          ..add(label);
        _own[_at].clear();
      });

  void _go(int to) {
    setState(() => _at = to);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _send() async {
    final watch = ref.read(agentWatchProvider);
    if (watch == null) return;
    setState(() {
      _busy = true;
      _wrong = null;
    });
    final why = await watch.reply(widget.agent, widget.asking.id, {for (final (i, q) in _all.indexed) q.text: _answer(i)});
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sent = why == null;
      _wrong = why;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final q = _all[_at];
    final last = _at == _all.length - 1;
    final screen = MediaQuery.of(context);
    final room = (screen.size.height - screen.viewInsets.bottom) * 0.45;
    final many = _all.length > 1;
    final head = InkWell(
      onTap: () => setState(() => _folded = !_folded),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        child: Row(
          spacing: 8,
          children: [
            Icon(Icons.help_outline, size: 18, color: theme.colorScheme.primary),
            Expanded(
              child: Text(
                _sent
                    ? 'Sent. ${widget.title} goes on.'
                    : many
                        ? '${widget.title} asks: ${_at + 1} of ${_all.length}'
                        : '${widget.title} asks',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge,
              ),
            ),
            if (!_sent) Icon(_folded ? Icons.expand_less : Icons.expand_more, semanticLabel: _folded ? 'Show the questions' : 'Hide the questions'),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            head,
            if (!_folded && !_sent) ...[
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: room),
                child: SingleChildScrollView(
                  controller: _scroll,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                        child: Text(q.text, style: theme.textTheme.titleMedium),
                      ),
                      if (q.many) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text('Choose as many as you like.', style: quiet)),
                      for (final o in q.options)
                        Semantics(
                          inMutuallyExclusiveGroup: !q.many,
                          checked: _chosen[_at].contains(o.label),
                          child: ListTile(
                            dense: true,
                            enabled: !_busy,
                            leading: Icon(
                              switch ((q.many, _chosen[_at].contains(o.label))) {
                                (true, true) => Icons.check_box,
                                (true, false) => Icons.check_box_outline_blank,
                                (false, true) => Icons.radio_button_checked,
                                (false, false) => Icons.radio_button_unchecked,
                              },
                              color: _chosen[_at].contains(o.label) ? theme.colorScheme.primary : null,
                            ),
                            title: Text(o.label, style: theme.textTheme.bodyLarge),
                            subtitle: o.description.isEmpty ? null : Text(o.description),
                            onTap: () => _choose(o.label),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: TextField(
                          key: ValueKey(_at),
                          controller: _own[_at],
                          enabled: !_busy,
                          minLines: 1,
                          maxLines: 4,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(isDense: true, border: const OutlineInputBorder(), labelText: q.many ? 'Something else as well' : 'Something else'),
                          onChanged: (text) => setState(() {
                            if (!q.many && text.trim().isNotEmpty) _chosen[_at].clear();
                          }),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_wrong case final wrong?)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('Not sent: $wrong.', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 12, 8),
                child: Row(
                  children: [
                    if (_at > 0) TextButton(onPressed: _busy ? null : () => _go(_at - 1), child: const Text('Back')),
                    const Spacer(),
                    FilledButton(
                      onPressed: _busy || _answer(_at).isEmpty ? null : () => last ? unawaited(_send()) : _go(_at + 1),
                      child: Text(last ? 'Send' : 'Next'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
