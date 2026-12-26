import 'package:flutter/material.dart';

import '../chat/poll.dart';
import '../words/tr.dart';

/// A poll in a message: what was asked, and how many chose each answer.
class PollCard extends StatelessWidget {
  const PollCard(this.poll, {super.key, required this.votes, required this.mine, required this.color, required this.onVote});
  final Poll poll;

  /// The others' reactions, and this account's own.
  final List<String> votes;
  final String? mine;
  final Color color;

  /// Null takes the vote back.
  final void Function(String? emoji) onVote;

  @override
  Widget build(BuildContext context) {
    final counts = List.filled(poll.options.length, 0);
    for (final v in [...votes, ?mine]) {
      if (poll.voted(v) case final i?) counts[i]++;
    }
    final all = counts.fold(0, (a, b) => a + b);
    final chosen = mine == null ? null : poll.voted(mine!);
    final style = TextStyle(color: color, fontSize: 15, height: 1.35);
    return SizedBox(
      width: 280,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(poll.question, style: style.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          for (final (i, option) in poll.options.indexed)
            MergeSemantics(
              child: Semantics(
                button: true,
                selected: i == chosen,
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => onVote(i == chosen ? null : Poll.vote(i)),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Icon(i == chosen ? Icons.check_circle : Icons.circle_outlined, size: 20, color: color),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(child: Text(option, style: style)),
                                  const SizedBox(width: 8),
                                  Text('${counts[i]}', semanticsLabel: counts[i] == 1 ? tr('1 vote') : tr('{0} votes', [counts[i]]), style: style),
                                ],
                              ),
                              const SizedBox(height: 4),
                              ExcludeSemantics(
                                child: LinearProgressIndicator(
                                  value: all == 0 ? 0 : counts[i] / all,
                                  color: color,
                                  backgroundColor: color.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Asks for a poll. Null when it was closed.
Future<Poll?> askPoll(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<Poll>(fullscreenDialog: true, builder: (_) => const _NewPoll()));

class _NewPoll extends StatefulWidget {
  const _NewPoll();

  @override
  State<_NewPoll> createState() => _NewPollState();
}

class _NewPollState extends State<_NewPoll> {
  final _question = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];

  @override
  void dispose() {
    for (final c in [_question, ..._options]) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() => setState(() {
        // There is always one more to fill in.
        if (_options.last.text.trim().isNotEmpty && _options.length < Poll.most) _options.add(TextEditingController());
      });

  @override
  Widget build(BuildContext context) {
    final options = [for (final o in _options) if (o.text.trim().isNotEmpty) o.text.trim()];
    final ready = _question.text.trim().isNotEmpty && options.length > 1;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('New poll')),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: ready ? () => Navigator.pop(context, Poll(_question.text.trim(), options)) : null,
              child: Text(tr('Send')),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _question,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              onChanged: (_) => _changed(),
              decoration: InputDecoration(labelText: tr('Question'), border: OutlineInputBorder()),
            ),
            const SizedBox(height: 16),
            for (final (i, option) in _options.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: option,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  onChanged: (_) => _changed(),
                  decoration: InputDecoration(labelText: tr('Answer {0}', [i + 1]), border: const OutlineInputBorder()),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
