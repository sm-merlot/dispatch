import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:record/record.dart';

import '../files/plain.dart';
import '../omemo/files.dart';
import '../words/tr.dart';

final _sound = RegExp(r'\.(m4a|aac|mp3|ogg|oga|opus|wav|amr)$', caseSensitive: false);

bool isSound(String url) {
  final uri = Uri.tryParse(url);
  return uri != null && (isSealedFile(url) || uri.isScheme('https')) && _sound.hasMatch(uri.path);
}

/// What a recording made in Dispatch is called.
const recordingName = 'voice.m4a';

/// The name of a sound that was sent as a file. Null for a voice message, and
/// for a sound from another app that doesn't say what it is.
String? soundName(String url) {
  final name = givenName(url);
  return name == recordingName ? null : name;
}

final _video = RegExp(r'\.(mp4|mov|m4v|webm|mkv|3gp)$', caseSensitive: false);

bool isVideo(String url) {
  final uri = Uri.tryParse(url);
  return uri != null && (isSealedFile(url) || uri.isScheme('https')) && _video.hasMatch(uri.path);
}

final _picture = RegExp(r'\.(png|jpe?g|gif|webp)$', caseSensitive: false);

bool isPicture(String url) {
  final uri = Uri.tryParse(url);
  return uri != null && (isSealedFile(url) || uri.isScheme('https')) && _picture.hasMatch(uri.path);
}

/// How the name of a sticker ends. To other apps it is a picture.
const stickerEnd = '.sticker.png';
bool isSticker(String url) => isPicture(url) && Uri.parse(url).path.endsWith(stickerEnd);

/// "1:05"
String clock(Duration d) => '${d.inMinutes}:${'${d.inSeconds % 60}'.padLeft(2, '0')}';

/// The microphone.
abstract class VoiceRecorder {
  /// False when the app may not listen.
  Future<bool> start();
  Future<void> pause();
  Future<void> resume();

  /// The recording, or null when there is none.
  Future<Uint8List?> stop();
  Future<void> cancel();
}

final voiceRecorderProvider = Provider<VoiceRecorder>((ref) {
  final recorder = _Recorder();
  ref.onDispose(recorder.close);
  return recorder;
});

class _Recorder implements VoiceRecorder {
  late final _mic = AudioRecorder();
  File? _file;

  void close() {
    if (_file != null) unawaited(cancel());
  }

  @override
  Future<bool> start() async {
    if (!await _mic.hasPermission()) return false;
    final file = _file = File(p.join((await plainFolder()).path, 'recording.m4a'));
    // Every phone plays this; about 0.3 MB a minute.
    await _mic.start(const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 40000, sampleRate: 44100, numChannels: 1), path: file.path);
    return true;
  }

  @override
  Future<void> pause() => _mic.pause();
  @override
  Future<void> resume() => _mic.resume();

  @override
  Future<Uint8List?> stop() async {
    try {
      await _mic.stop();
      final file = _file;
      return file != null && file.existsSync() ? await file.readAsBytes() : null;
    } finally {
      _drop();
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await _mic.stop();
    } finally {
      _drop();
    }
  }

  void _drop() {
    _file?.delete().ignore();
    _file = null;
  }
}

/// Plays one file at a time.
abstract class VoicePlayer {
  Future<void> play(Uint8List bytes, String name);
  Future<void> pause();
  Future<void> resume();
  Future<void> seek(Duration to);

  /// Also for what is played later.
  Future<void> speed(double times);
  Future<void> stop();
  Stream<Duration> get position;
  Stream<Duration> get length;
  Stream<void> get finished;
}

final voicePlayerProvider = Provider<VoicePlayer>((ref) {
  final player = _Player();
  ref.onDispose(player.close);
  return player;
});

class _Player implements VoicePlayer {
  final _player = AudioPlayer();
  File? _file;

  void close() {
    _drop();
    unawaited(_player.dispose());
  }

  @override
  Future<void> play(Uint8List bytes, String name) async {
    await stop();
    final file = _file = await plainFile(bytes, name);
    await _player.play(DeviceFileSource(file.path));
  }

  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> resume() => _player.resume();
  @override
  Future<void> seek(Duration to) => _player.seek(to);
  @override
  Future<void> speed(double times) => _player.setPlaybackRate(times);
  @override
  Future<void> stop() async {
    await _player.stop();
    _drop();
  }

  void _drop() {
    _file?.delete().ignore();
    _file = null;
  }

  @override
  Stream<Duration> get position => _player.onPositionChanged;
  @override
  Stream<Duration> get length => _player.onDurationChanged;
  @override
  Stream<void> get finished => _player.onPlayerComplete;
}

typedef SoundFetcher = Future<Uint8List> Function(String url);

final soundFetcherProvider = Provider<SoundFetcher>((_) => (url) async {
      if (isSealedFile(url)) return fetchSealed(url);
      try {
        final reply = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
        if (reply.statusCode == 200) return reply.bodyBytes;
        throw SealedFileError(reply.statusCode == 404 ? tr('The server no longer has this file.') : tr('Couldn\'t download the file ({0}).', [reply.statusCode]));
      } on SealedFileError {
        rethrow;
      } on Exception {
        throw SealedFileError(tr('Couldn\'t download the file.'));
      }
    });

/// What is being played, or was last.
class Playing {
  const Playing(this.url, {this.busy = false, this.on = false, this.at = Duration.zero, this.length, this.error});
  final String url;

  /// On its way here.
  final bool busy;
  final bool on;
  final Duration at;
  final Duration? length;
  final String? error;

  Playing but({bool? busy, bool? on, Duration? at, Duration? length, String? error}) =>
      Playing(url, busy: busy ?? this.busy, on: on ?? this.on, at: at ?? this.at, length: length ?? this.length, error: error);
}

/// How fast sounds are played, until the app is closed.
final speedProvider = NotifierProvider<Speed, double>(Speed.new);

class Speed extends Notifier<double> {
  static const _all = [1.0, 1.5, 2.0];

  @override
  double build() => _all.first;
  void next() => state = _all[(_all.indexOf(state) + 1) % _all.length];
}

final playingProvider = NotifierProvider<PlayingNotifier, Playing?>(PlayingNotifier.new);

class PlayingNotifier extends Notifier<Playing?> {
  VoicePlayer? _player;
  bool _loaded = false;
  double _speed = 1;

  VoicePlayer _ready() {
    if (_player case final player?) return player;
    final player = ref.read(voicePlayerProvider);
    _player = player;
    final heard = [
      player.position.listen((at) => state = state?.on ?? false ? state!.but(at: at) : state),
      player.length.listen((length) => state = state?.but(length: length)),
      player.finished.listen((_) {
        _loaded = false;
        state = state?.but(on: false, at: Duration.zero);
        unawaited(player.stop());
      }),
    ];
    ref.listen(speedProvider, (_, _) {
      if (state case final now?) _pace(now.url);
    });
    ref.onDispose(() {
      for (final h in heard) {
        unawaited(h.cancel());
      }
    });
    return player;
  }

  @override
  Playing? build() => null;

  /// Only voice messages can be hurried.
  void _pace(String url) {
    final speed = soundName(url) == null ? ref.read(speedProvider) : 1.0;
    if (speed == _speed) return;
    _speed = speed;
    unawaited(_player!.speed(speed));
  }

  /// Plays it, or pauses when it is playing.
  Future<void> toggle(String url) async {
    final player = _ready();
    final now = state;
    if (now != null && now.url == url) {
      if (now.busy) return;
      if (_loaded) {
        state = now.but(on: !now.on);
        return now.on ? player.pause() : player.resume();
      }
    }
    _loaded = false;
    final mine = state = Playing(url, busy: true, length: now?.url == url ? now?.length : null);
    try {
      await player.stop();
      final bytes = await ref.read(soundFetcherProvider)(url);
      // Another one was tapped, or it was stopped.
      if (!ref.mounted || state != mine) return;
      _loaded = true;
      state = mine.but(busy: false, on: true);
      _pace(url);
      await player.play(bytes, Uri.parse(url).path);
    } on SealedFileError catch (e) {
      _failed(url, e.message);
    } on Exception {
      _failed(url, tr('This device can\'t play it.'));
    }
  }

  void _failed(String url, String why) {
    if (!ref.mounted || state?.url != url) return;
    _loaded = false;
    state = Playing(url, error: why);
  }

  Future<void> seek(Duration to) async {
    if (!_loaded) return;
    state = state?.but(at: to);
    await _player?.seek(to);
  }

  /// Before recording: it would be heard in it.
  Future<void> stop() async {
    if (state == null) return;
    _loaded = false;
    state = null;
    await _player?.stop();
  }
}
