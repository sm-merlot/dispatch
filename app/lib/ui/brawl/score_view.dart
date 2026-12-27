import 'package:flutter/material.dart';

import '../../chat/client.dart';
import '../../games/brawl.dart';
import '../../games/score.dart';
import '../../words/tr.dart';
import '../group_screen.dart' show nameOf;
import 'brawl_screen.dart';
import 'painter.dart';

/// Who is the best in a chat, from what they shared.
class ScoreTable extends StatelessWidget {
  const ScoreTable(this.client, this.chat, this.contest, {super.key, this.color, this.most = 5});
  final ChatClient client;
  final String chat;
  final Contest contest;
  final Color? color;
  final int most;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: color, fontSize: 14);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, (:who, :score)) in client.scores(chat, contest).take(most).indexed)
          Row(spacing: 6, children: [
            SizedBox(width: 24, child: Text(i < 3 ? const ['🥇', '🥈', '🥉'][i] : '${i + 1}.', style: style, textAlign: TextAlign.center)),
            Expanded(child: Text(who == client.account ? tr('You') : nameOf(client, who), style: style, overflow: TextOverflow.ellipsis)),
            Tooltip(message: score.fighter.title, child: FighterView(score.fighter, score.fighter.index, size: 22)),
            Text(score.number, style: style.copyWith(fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
      ],
    );
  }
}

/// A shared result in the chat, and who is ahead.
class ScoreCard extends StatelessWidget {
  const ScoreCard(this.score, {super.key, required this.client, required this.chat, required this.color});
  final Score score;
  final ChatClient client;
  final String chat;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 260,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(score.line, style: TextStyle(color: color, fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            ScoreTable(client, chat, score.contest, color: color, most: 3),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                style: TextButton.styleFrom(foregroundColor: color),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => BrawlScreen(client: client, chat: chat, contest: score.contest))),
                child: Text(tr('Beat this score')),
              ),
            ),
          ],
        ),
      );
}
