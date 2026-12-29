import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../chat/client.dart';
import '../chat/request.dart';
import '../chat/store.dart';
import '../words/tr.dart';
import 'code.dart';
import 'theme.dart';

/// A permission prompt: what is asked for, and the answers. Once it is over,
/// a line that says how, and shows the rest when it is tapped.
class RequestCard extends StatefulWidget {
  const RequestCard(this.prompt, {super.key, required this.time, required this.open, this.given, this.taken = false, required this.onAnswer, this.more, this.lit = false});
  final ChatMessage prompt;
  final String time;

  /// It still waits for an answer.
  final bool open;

  /// The answer from here, and whether the agent has [taken] it.
  final Answer? given;
  final bool taken;
  final void Function(Answer) onAnswer;

  /// A button for what else can be done with it.
  final Widget? more;
  final bool lit;

  @override
  State<RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<RequestCard> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final request = Request.parse(promptText(widget.prompt.body)!);
    final muted = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final whole = widget.open || _shown;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: 10),
        constraints: const BoxConstraints(maxWidth: 520),
        child: Material(
          color: scheme.surfaceContainerHigh,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: widget.lit || widget.open ? scheme.primary : scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.open) _question(theme, request, muted) else _outcome(theme, request, muted),
              if (whole)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (request.about.isNotEmpty) SelectableText(request.about, style: theme.textTheme.bodyMedium),
                      if (request.about.isNotEmpty && request.detail.isNotEmpty) const SizedBox(height: 10),
                      if (request.detail.isNotEmpty) _Detail(request.detail, language: request.tool == 'Bash' ? 'bash' : ''),
                      if (widget.open)
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: AnswerButtons(widget.prompt, given: widget.given, onAnswer: widget.onAnswer),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _question(ThemeData theme, Request request, TextStyle? muted) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Row(
          children: [
            Icon(_icon(request.tool), size: 22, color: theme.colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(child: Semantics(header: true, child: Text(_title(request), style: theme.textTheme.titleSmall))),
            const SizedBox(width: 8),
            Text(widget.time, style: muted),
            ?widget.more,
          ],
        ),
      );

  Widget _outcome(ThemeData theme, Request request, TextStyle? muted) {
    final asked = request.tool.isNotEmpty;
    final (icon, color, words) = switch (widget.taken ? widget.given : null) {
      Answer.yes => (Icons.check_circle_outline, goodColor(context), asked ? tr('Allowed') : Answer.yes.label),
      Answer.always => (Icons.check_circle_outline, goodColor(context), asked ? tr('Always allowed') : Answer.always.label),
      Answer.no => (Icons.cancel, badColor(context), asked ? tr('Denied') : Answer.no.label),
      null when widget.taken => (Icons.check_circle_outline, theme.colorScheme.onSurfaceVariant, tr('Answered')),
      // In the terminal, or something else came first.
      null => (Icons.remove_circle_outline, theme.colorScheme.onSurfaceVariant, tr('No longer open')),
    };
    final about = (request.about.isEmpty ? request.detail : request.about).replaceAll(RegExp(r'\s+'), ' ');
    return Semantics(
      expanded: _shown,
      child: InkWell(
        onTap: () => setState(() => _shown = !_shown),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(words, style: theme.textTheme.labelLarge?.copyWith(color: color)),
                    if (!_shown) Text(about, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(widget.time, style: muted),
              Icon(_shown ? Icons.expand_less : Icons.expand_more, size: 20, color: theme.colorScheme.onSurfaceVariant),
              ?widget.more,
            ],
          ),
        ),
      ),
    );
  }
}

IconData _icon(String tool) => switch (tool) {
      'Bash' => Icons.terminal,
      'Edit' || 'MultiEdit' || 'NotebookEdit' => Icons.edit_document,
      'Write' => Icons.note_add_outlined,
      'Read' => Icons.description_outlined,
      'WebFetch' || 'WebSearch' => Icons.language,
      '' => Icons.help_outline,
      _ => Icons.extension_outlined,
    };

String _title(Request request) => switch (request.tool) {
      'Bash' => tr('Run a command?'),
      'Edit' || 'MultiEdit' || 'NotebookEdit' => tr('Change a file?'),
      'Write' => tr('Write a file?'),
      'Read' => tr('Read a file?'),
      'WebFetch' => tr('Open a web page?'),
      'WebSearch' => tr('Search the web?'),
      '' => tr('Needs your answer'),
      _ => tr('Use {0}?', [request.toolName]),
    };

/// The command or the file, wrapped: all of it is to be read before the answer.
/// A long one says that there is more.
class _Detail extends StatefulWidget {
  const _Detail(this.text, {required this.language});
  final String text, language;

  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  static const _most = 8;
  bool _all = false;

  Future<void> _copy() async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(tr('Copied'))));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final span = colouredCode(widget.text, widget.language, codeStyle.copyWith(color: scheme.onSurface, fontSize: 13, height: 1.45), theme.brightness);
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: LayoutBuilder(builder: (context, box) {
        const left = 12.0, right = 44.0;
        final painter = TextPainter(text: span, maxLines: _most, textDirection: TextDirection.ltr, textScaler: MediaQuery.textScalerOf(context))
          ..layout(maxWidth: box.maxWidth - left - right);
        final long = painter.didExceedMaxLines;
        painter.dispose();
        return Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(left, 10, right, long ? 0 : 10),
                  child: Text.rich(span, textDirection: TextDirection.ltr, maxLines: _all ? null : _most, overflow: _all ? null : TextOverflow.ellipsis),
                ),
                if (long)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(onPressed: () => setState(() => _all = !_all), child: Text(_all ? tr('Show less') : tr('Show all'))),
                  ),
              ],
            ),
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                onPressed: () => unawaited(_copy()),
                tooltip: tr('Copy'),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.copy, size: 16, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        );
      }),
    );
  }
}

/// The answers to a permission prompt.
class AnswerButtons extends StatelessWidget {
  const AnswerButtons(this.prompt, {super.key, required this.given, required this.onAnswer});
  final ChatMessage prompt;
  final Answer? given;
  final void Function(Answer) onAnswer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final asked = Request.parse(promptText(prompt.body)!).tool.isNotEmpty;
    final all = answersTo(prompt.body);
    // Three fit next to each other on a phone, too.
    const size = WidgetStatePropertyAll(Size(0, 48)), padding = WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8));
    Widget button(Answer a, String label) {
      final child = FittedBox(fit: BoxFit.scaleDown, child: Text(label));
      return Expanded(
        child: a == Answer.yes
            ? FilledButton(style: answerStyle(context, a).copyWith(minimumSize: size, padding: padding), onPressed: () => onAnswer(a), child: child)
            : OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: a == Answer.no ? badColor(context) : scheme.onSurface, side: BorderSide(color: scheme.outline))
                    .copyWith(minimumSize: size, padding: padding),
                onPressed: () => onAnswer(a),
                child: child,
              ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 8,
          children: [
            button(Answer.no, asked ? tr('Deny') : Answer.no.label),
            if (all.contains(Answer.always)) button(Answer.always, Answer.always.label),
            button(Answer.yes, asked ? tr('Allow') : Answer.yes.label),
          ],
        ),
        if (given case final given?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              tr('Sent “{0}”. Waiting for the agent.', [
                !asked ? given.label : switch (given) { Answer.yes => tr('Allow'), Answer.always => given.label, Answer.no => tr('Deny') },
              ]),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}
