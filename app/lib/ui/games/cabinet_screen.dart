import 'package:flutter/material.dart';

import '../../chat/client.dart';
import '../../games/cabinet.dart';
import '../../games/game.dart';
import '../../games/invite.dart';
import '../../games/kitchen.dart';
import '../../voice/voice.dart' show clock;
import '../../words/tr.dart';
import '../group_screen.dart' show nameOf;
import '../kitchen/together.dart';
import '../solo/solo.dart';

/// Says which trophies are new, if any, after a game.
Future<void> tellTrophies(BuildContext context, ChatClient client) async {
  final messenger = ScaffoldMessenger.of(context), navigator = Navigator.of(context);
  final fresh = (await Cabinet.open(client))?.fresh ?? const {};
  if (fresh.isEmpty || !messenger.mounted) return;
  messenger.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    content: Text(fresh.length == 1 ? tr('New trophy: {0}', ['${fresh.single.sign} ${fresh.single.title}']) : tr('{0} new trophies', [fresh.length])),
    action: SnackBarAction(
      label: tr('View'),
      onPressed: () => navigator.mounted ? navigator.push(MaterialPageRoute<void>(builder: (_) => CabinetScreen(client: client, fresh: fresh))) : null,
    ),
  ));
}

/// What the user reached in the games: trophies, high scores and wins.
class CabinetScreen extends StatefulWidget {
  const CabinetScreen({super.key, required this.client, this.fresh = const {}});
  final ChatClient client;

  /// Those that were told about just now.
  final Set<Trophy> fresh;

  @override
  State<CabinetScreen> createState() => _CabinetScreenState();
}

class _CabinetScreenState extends State<CabinetScreen> {
  late final _all = Cabinet.open(widget.client);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(tr('Trophy cabinet'))),
        body: SafeArea(
          child: FutureBuilder(
            future: _all,
            builder: (context, all) => switch (all.data) {
              null => const SizedBox.shrink(),
              final open => Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: _list(context, open.cabinet, open.trophies, {...open.fresh, ...widget.fresh}))),
            },
          ),
        ),
      );

  Widget _list(BuildContext context, Cabinet cabinet, Set<Trophy> has, Set<Trophy> fresh) {
    final theme = Theme.of(context), quiet = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    Widget title(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Semantics(header: true, child: Text(text, style: theme.textTheme.titleMedium)),
        );
    final scores = _scores(cabinet);
    final wins = [for (final MapEntry(:key, :value) in cabinet.wins.entries) (who: key, kinds: value, all: Cabinet.sum(value.values))]
      ..sort((a, b) => (b.all.won + b.all.lost).compareTo(a.all.won + a.all.lost));
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        title('${tr('Trophies')} · ${has.length}/${Trophy.values.length}'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: LayoutBuilder(builder: (context, box) {
            // As high as the longest beside it, whatever the size of the text.
            final across = (box.maxWidth / 170).floor().clamp(2, 4), all = Trophy.values;
            return Column(children: [
              for (var row = 0; row < all.length; row += across)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = row; i < row + across; i++)
                        Expanded(child: i < all.length ? _TrophyTile(all[i], has: has.contains(all[i]), fresh: fresh.contains(all[i])) : const SizedBox.shrink()),
                    ],
                  ),
                ),
            ]);
          }),
        ),
        title(tr('High scores')),
        if (scores.isEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(tr('Nothing here yet. Play one of the games for one, or cook together.'), style: quiet)),
        for (final (sign, name, best) in scores)
          ListTile(dense: true, leading: Text(sign, style: const TextStyle(fontSize: 22)), title: Text(name), trailing: Text(best, style: theme.textTheme.titleSmall)),
        title(tr('Wins')),
        if (wins.isEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(tr('Nobody has won yet.'), style: quiet)),
        for (final (:who, :kinds, :all) in wins)
          ExpansionTile(
            leading: const Icon(Icons.sports_esports_outlined),
            title: Text(nameOf(widget.client, who), maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(_against(who, all)),
            children: [
              for (final MapEntry(key: kind, value: some) in kinds.entries)
                ListTile(
                  dense: true,
                  title: Text(switch (kind) { final GameKind k => k.title, final FastKind k => k.title, _ => '' }),
                  trailing: Text(_against(who, some)),
                ),
            ],
          ),
      ],
    );
  }

  String _against(String who, Tallied n) => '${tr('You')} ${n.won} · ${nameOf(widget.client, who)} ${n.lost}';

  /// Sign, name and the best, of what was played.
  static List<(String, String, String)> _scores(Cabinet cabinet) {
    final solo = cabinet.solo;
    String time(int seconds) => clock(Duration(seconds: seconds));
    (String, String, String)? timed(SoloKind kind, String key, String how) => switch (solo[key]) { null => null, final n => (kind.sign, '${kind.title} · $how', time(n)) };
    return [
      if (solo['snake'] case final n?) (SoloKind.snake.sign, SoloKind.snake.title, '$n 🍎'),
      if (solo['2048'] case final n?) (SoloKind.merge.sign, SoloKind.merge.title, tr('Points: {0}', [n])),
      if (solo['solitaire'] case final n?) (SoloKind.solitaire.sign, SoloKind.solitaire.title, tr('Games won: {0}', [n])),
      for (final l in Level.values) ?timed(SoloKind.mines, 'mines ${l.name}', l.title),
      ?timed(SoloKind.sudoku, 'sudoku daily', tr('Daily')),
      for (final l in Level.values) ?timed(SoloKind.sudoku, 'sudoku ${l.name}', l.title),
      for (var i = 0; i < Kitchen.levels; i++)
        if (cabinet.stars[i] case final n?) (FastKind.kitchen.sign, KitchenMeeting.named(i), starsWords(n)),
    ];
  }
}

/// One of them. Grey, with how to get it, as long as it isn't there.
class _TrophyTile extends StatelessWidget {
  const _TrophyTile(this.trophy, {required this.has, required this.fresh});
  final Trophy trophy;
  final bool has, fresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme, hidden = trophy.secret && !has;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: MergeSemantics(
        child: Material(
          color: has ? scheme.primaryContainer : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              spacing: 4,
              children: [
                ExcludeSemantics(
                  child: ColorFiltered(
                    // Without its colours, and pale.
                    colorFilter: has
                        ? const ColorFilter.mode(Color(0x00000000), BlendMode.dst)
                        : const ColorFilter.matrix([0.21, 0.72, 0.07, 0, 0, 0.21, 0.72, 0.07, 0, 0, 0.21, 0.72, 0.07, 0, 0, 0, 0, 0, 0.45, 0]),
                    child: Text(hidden ? '❔' : trophy.sign, style: const TextStyle(fontSize: 34)),
                  ),
                ),
                Text(hidden ? tr('Secret') : trophy.title, textAlign: TextAlign.center, style: theme.textTheme.titleSmall?.copyWith(color: has ? scheme.onPrimaryContainer : scheme.onSurfaceVariant)),
                if (!hidden) Text(trophy.about, textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: has ? scheme.onPrimaryContainer : scheme.onSurfaceVariant)),
                if (fresh) Text(tr('New'), style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
