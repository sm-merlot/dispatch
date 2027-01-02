import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../games/fast.dart';
import '../../games/netplay.dart';
import '../../games/room.dart';
import '../../games/talk.dart';
import '../../sound/ears.dart';
import '../../sound/sounds.dart';
import '../../words/tr.dart';
import 'controller.dart';
import 'controls.dart';
import 'live.dart';
import 'talk_view.dart';

const _outline = [Shadow(blurRadius: 6), Shadow(blurRadius: 2)];

/// Words over a game.
const arenaStyle = TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w900, shadows: _outline, fontFeatures: [FontFeature.tabularFigures()]);

/// Keeps the screen on its side and to itself, for fast games.
mixin Sideways<W extends StatefulWidget> on State<W> {
  void sideways(bool on) {
    SystemChrome.setPreferredOrientations(on ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : const []);
    SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  @override
  void initState() {
    super.initState();
    sideways(true);
  }

  @override
  void dispose() {
    sideways(false);
    super.dispose();
  }
}

/// Where a fast game is played: stick, buttons, the clock, and the end.
/// Either on this device only, or with others in a [room].
class Arena<G extends Fast> extends StatefulWidget {
  const Arena.alone({
    super.key,
    required G this.game,
    required List<int> Function(G game, int mine) this.presses,
    required this.painter,
    required this.follow,
    required this.hud,
    required this.buttons,
    required this.go,
    required this.ending,
    this.more = const [],
    this.onOver,
    this.steer,
    this.fine = false,
    required this.onAgain,
    this.after,
    required this.onEnd,
  })  : play = null,
        names = const [],
        room = null;

  const Arena.together({
    super.key,
    required Netplay<G> this.play,
    required Room this.room,
    required this.names,
    required this.painter,
    required this.follow,
    required this.hud,
    required this.buttons,
    required this.go,
    required this.ending,
    this.onOver,
    this.steer,
    this.fine = false,
    required this.onEnd,
  })  : game = null,
        presses = null,
        more = const [],
        after = null,
        onAgain = null;

  final G? game;

  /// What all press, given what the user does.
  final List<int> Function(G game, int mine)? presses;
  final Netplay<G>? play;
  final Room? room;

  /// Of those who play, by seat.
  final List<String> names;

  final CustomPainter Function(G game, Listenable frame) painter;

  /// Once for each frame: moves the camera, and shows what happened. The last is
  /// the shape of the screen.
  final void Function(G game, List<Bang> bangs, double shape) follow;
  final List<Widget> Function(G game) hud;
  final List<ArenaButton> Function(G game) buttons;

  /// Said when it begins.
  final String go;

  /// How it ended, and a line below that.
  final (String, String?) Function(G game) ending;

  /// Buttons for the end.
  final List<Widget> more;
  final void Function(G game)? onOver;

  /// What the stick means, where the game isn't seen from the usual side.
  final int Function(G game, int press)? steer;

  /// Whether it wants to know exactly where the stick points, and has more than
  /// the usual buttons. Others would not know what to do with it.
  final bool fine;
  final VoidCallback? onAgain;

  /// What it says at the end where one leaves, when it isn't just over.
  final String? after;
  final VoidCallback onEnd;

  @override
  State<Arena<G>> createState() => _ArenaState<G>();
}

class _ArenaState<G extends Fast> extends State<Arena<G>> with SingleTickerProviderStateMixin {
  final _pressed = Pressed(), _keys = FocusNode(), _frame = ValueNotifier(0);
  late final Ticker _ticker = createTicker(_tick);
  late final AppLifecycleListener _life;
  late final Controller _controller;
  final _menu = FocusScopeNode();
  static const _step = 1000000 ~/ Fast.perSecond;
  Duration _last = Duration.zero;
  int _owed = 0, _count = 90, _since = 0, _after = 0;
  bool _paused = false, _over = false;
  late final _ear = Ear.of(_game);
  double _shape = 16 / 9;

  /// With others: the user can go to their chats meanwhile. Their player stands
  /// still, and nothing is heard of it.
  Live? _live;
  bool _away = false;

  Netplay<G>? get _play => widget.play;
  G get _game => _over && _play != null ? _play!.ended : _play?.shown ?? widget.game!;
  int get _me => _play?.eye ?? 0;
  bool get _watches => _play?.watches ?? false;

  @override
  void initState() {
    super.initState();
    _ticker.start();
    unawaited(sounds.prepare());
    _life = AppLifecycleListener(onInactive: () {
      _pressed.clear();
      if (_play == null) _pause(true);
    });
    _controller = Controller(_pressed, buttons: () => widget.buttons(_game), onMenu: _choose, onGone: () {
      if (_play == null) _pause(true);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _live = _play == null ? null : LiveScope.of(context);
    final away = _live?.away ?? false;
    if (away == _away) return;
    _away = away;
    _pressed.clear();
    _paused = false;
    if (!away) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _keys.requestFocus() : null);
  }

  /// With a controller, through what is shown over the game.
  void _choose(PadMenu what) {
    if (_away) return;
    if (what == PadMenu.pause) return _pause(!_paused);
    // Whoever still hits when it ends has not chosen anything.
    if (!_paused && !_over || _over && _after < 30) return;
    final now = _menu.focusedChild;
    switch (what) {
      case PadMenu.next || PadMenu.choose when now == null:
        _menu.nextFocus();
      case PadMenu.next:
        now?.nextFocus();
      case PadMenu.previous:
        now?.previousFocus();
      case PadMenu.choose:
        if (now?.context case final at?) Actions.maybeInvoke(at, const ActivateIntent());
      case PadMenu.back:
        _pause(false);
      case PadMenu.pause:
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _menu.dispose();
    _pressed.padded.dispose();
    _life.dispose();
    _ticker.dispose();
    _frame.dispose();
    _keys.dispose();
    sounds.quiet = false;
    super.dispose();
  }

  void _pause(bool on) {
    if (!mounted || _over || on == _paused) return;
    setState(() => _paused = on);
  }

  void _end() {
    setState(() => _over = true);
    if (!_away) sounds.play(switch (_watches ? null : _ear?.won(_game, _me)) { true => Sfx.win, false => Sfx.lose, null => Sfx.over });
    if (!_watches) widget.room?.stop();
    widget.onOver?.call(_game);
  }

  int _take() {
    final all = _pressed.take();
    if (_away || _watches) return 0;
    final press = widget.fine ? all | _pressed.angle * 1024 : all & 255;
    return widget.steer?.call(_game, press) ?? press;
  }

  /// It goes at the same speed on every screen.
  void _tick(Duration now) {
    // After a hiccup it doesn't race to catch up.
    _owed = min(_owed + (now - _last).inMicroseconds, _step * 4);
    _last = now;
    if (_paused && _play == null) {
      _owed = 0;
      return;
    }
    while (_owed >= _step) {
      _owed -= _step;
      var bangs = const <Bang>[];
      final count = _count;
      if (_over) {
        // Only the sparks fly on.
        _after++;
      } else if (_play case final play?) {
        if (play.tick(_take()) case final told?) widget.room!.press(told.frame, told.press);
        bangs = [...play.bangs];
        play.bangs.clear();
        _count = max(0, play.ready - play.frame);
        // Who comes late is not in time for the start.
        _since = max(0, play.frame - play.ready);
      } else if (_count > 0) {
        _count--;
      } else {
        _since++;
        widget.game!.step(widget.presses!(widget.game!, _take()));
        bangs = widget.game!.bangs;
      }
      for (final b in bangs) {
        if (b.seat == _me && !_away && !_watches) b.out ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact();
      }
      if (_count < count && !_away) {
        if (_count == 0) {
          sounds.play(Sfx.go);
        } else if (_count <= 90 && (_count % 30 == 0 || count > 90)) {
          sounds.play(Sfx.tick);
        }
      }
      if (!_over && !_away) _ear?.hear(_game, bangs, _me);
      if (!_over && (_play?.over ?? widget.game!.over)) _end();
      widget.follow(_game, bangs, _shape);
    }
    _frame.value++;
  }

  /// Whom one follows, and a tap for the next one.
  Widget _watching() {
    final play = _play!, name = widget.names.elementAtOrNull(play.eye) ?? '';
    return FilledButton.icon(
      style: FilledButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
      onPressed: () => setState(() => play.eye = (play.eye + 1) % play.seats),
      icon: const Icon(Icons.visibility_outlined, size: 18),
      label: Text(tr('Watching {0}', [name])),
    );
  }

  /// For who plays: who looks on.
  Widget _lookers(Room room) => room.watchers.isEmpty || _watches
      ? const SizedBox()
      : Semantics(
          container: true,
          label: tr('Watching: {0}', [room.watchers.length]),
          excludeSemantics: true,
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
            const Icon(Icons.visibility_outlined, size: 18, color: Colors.white, shadows: _outline),
            Text('${room.watchers.length}', style: arenaStyle.copyWith(fontSize: 16)),
          ]),
        );

  /// Gone while a controller is in use, but a touch brings it back.
  Widget _glass(Widget child) => ValueListenableBuilder(valueListenable: _pressed.padded, builder: (_, padded, child) => Opacity(opacity: padded ? 0 : 1, child: child), child: child);

  @override
  Widget build(BuildContext context) {
    final talk = TalkScope.of(context);
    sounds.quiet = talk?.notifier?.state == Talking.on;
    final (title, below) = _over ? widget.ending(_game) : ('', null);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (gone, _) => gone ? null : _over || _live == null ? widget.onEnd() : _live!.goAway(),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _keys,
          autofocus: true,
          onKeyEvent: (_, e) {
            if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
              _pause(!_paused);
              return KeyEventResult.handled;
            }
            return _pressed.key(e) ? KeyEventResult.handled : KeyEventResult.ignored;
          },
          child: LayoutBuilder(builder: (context, box) {
            _shape = box.maxWidth / box.maxHeight;
            return Stack(
              children: [
                // Which game is on the screen changes when it was guessed wrong.
                Positioned.fill(child: ValueListenableBuilder(valueListenable: _frame, builder: (_, _, _) => CustomPaint(painter: widget.painter(_game, _frame)))),
                if (_watches)
                  Positioned(right: 14 + MediaQuery.paddingOf(context).right, bottom: 14, child: _watching())
                else ...[
                Positioned.fill(right: box.maxWidth * 0.52, child: _glass(Stick(_pressed))),
                Positioned(right: 14 + MediaQuery.paddingOf(context).right, bottom: 14, child: _glass(ValueListenableBuilder(valueListenable: _frame, builder: (_, _, _) => Buttons(_pressed, widget.buttons(_game))))),
                ],
                if (widget.room case final room?) Positioned(right: 14 + MediaQuery.paddingOf(context).right, top: 48, child: IgnorePointer(child: ListenableBuilder(listenable: room, builder: (_, _) => _lookers(room)))),
                Positioned(
                  left: talk == null ? 60 : 104,
                  right: talk == null ? 60 : 104,
                  top: 6,
                  child: IgnorePointer(
                    child: ValueListenableBuilder(
                      valueListenable: _frame,
                      builder: (_, _, _) => Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 4, children: widget.hud(_game)),
                    ),
                  ),
                ),
                Positioned(
                  right: 8 + MediaQuery.paddingOf(context).right,
                  top: 4,
                  child: IconButton(
                    tooltip: _play == null ? tr('Pause') : tr('Leave'),
                    color: Colors.white,
                    icon: Icon(_play == null ? Icons.pause : Icons.logout),
                    onPressed: () => _pause(true),
                  ),
                ),
                if (talk != null) Positioned(right: 52 + MediaQuery.paddingOf(context).right, top: 4, child: TalkCorner(talk)),
                if (!_paused && !_over)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: ValueListenableBuilder(
                          valueListenable: _frame,
                          builder: (_, _, _) => Text(_count > 0 ? '${(_count / 30).ceil()}' : _since < 40 ? widget.go : '', style: arenaStyle),
                        ),
                      ),
                    ),
                  ),
                if (_paused || _over)
                  Positioned.fill(
                    child: FocusScope(
                      node: _menu,
                      autofocus: true,
                      child: FilledButtonTheme(
                      // With a controller one has to see which is chosen.
                      data: FilledButtonThemeData(style: ButtonStyle(side: WidgetStateProperty.resolveWith((s) => _pressed.padded.value && s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 3) : null)).merge(FilledButtonTheme.of(context).style)),
                      child: ColoredBox(
                      color: Colors.black45,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 16,
                        children: [
                          Text(_over ? title : _play == null ? tr('Pause') : tr('Leave?'), style: arenaStyle, textAlign: TextAlign.center),
                          if (below != null) Text(below, style: arenaStyle.copyWith(fontSize: 18), textAlign: TextAlign.center),
                          Wrap(spacing: 12, children: [
                            if (_over) ...widget.more,
                            if (!_over)
                              FilledButton(autofocus: true, onPressed: () => _pause(false), child: Text(tr('Continue')))
                            else if (widget.onAgain case final again?)
                              FilledButton(autofocus: true, onPressed: again, child: Text(tr('Play again'))),
                            if (!_over)
                              if (_live case final live?) FilledButton.tonal(onPressed: live.goAway, child: Text(tr('Back to chats'))),
                            FilledButton.tonal(onPressed: widget.onEnd, child: Text(_play == null ? (_over ? widget.after : null) ?? tr('Stop') : _over ? tr('Back to the room') : tr('Leave'))),
                          ]),
                        ],
                      ),
                    ))),
                  ),
                if (!_over && !_watches)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 14,
                    child: IgnorePointer(
                      child: ListenableBuilder(
                        listenable: Listenable.merge([_frame, _pressed.padded]),
                        builder: (_, _) => _pressed.padded.value && (_paused || _count > 0) ? PadLegend(widget.buttons(_game), signs: _controller.signs) : const SizedBox(),
                      ),
                    ),
                  ),
              ],
            );
          }),
        ),
      ),
    );
  }
}
