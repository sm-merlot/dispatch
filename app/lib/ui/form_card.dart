import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/models.dart';
import '../state.dart';
import 'looks.dart';
import '../words/tr.dart';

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
    final look = ChatLook.of(context);
    final theme = _onTheirs(Theme.of(context), look);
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
            Icon(Icons.help_outline, size: 18, color: look.onMine),
            Expanded(
              child: Text(
                _sent
                    ? tr('Sent. {0} goes on.', [widget.title])
                    : many
                        ? tr('{0} asks: {1} of {2}', [widget.title, _at + 1, _all.length])
                        : tr('{0} asks', [widget.title]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(color: look.onMine),
              ),
            ),
            if (!_sent) Icon(_folded ? Icons.expand_less : Icons.expand_more, color: look.onMine, semanticLabel: _folded ? tr('Show the questions') : tr('Hide the questions')),
          ],
        ),
      ),
    );
    final radius = look.radius.clamp(2.0, 18.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Theme(
       data: theme,
       child: Material(
        color: look.theirs,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: look.theirsEdge ?? look.accent.withValues(alpha: 0.4)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Ink(decoration: _mine(look), child: head),
            if (!_folded && !_sent) ...[
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: room),
                child: SingleChildScrollView(
                  controller: _scroll,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                        child: Text(q.text, style: look.text(look.onTheirs).copyWith(fontSize: look.lettering.size + 1, fontWeight: FontWeight.w600)),
                      ),
                      if (q.many) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(tr('Choose as many as you like.'), style: quiet)),
                      for (final o in q.options) _option(o, look, chosen: _chosen[_at].contains(o.label), many: q.many, radius: radius),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
                        child: TextField(
                          key: ValueKey(_at),
                          controller: _own[_at],
                          enabled: !_busy,
                          minLines: 1,
                          maxLines: 4,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(isDense: true, border: const OutlineInputBorder(), labelText: q.many ? tr('Something else as well') : tr('Something else')),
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
                  child: Text(tr('Not sent: {0}.', [wrong]), style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 12, 8),
                child: Row(
                  children: [
                    if (_at > 0) TextButton(onPressed: _busy ? null : () => _go(_at - 1), child: Text(tr('Back'))),
                    const Spacer(),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: look.mine.first, foregroundColor: look.onMine),
                      onPressed: _busy || _answer(_at).isEmpty ? null : () => last ? unawaited(_send()) : _go(_at + 1),
                      child: Text(last ? tr('Send') : tr('Next')),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
       ),
      ),
    );
  }

  /// The colours of the other side's bubbles, for all that is on the card.
  static ThemeData _onTheirs(ThemeData theme, ChatLook look) => theme.copyWith(
        colorScheme: theme.colorScheme.copyWith(
          primary: look.accent,
          onSurface: look.onTheirs,
          onSurfaceVariant: look.onTheirs.withValues(alpha: 0.8),
          outline: look.onTheirs.withValues(alpha: 0.5),
        ),
        textTheme: theme.textTheme.apply(bodyColor: look.onTheirs, displayColor: look.onTheirs),
      );

  /// The colours of the user's own bubbles.
  static BoxDecoration _mine(ChatLook look, [double radius = 0]) => BoxDecoration(
        color: look.mine.length == 1 ? look.mine.single : null,
        gradient: look.mine.length == 1 ? null : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: look.mine),
        borderRadius: BorderRadius.circular(radius),
      );

  /// Chosen, it looks like something the user said.
  Widget _option(({String label, String description}) o, ChatLook look, {required bool chosen, required bool many, required double radius}) {
    final ink = chosen ? look.onMine : look.onTheirs;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Semantics(
        inMutuallyExclusiveGroup: !many,
        checked: chosen,
        child: Ink(
          decoration: chosen
              ? _mine(look, radius)
              : BoxDecoration(borderRadius: BorderRadius.circular(radius), border: Border.all(color: look.onTheirs.withValues(alpha: 0.2))),
          child: ListTile(
            dense: true,
            enabled: !_busy,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
            leading: Icon(
              switch ((many, chosen)) {
                (true, true) => Icons.check_box,
                (true, false) => Icons.check_box_outline_blank,
                (false, true) => Icons.radio_button_checked,
                (false, false) => Icons.radio_button_unchecked,
              },
              color: ink,
            ),
            title: Text(o.label, style: look.text(ink)),
            subtitle: o.description.isEmpty ? null : Text(o.description, style: TextStyle(color: ink.withValues(alpha: 0.8))),
            onTap: () => _choose(o.label),
          ),
        ),
      ),
    );
  }
}
