import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../files/plain.dart';
import '../omemo/files.dart';
import '../voice/voice.dart';
import 'sealed_file.dart';
import '../words/tr.dart';

/// Puts a decrypted video where the player can read it.
final plainFileProvider = Provider<Future<File> Function(Uint8List bytes, String name)>((_) => plainFile);

/// A video in a chat. It is fetched when it is tapped: it can be large.
class VideoTile extends ConsumerWidget {
  const VideoTile(this.url, {super.key});
  final String url;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Semantics(
          button: true,
          label: tr('Play the video'),
          excludeSemantics: true,
          child: Material(
            color: Colors.black87,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () {
                unawaited(ref.read(playingProvider.notifier).stop());
                Navigator.of(context).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => VideoScreen(url)));
              },
              child: SizedBox(
                width: 220,
                height: 130,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.play_circle_outline, size: 48, color: Colors.white),
                    SizedBox(height: 4),
                    Text(tr('Video'), style: TextStyle(color: Colors.white)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class VideoScreen extends ConsumerStatefulWidget {
  const VideoScreen(this.url, {super.key});
  final String url;

  @override
  ConsumerState<VideoScreen> createState() => _VideoScreenState();
}

class _VideoScreenState extends ConsumerState<VideoScreen> {
  Uint8List? _bytes;
  File? _file;
  VideoPlayerController? _player;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final bytes = _bytes ??= await ref.read(soundFetcherProvider)(widget.url);
      if (!mounted) return;
      final file = await ref.read(plainFileProvider)(bytes, Uri.parse(widget.url).path);
      if (!mounted) return file.delete().ignore();
      _file = file;
      final player = _player = VideoPlayerController.file(file);
      await player.initialize();
      if (!mounted) return;
      player.addListener(_changed);
      setState(() => _ready = true);
      await player.play();
    } on SealedFileError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Exception {
      if (mounted) setState(() => _error = tr('This device can\'t play it. You can open it in another app.'));
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    final (player, file) = (_player, _file);
    player?.removeListener(_changed);
    unawaited(() async {
      await player?.dispose();
      file?.delete().ignore();
    }());
    super.dispose();
  }

  void _toggle() {
    final player = _player!;
    unawaited(player.value.isPlaying ? player.pause() : player.play());
  }

  @override
  Widget build(BuildContext context) {
    final value = _ready ? _player!.value : null;
    final bytes = _bytes;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          Builder(
            builder: (context) => IconButton(
              onPressed: bytes == null ? null : () => shareFile(context, Uri.parse(widget.url).pathSegments.last, bytes),
              tooltip: tr('Save or share'),
              icon: const Icon(Icons.ios_share),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: _error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 12,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                    ),
                    if (bytes == null) FilledButton(onPressed: _load, child: Text(tr('Try again'))),
                  ],
                ),
              )
            : value == null
                ? Center(child: CircularProgressIndicator(semanticsLabel: tr('Fetching the video')))
                : Column(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: _toggle,
                          child: Center(child: AspectRatio(aspectRatio: value.aspectRatio, child: VideoPlayer(_player!))),
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            onPressed: _toggle,
                            color: Colors.white,
                            tooltip: value.isPlaying ? tr('Pause') : tr('Play'),
                            icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                          ),
                          Expanded(
                            child: Slider(
                              max: value.duration.inMilliseconds <= 0 ? 1 : value.duration.inMilliseconds.toDouble(),
                              value: value.position.inMilliseconds.clamp(0, value.duration.inMilliseconds <= 0 ? 1 : value.duration.inMilliseconds).toDouble(),
                              semanticFormatterCallback: (v) => clock(Duration(milliseconds: v.round())),
                              onChanged: (v) => _player!.seekTo(Duration(milliseconds: v.round())),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(right: 16),
                            child: Text('${clock(value.position)} / ${clock(value.duration)}', style: const TextStyle(color: Colors.white)),
                          ),
                        ],
                      ),
                    ],
                  ),
      ),
    );
  }
}
