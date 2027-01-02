import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../chat/client.dart';
import '../../games/daily.dart' show Daily;
import '../../games/game.dart' show Level;
import '../../games/sudoku.dart';
import '../../sound/sounds.dart';
import '../../words/tr.dart';
import 'result_picture.dart';
import 'solo.dart';

String _make(({Level level, int? day}) wish) => Sudoku.fresh(wish.level, day: wish.day).text;

/// Sudoku: the one of the day, which is the same for everybody, or any.
class SudokuScreen extends StatefulWidget {
  const SudokuScreen({super.key, required this.client, this.level, this.make});

  /// To begin with. Null: the one of the day.
  final Level? level;
  final ChatClient client;

  /// Making one takes a moment, so it is done elsewhere.
  final Future<String> Function(({Level level, int? day}) wish)? make;

  @override
  State<SudokuScreen> createState() => _SudokuScreenState();
}

class _SudokuScreenState extends State<SudokuScreen> with WidgetsBindingObserver {
  /// Null for the one of the day.
  late Level? _level = widget.level;
  Sudoku? _game;
  int? _at, _best;
  bool _notes = false, _record = false;
  final _before = <String>[];
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    if (_game case final game? when !game.won) unawaited(SoloStore.keep(_key, game.text));
    super.dispose();
  }

  /// The clock stands still while one is away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _tick?.cancel();
    if (state != AppLifecycleState.resumed) return;
    if (_level == null && _game != null && _game!.day != Daily.dayOf(DateTime.now())) {
      unawaited(_load());
    } else {
      _run();
    }
  }

  String get _key => 'sudoku ${_level?.name ?? 'daily'}';

  void _run() {
    _tick?.cancel();
    if (_game == null || _game!.won) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _game!.seconds++));
  }

  Future<void> _load({bool fresh = false}) async {
    final level = _level, day = level == null ? Daily.dayOf(DateTime.now()) : null;
    _tick?.cancel();
    setState(() {
      _game = null;
      _at = null;
      _record = false;
      _before.clear();
    });
    final best = await SoloStore.best(_key);
    var game = fresh ? null : Sudoku.read(await SoloStore.text(_key));
    if (game != null && game.day != day) game = null;
    game ??= Sudoku.read(await (widget.make ?? (w) => compute(_make, w))((level: level ?? Level.medium, day: day)));
    if (!mounted || level != _level) return;
    setState(() {
      _game = game;
      _best = best;
    });
    _run();
  }

  void _do(void Function(Sudoku game, int cell) what) {
    final game = _game, at = _at;
    if (game == null || at == null || game.won || game.given[at] != 0) return;
    unawaited(HapticFeedback.selectionClick());
    _before.add(game.text);
    setState(() => what(game, at));
    unawaited(SoloStore.keep(_key, game.text));
    sounds.play(game.won ? Sfx.win : Sfx.place, loud: 0.7);
    if (!game.won) return;
    _tick?.cancel();
    if (_best == null || game.seconds < _best!) {
      setState(() {
        _best = game.seconds;
        _record = true;
      });
      unawaited(SoloStore.keepBest(_key, game.seconds));
    }
  }

  void _number(int n) => _do((game, at) => _notes ? game.note(at, n) : game.put(at, n));

  void _undo() {
    final seconds = _game!.seconds;
    setState(() => _game = Sudoku.read(_before.removeLast())!..seconds = seconds);
  }

  KeyEventResult _keyed(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final at = _at ?? 40, key = event.logicalKey;
    final to = switch (key) {
      LogicalKeyboardKey.arrowLeft => at % 9 == 0 ? at : at - 1,
      LogicalKeyboardKey.arrowRight => at % 9 == 8 ? at : at + 1,
      LogicalKeyboardKey.arrowUp => at < 9 ? at : at - 9,
      LogicalKeyboardKey.arrowDown => at > 71 ? at : at + 9,
      _ => null,
    };
    if (to != null) {
      setState(() => _at = to);
    } else if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.delete) {
      _do((game, at) => game.clear(at));
    } else if (int.tryParse(event.character ?? '') case final n? when n > 0) {
      _number(n);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  static String _time(int seconds) => '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';

  Widget _cell(Sudoku game, int c, double size) {
    final scheme = Theme.of(context).colorScheme, n = game.cells[c], at = _at;
    final own = game.given[c] == 0, wrong = own && game.clashes(c);
    final same = at != null && n != 0 && game.cells[at] == n;
    Color line(bool thick) => thick ? scheme.onSurface : scheme.outlineVariant;
    return Semantics(
      button: true,
      selected: c == at,
      label: '${c % 9 + 1}, ${c ~/ 9 + 1}: ${n == 0 ? tr('empty') : '$n'}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _at = c),
        child: Container(
          key: ValueKey(('cell', c)),
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: c == at ? scheme.primaryContainer : same ? scheme.secondaryContainer : at != null && Sudoku.sees(at, c) ? scheme.surfaceContainerHigh : null,
            border: Border(
              right: BorderSide(color: line(c % 9 == 2 || c % 9 == 5), width: c % 9 == 2 || c % 9 == 5 ? 1.6 : 0.6),
              bottom: BorderSide(color: line(c ~/ 9 == 2 || c ~/ 9 == 5), width: c ~/ 9 == 2 || c ~/ 9 == 5 ? 1.6 : 0.6),
            ),
          ),
          child: n != 0
              ? Center(
                  child: Text('$n',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(fontSize: size * 0.58, height: 1, fontWeight: own ? FontWeight.w500 : FontWeight.w800, color: wrong ? scheme.error : own ? scheme.primary : scheme.onSurface)),
                )
              : game.notes[c] == 0
                  ? null
                  : Column(
                      children: [
                        for (var y = 0; y < 3; y++)
                          Expanded(
                            child: Row(
                              children: [
                                for (var x = 1; x < 4; x++)
                                  Expanded(
                                    child: Center(
                                      child: Text(game.notes[c] & (1 << (y * 3 + x)) != 0 ? '${y * 3 + x}' : '',
                                          textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size * 0.26, height: 1, color: scheme.onSurfaceVariant)),
                                    ),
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

  @override
  Widget build(BuildContext context) {
    final game = _game, scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(SoloKind.sudoku.title),
        actions: [
          IconButton(onPressed: _before.isEmpty || (game?.won ?? true) ? null : _undo, tooltip: tr('Undo'), icon: const Icon(Icons.undo)),
          if (_level != null) IconButton(onPressed: () => _load(fresh: true), tooltip: tr('New game'), icon: const Icon(Icons.replay)),
        ],
      ),
      body: SafeArea(
        child: Focus(
          autofocus: true,
          onKeyEvent: _keyed,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              spacing: 10,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 8,
                    children: [
                      for (final l in [null, ...Level.values])
                        ChoiceChip(
                          label: Text(l?.title ?? tr('Today')),
                          selected: l == _level,
                          onSelected: (_) {
                            if (l == _level) return;
                            if (_game case final now? when !now.won) unawaited(SoloStore.keep(_key, now.text));
                            _level = l;
                            unawaited(_load());
                          },
                        ),
                    ],
                  ),
                ),
                if (game == null)
                  const Expanded(child: Center(child: CircularProgressIndicator()))
                else ...[
                  Text(['⏱ ${_time(game.seconds)}', if (_best case final best?) tr('Best: {0}', [_time(best)])].join('   ')),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: Container(
                            decoration: BoxDecoration(border: Border.all(color: scheme.onSurface, width: 2)),
                            child: LayoutBuilder(
                              builder: (context, box) => Column(
                                children: [for (var y = 0; y < 9; y++) Row(children: [for (var x = 0; x < 9; x++) _cell(game, y * 9 + x, box.maxWidth / 9)])],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (game.won)
                    SoloEnd(
                      tr('Solved in {0}', [_time(game.seconds)]),
                      more: _record ? tr('Your best yet!') : '',
                      onShare: () => shareResult(context, widget.client, SoloKind.sudoku, '🧩 ${tr('Sudoku')} ${game.day ?? game.level.title}: ${_time(game.seconds)}', ResultPicture.sudoku(game), level: _level),
                      onAgain: _level == null ? null : () => _load(fresh: true),
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        spacing: 8,
                        children: [
                          Row(
                            spacing: 4,
                            children: [
                              for (var n = 1; n <= 9; n++)
                                Expanded(
                                  child: FilledButton.tonal(
                                    style: FilledButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                                    onPressed: game.full(n) && !_notes ? null : () => _number(n),
                                    child: Text('$n', textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 22)),
                                  ),
                                ),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              FilterChip(label: Text(tr('Notes')), selected: _notes, onSelected: (on) => setState(() => _notes = on)),
                              ActionChip(avatar: const Icon(Icons.backspace_outlined, size: 18), label: Text(tr('Erase')), onPressed: () => _do((game, at) => game.clear(at))),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
