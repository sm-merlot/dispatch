import 'dart:math';

import 'package:flutter/material.dart';

import '../../games/brawl.dart' show Fighter;
import '../../games/cup.dart';
import '../../games/football.dart';
import '../../games/table.dart' show Setup;
import '../../words/tr.dart';
import '../brawl/painter.dart';
import 'mate.dart';
import 'painter.dart';
import 'together.dart';

String cupTitle(Cup cup) => switch (cup) {
      Cup.wood => tr('Wooden cup'),
      Cup.bronze => tr('Bronze cup'),
      Cup.silver => tr('Silver cup'),
      Cup.gold => tr('Golden cup'),
      Cup.diamond => tr('Diamond cup'),
      Cup.dispatch => tr('Dispatch cup'),
    };

/// The cups: which one, then its table and matches, and what became of it.
class CupScreen extends StatefulWidget {
  const CupScreen(this.captain, this.mates, {super.key, required this.onEnd, this.seed});
  final Fighter captain;
  final List<Mate> mates;
  final VoidCallback onEnd;

  /// Only for tests: otherwise each time is another one.
  final int? seed;

  @override
  State<CupScreen> createState() => _CupScreenState();
}

class _CupScreenState extends State<CupScreen> {
  /// The one that is being played.
  Widget? _match;

  void _kickOff(CupRun run) {
    final cup = run.cup, foe = run.foe;
    final game = Football(
      [(fighter: run.captain, team: 0)],
      mates: [run.mates, const []],
      foe: foe,
      skill: cup.skill,
      own: 1,
      // The rival always has a little more in the tank.
      pace: cup.pace + (foe == run.rival ? 3 : 0),
      seed: (run.seed * 7 + run.played.length * 7919 + DateTime.now().millisecond) % 0x7ffffff0 + 1,
    );
    setState(() => _match = FootballMeeting.match(
          game,
          onOver: (g) => cups.play(run.after((g.goals[0], g.goals[1]))),
          after: tr('Go on'),
          onEnd: () => setState(() => _match = null),
        ));
  }

  @override
  Widget build(BuildContext context) =>
      _match ??
      ValueListenableBuilder(
        valueListenable: cups,
        builder: (context, now, _) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (gone, _) => gone ? null : widget.onEnd(),
          child: Scaffold(
            appBar: AppBar(
              toolbarHeight: 48,
              leading: BackButton(onPressed: widget.onEnd),
              title: Text(now.run == null ? tr('Cups') : cupTitle(now.run!.cup)),
              actions: [
                if (now.run case final run? when run.stage == Stage.league || run.stage == Stage.last)
                  Padding(padding: const EdgeInsets.only(right: 16), child: TextButton(onPressed: () => _giveUp(context), child: Text(tr('Give up')))),
              ],
            ),
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: switch (now.run) {
                    null => _shelf(context, now.won),
                    final run => switch (run.stage) {
                        Stage.league || Stage.last => _league(context, run),
                        Stage.won || Stage.lost => _end(context, run),
                      },
                  },
                ),
              ),
            ),
          ),
        ),
      );

  Future<void> _giveUp(BuildContext context) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Give up this cup?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Give up'))),
        ],
      ),
    );
    if (sure ?? false) await cups.play(null);
  }

  Widget _shelf(BuildContext context, Map<Cup, Fighter> won) {
    final theme = Theme.of(context);
    return Column(spacing: 14, children: [
      Text(tr('Five matches against five teams, and the best two play the final. Who wins a cup opens the next one, and each is harder'), textAlign: TextAlign.center),
      Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
        for (final cup in Cup.values)
          Material(
            color: theme.colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: cups.open(cup) ? () => cups.play(CupRun(cup, widget.captain, widget.mates, widget.seed ?? Setup.newSeed())) : null,
              child: SizedBox(
                width: 124,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  child: Column(spacing: 4, children: [
                    Stack(alignment: Alignment.bottomRight, children: [
                      Opacity(opacity: cups.open(cup) ? 1 : 0.3, child: Trophy(cup, size: 92)),
                      if (won[cup] case final f?) FighterView(f, f.index, size: 40),
                      if (!cups.open(cup)) Icon(Icons.lock, color: theme.colorScheme.onSurfaceVariant),
                    ]),
                    Text(cupTitle(cup), textAlign: TextAlign.center, style: theme.textTheme.labelLarge),
                  ]),
                ),
              ),
            ),
          ),
      ]),
      Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
        FighterView(widget.captain, teamSeats[0], size: 52),
        for (final m in widget.mates) MateView(m, teamSeats[0], size: 44),
        Flexible(child: Text(clubs[widget.captain]!.$1, style: theme.textTheme.titleMedium)),
      ]),
    ]);
  }

  Widget _league(BuildContext context, CupRun run) {
    final theme = Theme.of(context), foe = run.foe, last = run.stage == Stage.last, hated = foe == run.rival;
    return Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 20, runSpacing: 12, children: [
      SizedBox(width: 380, child: _table(context, run)),
      SizedBox(
        width: 360,
        child: Column(spacing: 8, children: [
          Text(last ? tr('The final. If it’s a draw you play it again') : tr('Match {0} of 5', ['${run.played.length + 1}']), style: theme.textTheme.titleMedium),
          Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 14, children: [
            FighterView(run.captain, teamSeats[0], size: 84),
            Text('–', style: theme.textTheme.headlineMedium),
            FighterView(foe, teamSeats[1], size: 84),
          ]),
          Text(clubs[foe]!.$1, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
          if (hated) Text(tr('Your arch-rival'), style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.error)),
          Text('“${_says(run, hated)}”', textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
          FilledButton.icon(onPressed: () => _kickOff(run), icon: const Icon(Icons.sports_soccer), label: Text(tr('Kick-off!'))),
        ]),
      ),
    ]);
  }

  /// The rival can't keep its mouth shut.
  static String _says(CupRun run, bool hated) {
    final lines = hated
        ? [
            tr('We have already engraved the trophy. It saves time.'),
            tr('Oh, you again. How sweet.'),
            tr('We rested our best players. All of them.'),
            tr('Our bus is waiting with the engine running. This won’t take long.'),
            tr('Which one of you is the ball boy?'),
            tr('We watched your last match. We laughed a lot.'),
          ]
        : [
            tr('May the better one win. So, us.'),
            tr('We only came for the sandwiches.'),
            tr('Nobody told us there would be running.'),
            tr('Is this the right pitch?'),
          ];
    return lines[(run.seed + run.played.length) % lines.length];
  }

  Widget _table(BuildContext context, CupRun run) {
    final theme = Theme.of(context);
    Widget line(List<String> cells, {Widget? who, bool bold = false, Color? color}) => ColoredBox(
          color: color ?? Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            child: Row(children: [
              SizedBox(width: 36, height: 30, child: who),
              Expanded(child: Text(cells[0], overflow: TextOverflow.ellipsis, style: bold ? const TextStyle(fontWeight: FontWeight.w800) : null)),
              for (final c in cells.skip(1)) SizedBox(width: 46, child: Text(c, textAlign: TextAlign.center, style: bold ? const TextStyle(fontWeight: FontWeight.w800) : null)),
            ]),
          ),
        );
    final round = run.played.length - 1;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 2, children: [
      line(['', tr('Goals'), tr('Points')]),
      for (final (i, r) in run.table.indexed)
        // The best two play the final.
        line([clubs[run.teams[r.team]]!.$1, '${r.scored}:${r.against}', '${r.points}'],
            who: FighterView(run.teams[r.team], r.team == 0 ? teamSeats[0] : teamSeats[1], size: 30), bold: r.team == 0, color: i < 2 ? theme.colorScheme.primaryContainer : null),
      if (round >= 0) ...[
        const SizedBox(height: 4),
        for (final (a, b, (x, y)) in run.results(round))
          Text('${clubs[run.teams[a]]!.$1}  $x : $y  ${clubs[run.teams[b]]!.$1}', textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
      ],
    ]);
  }

  Widget _end(BuildContext context, CupRun run) {
    final theme = Theme.of(context), won = run.stage == Stage.won, winner = won ? run.captain : run.rival;
    final next = won && run.cup != Cup.values.last ? Cup.values[run.cup.index + 1] : null;
    return Column(spacing: 12, children: [
      Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, spacing: 8, children: [
        FighterView(winner, teamSeats[won ? 0 : 1], size: 130),
        Trophy(run.cup, size: 130),
      ]),
      Text(won ? tr('{0} won it!', [clubs[winner]!.$1]) : tr('It goes to {0}', [clubs[winner]!.$1]), textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
      Text(won ? tr('“The pitch was uneven, the ball was too round, and the referee was missing.”') : tr('“Second is nice too. Somebody has to hold our coats.”'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
      if (next != null) Text(tr('{0} is open now', [cupTitle(next)]), textAlign: TextAlign.center),
      Wrap(spacing: 12, children: [
        if (!won) FilledButton(onPressed: () => cups.play(CupRun(run.cup, run.captain, run.mates, widget.seed ?? Setup.newSeed())), child: Text(tr('Once more'))),
        FilledButton.tonal(onPressed: () => cups.play(null), child: Text(tr('Go on'))),
      ]),
    ]);
  }
}

/// A cup, as it stands on the shelf.
class Trophy extends StatelessWidget {
  const Trophy(this.cup, {super.key, required this.size});
  final Cup cup;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _TrophyPainter(cup));
}

class _TrophyPainter extends CustomPainter {
  _TrophyPainter(this.cup);
  final Cup cup;
  static const _ink = Color(0xff2a2430);

  @override
  void paint(Canvas canvas, Size size) {
    final (light, dark) = switch (cup) {
      Cup.wood => (const Color(0xffc98d54), const Color(0xff8f5d30)),
      Cup.bronze => (const Color(0xffe09a5f), const Color(0xffa8612c)),
      Cup.silver => (const Color(0xffe3e9ef), const Color(0xffa3afbb)),
      Cup.gold => (const Color(0xffffd84d), const Color(0xffe09a12)),
      Cup.diamond => (const Color(0xffc9f4ff), const Color(0xff5cc3e8)),
      Cup.dispatch => (const Color(0xffa98bff), const Color(0xff5b34c9)),
    };
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.width / 100);
    final edge = Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 4.5..strokeJoin = StrokeJoin.round;
    void shape(Path path, Color fill) => canvas
      ..drawPath(path, Paint()..color = fill)
      ..drawPath(path, edge);
    for (final side in const [-1.0, 1.0]) {
      final ear = Rect.fromCenter(center: Offset(side * 28, -18), width: 26, height: 30);
      canvas
        ..drawOval(ear, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 11)
        ..drawOval(ear, Paint()..color = dark..style = PaintingStyle.stroke..strokeWidth = 4);
    }
    shape(Path()..addRect(const Rect.fromLTRB(-5, 8, 5, 28)), dark);
    shape(Path()..addRRect(RRect.fromLTRBR(-22, 26, 22, 42, const Radius.circular(4))), cup == Cup.wood ? dark : const Color(0xff4a3b35));
    final bowl = Path()
      ..moveTo(-28, -40)
      ..lineTo(28, -40)
      ..cubicTo(28, -4, 16, 12, 0, 12)
      ..cubicTo(-16, 12, -28, -4, -28, -40)
      ..close();
    canvas
      ..drawPath(bowl, Paint()..color = light)
      ..save()
      ..clipPath(bowl);
    switch (cup) {
      case Cup.wood:
        // Its age can be counted.
        for (var i = 1; i < 4; i++) {
          canvas.drawOval(Rect.fromCenter(center: const Offset(6, -18), width: i * 15, height: i * 12), Paint()..color = dark..style = PaintingStyle.stroke..strokeWidth = 2.5);
        }
      case Cup.diamond:
        for (final (a, b) in const [(Offset(-28, -40), Offset(0, 12)), (Offset(28, -40), Offset(0, 12)), (Offset(-14, -40), Offset(-8, 12)), (Offset(14, -40), Offset(8, 12)), (Offset(-40, -24), Offset(40, -24))]) {
          canvas.drawLine(a, b, Paint()..color = Colors.white..strokeWidth = 3);
        }
      case _:
        canvas.drawRect(const Rect.fromLTRB(8, -40, 40, 20), Paint()..color = dark.withValues(alpha: 0.6));
        canvas.drawLine(const Offset(-18, -34), const Offset(-14, -8), Paint()..color = Colors.white70..strokeWidth = 5..strokeCap = StrokeCap.round);
    }
    canvas
      ..restore()
      ..drawPath(bowl, edge);
    if (cup == Cup.dispatch || cup == Cup.gold) {
      final star = Path()..addPolygon([for (var i = 0; i < 10; i++) const Offset(0, -18) + Offset.fromDirection(i * pi / 5 - pi / 2, i.isEven ? 14 : 6)], true);
      canvas
        ..drawPath(star, Paint()..color = cup == Cup.gold ? Colors.white : const Color(0xffffd84d))
        ..drawPath(star, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 2.5..strokeJoin = StrokeJoin.round);
    }
  }

  @override
  bool shouldRepaint(_TrophyPainter old) => old.cup != cup;
}
