import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:video_player/video_player.dart';

import '../chat/client.dart';
import '../computer.dart';
import '../words/tr.dart';
import 'picture_editor.dart';
import 'trim_bar.dart';

/// Shows the files that wait to go to [chat] large, to change them and write
/// something with them. [note] is said there. True when they are to be sent now.
Future<bool> lookOver(BuildContext context, ChatClient client, String chat, {Attachment? first, String? note}) async =>
    await Navigator.of(context).push(MaterialPageRoute<bool>(
        fullscreenDialog: true, builder: (_) => _LookOver(client, chat, first: first, note: note))) ??
    false;

class _LookOver extends StatefulWidget {
  const _LookOver(this.client, this.chat, {this.first, this.note});
  final String? note;
  final ChatClient client;
  final String chat;
  final Attachment? first;

  @override
  State<_LookOver> createState() => _LookOverState();
}

class _LookOverState extends State<_LookOver> {
  late List<Attachment> _files = [...widget.client.attached(widget.chat)];
  late int _at = widget.first == null ? 0 : _files.indexOf(widget.first!).clamp(0, _files.length);
  late final _pages = PageController(initialPage: _at);
  late final _text = TextEditingController(text: widget.client.drafts[widget.chat]);
  bool _drawing = false;

  /// Of this page: what the chat's own says is behind it.
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  void _say(String what) => _messenger.currentState?.showSnackBar(SnackBar(
      content: Text(what), duration: const Duration(seconds: 8), behavior: SnackBarBehavior.floating, margin: const EdgeInsets.fromLTRB(12, 0, 12, 80)));

  Attachment? get _file => _files.elementAtOrNull(_at);

  @override
  void initState() {
    super.initState();
    widget.client.addListener(_changed);
    if (widget.note case final note?) WidgetsBinding.instance.addPostFrameCallback((_) => _say(note));
    _text.addListener(() => widget.client.drafts[widget.chat] = _text.text);
  }

  @override
  void dispose() {
    widget.client.removeListener(_changed);
    _pages.dispose();
    _text.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final files = [...widget.client.attached(widget.chat)];
    setState(() {
      _files = files;
      if (files.isNotEmpty) _at = _at.clamp(0, files.length - 1);
    });
  }

  void _remove(Attachment f) {
    widget.client.detach(widget.chat, f);
    if (_files.isEmpty) Navigator.pop(context, false);
  }

  void _go(int to) {
    if (to < 0 || to >= _files.length) return;
    unawaited(_pages.animateToPage(to, duration: const Duration(milliseconds: 200), curve: Curves.easeOut));
  }

  /// Has [how] make another picture of it.
  Future<void> _change(Attachment f, Future<Uint8List?> Function({required bool png}) how) async {
    if (_drawing) return;
    _drawing = true;
    try {
      final png = f.mime == 'image/png';
      final made = await how(png: png);
      if (made == null) return;
      widget.client.replace(widget.chat, f,
          Attachment(name: '${p.basenameWithoutExtension(f.name)}.${png ? 'png' : 'jpg'}', bytes: made, mime: png ? 'image/png' : 'image/jpeg'));
    } on Exception {
      _say(tr('Can\'t open {0}.', [f.name]));
    } finally {
      _drawing = false;
    }
  }

  void _send() => Navigator.pop(context, true);

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (!onComputer ||
        e is! KeyDownEvent ||
        e.logicalKey != LogicalKeyboardKey.enter ||
        HardwareKeyboard.instance.isShiftPressed ||
        _text.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    _send();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final f = _file;
    final video = f?.video;
    return DarkPage(
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context, false)},
        child: ScaffoldMessenger(
          key: _messenger,
          child: Scaffold(
          appBar: AppBar(
            leading: const CloseButton(),
            actions: [
              IconButtonTheme(
                // All of them fit on a narrow phone too.
                data: IconButtonThemeData(style: IconButton.styleFrom(visualDensity: MediaQuery.sizeOf(context).width < 360 ? VisualDensity.compact : null)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (f != null && f.isPicture && f.mime != 'image/gif') // It would stand still.
                      for (final tool in EditTool.values) ...[
                        IconButton(
                          onPressed: () => _change(f, ({required png}) => editPicture(context, f.bytes, png: png, tool: tool)),
                          tooltip: tool.label,
                          icon: Icon(tool.icon),
                        ),
                        if (tool == EditTool.crop)
                          IconButton(onPressed: () => _change(f, ({required png}) => turnPicture(f.bytes, png: png)), tooltip: tr('Rotate'), icon: const Icon(turnIcon)),
                      ],
                    if (f != null && video != null)
                      IconButton(
                        onPressed: () => widget.client.trim(widget.chat, f, part: video.part, mute: !video.mute),
                        tooltip: video.mute ? tr('Turn the sound on') : tr('Turn the sound off'),
                        icon: Icon(video.mute ? Icons.volume_off : Icons.volume_up),
                      ),
                    if (f != null && _files.length > 1)
                      IconButton(onPressed: () => _remove(f), tooltip: tr('Remove {0}', [f.name]), icon: const Icon(Icons.delete_outline)),
                  ],
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: PageView.builder(
                    controller: _pages,
                    itemCount: _files.length,
                    onPageChanged: (i) => setState(() => _at = i),
                    itemBuilder: (_, i) {
                      final f = _files[i];
                      if (f.video != null) {
                        return _VideoPage(
                          f,
                          key: ObjectKey(f),
                          shown: i == _at,
                          mute: f.video!.mute,
                          onPart: (part) => widget.client.trim(widget.chat, f, part: part, mute: f.video!.mute),
                        );
                      }
                      final name = _Name(f);
                      return f.isPicture
                          ? Center(child: Image.memory(f.bytes, semanticLabel: f.name, gaplessPlayback: true, errorBuilder: (_, _, _) => name))
                          : name;
                    },
                  ),
                ),
                if (_files.length > 1)
                  SizedBox(
                    height: 64,
                    child: Center(
                      child: ListView.separated(
                        shrinkWrap: true,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        itemCount: _files.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 6),
                        itemBuilder: (_, i) => Semantics(
                          button: true,
                          selected: i == _at,
                          label: _files[i].name,
                          child: GestureDetector(
                            onTap: () => _go(i),
                            child: Container(
                              width: 52,
                              foregroundDecoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: i == _at ? Colors.white : Colors.transparent, width: 2),
                              ),
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: Colors.white12),
                              child: AttachmentThumb(_files[i]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Focus(
                          onKeyEvent: _onKey,
                          child: TextField(
                            controller: _text,
                            autofocus: onComputer,
                            minLines: 1,
                            maxLines: 4,
                            textCapitalization: TextCapitalization.sentences,
                            keyboardType: TextInputType.multiline,
                            decoration: InputDecoration(
                              hintText: tr('Add a caption'),
                              isDense: true,
                              filled: true,
                              fillColor: Colors.white12,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton.filled(onPressed: _files.isEmpty ? null : _send, tooltip: tr('Send'), icon: const Icon(Icons.arrow_upward)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }
}

/// A waiting file, small. Fills its place.
class AttachmentThumb extends StatelessWidget {
  const AttachmentThumb(this.file, {super.key});
  final Attachment file;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(file.isVideo ? Icons.videocam_outlined : Icons.insert_drive_file_outlined, size: 22);
    if (file.isPicture) {
      return Image.memory(file.bytes, cacheHeight: 192, fit: BoxFit.cover, excludeFromSemantics: true, gaplessPlayback: true, errorBuilder: (_, _, _) => icon);
    }
    if (file.video == null) return icon;
    return FutureBuilder(
      future: file.video!.frames,
      builder: (_, frames) => Stack(
        fit: StackFit.expand,
        children: [
          if (frames.data?.firstOrNull case final first?) Image.memory(first, fit: BoxFit.cover, excludeFromSemantics: true, errorBuilder: (_, _, _) => const SizedBox()),
          Icon(Icons.play_arrow, color: Colors.white, shadows: const [Shadow(blurRadius: 6)]),
        ],
      ),
    );
  }
}

class _Name extends StatelessWidget {
  const _Name(this.file);
  final Attachment file;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [const Icon(Icons.insert_drive_file_outlined, size: 56), Text(file.name, textAlign: TextAlign.center)],
          ),
        ),
      );
}

class _VideoPage extends StatefulWidget {
  const _VideoPage(this.file, {super.key, required this.shown, required this.mute, required this.onPart});
  final Attachment file;

  /// Not one that is only swiped by.
  final bool shown;
  final bool mute;
  final ValueChanged<({Duration start, Duration end})?> onPart;

  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  late final _video = widget.file.video!;
  late final _player = VideoPlayerController.file(File(_video.file.path));
  List<Uint8List> _frames = const [];
  RangeValues _part = const RangeValues(0, 0);
  bool _ready = false, _broken = false, _playing = false;
  double get _all => _player.value.duration.inMilliseconds.toDouble();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_video.frames.then((f) {
      if (mounted) setState(() => _frames = f);
    }));
  }

  Future<void> _load() async {
    try {
      await _player.initialize();
      if (!mounted) return;
      await _player.setVolume(widget.mute ? 0 : 1);
      if (!mounted) return;
      _player.addListener(_changed);
      setState(() {
        final part = _video.part;
        _part = part == null ? RangeValues(0, _all) : RangeValues(part.start.inMilliseconds.toDouble(), part.end.inMilliseconds.toDouble());
        _ready = true;
      });
      if (_part.start > 0) await _player.seekTo(_video.part!.start);
    } on Exception {
      if (mounted) setState(() => _broken = true);
    }
  }

  @override
  void didUpdateWidget(_VideoPage old) {
    super.didUpdateWidget(old);
    if (!_ready) return;
    if (widget.mute != old.mute) unawaited(_player.setVolume(widget.mute ? 0 : 1));
    if (!widget.shown && _playing) unawaited(_player.pause());
  }

  @override
  void dispose() {
    _player.removeListener(_changed);
    unawaited(_player.dispose());
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final v = _player.value;
    if (v.isPlaying && v.position.inMilliseconds >= _part.end) {
      unawaited(_player.pause());
      unawaited(_player.seekTo(Duration(milliseconds: _part.start.round())));
    }
    if (v.isPlaying != _playing) setState(() => _playing = v.isPlaying);
  }

  Future<void> _toggle() async {
    if (_player.value.isPlaying) return _player.pause();
    final at = _player.value.position.inMilliseconds;
    if (at < _part.start || at >= _part.end - 60) await _player.seekTo(Duration(milliseconds: _part.start.round()));
    await _player.play();
  }

  void _cut(RangeValues to) {
    setState(() => _part = to);
    widget.onPart(to.start <= 0 && to.end >= _all
        ? null
        : (start: Duration(milliseconds: to.start.round()), end: Duration(milliseconds: to.end.round())));
  }

  @override
  Widget build(BuildContext context) {
    if (_broken) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(tr('This device can\'t play this video, so you can\'t trim it here.'), textAlign: TextAlign.center),
        ),
      );
    }
    if (!_ready) return const Center(child: CircularProgressIndicator());
    return Column(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            label: _playing ? tr('Pause') : tr('Play'),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggle,
              child: Center(
                child: AspectRatio(
                  aspectRatio: _player.value.aspectRatio,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      VideoPlayer(_player),
                      if (!_playing)
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                            child: const Icon(Icons.play_arrow, size: 40, color: Colors.white),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        TrimBar(player: _player, frames: _frames, part: _part, onPart: _cut),
        Text(tr('{0} to {1} ({2})', [trimTime(_part.start), trimTime(_part.end), trimTime(_part.end - _part.start)])),
        const SizedBox(height: 4),
      ],
    );
  }
}
