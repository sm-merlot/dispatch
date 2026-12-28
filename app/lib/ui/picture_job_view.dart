import 'dart:async';

import 'package:flutter/material.dart';

import '../chat/client.dart';
import '../chat/picture_job.dart';
import '../chat/store.dart';
import '../words/tr.dart';

String _stageWords(PictureJob job) => switch (job.stage) {
      PictureStage.queued => tr('Queued, {0} ahead', [job.ahead]),
      PictureStage.off => tr('Waiting for the image computer'),
      PictureStage.starting => tr('Starting'),
      PictureStage.loading => tr('Loading model'),
      PictureStage.drawing => tr('Step {0}/{1}', [job.step, job.steps]),
    };

/// '45 s', '1 min 5 s'.
String _short(Duration d) => d.inMinutes == 0 ? '${d.inSeconds} s' : '${d.inMinutes} min ${d.inSeconds % 60} s';

/// A picture that is being made, or waits for it: how far it is, how long it
/// still takes, and a way to cancel it. [small] is a line for a list.
class PictureJobView extends StatefulWidget {
  const PictureJobView(this.message, this.job, {super.key, required this.client, required this.chat, this.color, this.small = false});
  final ChatMessage message;
  final PictureJob job;
  final ChatClient client;
  final String chat;
  final Color? color;
  final bool small;

  @override
  State<PictureJobView> createState() => _PictureJobViewState();
}

class _PictureJobViewState extends State<PictureJobView> {
  Timer? _second;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    _count();
  }

  @override
  void didUpdateWidget(PictureJobView old) {
    super.didUpdateWidget(old);
    if (old.message.id != widget.message.id) _cancelling = false;
    _count();
  }

  /// Runs while there is time to count down.
  void _count() {
    if (widget.job.left == null) {
      _second?.cancel();
      _second = null;
    } else {
      _second ??= Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    }
  }

  @override
  void dispose() {
    _second?.cancel();
    super.dispose();
  }

  Future<void> _cancel() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _cancelling = true);
    final done = await widget.client.cancelPicture(widget.chat, widget.message.id);
    if (done) return; // the bot says so in the message, which ends this
    if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(tr('The bot didn\'t cancel it.'))));
    if (mounted) setState(() => _cancelling = false);
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final theme = Theme.of(context);
    final style = (widget.small ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium)?.copyWith(color: widget.color);
    final left = switch (job.left) { null => null, final all => all - DateTime.now().difference(widget.client.saidAt(widget.message)) };
    final time = left == null ? null : left.inSeconds < 1 ? tr('Almost done') : widget.small ? _short(left) : tr('about {0} left', [_short(left)]);
    final words = [
      if (job.model.isNotEmpty && !widget.small) '${widget.client.pictureMenu(widget.chat)?.modelWords(job.model) ?? job.model} (${job.nth})',
      _stageWords(job),
    ].join(': ');
    final bar = job.waits
        ? null
        : ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(value: job.done, minHeight: widget.small ? 3 : 6, semanticsLabel: tr('Making a picture')),
          );
    if (widget.small) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Text([_stageWords(job), ?time].join(' · '), textAlign: TextAlign.end, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ?bar,
        ],
      );
    }
    final bold = style?.copyWith(fontWeight: FontWeight.w600);
    return SizedBox(
      width: 280,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (bar != null) ...[
            const SizedBox(height: 4),
            Text(words, style: bold),
            const SizedBox(height: 8),
            bar,
          ],
          Row(
            children: [
              Expanded(
                child: bar == null
                    ? Text(words, style: bold)
                    : Text(time ?? '', style: style?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
              ),
              TextButton(
                onPressed: _cancelling ? null : _cancel,
                child: Text(_cancelling ? tr('Cancelling…') : tr('Cancel')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
