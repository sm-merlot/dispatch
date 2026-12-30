import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../computer.dart';
import '../voice/voice.dart';
import '../words/tr.dart';
import 'sealed_file.dart' show saveFile;

/// A voice message, or a sound that was sent as a file, in a chat.
class VoiceView extends ConsumerWidget {
  const VoiceView(this.url, {super.key, required this.color});
  final String url;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(playingProvider.select((p) => p?.url == url ? p : null));
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: color.withValues(alpha: 0.8));
    final title = TextStyle(color: color, fontSize: 15);
    final length = now?.length;
    final at = now?.at ?? Duration.zero;
    final time = Text(clock(at > Duration.zero ? at : length ?? Duration.zero), style: small);
    if (soundName(url) case final name?) {
      return SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: title, maxLines: 2, overflow: TextOverflow.ellipsis),
            Row(
              spacing: 8,
              children: [
                _PlayButton(url, now: now, color: color, style: _atEdge(Alignment.centerLeft)),
                Expanded(child: now?.error != null ? Text(now!.error!, style: small) : _Scrubber(now, color: color)),
                if (now?.error == null) time,
                _SaveButton(url, name: name, color: color),
              ],
            ),
          ],
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _PlayButton(url, now: now, color: color),
        Flexible(
          child: now?.error != null
              ? Text(now!.error!, style: small)
              : length == null
                  ? Text(tr('Voice message'), style: title)
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 170), child: _Scrubber(now)),
                        ),
                        time,
                        TextButton(
                          onPressed: ref.read(speedProvider.notifier).next,
                          style: TextButton.styleFrom(
                              foregroundColor: color, minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 4)),
                          child: Text(
                            switch (ref.watch(speedProvider)) { 1.5 => '1.5×', final s => '${s.round()}×' },
                            semanticsLabel: tr('Speed {0}', [ref.watch(speedProvider)]),
                          ),
                        ),
                      ],
                    ),
        ),
      ],
    );
  }
}

/// A button whose icon is in line with the text above and below it.
ButtonStyle _atEdge(Alignment side) =>
    IconButton.styleFrom(padding: EdgeInsets.zero, alignment: side, minimumSize: const Size(36, 44), tapTargetSize: MaterialTapTargetSize.shrinkWrap);

const _busyIcon = SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2));

class _PlayButton extends ConsumerWidget {
  const _PlayButton(this.url, {required this.now, required this.color, this.style});
  final String url;
  final Playing? now;
  final Color color;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (busy, on) = (now?.busy ?? false, now?.on ?? false);
    return IconButton(
      onPressed: busy ? null : () => ref.read(playingProvider.notifier).toggle(url),
      tooltip: on ? tr('Pause') : tr('Play'),
      style: style,
      icon: busy ? _busyIcon : Icon(on ? Icons.pause : Icons.play_arrow, color: color),
    );
  }
}

/// Where in the sound it is. With a [color] it is as wide as there is room,
/// and there before the sound was played.
class _Scrubber extends ConsumerWidget {
  const _Scrubber(this.now, {this.color});
  final Playing? now;
  final Color? color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final length = now?.length;
    final most = (length ?? Duration.zero).inMilliseconds.toDouble();
    final max = most <= 0 ? 1.0 : most;
    return Slider(
      max: max,
      value: (now?.at ?? Duration.zero).inMilliseconds.toDouble().clamp(0, max),
      padding: color == null ? null : const EdgeInsets.symmetric(vertical: 12),
      inactiveColor: color?.withValues(alpha: 0.3),
      semanticFormatterCallback: (v) => clock(Duration(milliseconds: v.round())),
      onChanged: length == null ? null : (v) => ref.read(playingProvider.notifier).seek(Duration(milliseconds: v.round())),
    );
  }
}

class _SaveButton extends ConsumerStatefulWidget {
  const _SaveButton(this.url, {required this.name, required this.color});
  final String url, name;
  final Color color;

  @override
  ConsumerState<_SaveButton> createState() => _SaveButtonState();
}

class _SaveButtonState extends ConsumerState<_SaveButton> {
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    await saveFile(context, widget.name, () => ref.read(soundFetcherProvider)(widget.url));
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => IconButton(
        onPressed: _busy ? null : _save,
        tooltip: onComputer ? tr('Save') : tr('Save or share'),
        style: _atEdge(Alignment.centerRight),
        icon: _busy ? _busyIcon : Icon(Icons.download, color: widget.color),
      );
}

/// In place of the message box while a voice message is recorded.
class RecordingBar extends ConsumerStatefulWidget {
  const RecordingBar({super.key, required this.onDone});

  /// With the recording, or null when it was thrown away or failed.
  final void Function(Uint8List? bytes, {String? problem}) onDone;

  @override
  ConsumerState<RecordingBar> createState() => _RecordingBarState();
}

class _RecordingBarState extends ConsumerState<RecordingBar> {
  late final VoiceRecorder _recorder = ref.read(voiceRecorderProvider);
  final _time = Stopwatch();
  Timer? _tick;
  bool _started = false, _done = false;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // The system stops the microphone there.
    _life = AppLifecycleListener(onHide: () => _started && _time.isRunning ? _pause() : null);
    _start();
  }

  Future<void> _start() async {
    try {
      final allowed = await _recorder.start();
      if (!mounted) return unawaited(allowed ? _recorder.cancel() : null);
      if (!allowed) return _finish(null, tr('Allow Dispatch to use the microphone in your device settings.'));
      _time.start();
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => setState(() {}));
      setState(() => _started = true);
    } on Exception {
      if (mounted) _finish(null, tr('Can\'t record on this device.'));
    }
  }

  void _finish(Uint8List? bytes, [String? problem]) {
    if (_done) return;
    _done = true;
    widget.onDone(bytes, problem: problem);
  }

  Future<void> _pause() async {
    setState(_time.isRunning ? _time.stop : _time.start);
    await (_time.isRunning ? _recorder.resume() : _recorder.pause());
  }

  Future<void> _send() async {
    // A slip of the finger.
    if (_time.elapsed < const Duration(milliseconds: 700)) return _drop();
    _stopClock();
    try {
      final bytes = await _recorder.stop();
      _finish(bytes, bytes == null || bytes.isEmpty ? tr('Nothing was recorded.') : null);
    } on Exception {
      _finish(null, tr('The recording failed.'));
    }
  }

  void _drop() {
    _stopClock();
    unawaited(_recorder.cancel().catchError((_) {}));
    _finish(null);
  }

  void _stopClock() {
    _time.stop();
    _tick?.cancel();
  }

  @override
  void dispose() {
    _stopClock();
    _life.dispose();
    if (_started && !_done) unawaited(_recorder.cancel().catchError((_) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = _time.isRunning;
    return Row(
      children: [
        IconButton(onPressed: _started ? _drop : null, tooltip: tr('Delete'), icon: const Icon(Icons.delete_outline)),
        Icon(Icons.circle, size: 12, color: on ? Theme.of(context).colorScheme.error : Theme.of(context).colorScheme.outline),
        const SizedBox(width: 8),
        Expanded(child: Text(on || !_started ? tr('Recording  {0}', [clock(_time.elapsed)]) : tr('Paused  {0}', [clock(_time.elapsed)]))),
        IconButton(
          onPressed: _started ? _pause : null,
          tooltip: on ? tr('Pause') : tr('Continue'),
          icon: Icon(on ? Icons.pause : Icons.mic_none),
        ),
        const SizedBox(width: 4),
        IconButton.filled(onPressed: _started ? _send : null, tooltip: tr('Send'), icon: const Icon(Icons.arrow_upward)),
      ],
    );
  }
}
