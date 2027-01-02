import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../calls/calls.dart';
import '../calls/media.dart';
import '../calls/system.dart';
import '../chat/client.dart';
import '../chat/state.dart';
import '../chat/store.dart';
import '../sound/sounds.dart';
import '../voice/voice.dart' show clock;
import 'voice_view.dart' show RecordingBar;
import 'fast/live.dart';
import 'games/call_games.dart';
import 'games/game_panel.dart' show openGameProvider;
import 'group_call_view.dart';
import 'session_icon.dart';
import '../words/tr.dart';

const _green = Color(0xFF2E9E5B);
const _red = Color(0xFFD93A3A);

/// Shows a call over the whole app, whatever is open. Made small, it is a bar
/// above the app. This is outside of the navigator: no tooltips or dialogs.
class CallCover extends ConsumerStatefulWidget {
  const CallCover({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<CallCover> createState() => _CallCoverState();
}

class _CallCoverState extends ConsumerState<CallCover> {
  /// The call that was made small.
  String? _small;

  /// The call that Android was told covers the app.
  String? _covered;

  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // A computer's camera goes on when the window can't be seen.
    void hidden(bool on) {
      if (_phone) ref.read(callsProvider)?.hidden(on);
    }

    // A game with turns is over for the call once it is closed. A rematch goes on.
    ref.listenManual(openGameProvider, (before, now) {
      final calls = ref.read(callsProvider);
      if (calls == null || before == null || before.id == now?.id || !calls.playsNow(before.id)) return;
      if (now != null && now.chat == before.chat) calls.plays(now.id, true);
      calls.plays(before.id, false);
    });
    _life = AppLifecycleListener(onHide: () => hidden(true), onShow: () => hidden(false));
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final calls = ref.watch(callsProvider);
    final client = ref.watch(chatProvider);
    if (calls == null || client == null) return _around(null, null);
    final floating = ref.watch(callSystemProvider).floating;
    final several = (ref.watch(accountsProvider).value?.length ?? 0) > 1;
    return ListenableBuilder(
      listenable: Listenable.merge([calls, client, floating]),
      builder: (context, _) {
        final call = calls.call;
        sounds.calling = calls.busy;
        // Not the chats, while the small window goes.
        if (floating.value) return _around(null, call == null ? const ColoredBox(color: Colors.black) : _Floating(call, calls: calls, client: client));
        if (call == null) return _around(null, null);
        final small = _small == call.id && !call.isOver && !call.locked;
        if (call.locked && _covered != call.id) {
          _covered = call.id;
          final system = ref.read(callSystemProvider);
          // Once it can be seen.
          WidgetsBinding.instance.addPostFrameCallback((_) => WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(system.covered())));
          WidgetsBinding.instance.scheduleFrame();
        }
        final asked = askedIn(calls, client, call);
        final ask = asked == null ? null : AskedCard(asked, onPlay: () {
          setState(() => _small = call.id);
          joinAsked(ref, calls, client, call, asked);
        }, onNo: () => calls.notNow(asked.id));
        if (small && call.group != null) {
          // Only who is in the corner of a game can be seen.
          final front = calls.inGame && call.theirCamera ? call.group!.front?.by : null;
          scheduleMicrotask(() => calls.sees({for (final by in call.group!.people.keys) by: by == front ? Shown.corner : Shown.hidden}));
        }
        return _around(
          small ? _CallBar(call, name: _nameOf(client, call), onOpen: () => setState(() => _small = null), below: ask) : null,
          small ? null : _CallScreen(call, calls: calls, client: client, several: several, onSmaller: () => setState(() => _small = call.id), onPlay: () => _play(calls, client, call), ask: ask),
          over: small && calls.inGame && call.theirCamera ? _Corner(onOpen: () => setState(() => _small = null), child: calls.picture(mine: false, whole: call.theirScreen)) : null,
        );
      },
    );
  }

  /// The call goes on in small, and comes back when no game was chosen.
  Future<void> _play(Calls calls, ChatClient client, Call call) async {
    setState(() => _small = call.id);
    // The game may be behind the chats.
    if (calls.inGame) return ref.read(liveGameProvider).back();
    if (!await playInCall(ref, calls, client, call) && mounted && _small == call.id) setState(() => _small = null);
  }

  /// The app keeps its place in the tree, or it would start anew.
  Widget _around(Widget? bar, Widget? cover, {Widget? over}) => Stack(
        children: [
          Column(
            children: [
              ?bar,
              Expanded(
                key: const ValueKey('app'),
                child: MediaQuery.removePadding(
                  context: context,
                  // The bar has taken it.
                  removeTop: bar != null,
                  // Its pages hide what was painted before them from screen
                  // readers: not the bar.
                  child: Semantics(
                    container: true,
                    child: ExcludeSemantics(
                      excluding: cover != null,
                      child: ExcludeFocus(excluding: cover != null, child: widget.child),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (over != null) Positioned.fill(child: over),
          if (cover != null) Positioned.fill(child: cover),
        ],
      );
}

/// Their picture over a game: to be moved where it isn't in the way.
class _Corner extends StatefulWidget {
  const _Corner({required this.onOpen, required this.child});
  final VoidCallback onOpen;
  final Widget child;

  @override
  State<_Corner> createState() => _CornerState();
}

class _CornerState extends State<_Corner> {
  /// From one edge to the other, so that it stays inside when the phone turns.
  Alignment _at = const Alignment(-1, -0.6);

  @override
  Widget build(BuildContext context) => SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final width = math.min(box.biggest.shortestSide * 0.24, 150.0), size = Size(width, width * 4 / 3);
            return Align(
              alignment: _at,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: GestureDetector(
                  onTap: widget.onOpen,
                  onPanUpdate: (d) => setState(() => _at = Alignment(
                        (_at.x + d.delta.dx * 2 / (box.maxWidth - size.width - 16)).clamp(-1.0, 1.0),
                        (_at.y + d.delta.dy * 2 / (box.maxHeight - size.height - 16)).clamp(-1.0, 1.0),
                      )),
                  child: ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox.fromSize(size: size, child: ColoredBox(color: Colors.black, child: widget.child))),
                ),
              ),
            );
          },
        ),
      );
}

bool get _phone => defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android;

String _nameOf(ChatClient client, Call call) =>
    call.chat == client.account ? tr('Your other device') : client.person(call.chat)?.title ?? call.chat;

String _words(Call call, bool toSelf) => switch (call.phase) {
      CallPhase.calling => call.rings ? tr('Ringing…') : tr('Calling…'),
      CallPhase.ringing => toSelf ? tr('Calling this device') : call.video ? tr('Incoming video call') : tr('Incoming call'),
      CallPhase.connecting || CallPhase.arriving => tr('Connecting…'),
      CallPhase.talking when call.interrupted => tr('Reconnecting…'),
      CallPhase.talking => clock(DateTime.now().difference(call.since!)),
      CallPhase.over => call.why ?? '',
    };

/// Builds again every second, for how long the call lasts.
class _Ticking extends StatefulWidget {
  const _Ticking(this.builder);
  final WidgetBuilder builder;

  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking> {
  late final _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

class _CallBar extends StatelessWidget {
  const _CallBar(this.call, {required this.name, required this.onOpen, this.below});
  final Call call;
  final String name;
  final VoidCallback onOpen;
  final Widget? below;

  @override
  Widget build(BuildContext context) => Material(
        color: _green,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: onOpen,
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(
                    spacing: 8,
                    children: [
                      Icon(call.muted ? Icons.mic_off : call.camera || call.theirCamera ? Icons.videocam : Icons.call, size: 18, color: Colors.white),
                      Expanded(
                        child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                      ),
                      _Ticking((_) => Text(_words(call, false), style: const TextStyle(color: Colors.white))),
                    ],
                  ),
                ),
              ),
            ),
            ?below,
          ],
        ),
      );
}

/// The call in a small window over other apps. Its buttons are Android's.
class _Floating extends StatelessWidget {
  const _Floating(this.call, {required this.calls, required this.client});
  final Call call;
  final Calls calls;
  final ChatClient client;

  @override
  Widget build(BuildContext context) {
    if (!call.isOver && (call.theirCamera || call.camera && !call.shows)) {
      return ColoredBox(color: Colors.black, child: calls.picture(mine: !call.theirCamera, whole: call.theirScreen));
    }
    return Material(
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                PersonIcon(client.person(call.chat) ?? Contact(address: call.chat), client: client, size: 64),
                Text(_nameOf(client, call)),
                _Ticking((_) => Text(_words(call, call.chat == client.account))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CallScreen extends StatefulWidget {
  const _CallScreen(this.call, {required this.calls, required this.client, required this.several, required this.onSmaller, required this.onPlay, this.ask});
  final VoidCallback onPlay;

  /// A game that they ask for.
  final Widget? ask;

  /// There are several accounts: it says which one is called.
  final bool several;
  final Call call;
  final Calls calls;
  final ChatClient client;
  final VoidCallback onSmaller;

  @override
  State<_CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<_CallScreen> {
  /// Only their picture, without the buttons.
  bool _bare = false;

  /// The devices are shown, to choose from.
  bool _choosing = false;

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          Positioned.fill(child: _call(context)),
          if (_screens case final screens? when !widget.call.isOver)
            Positioned.fill(child: _Screens(screens, calls: widget.calls, onDone: () => setState(() => _screens = null))),
          if (_choosing && !widget.call.isOver)
            Positioned.fill(child: _Devices(widget.call, calls: widget.calls, onDone: () => setState(() => _choosing = false))),
        ],
      );

  /// Those to choose from, on a computer.
  List<Screen>? _screens;

  Future<void> _show() async {
    if (_phone) return widget.calls.show(null);
    final screens = await widget.calls.screens();
    if (mounted && screens != null) setState(() => _screens = screens);
  }

  Widget _call(BuildContext context) {
    final call = widget.call, calls = widget.calls;
    if (call.group != null && (call.phase == CallPhase.talking || call.phase == CallPhase.connecting)) return _group(context);
    final theirs = call.phase == CallPhase.talking && call.theirCamera;
    // To check how one looks before they pick up.
    final own = call.camera && (call.phase == CallPhase.calling || call.phase == CallPhase.connecting);
    if (!theirs && !own) {
      return Stack(
        children: [
          Positioned.fill(child: _panel(context, picture: false)),
          if (call.camera && !call.shows && call.phase == CallPhase.talking) _ownPicture(calls),
        ],
      );
    }
    final bare = _bare && theirs;
    return Theme(
      data: ThemeData(brightness: Brightness.dark, fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily),
      child: Builder(
        builder: (context) => ColoredBox(
          color: Colors.black,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _bare = !_bare),
                  // Small print on a screen can be brought closer.
                  child: theirs && call.theirScreen
                      ? InteractiveViewer(maxScale: 6, child: calls.picture(mine: false, whole: true))
                      : calls.picture(mine: !theirs),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: bare,
                  child: AnimatedOpacity(opacity: bare ? 0 : 1, duration: const Duration(milliseconds: 200), child: _panel(context, picture: true)),
                ),
              ),
              if (theirs && call.camera && !call.shows) _ownPicture(calls),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ownPicture(Calls calls) => SafeArea(
        child: Align(
          alignment: AlignmentDirectional.topEnd,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 108,
                height: 152,
                child: Material(
                  color: Colors.black,
                  child: Stack(
                    children: [
                      Positioned.fill(child: calls.picture(mine: true)),
                      if (_phone)
                        Align(
                          alignment: Alignment.bottomRight,
                          child: IconButton(
                            onPressed: calls.flip,
                            icon: Icon(Icons.cameraswitch, color: Colors.white, semanticLabel: tr('Other camera'), shadows: [Shadow(blurRadius: 6)]),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  /// Who it is with, and the buttons: over a [picture], or on their own.
  Widget _panel(BuildContext context, {required bool picture}) {
    final theme = Theme.of(context);
    final call = widget.call, calls = widget.calls, client = widget.client, onSmaller = widget.onSmaller;
    final toSelf = call.chat == client.account;
    // To be read on any picture.
    final shadows = picture ? const [Shadow(blurRadius: 8)] : null;
    final short = !picture && MediaQuery.sizeOf(context).height < 480;
    final who = [
      if (!picture) _Rings(
        on: call.phase == CallPhase.ringing || call.phase == CallPhase.calling,
        child: PersonIcon(client.person(call.chat) ?? Contact(address: call.chat), client: client, size: short ? 72 : 128),
      ),
      if (!picture) SizedBox(height: short ? 8 : 28),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Text(_nameOf(client, call), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: (picture ? theme.textTheme.titleLarge : theme.textTheme.headlineMedium)?.copyWith(shadows: shadows)),
      ),
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: _Ticking((_) => Text(_words(call, toSelf), textAlign: TextAlign.center, style: theme.textTheme.titleMedium?.copyWith(color: picture ? null : theme.colorScheme.onSurfaceVariant, shadows: shadows))),
      ),
      if (widget.several && (call.phase == CallPhase.ringing || call.phase == CallPhase.arriving))
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 4, 32, 0),
          child: Text(client.account, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(shadows: shadows)),
        ),
      if (call.shows && !call.isOver)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(tr('You\'re sharing your screen'), style: theme.textTheme.bodyMedium?.copyWith(shadows: shadows)),
        ),
      if (call.problem case final problem? when !call.isOver)
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 12, 32, 0),
          child: Text(problem, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(shadows: shadows)),
        ),
    ];
    return Material(
      type: picture ? MaterialType.transparency : MaterialType.canvas,
      color: picture ? null : theme.colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 56,
              child: call.isOver || call.locked || call.phase == CallPhase.ringing || call.phase == CallPhase.arriving
                  ? null
                  : Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: IconButton(
                        onPressed: onSmaller,
                        icon: Icon(Icons.keyboard_arrow_down, size: 32, shadows: shadows, semanticLabel: tr('Back to chats')),
                      ),
                    ),
            ),
            // On its side, as in a game, a phone has little room.
            if (short) Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: Column(children: who))) else ...[
              if (!picture) const Spacer(),
              ...who,
              const Spacer(flex: 2),
            ],
            ..._foot(call, calls, short: short),
          ],
        ),
      ),
    );
  }

  /// A game to play, and the buttons.
  List<Widget> _foot(Call call, Calls calls, {required bool short}) => [
            if (widget.ask case final ask?)
              ask
            else if (call.phase == CallPhase.talking && call.chat != widget.client.account && !call.locked)
              Padding(
                padding: EdgeInsets.only(bottom: short ? 8 : 16),
                child: FilledButton.tonalIcon(onPressed: widget.onPlay, icon: const Icon(Icons.sports_esports_outlined), label: Text(calls.inGame ? tr('Back to the game') : tr('Play a game'))),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, short ? 12 : 40),
              child: call.leaving
                  ? _Leave(call.chat, client: widget.client, onDone: calls.end)
                  // Large text has to fit too.
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 20,
                        children: switch (call.phase) {
                          CallPhase.over => [
                              _Round(Icons.close, tr('Close'), onPressed: calls.end),
                              if (call.canLeave) _Round(Icons.voicemail, tr('Leave a message'), color: _green, onPressed: calls.leaveMessage),
                            ],
                          CallPhase.arriving => [_Round(Icons.call_end, tr('Decline'), color: _red, onPressed: calls.end)],
                          CallPhase.ringing => [
                              _Round(Icons.call_end, tr('Decline'), color: _red, onPressed: calls.end),
                              if (!call.video) const SizedBox(width: 48),
                              _Round(Icons.call, tr('Answer'), color: _green, onPressed: calls.pickUp),
                              if (call.video) _Round(Icons.videocam, tr('Video'), color: _green, onPressed: () => calls.pickUp(video: true)),
                            ],
                          _ => [
                              _Round(call.muted ? Icons.mic_off : Icons.mic, tr('Mute'), on: call.muted, onPressed: calls.toggleMute),
                              if (call.canVideo) _Round(Icons.videocam, tr('Camera'), on: call.camera && !call.shows, onPressed: calls.toggleCamera),
                              if (call.canVideo && Calls.canShow && call.phase == CallPhase.talking)
                                _Round(Icons.screen_share, tr('Screen'), on: call.shows, onPressed: call.shows ? calls.stopShowing : _show),
                              if (_phone && call.devices.any((d) => d.place == SoundPlace.headset))
                                _Round(_iconOf(calls.inUse(DeviceKind.output)), tr('Sound'), onPressed: () => setState(() => _choosing = true))
                              else if (_phone)
                                _Round(Icons.volume_up, tr('Speaker'), on: call.speaker, onPressed: calls.toggleSpeaker)
                              else if (call.devices.isNotEmpty)
                                _Round(Icons.settings_voice, tr('Devices'), onPressed: () => setState(() => _choosing = true)),
                              _Round(Icons.call_end, tr('Hang up'), color: _red, onPressed: calls.end),
                            ],
                        },
                      ),
                    ),
            ),
      ];

  /// One large in a group, with the others small, or all alike. Null: as it
  /// fits what there is to see.
  bool? _large;

  Widget _group(BuildContext context) {
    final call = widget.call, calls = widget.calls, group = call.group!;
    final large = group.people.isNotEmpty && (_large ?? group.people.values.any((f) => f.screen));
    final short = MediaQuery.sizeOf(context).height < 480;
    return Theme(
      data: ThemeData(brightness: Brightness.dark, fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily),
      child: Builder(
        builder: (context) => Material(
          color: Colors.black,
          child: SafeArea(
            child: Column(
              children: [
                SizedBox(
                  height: short ? 44 : 56,
                  child: Row(
                    children: [
                      IconButton(onPressed: widget.onSmaller, icon: Icon(Icons.keyboard_arrow_down, size: 32, semanticLabel: tr('Back to chats'))),
                      Expanded(
                        child: _Ticking((_) => Text('${_nameOf(widget.client, call)} · ${_words(call, false)}', textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
                      ),
                      if (call.camera && !call.shows && _phone) IconButton(onPressed: calls.flip, icon: Icon(Icons.cameraswitch, semanticLabel: tr('Other camera'))),
                      IconButton(
                        onPressed: group.people.isEmpty ? null : () => setState(() => _large = !large),
                        icon: Icon(large ? Icons.grid_view : Icons.picture_in_picture_alt, semanticLabel: large ? tr('Show everyone the same size') : tr('Show who speaks large')),
                      ),
                    ],
                  ),
                ),
                if (call.problem ?? (call.shows ? tr('You\'re sharing your screen') : null) case final words?)
                  Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text(words, textAlign: TextAlign.center)),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: GroupFaces(call, calls: calls, client: widget.client, speaker: large, onLarge: (by) {
                      setState(() => _large = by != null);
                      calls.pin(by);
                    }),
                  ),
                ),
                const SizedBox(height: 12),
                ..._foot(call, calls, short: short),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

IconData _iconOf(CallDevice? device) => switch (device) {
      CallDevice(place: SoundPlace.phone) => Icons.phone_in_talk,
      CallDevice(place: SoundPlace.headset) => Icons.headset,
      CallDevice(kind: DeviceKind.microphone) => Icons.mic,
      CallDevice(kind: DeviceKind.camera) => Icons.videocam,
      _ => Icons.volume_up,
    };

/// What to hear, speak and film with. No sheet of the navigator: the call is
/// outside of that.
class _Devices extends StatelessWidget {
  const _Devices(this.call, {required this.calls, required this.onDone});
  final Call call;
  final Calls calls;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            label: tr('Close'),
            button: true,
            child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onDone, child: const ColoredBox(color: Colors.black54)),
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 480, maxHeight: MediaQuery.sizeOf(context).height * 0.7),
            child: Material(
              color: theme.colorScheme.surfaceContainerHigh,
              clipBehavior: Clip.antiAlias,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              child: SafeArea(
                top: false,
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  children: [
                    for (final (kind, name) in [(DeviceKind.output, tr('Sound')), (DeviceKind.microphone, tr('Microphone')), (DeviceKind.camera, tr('Camera'))])
                      if ([for (final d in call.devices) if (d.kind == kind) d] case final some when some.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                          child: Semantics(
                            header: true,
                            child: Text(name, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
                          ),
                        ),
                        for (final d in some)
                          ListTile(
                            leading: Icon(_iconOf(d)),
                            title: Text(d.label),
                            selected: calls.inUse(kind) == d,
                            trailing: calls.inUse(kind) == d ? const Icon(Icons.check) : null,
                            onTap: () {
                              unawaited(calls.use(d));
                              // A phone has only these.
                              if (_phone) onDone();
                            },
                          ),
                      ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// What to show the other side: a whole screen, or only a window.
class _Screens extends StatelessWidget {
  const _Screens(this.screens, {required this.calls, required this.onDone});
  final List<Screen> screens;
  final Calls calls;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget group(String name, bool window) => SliverMainAxisGroup(slivers: [
          SliverToBoxAdapter(
            child: Semantics(
              header: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(name, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
              ),
            ),
          ),
          SliverGrid.extent(
            maxCrossAxisExtent: 220,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.35,
            children: [
              for (final s in screens)
                if (s.window == window)
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      onDone();
                      unawaited(calls.show(s));
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Column(
                        spacing: 6,
                        children: [
                          Expanded(
                            child: s.image == null || s.image!.isEmpty
                                ? Icon(window ? Icons.web_asset : Icons.desktop_mac_outlined, size: 48, color: theme.colorScheme.outline)
                                : Image.memory(s.image!, gaplessPlayback: true, excludeFromSemantics: true),
                          ),
                          Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ]);

    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: Text(tr('What do you want to share?'), style: theme.textTheme.titleLarge)),
                  IconButton(onPressed: onDone, icon: Icon(Icons.close, semanticLabel: tr('Close'))),
                ],
              ),
              Expanded(
                child: CustomScrollView(slivers: [
                  if (screens.any((s) => !s.window)) group(tr('Screens'), false),
                  if (screens.any((s) => s.window)) group(tr('Windows'), true),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Records a message after the tone, and sends it to the chat.
class _Leave extends ConsumerStatefulWidget {
  const _Leave(this.chat, {required this.client, required this.onDone});
  final String chat;
  final ChatClient client;
  final VoidCallback onDone;

  @override
  ConsumerState<_Leave> createState() => _LeaveState();
}

class _LeaveState extends ConsumerState<_Leave> {
  bool _toned = false;
  String? _words;

  @override
  void initState() {
    super.initState();
    unawaited(_tone());
  }

  Future<void> _tone() async {
    try {
      await ref.read(beepProvider)();
    } catch (_) {
      // Without it, then.
    }
    if (mounted) setState(() => _toned = true);
  }

  Future<void> _done(Uint8List? bytes, {String? problem}) async {
    if (bytes == null || bytes.isEmpty) {
      if (problem == null) return widget.onDone();
      setState(() => _words = problem);
    } else {
      setState(() => _words = tr('Sending…'));
      if (await widget.client.sendVoice(widget.chat, bytes)) return mounted ? widget.onDone() : null;
      if (!mounted) return;
      setState(() => _words = tr('Couldn\'t send it. It\'s waiting in the chat.'));
    }
    await Future<void>.delayed(const Duration(seconds: 4));
    if (mounted) widget.onDone();
  }

  @override
  Widget build(BuildContext context) => switch (_words) {
        final words? => Text(words, textAlign: TextAlign.center),
        _ when !_toned => Text(tr('Speak after the tone…'), textAlign: TextAlign.center),
        // Its buttons have tooltips, and the call is outside of the navigator.
        _ => SizedBox(height: 56, child: Overlay.wrap(child: Material(type: MaterialType.transparency, child: RecordingBar(onDone: _done)))),
      };
}

class _Round extends StatelessWidget {
  const _Round(this.icon, this.label, {required this.onPressed, this.color, this.on = false});
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color? color;

  /// Switched on.
  final bool on;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Semantics(
        toggled: on ? true : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            IconButton.filled(
              onPressed: onPressed,
              iconSize: 32,
              padding: const EdgeInsets.all(18),
              style: IconButton.styleFrom(
                backgroundColor: color ?? (on ? colors.primary : colors.surfaceContainerHighest),
                foregroundColor: color != null ? Colors.white : on ? colors.onPrimary : colors.onSurface,
              ),
              icon: Icon(icon),
            ),
            Text(label),
          ],
        ),
      ),
    );
  }
}

/// Circles that spread from the picture while it rings.
class _Rings extends StatefulWidget {
  const _Rings({required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  State<_Rings> createState() => _RingsState();
}

class _RingsState extends State<_Rings> with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(_Rings old) {
    super.didUpdateWidget(old);
    _follow();
  }

  void _follow() {
    final on = widget.on && !MediaQuery.disableAnimationsOf(context);
    if (on && !_wave.isAnimating) unawaited(_wave.repeat());
    if (!on) _wave.reset();
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _RingsPainter(_wave, Theme.of(context).colorScheme.primary), child: widget.child);
}

class _RingsPainter extends CustomPainter {
  _RingsPainter(this.wave, this.color) : super(repaint: wave);
  final Animation<double> wave;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (wave.value == 0) return;
    for (final offset in const [0.0, 0.5]) {
      final t = (wave.value + offset) % 1;
      canvas.drawCircle(size.center(Offset.zero), size.width / 2 * (1 + 0.6 * t), Paint()..color = color.withValues(alpha: 0.25 * (1 - t)));
    }
  }

  @override
  bool shouldRepaint(_RingsPainter old) => old.color != color;
}
