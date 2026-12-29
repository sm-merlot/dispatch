import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart' show Sha256;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'version.dart';

/// How the app starts again after an update.
enum Again { no, hidden, minimized, normal }

/// Updates the Windows app: gets the installer of the newest release on GitHub
/// (windows.yml puts it there), and runs it unseen once nobody needs the app.
class WindowsUpdate {
  WindowsUpdate({
    required this.version,
    required this.folder,
    required this.inUse,
    required this.closed,
    http.Client Function()? web,
    Future<void> Function(String file, List<String> arguments)? run,
    void Function()? leave,
    DateTime Function()? now,
  })  : _web = web ?? http.Client.new,
        _run = run ?? ((file, arguments) => Process.start(file, arguments, mode: ProcessStartMode.detached)),
        _leave = leave ?? (() => exit(0)),
        _now = now ?? DateTime.now;

  /// The one that runs.
  final String version;
  final Future<Directory> Function() folder;

  /// A call goes on, or something is half written.
  final bool Function() inUse;

  /// It runs without its window.
  final bool Function() closed;
  final http.Client Function() _web;
  final Future<void> Function(String file, List<String> arguments) _run;
  final void Function() _leave;
  final DateTime Function() _now;

  static const _key = 'windows_update', installer = 'Dispatch-Setup.exe';

  /// How long after its last use the app may be closed for an update.
  static const quiet = Duration(minutes: 10);
  static const _between = Duration(hours: 6);

  bool _on = false;
  bool get on => _on;
  Timer? _timer;
  DateTime? _looked, _left;
  File? _ready;
  Future<bool>? _getting;
  bool _gone = false;

  /// On, unless it was switched off.
  Future<bool> start() async {
    _on = (await SharedPreferences.getInstance()).getBool(_key) ?? true;
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => unawaited(tick()));
    unawaited(tick());
    return _on;
  }

  void stop() => _timer?.cancel();

  Future<void> set(bool on) async {
    _on = on;
    await (await SharedPreferences.getInstance()).setBool(_key, on);
    if (on) unawaited(tick());
  }

  /// Another window is in front, or none.
  void left() => _left ??= _now();
  void back() => _left = null;

  Future<void> tick() async {
    if (!_on || _gone) return;
    final looked = _looked;
    if (_ready == null && (looked == null || _now().difference(looked) >= _between)) {
      _looked = _now();
      try {
        await get();
      } on Exception {
        // Offline, or GitHub is. Next time.
      }
    }
    final left = _left;
    if (_on && _ready != null && left != null && _now().difference(left) >= quiet && !inUse()) await install(closed() ? Again.hidden : Again.minimized);
  }

  /// The user closes the app.
  Future<void> closing() async {
    if (_on && _ready != null && !_gone) {
      _gone = true;
      await _start(Again.no);
    }
  }

  /// Runs the installer that is there, and ends the app: it waits for that.
  Future<void> install(Again again) async {
    if (_gone || _ready == null) return;
    _gone = true;
    if (await _start(again)) _leave();
    _gone = false;
  }

  Future<bool> _start(Again again) async {
    final file = _ready!;
    try {
      await _run(file.path, ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/update=1', '/again=${again.name}']);
      return true;
    } on ProcessException {
      _ready = null; // removed meanwhile, or not allowed: it is fetched again
      return false;
    }
  }

  /// Has the installer of a newer version here. False when there is none newer.
  Future<bool> get() => _getting ??= _get().whenComplete(() => _getting = null);

  Future<bool> _get() async {
    final web = _web();
    try {
      final newest = await _newest(web);
      final into = await folder();
      final file = newest == null ? null : File(p.join(into.path, 'Dispatch-${newest.version}.exe'));
      if (await into.exists()) {
        await for (final old in into.list()) {
          if (old.path != file?.path) await old.delete(recursive: true);
        }
      }
      if (newest == null || file == null) {
        _ready = null;
        return false;
      }
      if (!await file.exists() || await _sum(await file.readAsBytes()) != newest.sum) {
        final got = await web.get(newest.from).timeout(const Duration(minutes: 10));
        if (got.statusCode != 200) throw HttpException('${got.statusCode}');
        if (await _sum(got.bodyBytes) != newest.sum) throw const HttpException('Not the file that was announced');
        await into.create(recursive: true);
        final part = File('${file.path}.part');
        await part.writeAsBytes(got.bodyBytes, flush: true);
        await part.rename(file.path);
      }
      _ready = file;
      return true;
    } finally {
      web.close();
    }
  }

  static Future<String> _sum(List<int> bytes) async =>
      [for (final b in (await Sha256().hash(bytes)).bytes) b.toRadixString(16).padLeft(2, '0')].join();

  Future<({String version, Uri from, String sum})?> _newest(http.Client web) async {
    final answer = await web.get(
      Uri.https('api.github.com', '/repos/sm-merlot/dispatch/releases', {'per_page': '40'}),
      headers: {'Accept': 'application/vnd.github+json'},
    ).timeout(const Duration(seconds: 20));
    if (answer.statusCode != 200) throw HttpException('${answer.statusCode}');
    return newest(jsonDecode(utf8.decode(answer.bodyBytes)), version);
  }

  /// The newest release of the app after [than] whose installer is there. The
  /// servers have releases, too, and the installer comes some minutes later.
  static ({String version, Uri from, String sum})? newest(Object? releases, String than) {
    ({String version, Uri from, String sum})? best;
    for (final r in releases is List ? releases : const <Object?>[]) {
      if (r case {'tag_name': final String tag, 'draft': false, 'prerelease': false, 'assets': final List assets} when tag.startsWith('app-v')) {
        final version = tag.substring(5);
        if (!isNewer(version, best?.version ?? than)) continue;
        for (final a in assets) {
          if (a case {'name': installer, 'state': 'uploaded', 'digest': final String digest, 'browser_download_url': final String url}
              when digest.startsWith('sha256:') && url.startsWith('https://github.com/')) {
            best = (version: version, from: Uri.parse(url), sum: digest.substring(7));
          }
        }
      }
    }
    return best;
  }
}
