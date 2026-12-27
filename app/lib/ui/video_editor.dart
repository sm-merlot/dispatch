import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../files/shrink.dart';
import '../words/tr.dart';

/// Lets the user cut the video in [file] and take its sound away. The new one,
/// or null when they changed nothing.
Future<Uint8List?> editVideo(BuildContext context, File file) => Navigator.of(context)
    .push(MaterialPageRoute<Uint8List>(fullscreenDialog: true, builder: (_) => _VideoEditor(file)));

class _VideoEditor extends StatefulWidget {
  const _VideoEditor(this.file);
  final File file;

  @override
  State<_VideoEditor> createState() => _VideoEditorState();
}

class _VideoEditorState extends State<_VideoEditor> {
  late final _player = VideoPlayerController.file(widget.file);
  String? _error;
  bool _ready = false;
  bool _busy = false;
  bool _mute = false;

  /// In milliseconds.
  RangeValues _part = const RangeValues(0, 0);
  double get _all => _player.value.duration.inMilliseconds.toDouble();

  /// No shorter than this.
  static const _least = 500.0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await _player.initialize();
      if (!mounted) return;
      _player.addListener(_changed);
      setState(() {
        _part = RangeValues(0, _all);
        _ready = true;
      });
    } on Exception {
      if (mounted) setState(() => _error = tr('This device can\'t play this video, so you can\'t trim it here.'));
    }
  }

  void _changed() {
    if (!mounted) return;
    final v = _player.value;
    if (v.isPlaying && v.position.inMilliseconds >= _part.end) {
      unawaited(_player.pause());
      unawaited(_seek(_part.start));
    }
    setState(() {});
  }

  Future<void> _seek(double ms) => _player.seekTo(Duration(milliseconds: ms.round()));

  void _cut(RangeValues to) {
    if (to.end - to.start < min(_least, _all)) return;
    // Shows where the end that moves is now.
    unawaited(_seek(to.start != _part.start ? to.start : to.end));
    setState(() => _part = to);
  }

  Future<void> _toggle() async {
    if (_player.value.isPlaying) return _player.pause();
    final at = _player.value.position.inMilliseconds;
    if (at < _part.start || at >= _part.end - 50) await _seek(_part.start);
    await _player.play();
  }

  Future<void> _done() async {
    if (!_mute && _part.start == 0 && _part.end == _all) return Navigator.pop(context);
    setState(() => _busy = true);
    await _player.pause();
    final made = await cutVideo(widget.file.path,
        start: Duration(milliseconds: _part.start.round()), end: Duration(milliseconds: _part.end.round()), mute: _mute);
    if (!mounted) return;
    if (made != null) return Navigator.pop(context, made);
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('That didn\'t work. The video wasn\'t changed.'))));
  }

  @override
  void dispose() {
    _player.removeListener(_changed);
    unawaited(_player.dispose());
    super.dispose();
  }

  static String _time(double ms) {
    final s = ms / 1000;
    return '${s ~/ 60}:${(s % 60).toStringAsFixed(1).padLeft(4, '0')}';
  }

  @override
  Widget build(BuildContext context) => Theme(
        data: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Theme.of(context).colorScheme.primary, brightness: Brightness.dark)
              .copyWith(surface: Colors.black),
        ),
        child: PopScope(
          canPop: !_busy,
          child: Scaffold(
            appBar: AppBar(
              leading: const CloseButton(),
              actions: [
                TextButton(onPressed: _ready && !_busy ? _done : null, child: Text(_busy ? tr('One moment…') : tr('Done'))),
                const SizedBox(width: 8),
              ],
            ),
            body: SafeArea(
              child: _error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
                  : !_ready
                      ? const Center(child: CircularProgressIndicator())
                      : AbsorbPointer(
                          absorbing: _busy,
                          child: Column(
                            children: [
                              Expanded(
                                child: Center(
                                  child: AspectRatio(aspectRatio: _player.value.aspectRatio, child: VideoPlayer(_player)),
                                ),
                              ),
                              if (_busy) const LinearProgressIndicator(),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                                child: Row(
                                  children: [
                                    IconButton(
                                      onPressed: _toggle,
                                      tooltip: _player.value.isPlaying ? tr('Pause') : tr('Play'),
                                      icon: Icon(_player.value.isPlaying ? Icons.pause : Icons.play_arrow),
                                    ),
                                    Expanded(
                                      child: RangeSlider(
                                        values: _part,
                                        max: _all,
                                        semanticFormatterCallback: _time,
                                        onChanged: _cut,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(tr('{0} to {1} ({2})', [_time(_part.start), _time(_part.end), _time(_part.end - _part.start)])),
                              SwitchListTile(
                                title: Text(tr('Sound')),
                                value: !_mute,
                                onChanged: (on) {
                                  setState(() => _mute = !on);
                                  unawaited(_player.setVolume(on ? 1 : 0));
                                },
                              ),
                            ],
                          ),
                        ),
            ),
          ),
        ),
      );
}
