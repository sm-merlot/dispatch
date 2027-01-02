import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../chat/client.dart';
import '../../games/game.dart' show Level;
import '../../games/mines.dart';
import '../../sound/sounds.dart';
import '../../words/tr.dart';
import 'result_picture.dart';
import 'solo.dart';

/// By number. The first is for a flag or a mine: an emoji takes the opacity of it.
const minesColours = [Color(0xff000000), Color(0xff2f6fde), Color(0xff2e8b57), Color(0xffd9482b), Color(0xff7446c4), Color(0xffa0522d), Color(0xff0c8577), Color(0xff777777), Color(0xff777777)];

/// Minesweeper: a tap opens, a long press sets a flag, or the other way round.
class MinesScreen extends StatefulWidget {
  const MinesScreen({super.key, required this.client, this.level});
  final Level? level;
  final ChatClient client;

  @override
  State<MinesScreen> createState() => _MinesScreenState();
}

class _MinesScreenState extends State<MinesScreen> {
  late var _game = Mines(widget.level ?? Level.easy);
  final _watch = Stopwatch();
  Timer? _tick;
  int? _best;
  bool _flags = false, _record = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String get _key => 'mines ${_game.level.name}';

  Future<void> _load() async {
    final game = _game, best = await SoloStore.best(_key);
    if (mounted && game == _game) setState(() => _best = best);
  }

  void _start(Level level) {
    _tick?.cancel();
    _watch
      ..stop()
      ..reset();
    setState(() {
      _game = Mines(level);
      _best = null;
      _record = false;
    });
    unawaited(_load());
  }

  void _do(int cell, {required bool flag}) {
    if (_game.over) return;
    final begun = _game.begun;
    unawaited(HapticFeedback.selectionClick());
    setState(() => flag ? _game.flag(cell) : _game.tap(cell));
    if (!begun && _game.begun) {
      _watch.start();
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    }
    if (!_game.over) return sounds.play(flag ? Sfx.place : Sfx.pop, loud: 0.7);
    _tick?.cancel();
    _watch.stop();
    sounds.play(_game.won ? Sfx.win : Sfx.smash);
    if (!_game.won) return unawaited(HapticFeedback.heavyImpact());
    final time = _watch.elapsed.inSeconds;
    if (_best == null || time < _best!) {
      setState(() {
        _best = time;
        _record = true;
      });
      unawaited(SoloStore.keepBest(_key, time));
    }
  }

  static String _time(int seconds) => '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';

  Widget _cell(int c, double size) {
    final scheme = Theme.of(context).colorScheme, game = _game;
    final open = game.open.contains(c), near = open ? game.near(c) : 0;
    final mine = game.over && game.mines.contains(c), flag = game.flags.contains(c);
    final what = mine ? '💣' : flag ? '🚩' : near > 0 ? '$near' : '';
    return Semantics(
      button: !open,
      label: '${c % game.width + 1}, ${c ~/ game.width + 1}: ${mine ? tr('Mine') : flag ? tr('Flag') : open ? '$near' : tr('Closed')}',
      excludeSemantics: true,
      onTap: () => _do(c, flag: _flags),
      onLongPress: () => _do(c, flag: !_flags),
      child: GestureDetector(
        onTap: () => _do(c, flag: _flags && !open),
        onLongPress: () => _do(c, flag: !_flags),
        onSecondaryTap: () => _do(c, flag: true),
        child: Container(
          width: size,
          height: size,
          padding: EdgeInsets.all(size * 0.04),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c == game.hit ? scheme.errorContainer : open ? scheme.surfaceContainerLow : scheme.primaryContainer,
              borderRadius: BorderRadius.circular(size * 0.16),
            ),
            child: Center(child: Text(what, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size * 0.52, height: 1, fontWeight: FontWeight.w800, color: minesColours[near]))),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final game = _game, time = _watch.elapsed.inSeconds;
    return Scaffold(
      appBar: AppBar(
        title: Text(SoloKind.mines.title),
        actions: [IconButton(onPressed: () => _start(game.level), tooltip: tr('New game'), icon: const Icon(Icons.replay))],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            spacing: 10,
            children: [
              Wrap(
                spacing: 8,
                children: [for (final l in Level.values) ChoiceChip(label: Text(l.title), selected: l == game.level, onSelected: (_) => _start(l))],
              ),
              Text(['🚩 ${game.flags.length}/${game.count}', '⏱ ${_time(time)}', if (_best case final best?) tr('Best: {0}', [_time(best)])].join('   ')),
              Expanded(
                child: LayoutBuilder(builder: (context, box) {
                  final wide = box.maxWidth / game.width, high = box.maxHeight / game.height;
                  final size = (wide < high ? wide : high).clamp(0.0, 52.0);
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [for (var y = 0; y < game.height; y++) Row(mainAxisSize: MainAxisSize.min, children: [for (var x = 0; x < game.width; x++) _cell(y * game.width + x, size)])],
                    ),
                  );
                }),
              ),
              if (game.over)
                SoloEnd(
                  game.won ? tr('Cleared in {0}', [_time(time)]) : tr('You hit a mine'),
                  more: _record ? tr('Your best yet!') : '',
                  onShare: () => shareResult(context, widget.client, SoloKind.mines, '💣 ${tr('Minesweeper')}, ${game.level.title}: ${game.won ? _time(time) : '💥'}', ResultPicture.mines(game), level: game.level),
                  onAgain: () => _start(game.level),
                )
              else
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(value: false, label: Text(tr('Open')), icon: const Icon(Icons.touch_app_outlined)),
                    ButtonSegment(value: true, label: Text(tr('Flag')), icon: const Icon(Icons.flag_outlined)),
                  ],
                  selected: {_flags},
                  onSelectionChanged: (to) => setState(() => _flags = to.single),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
