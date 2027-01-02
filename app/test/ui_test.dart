import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show Point, min;
import 'dart:ui' as ui;

import 'package:client/computer.dart';
import 'package:client/api/board_client.dart';
import 'package:client/api/models.dart';
import 'package:client/calls/calls.dart';
import 'package:client/calls/less_data.dart';
import 'package:client/calls/media.dart';
import 'package:client/calls/note.dart';
import 'package:client/calls/other_accounts.dart';
import 'package:client/calls/system.dart';
import 'package:client/chat/client.dart';
import 'package:client/chat/peer.dart';
import 'package:client/chat/poll.dart';
import 'package:client/games/battleships.dart';
import 'package:client/games/chess.dart';
import 'package:client/games/computer.dart';
import 'package:client/games/game.dart';
import 'package:client/games/play.dart';
import 'package:client/games/guessing.dart';
import 'package:client/games/position.dart';
import 'package:client/games/rows.dart';
import 'package:client/stickers/own.dart';
import 'package:client/ui/project_screen.dart';
import 'package:client/ui/message_menu.dart';
import 'package:client/ui/games/choices.dart' show RulesDialog;
import 'package:client/ui/games/draw_page.dart';
import 'package:client/ui/stickers.dart';
import 'package:client/ui/games/computer_player.dart';
import 'package:client/ui/games/boards.dart' as games;
import 'package:client/ui/games/game_panel.dart';
import 'package:client/games/know.dart' show Answers;
import 'package:client/ui/games/guess_views.dart';
import 'package:client/ui/games/sea.dart';
import 'package:client/ui/games/word_view.dart';
import 'package:client/chat/state.dart';
import 'package:client/main.dart';
import 'package:client/ui/account_screen.dart';
import 'package:client/omemo/keys.dart';
import 'package:client/chat/picture_menu.dart';
import 'package:client/chat/store.dart';
import 'package:client/files/kept.dart';
import 'package:client/files/shrink.dart';
import 'package:client/location/live.dart';
import 'package:client/location/location.dart';
import 'package:client/omemo/files.dart';
import 'package:client/push/notes.dart';
import 'package:client/push/push.dart';
import 'package:client/state.dart';
import 'package:client/emoji/big.dart';
import 'package:client/gifs/gifs.dart';
import 'package:client/ui/big_emoji.dart';
import 'package:client/ui/celebration.dart';
import 'package:client/ui/looks.dart';
import 'package:client/ui/trim_bar.dart';
import 'package:client/ui/motifs.dart';
import 'package:client/ui/theme.dart';
import 'package:client/ui/app_lock.dart';
import 'package:client/ui/board_view.dart';
import 'package:client/ui/chat_screen.dart';
import 'package:client/ui/dressed_row.dart';
import 'package:client/ui/emoji_picker.dart';
import 'package:client/ui/location_view.dart';
import 'package:client/ui/map_view.dart';
import 'package:client/ui/setup_screen.dart';
import 'package:client/ui/session_icon.dart' show PersonIcon;
import 'package:client/ui/steps_view.dart';
import 'package:client/xmpp/map_server.dart';
import 'package:client/ui/own_name.dart';
import 'package:client/ui/emoji_picture.dart';
import 'package:client/ui/forward_screen.dart' show forward;
import 'package:client/ui/own_picture.dart';
import 'package:client/ui/pictures.dart';
import 'package:client/ui/video_view.dart';
import 'package:client/ui/voice_view.dart';
import 'package:client/voice/voice.dart';
import 'package:client/ui/sealed_file.dart';
import 'package:client/update/version.dart';
import 'package:client/ui/settings_screen.dart';
import 'package:client/ui/code.dart';
import 'package:client/ui/changes_screen.dart';
import 'package:client/ui/form_card.dart';
import 'package:client/ui/gif_view.dart';
import 'package:client/ui/home_screen.dart';
import 'package:client/ui/host_window.dart';
import 'package:client/ui/people_view.dart';
import 'package:client/ui/extend_sheet.dart';
import 'package:client/ui/mask_page.dart';
import 'package:client/ui/picture_job_view.dart';
import 'package:client/ui/picture_options.dart';
import 'package:client/ui/preview_card.dart';
import 'package:client/ui/status_sheet.dart';
import 'package:client/ui/unread.dart';
import 'package:client/xmpp/link.dart';
import 'package:client/xmpp/message.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride, listEquals;
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart' show IdentityKey, SignalProtocolAddress;
import 'package:moxxmpp/moxxmpp.dart' show Stanza, XMLNode;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;
import 'package:video_player/video_player.dart' show VideoPlayer;
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'fake_call.dart';
import 'fake_link.dart';

/// The board is the first account's, or nobody's.
class MemoryStore implements ConfigStore {
  MemoryStore([this.config]);
  ServerConfig? config;
  String? owner;
  final others = <String, ServerConfig>{};
  bool _mine(String? account) => account == null || account == (owner ??= account);
  @override
  Future<ServerConfig?> load(String? account) async => _mine(account) ? config : others[account];
  @override
  Future<void> save(String? account, ServerConfig c) async => _mine(account) ? config = c : others[account!] = c;
  @override
  Future<void> remove(String? account) async => _mine(account) ? config = null : others.remove(account);
}

class MemoryAccount implements AccountStore {
  MemoryAccount([ChatAccount? account, ChatAccount? other]) : accounts = [?account, ?other];
  List<ChatAccount> accounts;
  ChatAccount? get account => accounts.firstOrNull;
  @override
  Future<List<ChatAccount>> load() async => accounts;
  @override
  Future<void> save(List<ChatAccount> all) async => accounts = all;
}

class FakePush implements PushDevice {
  @override
  late Future<String?> Function(String what, Map<String, String> about) reader;
  final token = StreamController<String>.broadcast(sync: true);
  final ringToken = StreamController<String>.broadcast(sync: true);
  final tap = StreamController<PushTap>.broadcast(sync: true);
  final shown = <String?>[];
  bool? allowed = true;
  @override
  Stream<String> get tokens => token.stream;
  @override
  Stream<PushTap> get taps => tap.stream;
  @override
  Stream<String> get ringTokens => ringToken.stream;
  @override
  Future<bool?> start() async => allowed;
  @override
  Future<void> showing(String? session, {String account = ''}) async => shown.add(session);
  final notes = <({String title, String body, String kind, String session, String account})>[];
  @override
  Future<void> note({required String title, required String body, String kind = '', String session = '', String account = ''}) async =>
      notes.add((title: title, body: body, kind: kind, session: session, account: account));
  final unreads = <(String, List<String>)>[];
  @override
  Future<void> unread(List<String> sessions, {required String account}) async => unreads.add((account, sessions));
  final unsents = <(List<String>, String, String)>[];
  @override
  Future<void> unsent(List<String> accounts, {String account = '', String session = ''}) async => unsents.add((accounts, account, session));
}

/// A Mac's window, on a screen with room.
class _Window implements HostWindow {
  _Window(this.t);
  final WidgetTester t;
  final asked = <double>[];
  Size? _before;
  double get width => t.view.physicalSize.width / t.view.devicePixelRatio;
  @override
  Future<double> widen(double width) async {
    asked.add(width);
    if (this.width < width) {
      _before = t.view.physicalSize;
      t.view.physicalSize = Size(width * t.view.devicePixelRatio, _before!.height);
    }
    return this.width;
  }

  @override
  Future<void> restore() async {
    if (_before case final before?) t.view.physicalSize = before;
  }
}

class _Reminders implements ReminderList {
  _Reminders(this.all);
  List<Reminder> all;
  String? refusal;
  @override
  Future<List<Reminder>> read() async => refusal == null ? all : throw ServerFailure(refusal!);
  @override
  Future<List<Reminder>> put(Reminder r) async {
    await read();
    final made = r.id == 0 ? Reminder.fromJson({...r.toJson(), 'id': 9}) : r;
    return all = [...all.where((o) => o.id != r.id), made]..sort((a, b) => a.at.compareTo(b.at));
  }

  @override
  Future<List<Reminder>> delete(int id) async => all = [...all.where((o) => o.id != id)];
  @override
  ServerConfig get config => throw UnimplementedError();
  @override
  http.Client Function() get newClient => throw UnimplementedError();
}

class _Watch implements AgentWatch {
  final asked = <String>[];
  Steps now = const Steps();
  @override
  Future<Steps> steps(String agent, {String? sub}) async {
    asked.add('$agent ${sub ?? ''}'.trim());
    return sub == null ? now : Steps(steps: [AgentStep(id: 'x', kind: StepKind.did, title: 'Look for it', at: ago(1), end: ago(1))]);
  }

  @override
  Future<StepDetail> step(String agent, String id, {String? sub}) async => id == 'e'
      ? StepDetail.fromJson(const {'input': 'shot.png', 'output': '[image]', 'images': [{'media_type': 'image/png', 'data': 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='}]})
      : StepDetail(input: 'go test ./...', output: 'ok $id');
  @override
  Future<String?> reply(String agent, String id, Map<String, String> answers) async {
    asked.add('$agent $id $answers');
    return refuses;
  }

  String? refuses;
  @override
  Future<String?> stop(String agent) async {
    asked.add('stop $agent');
    return null;
  }

  @override
  ServerConfig get config => throw UnimplementedError();
  @override
  http.Client Function() get newClient => throw UnimplementedError();
}

/// Pieces of a map with nothing on them.
class _Paper extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) => MemoryImage(TileProvider.transparentImage);
}

/// Where a message is typed; the list has a search field.
final messageField = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Message');

final messageOrPerson = find.byWidgetPredicate(
    (w) => w is TextField && (w.decoration?.hintText?.startsWith('Message') ?? false));

const signedIn = ChatAccount(address: 'me@example.org', password: 'pw');

DateTime ago(int minutes) => DateTime.now().toUtc().subtract(Duration(minutes: minutes));

Board board({Source sessions = const Source(), Source alerts = const Source(), List<Alert>? firing, bool canWrapUp = false, bool canWatch = false, bool canRemind = false, Asking? asking}) => Board(
      canRemind: canRemind,
      canWrapUp: canWrapUp,
      canWatch: canWatch,
      now: DateTime.now().toUtc(),
      sessionsSource: sessions.pending ? Source(at: ago(0)) : sessions,
      alertsSource: alerts.pending ? Source(at: ago(0)) : alerts,
      chatDomain: 'agents.example.org',
      serverVersion: '0.4.9 (abc1234)',
      serverLatest: '0.4.9',
      appLatest: '0.10.0',
      agentVersion: '0.9.0 (def5678)',
      agentLatest: '0.10.0',
      usage: '🤖 Claude: 5h 5% (resets 1h59m) · 7d 3% (resets 6d7h)',
      sessions: [
        Session(name: 'general', title: 'General', state: SessionState.idle, since: ago(3), wrapupAt: ago(-42),
            status: 'Started the new project. Its agent has its own chat.'),
        Session(name: 'getchops', title: 'Get Chops', state: SessionState.idle, since: ago(38), wrapupAt: ago(-7),
            status: 'Release 0.9.0 is on TestFlight.'),
        Session(name: 'home', title: 'Home', state: SessionState.busy, since: ago(12), doing: 'Read the changelog', helpers: 2, asking: asking,
            status: 'Reviewing the Renovate pull requests, two of them need a closer look at the changelog first.'),
        Session(name: 'stitches', title: 'Stitches', state: SessionState.busy, background: true, since: ago(2),
            status: 'Running the test suite'),
        Session(name: 'workshop', title: 'Workshop', state: SessionState.busy, wrapupSent: ago(1)),
        Session(name: 'camkeeper', title: 'Webcam Keeper', state: SessionState.offline, since: ago(21 * 60)),
        Session(name: 'cooking', title: 'Cooking', state: SessionState.offline, since: ago(3 * 24 * 60)),
      ],
      alerts: firing ??
          [
            Alert(id: 'a', name: 'PodCrashLooping', severity: 'critical', namespace: 'immich', since: ago(4),
                summary: 'immich-server keeps restarting', description: 'Check the logs of the previous run.'),
            Alert(id: 'b', name: 'DiskFilling', severity: 'warning', since: ago(300), summary: 'nas is 88% full'),
          ],
    );

final config = ServerConfig(url: Uri.parse('https://board.example.org'), token: 't');

/// Opens the settings, and one of their pages.
Future<void> settings(WidgetTester t, String page) async {
  await t.tap(find.byTooltip('Settings'));
  await t.pumpAndSettle();
  await t.tap(find.text(page));
  await t.pumpAndSettle();
}

/// Whom the agents chat with, when the board server knows.
Set<String>? agentsWith;

Future<StreamController<Board>> open(WidgetTester t, {Size size = const Size(390, 844), MemoryStore? store, MemoryAccount? account, FakeLink? link, Map<String, FakeLink> links = const {}, List<Override> more = const [], FakePush? push, PushRegistrar? registrar, Map<String, Object> kept = const {}, Future<Uint8List> Function(String url)? files, Locator? locator, Stream<Place> Function()? places, VoiceRecorder? recorder, VoicePlayer? player, SoundFetcher? sounds, Future<File> Function(Uint8List, String)? plain, Future<bool> Function()? locationSettings, TileProvider Function(MapServer)? tiles, AgentWatch? watch, HostWindow? window, Future<String?> Function(ServerConfig, String)? wrapUp, http.Client? gifs, Directory? stickers}) async {
  SharedPreferences.setMockInitialValues(kept);
  PackageInfo.setMockInitialValues(
      appName: 'Dispatch', packageName: 'app', version: '0.5.0', buildNumber: '42', buildSignature: '');
  t.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final feed = StreamController<Board>.broadcast();
  await t.pumpWidget(ProviderScope(
    overrides: [
      configStoreProvider.overrideWithValue(store ?? MemoryStore(config)),
      boardConnectorProvider.overrideWithValue((_) => feed.stream),
      accountStoreProvider.overrideWithValue(account ?? MemoryAccount()),
      accountCheckProvider.overrideWithValue((a) async => a.password == 'pw' ? null : 'Refused.'),
      accountAskProvider.overrideWithValue((_, account) async => agentsWith?.contains(account)),
      pushDeviceProvider.overrideWithValue(push ?? FakePush()),
      pushRegistrarProvider.overrideWithValue(registrar ?? (_, _, _) async => 204),
      linkProvider.overrideWithValue((a) => links[a.address] ?? link ?? FakeLink()),
      databaseProvider.overrideWithValue((_) async => sqlite3.openInMemory()),
      hostWindowProvider.overrideWithValue(window),
      ...more,
      if (gifs != null) ...[gifKeyProvider.overrideWithValue('k'), gifClientProvider.overrideWithValue(() => gifs)],
      if (watch != null) agentWatchProvider.overrideWithValue(watch),
      if (wrapUp != null) wrapUpProvider.overrideWithValue(wrapUp),
      if (recorder != null) voiceRecorderProvider.overrideWithValue(recorder),
      if (player != null) voicePlayerProvider.overrideWithValue(player),
      if (plain != null) plainFileProvider.overrideWithValue(plain),
      // It would leave the folder for plain files half made, for all tests after it.
      videoFrameProvider.overrideWith((_, _) async => null),
      if (sounds != null) soundFetcherProvider.overrideWithValue(sounds),
      if (tiles != null) tilesProvider.overrideWithValue(tiles),
      if (places != null) placesProvider.overrideWithValue(places),
      if (locator != null) locatorProvider.overrideWithValue(locator),
      if (locationSettings != null) locationSettingsProvider.overrideWithValue(locationSettings),
      if (stickers != null) stickerFolderProvider.overrideWithValue(() async => stickers),
      if (files != null) sealedFileProvider.overrideWith((_, url) => files(url)),
    ],
    child: const RepaintBoundary(child: ClientApp()),
  ));
  await t.pump();
  await t.pump();
  await t.pump(); // whether it is locked
  return feed;
}

/// For the tests in other files: a picture, when they are asked for.
Future<void> look(WidgetTester t, String name) async {
  if (shots == null) return;
  await fonts(t);
  await t.pumpAndSettle();
  await _shoot(t, name);
}

/// The same while something moves.
Future<void> picture(WidgetTester t, String name) async {
  if (shots == null) return;
  await fonts(t);
  await _shoot(t, name);
}

Future<void> _shoot(WidgetTester t, String name) {
  final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
  return t.runAsync(() async {
    final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
    await File('$shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
  });
}

Future<void> send(WidgetTester t, StreamController<Board> feed, Board b) async {
  feed.add(b);
  await t.pump();
  await t.pump();
}

/// Lets the 5 s clock and any retry timer end with the test.
Future<void> close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 40));
}

/// Fills in what an encrypted chat leaves behind: two devices of theirs, and
/// messages of each kind.
void encryptedChat(ChatClient client, FakeLink link, String who) {
  link.devices[who] = [10, 171];
  final keys = client.store.keys..create(NewKeys.make());
  void devices(String address, List<int> ids) {
    keys.setListed(address, ids);
    for (final id in ids) {
      keys.saveIdentity(SignalProtocolAddress(address, id), IdentityKey.fromBytes(Uint8List.fromList([5, ...List.filled(32, id)]), 0));
    }
    keys.commit();
  }

  devices(who, [10, 171]);
  devices(client.account, [94, 200]);
  final at = DateTime.now().toUtc().subtract(const Duration(minutes: 9));
  Incoming m(int n, String body, Secrecy secrecy, {bool mine = false}) =>
      Incoming(chat: who, mine: mine, at: at.add(Duration(minutes: n)), id: 'e$n', body: body, secrecy: secrecy);
  client.store.addAll([
    m(0, '', Secrecy.unreadable),
    m(1, 'Hello from my old app', Secrecy.plain),
    m(2, 'Dinner on Friday?', Secrecy.encrypted),
    m(3, 'Yes! Around eight?', Secrecy.encrypted, mine: true),
    m(4, 'Perfect, see you there 🎉', Secrecy.encrypted),
  ]);
  client.write(who, ''); // shows it
}

/// Encrypted messages from [who] as they are kept once opened: a text, or the
/// name of a picture.
class FakeRecorder implements VoiceRecorder {
  bool allowed = true;
  final did = <String>[];
  @override
  Future<bool> start() async {
    did.add('start');
    return allowed;
  }

  @override
  Future<void> pause() async => did.add('pause');
  @override
  Future<void> resume() async => did.add('resume');
  @override
  Future<Uint8List?> stop() async {
    did.add('stop');
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<void> cancel() async => did.add('cancel');
}

class FakePlayer implements VoicePlayer {
  final did = <String>[];
  final at = StreamController<Duration>.broadcast(), long = StreamController<Duration>.broadcast(), end = StreamController<void>.broadcast();
  @override
  Future<void> play(Uint8List bytes, String name) async => did.add('play ${bytes.first}');
  @override
  Future<void> pause() async => did.add('pause');
  @override
  Future<void> resume() async => did.add('resume');
  @override
  Future<void> seek(Duration to) async => did.add('seek');
  @override
  Future<void> speed(double times) async => did.add('speed $times');
  @override
  Future<void> stop() async {}
  @override
  Stream<Duration> get position => at.stream;
  @override
  Stream<Duration> get length => long.stream;
  @override
  Stream<void> get finished => end.stream;
}

class FakeVideo extends VideoPlayerPlatform {
  final did = <String>[];
  StreamController<VideoEvent> get events => _events[_last]!;
  final _events = <int, StreamController<VideoEvent>>{};
  int _last = 0;
  bool broken = false;
  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async {
    did.add('open');
    _events[++_last] = StreamController();
    if (broken) {
      events.addError(PlatformException(code: 'no'));
    } else {
      events.add(VideoEvent(eventType: VideoEventType.initialized, size: const Size(160, 90), duration: const Duration(seconds: 65)));
    }
    return _last;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => _events[playerId]!.stream;
  @override
  Future<void> play(int playerId) async => did.add('play');
  @override
  Future<void> pause(int playerId) async => did.add('pause');
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Future<void> seekTo(int playerId, Duration position) async => did.add('seek ${position.inSeconds}');
  @override
  Future<Duration> getPosition(int playerId) async => const Duration(seconds: 7);
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const ColoredBox(color: Colors.blueGrey);
  @override
  Future<void> dispose(int playerId) async => did.add('close');
}

void addSealed(ChatClient client, String who, List<String> what) {
  final at = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
  client.store.addAll([
    for (final (i, w) in what.indexed)
      if (w.endsWith('.png') ? 'aesgcm://f.example.org/$w#k' : null case final url?)
        Incoming(chat: who, mine: false, at: at.add(Duration(seconds: i)), id: 's$i', body: url, urls: [url], secrecy: Secrecy.encrypted)
      else
        Incoming(chat: who, mine: false, at: at.add(Duration(seconds: i)), id: 's$i', body: w, secrecy: Secrecy.encrypted),
  ]);
  client.write(who, ''); // shows it
}

ChatClient clientOf(WidgetTester t) => ProviderScope.containerOf(t.element(find.byType(HomeScreen))).read(chatProvider)!;

final shots = Platform.environment['SHOTS'];

/// Real letters and icons, for pictures to look at.
class _Large extends CustomPainter {
  const _Large(this.path);
  final Path path;

  @override
  void paint(Canvas canvas, Size size) => canvas
    ..translate(size.width / 2, size.height / 2 + 8)
    ..scale(6.3)
    ..drawPath(path, Paint()..color = const Color(0xFF6B4532));

  @override
  bool shouldRepaint(_Large old) => old.path != path;
}

Future<void> fonts(WidgetTester t) async {
  await t.runAsync(() async {
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    // A Mac's own font has other names, and is not here.
    for (final family in ['Roboto', 'CupertinoSystemText', 'CupertinoSystemDisplay', '.AppleSystemUIFont']) {
      final font = FontLoader(family);
      for (final w in ['Regular', 'Medium']) {
        font.addFont(File('$fonts/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView));
      }
      await font.load();
    }
    // EMOJI=<a .ttf with colours>, or they are missing.
    if (Platform.environment['EMOJI'] case final emoji?) {
      await (FontLoader('Noto Color Emoji')..addFont(File(emoji).readAsBytes().then(ByteData.sublistView))).load();
    }
    // MONO=<a fixed-width .ttf>, or code shows as bars.
    if (Platform.environment['MONO'] case final mono?) {
      await (FontLoader('Menlo')..addFont(File(mono).readAsBytes().then(ByteData.sublistView))).load();
    }
    for (final (family, file) in [('Nunito', 'Nunito'), ('Lora', 'Lora'), ('PatrickHand', 'PatrickHand-Regular'), ('NotoEmoji', 'NotoEmoji')]) {
      await (FontLoader(family)..addFont(File('assets/fonts/$file.ttf').readAsBytes().then(ByteData.sublistView))).load();
    }
    await (FontLoader('MaterialIcons')
          ..addFont(File('$fonts/MaterialIcons-Regular.otf').readAsBytes().then(ByteData.sublistView)))
        .load();
  });
}

/// In the list of games, which is longer than the screen.
Future<void> pickGame(WidgetTester t, String title) async {
  // Those that don't move are samples in it.
  final list = find.byWidgetPredicate((w) => w is Scrollable && w.physics is! NeverScrollableScrollPhysics).last;
  await t.scrollUntilVisible(find.text(title), 150, scrollable: list);
  await t.ensureVisible(find.text(title));
  await t.pumpAndSettle();
  await t.tap(find.text(title));
  await t.pumpAndSettle();
}

void main() {
  setUp(() => keptFiles = KeptFiles(() => throw MissingPluginException()));
  testWidgets('the counts, general, then busy, idle and offline, each with one line', (t) async {
    final feed = await open(t);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
    await send(t, feed, board());
    double top(String s) => t.getTopLeft(find.text(s)).dy;
    expect(find.text('Agents'), findsOneWidget); // the tab
    expect(top('3 busy'), lessThan(top('General')));
    expect(top('General'), lessThan(top('Home')));
    expect(top('Home'), lessThan(top('Stitches')));
    double height(String s) => t.getSize(find.ancestor(of: find.text(s), matching: find.byType(SessionCard))).height;
    expect(height('Home'), height('General')); // also without a closing time
    expect(t.widget<Text>(find.textContaining('Started the new project')).maxLines, 1);
    expect(find.text('Idle for 3m, closes in 41m'), findsOneWidget);
    expect(find.text('Busy for 12m'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Background work for 2m'), 200, scrollable: find.byType(Scrollable).first);
    await t.scrollUntilVisible(find.text('Get Chops'), 100, scrollable: find.byType(Scrollable).first);
    expect(top('Workshop'), lessThan(top('Get Chops')));
    await t.scrollUntilVisible(find.text('Cooking'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('3 d'), findsOneWidget);
    await close(t);
  });

  test('offline agents: the last to close first, no known time at the end', () {
    Session off(String name, [int? minutes]) =>
        Session(name: name, title: name, state: SessionState.offline, since: minutes == null ? null : ago(minutes));
    final all = [
      off('unknown'),
      off('old', 5000),
      Session(name: 'busy', title: 'busy', state: SessionState.busy, since: ago(1)),
      off('new', 10),
      off('middle', 300),
      off('also unknown'),
    ];
    expect([for (final s in inState(all, SessionState.offline)) s.name],
        ['new', 'middle', 'old', 'also unknown', 'unknown']);
    expect([for (final s in inState(all, SessionState.busy)) s.name], ['busy']);
  });

  testWidgets('all sessions at a glance, and to a chat from there', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump(); // the chats are open
    await t.tap(find.text('3 busy'));
    await t.pumpAndSettle();
    final sheet = find.byType(StatusSheet);
    Finder chip(String s) => find.descendant(of: sheet, matching: find.widgetWithText(ActionChip, s));
    expect(find.descendant(of: sheet, matching: find.byType(ActionChip)), findsNWidgets(7));
    double top(String s) => t.getTopLeft(chip(s)).dy;
    expect(top('Home  12m'), lessThan(top('Get Chops  38m')));
    expect(top('Get Chops  38m'), lessThan(top('Cooking  3d')));
    await t.tap(chip('Cooking  3d'));
    await t.pumpAndSettle();
    expect(sheet, findsNothing);
    expect(find.text('Offline for 3 d'), findsOneWidget);
    await close(t);
  });

  testWidgets('an offline agent that writes comes to the top of the offline ones', (t) async {
    final link = FakeLink();
    final feed = await open(t, size: const Size(390, 2400), account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    link.online();
    await t.pumpAndSettle();
    double top(String text) => t.getTopLeft(find.text(text)).dy;
    expect(top('Webcam Keeper'), lessThan(top('Cooking')));
    link.receive("<message from='cooking@agents.example.org' to='me@example.org' type='chat' id='c1'><body>Merged 3 updates</body>"
        "<delay xmlns='urn:xmpp:delay' from='example.org' stamp='${ago(4).toIso8601String()}'/></message>");
    await t.pumpAndSettle();
    expect(top('Cooking'), lessThan(top('Webcam Keeper')));
    expect(find.text('3 d'), findsNothing);
    await close(t);
  });

  testWidgets('the app updates itself, where it can and once it may', (t) async {
    var allowed = false;
    final asked = <String>[];
    const channel = MethodChannel('dispatch/update');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call.method);
      return switch (call.method) { 'on' => false, 'set' => allowed && call.arguments == true, _ => 'newest' };
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await open(t, size: const Size(390, 2400));
    await settings(t, 'About');
    expect(find.text('Update now'), findsNothing);
    await t.tap(find.text('Automatic updates'));
    await t.pumpAndSettle();
    expect(find.textContaining('Allow Dispatch to install apps'), findsOneWidget);
    expect(find.text('Update now'), findsNothing);
    allowed = true;
    await t.tap(find.text('Automatic updates'));
    await t.pumpAndSettle();
    await t.tap(find.text('Update now'));
    await t.pumpAndSettle(const Duration(seconds: 5));
    expect(find.text('You\'re up to date.'), findsOneWidget);
    expect(asked, ['on', 'set', 'set', 'now']);
    await close(t);
  });

  testWidgets('a line for each call, and only an answered one counts as read', (t) async {
    final link = FakeLink()..roster['ana@example.org'] = {'name': 'Ana', 'subscription': 'both'};
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    link.online();
    await t.pumpAndSettle();
    void say(String id, CallNote note) =>
        link.receive("<message from='ana@example.org/x' to='me@example.org' type='chat' id='$id'><body>${note.message}</body></message>");
    say('1', const CallNote(CallOutcome.talked, Duration(minutes: 5, seconds: 3)));
    await t.pumpAndSettle();
    expect(clientOf(t).unread()['ana@example.org'] ?? 0, 0);
    say('2', const CallNote(CallOutcome.missed));
    await t.pumpAndSettle();
    expect(clientOf(t).unread()['ana@example.org'], 1);
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Chats')));
    await t.pumpAndSettle();
    expect(find.text('📞 Missed call'), findsOneWidget);
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    expect(find.text('Incoming call · 5:03'), findsOneWidget);
    expect(find.text('Missed call'), findsOneWidget);
    // Typed, it is just a text.
    expect(CallNote.parse('📞 Missed call'), isNull);
    await close(t);
  });

  testWidgets('alerts tab: worst first, details on tap, empty state', (t) async {
    final feed = await open(t);
    await send(t, feed, board());
    expect(find.text('2'), findsOneWidget); // the badge
    await t.tap(find.text('Alerts'));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('PodCrashLooping')).dy, lessThan(t.getTopLeft(find.text('DiskFilling')).dy));
    expect(find.text('Critical for 4 min in immich'), findsOneWidget);
    expect(find.text('Check the logs of the previous run.'), findsNothing);
    await t.tap(find.byTooltip('Show details'));
    await t.pumpAndSettle();
    expect(find.text('Check the logs of the previous run.'), findsOneWidget);
    await send(t, feed, board(firing: []));
    expect(find.text('No active alerts'), findsOneWidget);
    await close(t);
  });

  testWidgets('tapping an alert copies its name', (t) async {
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    final feed = await open(t);
    await send(t, feed, board());
    await t.tap(find.text('Alerts'));
    await t.pumpAndSettle();
    await t.tap(find.text('PodCrashLooping'));
    await t.pumpAndSettle();
    expect(copied, 'PodCrashLooping');
    expect(find.text('Copied PodCrashLooping'), findsOneWidget);
    expect(find.text('Check the logs of the previous run.'), findsNothing);
    await close(t);
  });

  testWidgets('never says nothing is firing when the alerts could not be read', (t) async {
    final feed = await open(t);
    await send(t, feed, board(firing: [], alerts: Source(at: ago(9), error: 'Can\'t reach Alertmanager')));
    await t.tap(find.text('Alerts'));
    await t.pumpAndSettle();
    expect(find.text('Can\'t reach Alertmanager. Last updated 9 min ago.'), findsOneWidget);
    expect(find.text('No active alerts'), findsNothing);
    await close(t);
  });

  testWidgets('a lost connection says so, keeps the board and comes back', (t) async {
    final feed = await open(t);
    await send(t, feed, board());
    feed.addError(const ServerFailure('gone'));
    await t.pump();
    await t.pump();
    expect(find.textContaining('Not connected'), findsNothing); // not at the first failure
    expect(find.text('General'), findsOneWidget);
    await t.pump(const Duration(seconds: 2)); // the first retry
    feed.addError(const ServerFailure('gone'));
    await t.pump(const Duration(seconds: 4));
    expect(find.textContaining('Not connected'), findsNothing);
    feed.addError(const ServerFailure('gone'));
    await t.pump(const Duration(seconds: 5));
    await t.pump();
    expect(find.textContaining('Not connected. Last updated'), findsOneWidget);
    // Coming back to the app, it is given time again.
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
        AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    await t.pump();
    expect(find.textContaining('Not connected'), findsNothing);
    await send(t, feed, board());
    await t.pump(const Duration(seconds: 11));
    expect(find.textContaining('Not connected'), findsNothing);
    feed.addError(const WrongToken());
    await t.pump();
    await t.pump();
    expect(find.text('The server no longer accepts this token.'), findsOneWidget);
    await close(t);
  });

  testWidgets('setup checks the server before saving', (t) async {
    final store = MemoryStore();
    final feed = await open(t, store: store);
    // From Settings, once there is an account.
    unawaited(t.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => const SetupScreen())));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'http://board.example.org');
    await t.enterText(find.byType(TextField).last, 'secret');
    await t.tap(find.text('Connect'));
    await t.pump();
    expect(find.text('Enter the server\'s https address.'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'board.example.org');
    await t.tap(find.text('Connect'));
    await t.pump();
    feed.addError(const WrongToken());
    await t.pump();
    await t.pump();
    expect(find.text('Wrong token.'), findsOneWidget);
    expect(store.config, isNull);
    await t.tap(find.text('Connect'));
    await t.pump();
    await send(t, feed, board());
    expect(store.config!.url.toString(), 'https://board.example.org');
    await t.pump();
    await send(t, feed, board());
    expect(find.text('General'), findsOneWidget);
    await close(t);
  });

  for (final (what, size) in [('phone', const Size(390, 844)), ('tablet', const Size(1200, 800))]) {
    testWidgets('without a board server: only chats with people ($what)', (t) async {
      final (store, account, link, push) = (MemoryStore(), MemoryAccount(), FakeLink(), FakePush());
      link.refusesDevices = true;
      await open(t, size: size, store: store, account: account, link: link, push: push,
          registrar: (_, _, _) async => fail('there is no board server'));
      // Only the name: it says what is missing.
      expect(find.textContaining('Your whole address'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Address'), 'mel');
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();
      expect(find.textContaining('The server is missing.'), findsOneWidget);
      await picture(t, 'address-$what');
      await t.enterText(find.widgetWithText(TextField, 'Address'), 'mel@example.org');
      await t.enterText(find.widgetWithText(TextField, 'Password'), 'wrong');
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();
      expect(find.text('Refused.'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();
      expect(account.account!.address, 'mel@example.org');
      expect(find.byType(HomeScreen), findsOneWidget);

      // Registers with the chat server once connected, and again when refused.
      push.token.add('ab12');
      await t.pumpAndSettle();
      expect(link.notified, isEmpty);
      link.online();
      await t.pumpAndSettle();
      expect(link.notified, isEmpty);
      link.refusesDevices = false;
      await t.pump(const Duration(minutes: 2));
      await t.pumpAndSettle();
      expect(link.notified.single, containsPair('token', 'ab12'));
      expect(link.notified.single, containsPair('version', '0.5.0'));
      final id = link.notified.single['id'];

      expect(find.text('Agents'), findsNothing);
      expect(find.text('Alerts'), findsNothing);
      link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
      link.receive("<message from='ana@example.net/x' to='mel@example.org' type='chat' id='m1'><body>Hello Mel</body></message>");
      await t.pumpAndSettle();
      await t.tap(find.text('Ana'));
      await t.pumpAndSettle();
      expect(find.byType(ChatScreen), findsOneWidget);
      await t.enterText(messageOrPerson, 'Hi!');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pumpAndSettle();
      expect(link.sent.any((m) => m.firstTag('body')?.innerText() == 'Hi!'), isTrue);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();

      await settings(t, 'Privacy');
      expect(find.byType(SwitchListTile), findsNWidgets(4)); // what people see: three, and the counts
      if (size.width < 720) await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.text('Notifications'));
      await t.pumpAndSettle();
      expect(find.byType(SwitchListTile), findsNWidgets(2)); // people, and what they write
      await t.tap(find.widgetWithText(SwitchListTile, 'People'));
      await t.pumpAndSettle();
      expect(link.notified.last, {'id': id});
      await t.tap(find.widgetWithText(SwitchListTile, 'People'));
      await t.pumpAndSettle();
      expect(link.notified.last, containsPair('token', 'ab12'));
      if (size.width < 720) await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.text('mel@example.org'));
      await t.pumpAndSettle();
      await t.tap(find.text('Sign out'));
      await t.pumpAndSettle();
      expect(link.notified.last, {'id': id});
      expect(link.notified, hasLength(4));
      expect(account.account, isNull);
      expect(find.text('Paste invitation link'), findsOneWidget);
      await close(t);
    });
  }

  testWidgets('a board server can be added later, and takes over the notifications', (t) async {
    final (store, link, push) = (MemoryStore(), FakeLink(), FakePush());
    final asked = <Map<String, Object>?>[];
    final feed = await open(t, store: store, account: MemoryAccount(signedIn), link: link, push: push,
        registrar: (_, _, wants) async {
      asked.add(wants);
      return 204;
    });
    link.online();
    push.token.add('ab12');
    await t.pumpAndSettle();
    expect(link.notified, hasLength(1));
    await settings(t, 'About');
    await t.tap(find.text('Board server'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'board.example.org');
    await t.enterText(find.byType(TextField).last, 'secret');
    await t.tap(find.text('Connect'));
    await t.pump();
    await send(t, feed, board());
    await t.pumpAndSettle();
    expect(find.byType(SetupScreen), findsNothing);
    await send(t, feed, board());
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('board.example.org'), findsOneWidget);
    await t.tap(find.text('Notifications'));
    await t.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsNWidgets(4)); // people, what they write, agents and alerts
    expect(asked.last, containsPair('sessions', true));
    expect(link.notified, hasLength(1));
    await close(t);
  });

  String from(String session, String id, String body) => "<message from='$session@agents.example.org/s' "
      "to='me@example.org' type='chat' id='$id'><body>$body</body></message>";
  const prompt = 'Bash: flutter build ipa\n\nAnswer yes / always / no, or react 👍 / ❤️ / 👎.';

  testWidgets('chat: sign in, write, answer a prompt', (t) async {
    final account = MemoryAccount();
    final link = FakeLink();
    final feed = await open(t, account: account, link: link);
    await send(t, feed, board());
    await t.ensureVisible(find.text('Get Chops'));
    await t.pump();
    await t.tap(find.text('Get Chops'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Me@example.org');
    await t.enterText(find.byType(TextField).last, 'wrong');
    await t.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await t.pumpAndSettle();
    expect(find.text('Refused.'), findsOneWidget);
    expect(account.account, isNull);
    await t.enterText(find.byType(TextField).last, 'pw');
    await t.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await t.pumpAndSettle();
    expect(account.account!.address, 'me@example.org');
    link.online();
    await t.pumpAndSettle();
    expect(find.text('No messages yet.'), findsOneWidget);

    await t.enterText(messageField, 'How is the build?');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(link.sent.where((s) => s.firstTag('body')?.innerText() == 'How is the build?'), hasLength(1));
    expect(find.bySemanticsLabel(RegExp('Waiting to be sent')), findsOneWidget);
    link.listener.onConfirmed(link.sent.last.id!);
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Sent')), findsOneWidget);

    link.receive(from('getchops', 'p1', prompt));
    await t.pumpAndSettle();
    expect(find.text('Bash: flutter build ipa'), findsOneWidget);
    await t.tap(find.text('Always'));
    await t.pumpAndSettle();
    final reaction = link.sent.last.firstTag('reactions')!;
    expect((reaction.attributes['id'], reaction.children.single.innerText()), ('p1', '❤️'));
    expect(find.textContaining('Waiting for the agent'), findsOneWidget);
    link.receive("<message from='getchops@agents.example.org' to='me@example.org' type='chat' id='r'>"
        "<reactions xmlns='urn:xmpp:reactions:0' id='p1'><reaction>👌</reaction></reactions></message>");
    await t.pumpAndSettle();
    expect(find.widgetWithText(OutlinedButton, 'Always'), findsNothing);

    // Offline an answer is refused, a message waits.
    link.receive(from('getchops', 'p2', prompt));
    link.listener.onState(LinkState.lost);
    await t.pumpAndSettle();
    final before = link.sent.length;
    await t.tap(find.text('Yes'));
    await t.pump();
    expect(find.text('Not connected. Answer not sent.'), findsOneWidget);
    await t.pump(const Duration(seconds: 11));
    await t.pump();
    expect(find.textContaining('Messages will be sent later'), findsOneWidget);
    expect(link.sent, hasLength(before));
    await close(t);
  });

  testWidgets('replies to a message with a swipe, and a quote leads back to it', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    link.receive(from('home', 'q', 'Shall I merge the old one?'));
    for (var i = 0; i < 90; i++) {
      link.receive(from('home', 'n$i', 'Line $i of the news\nand more of it'));
    }
    link.receive(from('home', 'z', 'Anything else?'));
    await t.pumpAndSettle();
    final last = find.text('Anything else?', findRichText: true);
    // Not far enough, then up instead of sideways: nothing.
    await t.drag(last, const Offset(50, 0));
    await t.pumpAndSettle();
    expect(find.byTooltip('Cancel reply'), findsNothing);
    await t.drag(last, const Offset(120, 0));
    await t.pumpAndSettle();
    expect(find.byTooltip('Cancel reply'), findsOneWidget);
    await t.tap(find.byTooltip('Cancel reply'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Cancel reply'), findsNothing);
    await t.drag(last, const Offset(120, 0));
    await t.pumpAndSettle();
    await t.enterText(messageField, 'No');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Cancel reply'), findsNothing);
    final sent = link.sent.lastWhere((s) => s.firstTag('body') != null);
    expect(sent.firstTag('body')!.innerText(), '> Anything else?\nNo');
    expect(sent.firstTag('reply')!.attributes, containsPair('id', 'z'));
    expect(sent.firstTag('reply')!.attributes['to'], 'home@agents.example.org');

    // The session answers the first message, far up.
    link.receive("<message from='home@agents.example.org/s' to='me@example.org' type='chat' id='a'>"
        "<body>&gt; Shall I merge the old one?\nI did</body><reply xmlns='urn:xmpp:reply:0' id='q'/>"
        "<fallback xmlns='urn:xmpp:fallback:0' for='urn:xmpp:reply:0'><body start='0' end='29'/></fallback></message>");
    await t.pumpAndSettle();
    expect(find.text('I did', findRichText: true), findsOneWidget);
    expect(find.text('Shall I merge the old one?', findRichText: true), findsOneWidget); // the quote
    await t.tap(find.text('Shall I merge the old one?'));
    await t.pumpAndSettle();
    expect(find.text('I did', findRichText: true), findsNothing);
    expect(find.text('Shall I merge the old one?', findRichText: true), findsOneWidget); // itself
    await t.pump(const Duration(seconds: 3));
    await close(t);
  });

  testWidgets('offers "always" only where the prompt has it', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    link.receive(from('home', 'p1', prompt));
    await t.pumpAndSettle();
    expect(find.text('Always'), findsOneWidget);
    link.receive(from('home', 'p2', 'Bash: a && b\n\nAnswer yes / no, or react 👍 / 👎.'));
    await t.pumpAndSettle();
    expect(find.text('Always'), findsNothing);
    expect(find.text('Yes'), findsOneWidget);
    expect(find.text('No'), findsOneWidget);
    expect(find.text('Bash: a && b', findRichText: true), findsOneWidget);
    await close(t);
  });

  testWidgets('Quinn asks with buttons, and the answer is a reply', (t) async {
    if (shots != null) await fonts(t);
    const bot = 'quinn@chat.merlot.family';
    final link = FakeLink()..roster[bot] = {'subscription': 'both', 'name': 'Quinn'};
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    final client = clientOf(t);
    await t.scrollUntilVisible(find.text('Quinn'), 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Quinn'));
    await t.pumpAndSettle();
    // It has no opinion for a poll, but it can play.
    await t.tap(find.byTooltip('Attach'));
    await t.pumpAndSettle();
    expect(find.text('Poll'), findsNothing);
    await t.tap(find.text('Game'));
    await t.pumpAndSettle();
    // That one needs others: it is shown, but does nothing.
    await t.ensureVisible(find.text('Draw and guess'));
    await t.pumpAndSettle();
    await t.tap(find.text('Draw and guess'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(find.text('Needs other players'), findsOneWidget);
    expect(find.text('Multiplayer'), findsNothing);
    await t.ensureVisible(find.text('Tic-tac-toe'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tic-tac-toe'));
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(client.store.messages(bot).first.body, contains('Allowed: 1 2 3 4 5 6 7 8 9'));
    expect(find.text("Quinn's turn"), findsWidgets);
    // Closed, a button leads back to it, whoever's turn it is.
    expect(find.byTooltip('Open the game'), findsNothing);
    await t.tap(find.byTooltip('Close game'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Open the game'));
    await t.pumpAndSettle();
    expect(find.byType(GamePanel), findsOneWidget);
    expect(find.byTooltip('Open the game'), findsNothing);
    await t.tap(find.byTooltip('Close game'));
    await t.pumpAndSettle();
    if (shots != null) {
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/game-button.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }
    void says(String id, String body, {int after = 0, bool mine = false}) {
      client.store.addAll([
        Incoming(chat: bot, mine: mine, at: DateTime.now().toUtc().add(Duration(seconds: after)), id: id, body: body, secrecy: Secrecy.encrypted),
      ]);
      client.write(bot, '');
    }

    // What doesn't count is said to it, three times at the most.
    final said = client.store.messages(bot).first.body, id = RegExp('id: (\\w+)').firstMatch(said)![1]!;
    for (var i = 1; i <= 5; i++) {
      says('g$i', 'My move:\n🕹 Tic-tac-toe: move 1\ngame: ttt, id: $id, move: 1, play: 12', after: 2 * i);
      await t.pumpAndSettle();
      expect(client.store.messages(bot).where((m) => m.mine && m.body.contains('play: go')), hasLength(min(i, 3)));
    }
    says('g6', '🕹 Tic-tac-toe: move 1\ngame: ttt, id: $id, move: 1, play: 5', after: 12);
    await t.pumpAndSettle();
    expect(client.games(bot)[id]!.turnOf(client.account), true);

    says('p1', "I'd like to run this:\n```bash\nls | wc -l\n```\nAnswer yes / no.", after: 14);
    await t.pumpAndSettle();
    expect(find.byTooltip('Picture options'), findsNothing);
    expect(find.text('Always'), findsNothing);
    expect(find.textContaining('Answer yes', findRichText: true), findsNothing);
    expect(find.text('Run a command?'), findsOneWidget);
    await t.tap(find.text('Allow'));
    await t.pumpAndSettle();
    final answer = client.store.messages(bot).first;
    expect((answer.mine, answer.body, answer.quote!.id, answer.myReaction), (true, 'Yes', 'p1', null));
    // Once is enough.
    expect(find.text('Allow'), findsNothing);
    expect(find.text('Allowed'), findsOneWidget);
    says('p2', 'And this?\nAnswer yes / no.', after: 20);
    await t.pumpAndSettle();
    expect(find.widgetWithText(OutlinedButton, 'No'), findsOneWidget);
    link.listener.onState(LinkState.lost);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(OutlinedButton, 'No'));
    await t.pumpAndSettle();
    expect(find.textContaining('Not connected'), findsOneWidget);
    expect(client.store.messages(bot).first.id, 'p2');
    await t.pumpAndSettle(const Duration(seconds: 5));
    await close(t);
  });

  testWidgets('a permission prompt is a card, and a line once it is answered', (t) async {
    if (shots != null) await fonts(t);
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    final command = [for (var i = 1; i <= 12; i++) 'git fetch origin branch-$i'].join('\n');
    String asks(String text, [String how = 'yes / always / no, or react 👍 / ❤️ / 👎.']) => '$text\n\nAnswer $how';
    link.receive(from('home', 'p1', asks('home needs permission for Bash:\ngit push origin main\n(Push the fix to GitHub)')));
    await t.pumpAndSettle();
    expect((find.text('Run a command?').evaluate().length, find.text('Push the fix to GitHub').evaluate().length), (1, 1));
    expect(find.text('git push origin main', findRichText: true), findsOneWidget);
    expect(find.text('Show all'), findsNothing);
    if (shots != null) await _shoot(t, 'request');
    await t.tap(find.text('Allow'));
    await t.pumpAndSettle();
    expect(link.sent.last.firstTag('reactions')!.children.single.innerText(), '👍');
    expect(find.text('Allowed'), findsNothing, reason: 'the agent has not taken it yet');
    void taken(String id) => link.receive("<message from='home@agents.example.org' to='me@example.org' type='chat' id='r$id'>"
        "<reactions xmlns='urn:xmpp:reactions:0' id='$id'><reaction>👌</reaction></reactions></message>");
    taken('p1');
    await t.pumpAndSettle();
    expect((find.text('Allowed').evaluate().length, find.text('Allow').evaluate().length, find.text('👌').evaluate().length), (1, 0, 0));
    expect(find.text('git push origin main', findRichText: true), findsNothing);
    await t.tap(find.text('Allowed'));
    await t.pumpAndSettle();
    expect(find.text('git push origin main', findRichText: true), findsOneWidget);
    await t.tap(find.text('Allowed'));
    await t.pumpAndSettle();

    // A long one says that there is more, and one without "always" has no such button.
    link.receive(from('home', 'p2', asks('home needs permission for Bash:\n$command\n(Fetch the branches)', 'yes / no, or react 👍 / 👎.')));
    await t.pumpAndSettle();
    expect((find.text('Show all').evaluate().length, find.text('Always').evaluate().length), (1, 0));
    if (shots != null) await _shoot(t, 'request-long');
    await t.ensureVisible(find.text('Show all'));
    await t.tap(find.text('Show all'));
    await t.pumpAndSettle();
    expect(find.text('Show less'), findsOneWidget);
    await t.ensureVisible(find.text('Deny'));
    await t.pumpAndSettle();
    await t.tap(find.text('Deny'));
    taken('p2');
    await t.pumpAndSettle();
    expect(find.text('Denied'), findsOneWidget);

    // Answered in the terminal: nothing says how.
    link.receive(from('home', 'p3', asks('home needs permission for WebFetch:\nhttps://example.org')));
    link.receive(from('home', 'n', 'Done.'));
    await t.pumpAndSettle();
    expect(find.text('No longer open'), findsOneWidget);
    link.receive(from('home', 'p4', asks('home needs permission for Edit:\n/data/a.dart')));
    await t.pumpAndSettle();
    expect((find.text('Change a file?').evaluate().length, find.text('Always').evaluate().length), (1, 1));
    if (shots != null) await _shoot(t, 'request-after');
    await close(t);
  });

  testWidgets('reacts to a message, and takes it back', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    link.receive(from('home', 'q', 'Shall I merge it?'));
    await t.pumpAndSettle();
    List<String> sent() =>
        [for (final r in link.sent.last.firstTag('reactions')!.children) r.innerText()];
    await t.longPress(find.byType(PressArea));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('React with 👍'));
    await t.pumpAndSettle();
    expect(link.sent.last.firstTag('reactions')!.attributes['id'], 'q');
    expect(sent(), ['👍']);
    expect(find.text('👍'), findsOneWidget);
    await t.longPress(find.byType(PressArea));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Remove 👍'));
    await t.pumpAndSettle();
    expect(sent(), isEmpty);
    expect(find.text('👍'), findsNothing);
    // Any other emoji, which is then there to take away.
    await t.longPress(find.byType(PressArea));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Another emoji'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'rocket');
    await t.pumpAndSettle();
    await t.tap(find.text('🚀').last);
    await t.pumpAndSettle();
    expect(sent(), ['🚀']);
    await t.longPress(find.byType(PressArea));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.tap(find.byTooltip('Remove 🚀'));
    await t.pumpAndSettle();
    expect(sent(), isEmpty);
    // A prompt has its buttons instead.
    link.receive(from('home', 'p', prompt));
    await t.pumpAndSettle();
    expect(find.byType(PressArea), findsOneWidget);
    await close(t);
  });

  test('finds the code blocks in a message', () {
    List<(String, String?)> split(String s) => [for (final p in pieces(s)) (p.text, p.language)];
    expect(split('Just text\n  with `code`'), [('Just text\n  with `code`', null)]);
    expect(split('Run:\n```shell\nP=x\n  ls\n```\nthen\n\n```\nplain\n```'),
        [('Run:', null), ('P=x\n  ls', 'shell'), ('then', null), ('plain', '')]);
    expect(split('Cut off:\n```Go\nx := 1\ny'), [('Cut off:', null), ('x := 1\ny', 'go')]);
    expect(split('empty\n```\n```'), [('empty\n```\n```', null)]);
    expect(split('a ``` b'), [('a ``` b', null)]);
  });

  testWidgets('code has a box, colours and a copy button', (t) async {
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    const code = 'P=project\nif [ -n "\$P" ]; then echo "a very long line that does not fit on a phone at all"; fi # done';
    link.receive(from('home', 'c', 'Run `this` now:\n```shell\n${code.replaceAll('"', '&quot;')}\n```\nand tell me'));
    await t.pumpAndSettle();
    expect(find.text('Run this now:', findRichText: true), findsOneWidget);
    expect(find.textContaining('```', findRichText: true), findsNothing);
    final box = t.widget<SelectableText>(
        find.descendant(of: find.byType(CodeBlock), matching: find.byType(SelectableText)));
    expect(box.textSpan!.toPlainText(), code);
    final colours = <Color?>{};
    box.textSpan!.visitChildren((s) {
      colours.add(s.style?.color);
      return true;
    });
    expect(colours.length, greaterThan(2));
    await t.tap(find.text('Copy'));
    await t.pump();
    expect(copied, code);
    expect(find.text('Copied'), findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(find.text('Copy'), findsOneWidget);
    // In a line of text, a tap on it does.
    final line = t.allRenderObjects.whereType<RenderEditable>().firstWhere((r) => r.text!.toPlainText() == 'Run this now:');
    await t.tapAt(line.localToGlobal(line.getRectForComposingRange(const TextRange(start: 4, end: 8))!.center));
    await t.pumpAndSettle();
    expect(copied, 'this');
    expect(find.text('Copied: this'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 3));
    await close(t);
  });

  testWidgets('the menu of a message, by where it is pressed', (t) async {
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    final phone = !onComputer;
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    const text = 'See https://example.org/a and https://example.org/b?x=1 for more';
    link.receive(from('home', 'd', text));
    await t.pumpAndSettle();
    final shown = t.allRenderObjects.whereType<RenderEditable>().firstWhere((r) => r.text!.toPlainText().startsWith('See '));
    Offset at(String word) => shown.localToGlobal(shown
        .getBoxesForSelection(TextSelection(baseOffset: text.indexOf(word), extentOffset: text.indexOf(word) + word.length))
        .first
        .toRect()
        .center);
    Future<void> press(Offset at) async {
      phone ? await t.longPressAt(at) : await t.tapAt(at, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.byTooltip('React with 👍'), findsOneWidget);
      expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
    }

    Future<void> choose(String what) async {
      await t.tap(find.text(what));
      // Until what says "Copied" is gone, which is over the message.
      await t.pumpAndSettle();
      await t.pumpAndSettle(const Duration(seconds: 3));
    }

    await press(at('/a'));
    await choose('Copy link');
    expect(copied, 'https://example.org/a');
    await press(at('x=1'));
    await choose('Copy link');
    expect(copied, 'https://example.org/b?x=1');
    await press(at('more'));
    expect(find.text('Copy link'), findsNothing);
    expect(find.text('Select text'), phone ? findsOneWidget : findsNothing);
    expect(find.byTooltip('Message options'), findsNothing);
    await choose('Copy');
    expect(copied, text);
    if (phone) {
      await press(at('more'));
      await choose('Select text');
      expect(find.descendant(of: find.byType(BottomSheet), matching: find.text(text)), findsOneWidget);
      await t.binding.handlePopRoute();
    } else {
      // Without a mouse.
      final message = Focus.of(t.element(find.byType(PressArea).first));
      for (final key in [LogicalKeyboardKey.contextMenu, LogicalKeyboardKey.enter]) {
        message.requestFocus();
        await t.pump();
        await t.sendKeyEvent(key);
        await t.pumpAndSettle();
        expect(find.text('Copy'), findsOneWidget);
        // It is in the menu, and can go through it.
        expect(Focus.of(t.element(find.text('👍'))).hasPrimaryFocus, isTrue);
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pump();
        expect(Focus.of(t.element(find.text('Reply'))).hasPrimaryFocus, isTrue);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(find.text('Copy'), findsNothing);
      }
      // Only what is selected.
      final box = shown.localToGlobal(Offset.zero);
      await t.dragFrom(box + const Offset(1, 5), at('See') - box + const Offset(14, 0), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      final part = shown.selection!.textInside(text);
      expect(part, isNotEmpty);
      // Not when something else is pressed.
      await press(at('more'));
      await choose('Copy');
      expect(copied, text);
      expect(shown.selection!.textInside(text), part);
      await press(at('See'));
      await choose('Copy');
      expect(copied, part);
    }
    await t.pumpAndSettle(const Duration(seconds: 3));
    await close(t);
  }, variant: const TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS, TargetPlatform.macOS, TargetPlatform.windows}));

  testWidgets('Markdown in a message of an agent, also in what is searched', (t) async {
    debugDisableShadows = shots == null;
    if (shots != null) await fonts(t);
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    link.receive(from('home', 'c', '## Two things\n**Backups** work again, see [the PR](https://a.example/924).\n'
        '- [x] merged\n- [ ] `kubectl` in snake_case_name\n- src/**/*.dart\n&gt; Is it live?\n~~Tomorrow~~ Today'));
    await t.pumpAndSettle();
    const shown = 'Two things\nBackups work again, see the PR.\n☑ merged\n☐ kubectl in snake_case_name\n• src/**/*.dart\n▎ Is it live?\nTomorrow Today';
    final line = t.widget<SelectableText>(find.byWidgetPredicate((w) => w is SelectableText && w.textSpan?.toPlainText() == shown));
    TextStyle? style(String of) {
      TextStyle? found;
      line.textSpan!.visitChildren((s) {
        if (s is TextSpan && s.text == of) found = s.style;
        return found == null;
      });
      return found;
    }

    expect(style('Backups')!.fontWeight, FontWeight.w700);
    expect(style('Two things')!.fontSize, greaterThan(15));
    expect(style('Tomorrow')!.decoration, TextDecoration.lineThrough);
    expect(style('the PR')!.decoration, TextDecoration.underline);
    if (shots != null) {
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/markdown.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }
    debugDisableShadows = true;
    await close(t);
  });

  group('the details beside a chat', () {
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<_Window?> start(WidgetTester t, double width, {bool mac = false}) async {
      if (shots != null) await fonts(t);
      final link = FakeLink(), watch = _Watch(), window = mac ? _Window(t) : null;
      watch.now = Steps(steps: [AgentStep(id: 'e', kind: StepKind.did, title: 'Read the changelog', at: ago(2), running: true)], subagents: const []);
      final feed = await open(t, size: Size(width, 820), account: MemoryAccount(signedIn), link: link, watch: watch, window: window);
      await send(t, feed, board(canWatch: true));
      await t.pump();
      link.online();
      await t.pumpAndSettle();
      await t.tap(find.text('Home'));
      await settle(t);
      await t.tap(find.byType(StepsLine));
      await settle(t);
      return window;
    }

    double wide(WidgetTester t, Type what) => t.getSize(find.byType(what)).width;

    for (final (width, list) in [(1366.0, true), (1240.0, true), (1180.0, true), (1100.0, true), (1024.0, true), (834.0, false), (744.0, false)]) {
      testWidgets('are there at $width', (t) async {
        await start(t, width);
        expect(find.byType(StepsPage), findsNothing);
        expect(wide(t, StepsView), greaterThanOrEqualTo(318));
        expect(wide(t, ChatScreen), greaterThanOrEqualTo(338));
        expect(find.byType(SessionsView), list ? findsOneWidget : findsNothing);
        if (shots != null) {
          final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
          await t.runAsync(() async {
            final png = await (await box.toImage()).toByteData(format: ui.ImageByteFormat.png);
            await File('$shots/details-${width.round()}.png').writeAsBytes(png!.buffer.asUint8List());
          });
        }
        await t.tap(find.byType(StepsLine));
        await settle(t);
        expect((find.byType(StepsView).evaluate().length, find.byType(SessionsView).evaluate().length), (0, 1));
      });
    }

    testWidgets('make room for the list when a tab is tapped', (t) async {
      await start(t, 834);
      await t.tap(find.text('Agents'));
      await settle(t);
      expect((find.byType(StepsView).evaluate().length, find.byType(SessionsView).evaluate().length, find.byType(ChatScreen).evaluate().length), (0, 1, 1));
    });

    for (final narrow in [600.0, 900.0]) {
      testWidgets('get a window of $narrow wider, and back', (t) async {
        final window = (await start(t, narrow, mac: true))!;
        expect((window.width, window.asked.join()), (1180, '1180.0'));
        expect((find.byType(StepsView).evaluate().length, find.byType(StepsPage).evaluate().length, find.byType(SessionsView).evaluate().length), (1, 0, 1));
        await t.tap(find.byTooltip('Close'));
        await settle(t);
        expect((window.width, find.byType(StepsView).evaluate().length, find.byType(ChatScreen).evaluate().length), (narrow, 0, 1));
      });
    }

    testWidgets('go with the chat', (t) async {
      final window = (await start(t, 900, mac: true))!;
      final container = ProviderScope.containerOf(t.element(find.byType(ChatScreen)));
      container.read(openChatProvider.notifier).open(AgentPeer(container.read(boardProvider).board!.sessions.firstWhere((s) => s.name != 'home' && s.state != SessionState.offline)));
      await settle(t);
      expect(container.read(watchedProvider)?.agent, isNot('home'));
      expect(find.byType(StepsView), findsOneWidget);
      container.read(openChatProvider.notifier).close();
      await settle(t);
      expect((find.byType(StepsView).evaluate().length, window.width, window.asked.length), (0, 900, 1));
    });
  });

  test('the changelog is read', () {
    expect(releasesOf('# dispatch-app\n\n## 0.2.0\n\n### Minor Changes\n\n- 43bea8d: One.\n\n  More of it.\n- abc: not a commit\n\n### Patch Changes\n\n- 0ad8765: Two.\n\n## 0.1.0\n').map((r) => (r.version, r.changes.join('|'))),
        [('0.2.0', 'One.\nMore of it.|abc: not a commit|Two.')]);
  });

  testWidgets('what is new is in the settings', (t) async {
    final feed = await open(t);
    await send(t, feed, board());
    await settings(t, 'About');
    expect(find.text('What\'s new'), findsNWidgets(3));
    await t.runAsync(() => rootBundle.loadString('CHANGELOG.md'));
    await t.tap(find.text('App'));
    final releases = releasesOf(File('CHANGELOG.md').readAsStringSync());
    for (var i = 0; i < 40 && find.text(releases.first.version).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpAndSettle();
    expect(find.text(releases.first.version), findsOneWidget);
    expect(find.text(releases.first.changes.first), findsOneWidget);
    await t.scrollUntilVisible(find.text(releases.last.version), 1000, scrollable: find.byType(Scrollable).last, maxScrolls: 200);
    expect(t.takeException(), isNull);
    await close(t);
  });

  test('nobody is named in a changelog, which others can read', () {
    for (final f in [File('CHANGELOG.md'), File('../server/CHANGELOG.md'), File('../server/cmd/agent-server/CHANGELOG.md'), ...Directory('../.changeset').listSync().whereType<File>()]) {
      expect(f.readAsStringSync(), isNot(matches(RegExp('scott|quinn', caseSensitive: false))), reason: f.path);
    }
  });

  testWidgets('a version that is not installed yet comes first', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        releasesProvider(Part.app).overrideWith((_) async => [(version: '0.2.0', changes: ['B'])]),
        newerReleasesProvider('0.2.0').overrideWith((_) async => [(version: '0.3.0', changes: ['A'])]),
      ],
      child: const MaterialApp(home: ChangesScreen(Part.app, version: '0.2.0')),
    ));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('0.3.0 · not installed yet')).dy, lessThan(t.getTopLeft(find.text('0.2.0 · installed')).dy));
    expect([isNewer('0.10.0', '0.9.1'), isNewer('0.9.1', '0.9.1 (42)'), isNewer('', '0.1.0'), isNewer('0.9.0', '0.10.0')], [true, false, false, false]);
  });

  testWidgets('a server says what is new in it, or not', (t) async {
    Future<void> show(Future<List<Release>> Function() releases) async {
      await t.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [releasesProvider(Part.agents).overrideWith((_) => releases())],
        child: const MaterialApp(home: ChangesScreen(Part.agents, version: '0.2.0')),
      ));
      await t.pumpAndSettle();
    }

    await show(() async => [(version: '0.3.0', changes: ['A']), (version: '0.2.0', changes: ['B'])]);
    expect((find.text('0.3.0').evaluate().length, find.text('0.2.0 · installed').evaluate().length, find.text('Agent server').evaluate().length), (1, 1, 1));
    await show(() async => throw const ServerFailure('404'));
    expect(find.textContaining('load the changes from the server'), findsOneWidget);
  });

  testWidgets('files dragged in on the iPad are added to the message', (t) async {
    final folder = Directory.systemTemp.createTempSync('drops');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/plan.txt')..writeAsStringSync('x');
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link, size: const Size(1194, 834));
    await send(t, feed, board());
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    Future<void> say(String what, [Object? files]) async {
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
          'dispatch/drops', const StandardMethodCodec().encodeMethodCall(MethodCall(what, files)), (_) {});
      await t.pumpAndSettle();
    }

    final hint = find.text('Drop to attach');
    await say('over');
    expect(hint, findsOneWidget);
    await say('left');
    expect(hint, findsNothing);
    await say('over');
    await say('dropped', [{'path': file.path, 'mime': 'text/plain'}]);
    // Reading the file takes real time, on a busy machine more of it.
    final added = find.byTooltip('Remove plan.txt');
    for (var i = 0; i < 250 && added.evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pumpAndSettle();
    }
    expect(hint, findsNothing);
    expect(added, findsOneWidget);
    await close(t);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('an agent\'s questions are answered one at a time', (t) async {
    if (shots != null) await fonts(t);
    final link = FakeLink(), watch = _Watch()..refuses = 'that question is not open any more';
    final feed = await open(t, account: MemoryAccount(signedIn), link: link, watch: watch, kept: {'look_style': '{"look":"ocean","motif":"fish"}'});
    const asking = Asking('q1', [
      Question('Which day suits you for the update?', [(label: 'Saturday (Recommended)', description: 'Nobody needs the server then.'), (label: 'Monday', description: '')]),
      Question('What should go along?', [(label: 'The database', description: 'Needs ten minutes more.'), (label: 'The certificates', description: ''), (label: 'The logs', description: '')], many: true),
    ]);
    await send(t, feed, board(canWatch: true, asking: asking));
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    expect((find.text('Home asks: 1 of 2').evaluate().length, find.byType(StepsLine).evaluate().length), (1, 0));
    FilledButton button(String label) => t.widget(find.widgetWithText(FilledButton, label));
    expect(button('Next').onPressed, isNull);
    await t.tap(find.text('Monday'));
    await t.pumpAndSettle();
    if (shots != null) {
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/form.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }
    // Words of one's own take the place of a choice.
    final own = find.descendant(of: find.byType(FormCard), matching: find.byType(TextField));
    await t.enterText(own, 'Sunday');
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.radio_button_checked), findsNothing);
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    expect(find.text('Home asks: 2 of 2'), findsOneWidget);
    // Folded away and back, with what was chosen.
    await t.tap(find.text('The logs'));
    await t.tap(find.text('The database'));
    await t.pumpAndSettle();
    await t.tap(find.text('Home asks: 2 of 2'));
    await t.pumpAndSettle();
    expect(find.text('The logs'), findsNothing);
    await t.tap(find.text('Home asks: 2 of 2'));
    // The board comes again all the time.
    await send(t, feed, board(canWatch: true, asking: const Asking('q1', [Question('x', [])])));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.check_box), findsNWidgets(2));
    await t.ensureVisible(own);
    await t.enterText(own, 'the mail');
    await t.pumpAndSettle();
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    expect(watch.asked.last, 'home q1 {Which day suits you for the update?: Sunday, What should go along?: The database, The logs, the mail}');
    expect(find.text('Not sent: that question is not open any more.'), findsOneWidget);
    watch.refuses = null;
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    expect(find.text('Sent to Home'), findsOneWidget);
    await send(t, feed, board(canWatch: true));
    await t.pumpAndSettle();
    expect((find.byType(FormCard).evaluate().length, find.byType(StepsLine).evaluate().length), (0, 1));
  });

  for (final wide in [false, true]) {
    testWidgets('shows what an agent does, ${wide ? 'beside the chat' : 'on a page'}', (t) async {
      if (shots != null) await fonts(t);
      final link = FakeLink(), watch = _Watch();
      watch.now = Steps(steps: [
        AgentStep(id: 'a', kind: StepKind.asked, title: 'Look at the pull requests', at: ago(12), end: ago(12)),
        AgentStep(id: 'b', kind: StepKind.did, title: 'Watch the build', at: ago(11), running: true, background: true),
        AgentStep(id: 'c', kind: StepKind.said, title: 'I begin with the changelog.', at: ago(11), end: ago(11)),
        AgentStep(id: 'd', kind: StepKind.did, title: 'Run the tests', at: ago(10), end: ago(6), failed: true),
        AgentStep(id: 'e', kind: StepKind.did, title: 'Read the changelog', at: ago(2), running: true),
      ], subagents: const [
        Subagent(id: 's1', title: 'Find the breaking change', kind: 'Explore', running: true),
      ]);
      final feed = await open(t, size: wide ? const Size(1300, 844) : const Size(390, 844), account: MemoryAccount(signedIn), link: link, watch: watch);
      await send(t, feed, board());
      await t.pump();
      link.online();
      await t.pumpAndSettle();
      await t.tap(find.text('Home'));
      await t.pumpAndSettle();
      // The server can't tell.
      expect(find.byType(StepsLine), findsNothing);
      await send(t, feed, board(canWatch: true));
      await t.pumpAndSettle();
      expect(find.text('2 subagents'), findsOneWidget);
      expect(watch.asked, isEmpty);
      Future<void> settle() async {
        // What runs turns without an end.
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }

      await t.tap(find.byType(StepsLine));
      await settle();
      expect(find.byType(StepsLine), wide ? findsOneWidget : findsNothing);
      expect(find.text('Details'), findsOneWidget);
      expect(watch.asked, ['home']);
      expect(find.text('In the background'), findsOneWidget);
      expect(find.text('4 min'), findsOneWidget);
      double at(String text) => t.getTopLeft(find.descendant(of: find.byType(StepsView), matching: find.text(text))).dy;
      expect(at('Read the changelog'), lessThan(at('Run the tests')));
      expect(at('Watch the build'), lessThan(at('Find the breaking change')));
      await t.tap(find.text('Run the tests'));
      await settle();
      expect((find.text('go test ./...').evaluate().length, find.text('ok d').evaluate().length), (1, 1));
      if (shots != null) {
        final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
        await t.runAsync(() async {
          final png = await (await box.toImage(pixelRatio: wide ? 1 : 2)).toByteData(format: ui.ImageByteFormat.png);
          await File('$shots/steps-${wide ? 'wide' : 'phone'}.png').writeAsBytes(png!.buffer.asUint8List());
        });
      }
      await t.tap(find.text('Run the tests'));
      await settle();
      expect(find.text('ok d'), findsNothing);
      // A picture shows as one, and larger with a tap.
      await t.tap(find.descendant(of: find.byType(StepsView), matching: find.text('Read the changelog')));
      await settle();
      expect((find.text('[image]').evaluate().length, find.text('No output yet.').evaluate().length, find.bySemanticsLabel('Picture').evaluate().length), (0, 0, 1));
      // It has no size here, as it isn't decoded.
      t.widget<GestureDetector>(find.ancestor(of: find.byType(Image), matching: find.byType(GestureDetector)).first).onTap!();
      await settle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await t.tap(find.byType(CloseButton));
      await settle();
      await t.tap(find.descendant(of: find.byType(StepsView), matching: find.text('Read the changelog')));
      await settle();
      // It is read again while the agent works.
      watch.asked.clear();
      await t.pump(const Duration(seconds: 3));
      expect(watch.asked, ['home']);

      await t.tap(find.byTooltip('Stop'));
      await settle();
      await t.tap(find.widgetWithText(FilledButton, 'Stop'));
      await settle();
      expect(watch.asked, contains('stop home'));
      expect(find.text('Home was stopped.'), findsWidgets);

      // A subagent, and back one after the other.
      await t.tap(find.text('Find the breaking change'));
      await settle();
      expect((find.text('Look for it').evaluate().length, watch.asked.last, find.byTooltip('Stop').evaluate().length), (1, 'home s1', 0));
      await t.binding.handlePopRoute();
      await settle();
      expect(find.text('Details'), findsOneWidget);
      await t.binding.handlePopRoute();
      await settle();
      expect(find.byType(StepsView), findsNothing);
      expect(find.byType(StepsLine), findsOneWidget);
      watch.asked.clear();
      await t.pump(const Duration(seconds: 9));
      expect(watch.asked, isEmpty);
      await close(t);
    });
  }

  testWidgets('lists the reminders, sets, changes and deletes them', (t) async {
    if (Platform.environment['SHOTS'] != null) await fonts(t);
    final list = _Reminders([
      Reminder(id: 1, text: 'Move the notes bot to the new servers, before February.', agent: 'home', by: 'home', at: ago(-12 * 24 * 60), start: true),
      Reminder(id: 2, text: 'Look at the backups', agent: 'getchops', at: ago(-20 * 24 * 60), every: Every.month, start: true, notify: false, trouble: 'something half-typed is in its input box'),
      Reminder(id: 3, text: 'Water the plants', at: ago(60), last: ago(60), done: true),
    ]);
    final feed = await open(t, more: [remindersProvider.overrideWithValue(list)]);
    await send(t, feed, board());
    expect(find.byTooltip('Reminders'), findsNothing); // an older server
    await send(t, feed, board(canRemind: true));
    await look(t, 'reminders_button');
    list.refusal = 'the server can\'t be reached';
    await t.tap(find.byTooltip('Reminders'));
    await t.pumpAndSettle();
    expect(find.text('the server can\'t be reached'), findsOneWidget);
    list.refusal = null;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('Home · set by Home'), findsOneWidget);
    expect(find.text('Get Chops · Every month'), findsOneWidget);
    expect(find.text('Not delivered yet: something half-typed is in its input box'), findsOneWidget);
    expect(t.getTopLeft(find.text('Past')).dy, lessThan(t.getTopLeft(find.text('Water the plants')).dy));
    await look(t, 'reminders');

    // One of the two stays on.
    FilterChip chip(String label, int i) => t.widget(find.widgetWithText(FilterChip, label).at(i));
    expect(chip('Start the agent', 1).onSelected, isNull);
    await t.tap(find.widgetWithText(FilterChip, 'Notify me').first);
    await t.pumpAndSettle();
    final home = list.all.firstWhere((r) => r.id == 1);
    expect((home.start, home.notify), (true, false));
    expect(chip('Start the agent', 0).onSelected, isNull);

    // A new one, only for the user until an agent is chosen.
    await t.tap(find.text('New reminder'));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed, isNull);
    await t.enterText(find.widgetWithText(TextField, 'What about?'), 'Bins');
    await t.pump();
    expect(find.byType(SwitchListTile), findsNothing);
    await t.tap(find.text('None, only for me'));
    await t.pumpAndSettle();
    await t.tap(find.text('Stitches').last);
    await t.pumpAndSettle();
    expect([for (final s in t.widgetList<SwitchListTile>(find.byType(SwitchListTile))) s.value], [true, true]);
    await look(t, 'reminder_new');
    list.refusal = 'that time is over';
    await t.ensureVisible(find.text('Save'));
    await t.tap(find.text('Save'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Save'), findsOneWidget); // still open, with what was typed
    list.refusal = null;
    await t.pumpAndSettle(const Duration(seconds: 5));
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final made = list.all.firstWhere((r) => r.id == 9), at = made.at.toLocal(), tomorrow = DateTime.now().add(const Duration(days: 1));
    expect((made.text, made.agent, made.start, made.notify, at.hour, at.minute, at.day), ('Bins', 'stitches', true, true, 9, 0, tomorrow.day));

    await t.tap(find.text('Bins'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Delete'));
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(find.text('Bins'), findsNothing);
    await close(t);
  });

  testWidgets('asks an agent to wrap up, where the server can', (t) async {
    final link = FakeLink();
    final asked = <String>[];
    String? refusal;
    final feed = await open(t, account: MemoryAccount(signedIn), link: link, wrapUp: (_, agent) async {
      asked.add(agent);
      return refusal;
    });
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    Future<void> menu(String agent) async {
      await t.tap(find.text(agent));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
    }

    Future<void> back() async {
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    }

    await menu('Home');
    expect(find.text('Wrap up'), findsNothing);
    await back();
    await send(t, feed, board(canWrapUp: true));
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Wrap up'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(asked, ['home']);
    expect(find.text('Home will finish what it\'s doing, then wrap up.'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 5));
    refusal = 'it was already asked';
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Wrap up'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Can\'t wrap up Home: it was already asked.'), findsOneWidget);
    await t.pumpAndSettle(const Duration(seconds: 5));
    await back();
    // Asked already.
    await t.scrollUntilVisible(find.text('Workshop'), 100, scrollable: find.byType(Scrollable).first);
    await menu('Workshop');
    await t.tap(find.text('Wrap up'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(asked, ['home', 'home']);
    await close(t);
  });

  for (final size in const [Size(390, 844), Size(1000, 844)]) {
    testWidgets('wraps up the agents picked in the list, ${size.width.round()} wide', (t) async {
      final link = FakeLink();
      final asked = <String>[];
      final feed = await open(t, size: size, account: MemoryAccount(signedIn), link: link, wrapUp: (_, agent) async {
        asked.add(agent);
        return agent == 'home' ? 'it is not there' : null;
      });
      await send(t, feed, board());
      await t.pump();
      link.online();
      await t.pumpAndSettle();
      Finder card(String title) => find.widgetWithText(SessionCard, title);
      Future<void> tap(String title) async {
        await t.ensureVisible(card(title));
        await t.pumpAndSettle();
        await t.tap(card(title), warnIfMissed: false);
      }

      final picked = find.byIcon(Icons.check_circle);
      // The server can't: it opens the chat, as a tap does.
      await t.longPress(card('Home'));
      await t.pumpAndSettle();
      expect(find.textContaining('selected'), findsNothing);
      expect(messageOrPerson, findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await send(t, feed, board(canWrapUp: true));
      final at = t.getTopLeft(card('Home'));
      await t.longPress(card('Home'));
      await t.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
      expect(t.getTopLeft(card('Home')), at);
      // Two taps before the next picture.
      await t.tap(card('Stitches'));
      await t.tap(card('General'));
      await t.pumpAndSettle();
      expect(find.text('3 selected'), findsOneWidget);
      await tap('General');
      await tap('Get Chops');
      await t.pumpAndSettle();
      expect(find.text('3 selected'), findsOneWidget);
      expect(picked, findsWidgets);
      // Asked already: not to be picked, and its chat stays closed.
      await tap('Workshop');
      await t.pumpAndSettle();
      expect(find.text('3 selected'), findsOneWidget);
      expect(messageOrPerson, findsNothing);
      // Back ends it, and so does taking the last one off.
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.textContaining('selected'), findsNothing);
      await t.ensureVisible(card('Stitches'));
      await t.pumpAndSettle();
      await t.longPress(card('Stitches'));
      await t.pumpAndSettle();
      await tap('Stitches');
      await t.pumpAndSettle();
      expect(find.textContaining('selected'), findsNothing);
      expect(asked, isEmpty);
      // Another tab too.
      await t.longPress(card('Stitches'));
      await t.pumpAndSettle();
      await t.tap(find.text('Alerts'));
      await t.pumpAndSettle();
      await t.tap(find.text('Agents'));
      await t.pumpAndSettle();
      expect(find.textContaining('selected'), findsNothing);

      for (final a in ['Home', 'Get Chops', 'Stitches']) {
        await t.ensureVisible(card(a));
        await t.pumpAndSettle();
        a == 'Home' ? await t.longPress(card(a)) : await tap(a);
        await t.pumpAndSettle();
      }
      await t.tap(find.text('Wrap up'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(asked.toSet(), {'home', 'getchops', 'stitches'});
      expect(find.text('Asked 2 agents to wrap up.\nCan\'t wrap up Home: it is not there.'), findsOneWidget);
      expect(find.textContaining('selected'), findsNothing);
      await t.pumpAndSettle(const Duration(seconds: 5));
      await tap('Home');
      await t.pumpAndSettle();
      expect(messageOrPerson, findsOneWidget);
      await close(t);
    });
  }

  testWidgets('finds the links and files of an agent again, with what they are for', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    link.receive(from('home', '1', 'Two things are done.\n- The pull request: https://example.org/pull/7\n- **[The docs](https://example.org/docs)**'));
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Media, files and links'));
    await t.pumpAndSettle();
    await t.tap(find.text('Links'));
    await t.pumpAndSettle();
    expect(find.text('https://example.org/pull/7'), findsOneWidget);
    expect(find.textContaining(RegExp(r' · The pull request$')), findsOneWidget);
    expect(find.textContaining(RegExp(r' · The docs$')), findsOneWidget);
    await look(t, 'agent-links');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await close(t);
  });

  testWidgets('clears the chat with an agent, once asked', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    link.receive(from('home', '1', 'Something old'));
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    Future<void> clear(String answer) async {
      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      await t.tap(find.text('Clear chat'));
      await t.pumpAndSettle();
      await t.tap(find.text(answer));
      await t.pumpAndSettle();
    }

    await clear('Clear');
    expect(find.textContaining('can\'t do this yet'), findsOneWidget);
    link.clears = [];
    await clear('Cancel');
    expect(link.clears, isEmpty);
    expect(find.text('Something old'), findsOneWidget);
    await clear('Clear');
    expect(link.clears!.single.attributes['with'], 'home@agents.example.org');
    expect(find.text('Something old'), findsNothing);
    await close(t);
  });

  testWidgets('unread messages show on the card until the chat is opened', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    link
      ..receive(from('home', '1', 'one'))
      ..receive(from('home', '2', 'two'));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('2 unread messages')), findsOneWidget);
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    expect(link.sent.last.firstTag('displayed')!.attributes['id'], '2');
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('2 unread messages')), findsNothing);
    await close(t);
  });

  testWidgets('away from the server the last board is shown, and its chats work', (t) async {
    final feed = await open(t);
    await send(t, feed, Board.fromJson({
      'now': '2026-12-23T12:00:00Z', 'chat_domain': 'agents.example.org',
      'sessions': [{'name': 'cooking', 'title': 'Cooking', 'state': 'idle'}],
    }));
    final prefs = await SharedPreferences.getInstance();
    final kept = {for (final k in prefs.getKeys()) k: prefs.get(k)!};
    await close(t);

    final link = FakeLink();
    final gone = await open(t, account: MemoryAccount(signedIn), link: link, kept: kept);
    gone.addError(const ServerFailure('unreachable'));
    await t.pumpAndSettle();
    expect(find.text('Cooking'), findsOneWidget);
    await t.pump(const Duration(seconds: 11));
    await t.pump();
    expect(find.text('Try now'), findsOneWidget);
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.text('Cooking'));
    await t.pumpAndSettle();
    await t.enterText(messageField, 'Hello from the train');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(link.sent.last.to, 'cooking@agents.example.org');
    await close(t);
  });

  testWidgets('the number on Agents leaves out chats that have no card', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    Finder number(String n) => find.descendant(
        of: find.ancestor(of: find.byIcon(Icons.smart_toy_outlined), matching: find.byType(Badge)), matching: find.text(n));
    link.receive(from('status', '1', 'An old contact'));
    await t.pumpAndSettle();
    expect(number('1'), findsNothing);
    link.receive(from('cooking', '2', 'One that is offline'));
    await t.pumpAndSettle();
    expect(number('1'), findsOneWidget);
    await close(t);
  });

  testWidgets('with room the chat is beside the list, and moves when the window is resized', (t) async {
    final link = FakeLink();
    final feed = await open(t, size: const Size(1200, 760), account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    // General beside the status, then the busy ones left and the idle right.
    Finder agent(String s) => find.widgetWithText(SessionCard, s);
    expect(t.getTopLeft(agent('General')).dy, t.getTopLeft(find.byType(StatusSummary)).dy);
    expect(t.getBottomLeft(agent('General')).dy, t.getBottomLeft(find.widgetWithText(TextField, 'Search agents')).dy);
    expect(t.getTopLeft(agent('Home')).dx, t.getTopLeft(find.byType(StatusSummary)).dx);
    expect(t.getTopLeft(agent('Get Chops')).dx, t.getTopLeft(agent('General')).dx);
    expect(t.getTopLeft(agent('Get Chops')).dy, t.getTopLeft(agent('Home')).dy);
    expect(t.getSize(agent('Home')).width, t.getSize(agent('General')).width);
    // The same height, also without a last message. General's is that of what is beside it.
    expect({for (final s in ['Home', 'Stitches', 'Workshop', 'Get Chops']) t.getSize(agent(s)).height}, hasLength(1));

    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    expect(find.text('No messages yet.'), findsOneWidget);
    expect(find.byType(SessionsView), findsOneWidget);
    expect(t.getSize(find.byType(SessionsView)).width, twoColumns);
    await t.enterText(messageField, 'half a thought');

    // Another chat from the list, and back: what was typed is still there.
    await t.scrollUntilVisible(find.text('Get Chops'), 100,
        scrollable: find.descendant(of: find.byType(SessionsView), matching: find.byType(Scrollable)).first);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Get Chops'));
    await t.pump();
    await t.tap(find.text('Get Chops'));
    await t.pumpAndSettle();
    String typed() => t.widget<TextField>(messageField).controller!.text;
    expect(typed(), isEmpty);
    await t.scrollUntilVisible(find.widgetWithText(SessionCard, 'Home'), -100,
        scrollable: find.descendant(of: find.byType(SessionsView), matching: find.byType(Scrollable)).first);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(SessionCard, 'Home'));
    await t.pumpAndSettle();
    expect(typed(), 'half a thought');

    // Too small for both: the chat has the window, and going back closes it.
    t.view.physicalSize = const Size(600, 760) * 2;
    await t.pumpAndSettle();
    expect(find.byType(SessionsView), findsNothing);
    expect(typed(), 'half a thought');
    t.view.physicalSize = const Size(1200, 760) * 2;
    await t.pumpAndSettle();
    expect(find.byType(SessionsView), findsOneWidget);
    expect(typed(), 'half a thought');
    t.view.physicalSize = const Size(600, 760) * 2;
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    expect(messageField, findsNothing);
    t.view.physicalSize = const Size(1200, 760) * 2;
    await t.pumpAndSettle();
    expect(find.byType(SessionsView), findsOneWidget);

    // Closing: with the button, and with Android's back.
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Close chat'));
    await t.pumpAndSettle();
    expect(messageField, findsNothing);
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(messageField, findsNothing);
    expect(find.byType(SessionsView), findsOneWidget);

    // Signing out closes it too.
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await t.tap(find.text('me@example.org'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.byType(ChatScreen, skipOffstage: false), findsNothing);
    await close(t);
  });

  testWidgets('files wait for the text, and go as one message', (t) async {
    final link = FakeLink();
    final feed = await open(t, size: const Size(1200, 760), account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    final folder = Directory.systemTemp.createTempSync();
    addTearDown(() => folder.deleteSync(recursive: true));
    final icon = File('../design/icon/icon-192.png').readAsBytesSync();
    String put(String name, List<int> bytes) => (File('${folder.path}/$name')..writeAsBytesSync(bytes)).path;
    Future<void> native(String method, Object? arguments) => t.binding.defaultBinaryMessenger.handlePlatformMessage(
        'desktop_drop', const StandardMethodCodec().encodeMethodCall(MethodCall(method, arguments)), (_) {});
    Future<void> drop(List<String> paths, {Offset at = const Offset(800, 300), String? until}) async {
      await t.runAsync(() async {
        await native('entered', [at.dx, at.dy]);
        await native('updated', [at.dx, at.dy]);
        await native('performOperation_macos', [
          for (final p in paths) {'path': p, 'apple-bookmark': null, 'isDirectory': false, 'fromPromise': false},
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      // Until all of them are read, also on a busy machine.
      for (var i = 0; until != null && i < 100 && find.text(until).evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump();
      }
      await t.pumpAndSettle();
    }

    // On the list it is not for this chat.
    await drop([put('elsewhere.txt', [1])], at: const Offset(100, 300));
    expect(find.text('elsewhere.txt'), findsNothing);

    await drop([put('icon.png', icon), put('notes.pdf', [1, 2]), put('film.mov', List.filled(1024 * 1024 + 1, 0))], until: 'film.mov is too big (2 MB). The limit is 1 MB.');
    expect(find.text('Drop to attach'), findsNothing);
    expect(find.text('film.mov is too big (2 MB). The limit is 1 MB.'), findsOneWidget, reason: 'on the page that is in front');
    expect(find.text('Add a caption'), findsOneWidget);
    await t.tap(find.byType(CloseButton));
    await t.pumpAndSettle();
    expect(find.byTooltip('Remove icon.png'), findsOneWidget);
    expect(find.text('notes.pdf'), findsOneWidget);
    expect(link.uploaded, isEmpty);
    await drop([put('oops.txt', [1])]);
    await t.tap(find.byTooltip('Remove oops.txt'));
    await t.pumpAndSettle();
    expect(find.text('oops.txt'), findsNothing);

    // One is refused: nothing is sent, and all of it is still there.
    link.refuses.add('notes.pdf');
    final before = link.sent.length;
    await t.enterText(messageField, 'Look at these');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(link.sent, hasLength(before));
    expect(t.widget<TextField>(messageField).controller!.text, 'Look at these');
    expect(find.text('notes.pdf'), findsOneWidget);

    link.refuses.clear();
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(link.uploaded, ['icon.png', 'notes.pdf']);
    final message = link.sent.skip(before).single;
    const urls = ['https://files.example.org/1/icon.png', 'https://files.example.org/1/notes.pdf'];
    expect(message.firstTag('body')!.innerText(), 'Look at these\n${urls.join('\n')}');
    expect([for (final x in message.findTags('x')) x.firstTag('url')!.innerText()], urls);
    expect(find.byTooltip('Remove icon.png'), findsNothing);
    expect(t.widget<TextField>(messageField).controller!.text, isEmpty);
    // The bubble shows the text and the files, not their addresses.
    expect(find.text('Look at these'), findsOneWidget);
    expect(find.text('notes.pdf'), findsOneWidget);
    expect(find.textContaining('files.example.org'), findsNothing);
    await close(t);
  });

  test('places are read as other apps write them', () {
    final p = Place.parse('geo:48.107130,7.123456;u=15')!;
    expect((p.latitude, p.longitude, p.within), (48.10713, 7.123456, 15));
    expect(Place.parse(p.message)!.message, 'geo:48.107130,7.123456;u=15');
    expect(p.exactness, 'Within 15 m');
    expect(const Place(0, 0, within: 2400).exactness, 'Within 2.4 km');
    expect(Place.parse('geo:-33.8568,151.2153')!.longitude, 151.2153);
    expect(Place.parse('geo:48.2,16.3,183;crs=wgs84;u=10.5?z=15')!.within, 10);
    for (final no in ['geo:91,0', 'geo:0,181', 'geo:here', 'see geo:1,2', 'geo:1,2 and more', 'https://example.org']) {
      expect(Place.parse(no), isNull, reason: no);
    }
  });

  testWidgets('sends where the device is, once confirmed, and shows places', (t) async {
    final link = FakeLink();
    LocationError? error = const LocationError('Dispatch isn\'t allowed to use your location.', settings: true);
    var settings = 0;
    final feed = await open(t, size: const Size(1200, 760), account: MemoryAccount(signedIn), link: link,
        locator: () async => error == null ? const Place(48.10713, 7.123456, within: 15) : throw error, locationSettings: () async => ++settings > 0);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    await t.enterText(messageField, 'half a sentence');
    int count() => link.sent.where((m) => m.firstTag('body') != null).length;
    Future<void> ask() async {
      await t.tap(find.byTooltip('Attach'));
      await t.pumpAndSettle();
      await t.tap(find.text('Location'));
      await t.pumpAndSettle();
    }

    await ask();
    expect(find.text('Dispatch isn\'t allowed to use your location.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Send'), findsNothing);
    await t.tap(find.widgetWithText(TextButton, 'Settings'));
    expect(settings, 1);
    error = null;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.textContaining('Within 15 m'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(count(), 0);

    await ask();
    await t.tap(find.widgetWithText(FilledButton, 'Send'));
    await t.pumpAndSettle();
    expect(count(), 1);
    expect(link.sent.last.firstTag('body')!.innerText(), 'geo:48.107130,7.123456;u=15');
    expect(find.byType(PlaceCard), findsOneWidget);
    expect(t.widget<TextField>(messageField).controller!.text, 'half a sentence');
    link.receive("<message from='home@agents.example.org/s' to='me@example.org' type='chat' id='g'><body>geo:1.5,2.5</body></message>");
    await t.pumpAndSettle();
    expect(find.byType(PlaceCard), findsNWidgets(2));
    expect(find.textContaining('geo:'), findsNothing);
    await close(t);
  });

  testWidgets('a sound sent as a file shows its name, and plays', (t) async {
    final link = FakeLink();
    final player = FakePlayer();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, player: player, sounds: (_) async => Uint8List(1));
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    final key = 'ab' * 12 + 'cd' * 32;
    final url = 'aesgcm://f.example.org/1/${sealName('Slow waltz.mp3', key, '.mp3')}#$key';
    clientOf(t).store.addAll([
      Incoming(chat: 'ana@example.net', mine: false, at: DateTime.now().toUtc(), id: 'waltz', body: url, urls: [url], secrecy: Secrecy.encrypted),
    ]);
    clientOf(t).write('ana@example.net', '');
    await t.pumpAndSettle();
    expect(find.textContaining('🎵 Slow waltz.mp3'), findsOneWidget);
    expect(quotable(clientOf(t).store.messages('ana@example.net').single), '🎵 Slow waltz.mp3');
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    expect(find.text('Slow waltz.mp3'), findsOneWidget);
    expect(find.text('Voice message'), findsNothing);
    await t.tap(find.byTooltip('Play'));
    await t.pump();
    await t.pump();
    player.long.add(const Duration(seconds: 65));
    await t.pump();
    await t.pump();
    expect(find.text('1:05'), findsOneWidget);
    expect(find.text('Slow waltz.mp3'), findsOneWidget);
    expect(find.text('1×'), findsNothing);
    expect(player.did, ['play 0']);

    // The speed that was chosen for a voice message is not for this one.
    final all = ProviderScope.containerOf(t.element(find.byType(VoiceView)));
    all.read(speedProvider.notifier).next();
    await all.read(playingProvider.notifier).toggle('https://f.example.org/voice.m4a');
    await all.read(playingProvider.notifier).toggle(url);
    await t.pump();
    expect(player.did, ['play 0', 'speed 1.5', 'play 0', 'speed 1.0', 'play 0']);

    final folder = Directory.systemTemp.createTempSync('sound');
    addTearDown(() => folder.deleteSync(recursive: true));
    final channels = t.binding.defaultBinaryMessenger;
    final (paths, share) = (const MethodChannel('plugins.flutter.io/path_provider'), const MethodChannel('dev.fluttercommunity.plus/share'));
    final shared = <String>[];
    channels
      ..setMockMethodCallHandler(paths, (_) async => folder.path)
      ..setMockMethodCallHandler(share, (call) async {
        shared.addAll([for (final path in (call.arguments as Map)['paths'] as List) File('$path').uri.pathSegments.last]);
        return '';
      });
    addTearDown(() => channels
      ..setMockMethodCallHandler(paths, null)
      ..setMockMethodCallHandler(share, null));
    await t.tap(find.byTooltip('Save or share'));
    for (var i = 0; i < 20 && shared.isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
    }
    expect(shared, ['Slow waltz.mp3']);
    await t.pump(const Duration(minutes: 5));
    await close(t);
  });

  testWidgets('voice messages: recorded and sent, and played one at a time', (t) async {
    final link = FakeLink();
    final (recorder, player) = (FakeRecorder(), FakePlayer());
    var missing = false;
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, recorder: recorder, player: player,
        sounds: (url) async => missing ? throw const SealedFileError('The server no longer has this file.') : Uint8List.fromList([url.contains('one') ? 1 : 2]));
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, 'ana@example.net');
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    final mic = find.byTooltip('Record a voice message');
    await t.enterText(find.widgetWithText(TextField, 'Message'), 'x');
    await t.pump();
    expect(mic, findsNothing);
    await t.enterText(find.widgetWithText(TextField, 'Message'), '');
    await t.pump();

    recorder.allowed = false;
    await t.tap(mic);
    await t.pump();
    await t.pump();
    await t.pump();
    expect(find.textContaining('to use the microphone'), findsOneWidget);
    recorder.allowed = true;
    await t.tap(mic);
    await t.pump();
    await t.pump();
    await t.pump();
    expect(find.textContaining('Recording'), findsOneWidget);
    await t.tap(find.byTooltip('Pause'));
    await t.pump();
    expect(find.textContaining('Paused'), findsOneWidget);
    await t.tap(find.byTooltip('Delete'));
    await t.pump();
    expect(recorder.did, ['start', 'start', 'pause', 'cancel']);
    await t.tap(mic);
    await t.pump();
    await t.pump();
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 800)));
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
    }
    expect(recorder.did.last, 'stop');
    expect(find.byType(VoiceView), findsOneWidget);
    expect(mic, findsOneWidget);

    // Recorded here, and from another app that doesn't say what it is.
    expect(find.text('Voice message'), findsOneWidget);
    addSealed(clientOf(t), 'ana@example.net', ['one', 'two']);
    clientOf(t).store.addAll([
      for (final (i, n) in ['one', 'two'].indexed)
        Incoming(chat: 'ana@example.net', mine: false, at: DateTime.now().toUtc().add(Duration(minutes: 1 + i)), id: 'v$n',
            body: 'aesgcm://f.example.org/$n.m4a#k', urls: ['aesgcm://f.example.org/$n.m4a#k'], secrecy: Secrecy.encrypted),
    ]);
    clientOf(t).write('ana@example.net', '');
    await t.pump();
    await t.pump();
    Finder button(String n, String what) => find.descendant(
        of: find.byWidgetPredicate((w) => w is VoiceView && w.url.contains(n)), matching: find.byTooltip(what));
    await t.tap(button('one.m4a', 'Play'));
    await t.pump();
    await t.pump();
    player.long.add(const Duration(seconds: 65));
    await t.pump();
    await t.pump();
    expect(find.text('1:05'), findsOneWidget);
    player.at.add(const Duration(seconds: 7));
    await t.pump();
    await t.pump();
    expect(find.text('0:07'), findsOneWidget);
    for (final shown in ['1×', '1.5×', '2×']) {
      await t.tap(find.text(shown));
      await t.pump();
      await t.pump();
    }
    expect(find.text('1×'), findsOneWidget);
    expect(player.did.where((d) => d.startsWith('speed')), ['speed 1.5', 'speed 2.0', 'speed 1.0']);
    player.did.removeWhere((d) => d.startsWith('speed'));
    await t.tap(button('one.m4a', 'Pause'));
    await t.pump();
    await t.tap(button('one.m4a', 'Play'));
    await t.pump();
    await t.tap(button('two.m4a', 'Play'));
    await t.pump();
    await t.pump();
    expect(player.did, ['play 1', 'pause', 'resume', 'play 2']);
    expect(button('one.m4a', 'Play'), findsOneWidget);
    expect(button('two.m4a', 'Pause'), findsOneWidget);
    await t.tap(mic);
    for (var i = 0; i < 4; i++) {
      await t.pump();
    }
    expect(button('two.m4a', 'Play'), findsOneWidget); // not into the microphone
    await t.tap(find.byTooltip('Delete'));
    await t.pump();
    await t.tap(button('two.m4a', 'Play'));
    await t.pump();
    await t.pump();
    player.end.add(null);
    await t.pump();
    await t.pump();
    expect(button('two.m4a', 'Play'), findsOneWidget);
    missing = true;
    await t.tap(button('one.m4a', 'Play'));
    await t.pump();
    await t.pump();
    expect(find.text('The server no longer has this file.'), findsOneWidget);
    await close(t);
  });

  testWidgets('the app can be locked with the device\'s own lock', (t) async {
    var yes = true;
    final asked = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('dispatch/lock'), (call) async {
      asked.add(call.method);
      return switch (call.method) { 'able' => true, 'ask' => yes, _ => null };
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('dispatch/lock'), null));
    final after = LockGate.after;
    addTearDown(() => LockGate.after = after);
    void go(List<AppLifecycleState> states) => states.forEach(t.binding.handleAppLifecycleStateChanged);
    Future<void> awayAndBack() async {
      go([AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
      go([AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await t.pumpAndSettle();
    }

    Future<void> start([Map<String, Object> kept = const {}]) =>
        open(t, store: MemoryStore(), account: MemoryAccount(signedIn), kept: kept);
    await start();
    await t.pumpAndSettle();
    final cover = find.text('Dispatch is locked');
    expect(cover, findsNothing);
    LockGate.after = Duration.zero;
    await awayAndBack();
    expect(cover, findsNothing); // off to begin with
    await settings(t, 'Privacy');
    final lock = find.widgetWithText(SwitchListTile, 'App lock');
    yes = false;
    await t.tap(lock);
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(lock).value, isFalse);
    yes = true;
    await t.tap(lock);
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(lock).value, isTrue);

    LockGate.after = after;
    await awayAndBack();
    expect(cover, findsNothing); // only for a moment
    LockGate.after = Duration.zero;
    yes = false;
    await awayAndBack();
    expect(cover, findsOneWidget);
    await t.tap(find.text('Unlock'));
    await t.pumpAndSettle();
    expect(cover, findsOneWidget);
    yes = true;
    await t.tap(find.text('Unlock'));
    await t.pumpAndSettle();
    expect(cover, findsNothing);
    // A call in a small window is never hidden, but the user was away.
    final floating = ProviderScope.containerOf(t.element(find.byType(LockGate))).read(callSystemProvider).floating;
    int asks() => asked.where((a) => a == 'ask').length;
    final before = asks();
    go([AppLifecycleState.inactive]);
    floating.value = true;
    await t.pumpAndSettle();
    expect(cover, findsNothing);
    floating.value = false;
    go([AppLifecycleState.resumed]);
    await t.pump();
    await t.pumpAndSettle();
    expect(asks(), before + 1);
    expect(lock, findsOneWidget); // where it was

    expect((await SharedPreferences.getInstance()).getBool('app_lock'), isTrue);

    // Locked from the start.
    await close(t);
    yes = false;
    await start({'app_lock': true});
    await t.pumpAndSettle();
    expect(cover, findsOneWidget);
    expect(asked.last, 'ask');
    await close(t);
  });

  testWidgets('a poll: asked, voted in and counted', (t) async {
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    const ana = 'ana@example.net';
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': ana, 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, ana);
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Attach'));
    await t.pumpAndSettle();
    await t.tap(find.text('Poll'));
    await t.pumpAndSettle();
    Finder field(String label) => find.widgetWithText(TextField, label);
    await t.enterText(field('Question'), 'Dinner?');
    await t.enterText(field('Answer 1'), 'Pizza');
    await t.pump();
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Send')).onPressed, isNull);
    await t.enterText(field('Answer 2'), 'Curry');
    await t.pump();
    expect(field('Answer 3'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Send'));
    await t.pumpAndSettle();
    final store = clientOf(t).store;
    ChatMessage asked() => store.messages(ana).firstWhere((m) => Poll.parse(m.body) != null);
    expect(asked().body, '📊 Dinner?\n1️⃣ Pizza\n2️⃣ Curry');
    expect(clientOf(t).canEdit(ana, asked()), isFalse);
    expect(find.bySemanticsLabel(RegExp('Pizza\\s+0 votes')), findsOneWidget);

    await t.tap(find.text('Curry'));
    await t.pumpAndSettle();
    expect(asked().myReaction, '2️⃣');
    expect(find.bySemanticsLabel(RegExp('Curry\\s+1 vote')), findsOneWidget);
    expect(find.text('2️⃣'), findsNothing); // counted, not listed
    await t.tap(find.text('Curry'));
    await t.pumpAndSettle();
    expect(asked().myReaction, isNull);
    expect(find.bySemanticsLabel(RegExp('Curry\\s+0 votes')), findsOneWidget);
  });

  /// A chat with Ana, open.
  Future<FakeLink> withAna(WidgetTester t, {Size size = const Size(390, 844)}) async {
    if (shots != null) await fonts(t);
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, size: size);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    return link;
  }

  Future<void> begin(WidgetTester t, String game, {int? rounds}) async {
    await t.tap(find.byTooltip('Attach'));
    await t.pumpAndSettle();
    await t.tap(find.text('Game'));
    await t.pumpAndSettle();
    if (shots != null && game == 'Chess') await _shoot(t, 'games-pick');
    await pickGame(t, game);
    if (find.byType(RulesDialog).evaluate().isEmpty) return;
    if (rounds != null) await t.tap(find.descendant(of: find.byType(RulesDialog), matching: find.text('$rounds')));
    await t.pumpAndSettle();
    if (shots != null) await _shoot(t, 'game-rules-$game');
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
  }

  const ana = 'ana@example.net';
  var said = 0;
  Future<void> play(WidgetTester t, FakeLink link, String body) async {
    link.receive("<message from='$ana/x' to='me@example.org' type='chat' id='g${said++}'><body>$body</body></message>");
    await t.pumpAndSettle();
  }

  testWidgets('a game in a chat: played, folded, won and played again', (t) async {
    final link = await withAna(t);
    await begin(t, 'Four in a row');
    final store = clientOf(t).store;
    final id = GameMessage.parse(store.messages(ana).first.body)!.id;
    expect(find.text('Ana\'s turn'), findsWidgets);
    String move(int n, String play, [String words = '']) => GameMessage(kind: GameKind.fourInARow, id: id, move: n, play: play, over: words.isNotEmpty).text(words);
    // It isn't this side's turn.
    await t.tap(find.bySemanticsLabel(RegExp('^Column 1')).first);
    await t.pumpAndSettle();
    expect(store.messages(ana), hasLength(1));
    await play(t, link, move(1, 'd'));
    expect(find.text('Your turn'), findsWidgets);
    await t.tap(find.bySemanticsLabel(RegExp('^Column 5')).first);
    await t.pumpAndSettle();
    expect(store.messages(ana).first.body, move(2, 'e'));
    await play(t, link, move(3, 'd'));
    // Moves are not in the chat.
    expect(find.textContaining('move 3'), findsNothing);
    await t.enterText(find.byType(TextField).last, 'You will lose!');
    await t.pumpAndSettle();
    if (shots != null) await _shoot(t, 'game-four');
    t.view.viewInsets = const FakeViewPadding(bottom: 600);
    addTearDown(t.view.resetViewInsets);
    await t.pumpAndSettle();
    // In the line, and in the chat.
    expect(find.text('Four in a row: Your turn'), findsNWidgets(2));
    if (shots != null) await _shoot(t, 'game-folded');
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(find.text('Four in a row: Your turn'), findsOneWidget);
    Future<void> drop(int n, String column) async {
      await t.tap(find.bySemanticsLabel(RegExp('^Column $n')).first);
      await t.pumpAndSettle();
      expect(GameMessage.parse(store.messages(ana).first.body)!.play, column);
    }

    await drop(5, 'e');
    await play(t, link, move(5, 'a'));
    await drop(5, 'e');
    await play(t, link, move(7, 'a'));
    await drop(5, 'e');
    expect(store.messages(ana).first.body, move(8, 'e', 'I won! 🎉'));
    await t.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('You won'), findsWidgets);
    if (shots != null) await _shoot(t, 'game-won');
    await t.tap(find.text('Rematch').first);
    await t.pumpAndSettle();
    expect(GameMessage.parse(store.messages(ana).first.body)!.after, id);
    expect(find.text('Ana\'s turn'), findsWidgets);
    await t.tap(find.byTooltip('Close game'));
    await t.pumpAndSettle();
    expect(find.byType(GamePanel), findsNothing);
    expect(clientOf(t).canEdit(ana, store.messages(ana).first), isFalse);
    await t.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('chess beside the chat, from black\'s side', (t) async {
    final link = await withAna(t, size: const Size(1180, 820));
    await begin(t, 'Chess');
    final store = clientOf(t).store;
    final id = GameMessage.parse(store.messages(ana).first.body)!.id;
    Future<void> white(int n, String play_) => play(t, link, GameMessage(kind: GameKind.chess, id: id, move: n, play: play_).text());
    Future<void> black(String from, String to) async {
      await t.tap(find.bySemanticsLabel(RegExp('^$from')).first);
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel(RegExp('^$to')).first);
      await t.pumpAndSettle();
    }

    await white(1, 'e2e4');
    await black('e7', 'e5');
    await white(3, 'g1f3');
    await black('b8', 'c6');
    await white(5, 'f1b5');
    expect(GameMessage.parse(store.messages(ana)[1].body)!.play, 'b8c6');
    await t.tap(find.bySemanticsLabel(RegExp('^g8')).first);
    await t.pumpAndSettle();
    if (shots != null) await _shoot(t, 'game-chess');
    // Seen from black, so its pieces are below.
    expect(t.getCenter(find.bySemanticsLabel(RegExp('^e8')).first).dy, greaterThan(t.getCenter(find.bySemanticsLabel(RegExp('^e1')).first).dy));
    await t.tap(find.byTooltip('Game options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Give up'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Give up'));
    await t.pumpAndSettle();
    expect(find.text('You gave up'), findsWidgets);
  });

  testWidgets('word by word: rules, a move, and giving up', (t) async {
    final link = await withAna(t);
    await t.tap(find.byTooltip('Attach'));
    await t.pumpAndSettle();
    await t.tap(find.text('Game'));
    await t.pumpAndSettle();
    await pickGame(t, 'Word by word');
    // In a chat of two there is no question of how many.
    expect(find.text('Players'), findsNothing);
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    final game = clientOf(t).games('ana@example.net').values.single;
    expect((game.table!.seated.length, game.table!.round != null), (2, true));
    expect(find.byType(WordView), findsOneWidget);
    if (shots != null) await _shoot(t, 'game-words');
    // All of it is in sight, on phones of all but the smallest sizes.
    for (final (size, text) in const [(Size(411, 923), 1.0), (Size(360, 760), 1.0), (Size(390, 844), 1.3), (Size(430, 932), 1.0)]) {
      t.view.physicalSize = size * 2;
      t.platformDispatcher.textScaleFactorTestValue = text;
      await t.pumpAndSettle();
      expect(find.ancestor(of: find.byType(WordView), matching: find.byType(SingleChildScrollView)), findsNothing, reason: '$size');
      expect(t.getRect(find.textContaining('tiles left')).bottom, lessThan(t.getRect(find.byType(GamePanel)).bottom), reason: '$size');
      expect(t.getSize(find.byType(WordBoard).first).width, greaterThan(230), reason: '$size');
      await look(t, 'words-${size.width.round()}');
    }
    // There it scrolls.
    t.view.physicalSize = const Size(375, 600) * 2;
    t.platformDispatcher.clearTextScaleFactorTestValue();
    await t.pumpAndSettle();
    expect(find.ancestor(of: find.byType(WordView), matching: find.byType(SingleChildScrollView)), findsOneWidget);
    t.view.physicalSize = const Size(390, 844) * 2;
    await t.pumpAndSettle();
    // Whoever begins passes; the other one is seen to be next.
    final mine = game.turnOf('me@example.org');
    if (mine) {
      await t.ensureVisible(find.byTooltip('Pass'));
      await t.tap(find.byTooltip('Pass'));
      await t.pumpAndSettle();
      await t.tap(find.text('Pass'));
    } else {
      link.receive("<message from='ana@example.net/x' to='me@example.org' type='chat' id='w1'><body>${GameMessage(kind: GameKind.words, id: game.id, move: 1, play: 'pass').text()}</body></message>");
    }
    await t.pumpAndSettle();
    expect((find.text('Passed').evaluate().length, clientOf(t).games('ana@example.net').values.single.turnOf('me@example.org')), (1, !mine));
    await t.tap(find.byTooltip('Game options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Rules'));
    await t.pumpAndSettle();
    expect(find.textContaining('English words'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Game options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Give up'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Give up'));
    await t.pumpAndSettle();
    expect((find.text('You gave up').evaluate().isEmpty, find.text('Ana won').evaluate().isNotEmpty), (true, true));
    await close(t);
  });

  testWidgets('rock, paper, scissors: both throw at once, in a chat', (t) async {
    final link = await withAna(t);
    await t.tap(find.byTooltip('Attach'));
    await t.pumpAndSettle();
    await t.tap(find.text('Game'));
    await t.pumpAndSettle();
    await pickGame(t, 'Rock, paper, scissors');
    await t.tap(find.text('1'));
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    Game game() => clientOf(t).games('ana@example.net').values.first;
    expect((game().turnOf('me@example.org'), game().turnOf('ana@example.net')), (true, true));
    await t.ensureVisible(find.text('rock'));
    await t.tap(find.text('rock'));
    await t.pumpAndSettle();
    expect((find.text('Ana\'s turn').evaluate().isNotEmpty, game().turnOf('me@example.org')), (true, false));
    // It is with all the others, and the way back to it is a tap.
    await t.tap(find.byTooltip('Close game').first);
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Your games'));
    await t.pumpAndSettle();
    expect((find.text('Waiting for the others').evaluate().length, find.text('Your turn').evaluate().length), (1, 0));
    await look(t, 'games-all');
    await t.pageBack();
    await t.pumpAndSettle();
    expect((find.bySemanticsLabel(RegExp('Game in progress')).evaluate().isNotEmpty, find.bySemanticsLabel(RegExp('Game: your turn')).evaluate().isEmpty), (true, true));
    // A second one, that waits for me: from there it is a tap to the other.
    link.receive("<message from='ana@example.net/x' to='me@example.org' type='chat' id='s0'><body>${const GameMessage(kind: GameKind.ticTacToe, id: 'second').text()}</body></message>");
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('Game: your turn')), findsWidgets);
    await t.tap(find.byTooltip('Your games'));
    await t.pumpAndSettle();
    // From here one begins to play alone, too.
    await t.tap(find.text('Play alone'));
    await t.pumpAndSettle();
    await look(t, 'games-alone');
    await pickGame(t, 'Four in a row');
    await t.tap(find.text('None, I play both sides'));
    await t.pump();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    expect(find.text('Player 1'), findsWidgets);
    expect(clientOf(t).games('me@example.org').values.single.kind, GameKind.fourInARow);
    await t.tap(find.byTooltip('Close game').first);
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Your games'));
    await t.pumpAndSettle();
    await look(t, 'games-list');
    await t.tap(find.text('Tic-tac-toe · Ana'));
    await t.pumpAndSettle();
    await look(t, 'games-other');
    await t.tap(find.byTooltip('Other games'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(MenuItemButton, 'Rock, paper, scissors: Ana\'s turn'));
    await t.pumpAndSettle();
    expect(find.textContaining('can\'t see it yet'), findsOneWidget);
    // She threw before she heard of it: it has the same number.
    link.receive("<message from='ana@example.net/x' to='me@example.org' type='chat' id='s1'><body>${GameMessage(kind: GameKind.signs, id: game().id, move: 1, play: hideWord('1-scissors')).text()}</body></message>");
    await t.pumpAndSettle();
    expect((game().ending?.winner, find.text('You won').evaluate().isNotEmpty, find.text('Rematch').evaluate().isNotEmpty), ('me@example.org', true, true));
    await close(t);
  });

  testWidgets('battleships: placed, shot at, and won', (t) async {
    final link = await withAna(t);
    final store = clientOf(t).store;
    List<Ship> placed() => t.widget<Sea>(find.descendant(of: find.byType(PlaceFleet), matching: find.byType(Sea))).ships;
    Offset at(int cell) {
      final sea = t.getRect(find.descendant(of: find.byType(PlaceFleet), matching: find.byType(Sea)));
      return sea.topLeft + Offset((cell % Fleet.side + 0.5) * sea.width / Fleet.side, (cell ~/ Fleet.side + 0.5) * sea.height / Fleet.side);
    }

    /// Moves them to where a test knows them.
    Future<void> place(String fleet) async {
      final to = Fleet.read(fleet)!.ships;
      // Turned first, each while it is on top.
      for (var round = 0; round < 20 && Fleet(placed()).text != fleet; round++) {
        for (var i = 0; i < to.length; i++) {
          final now = placed()[i];
          final cell = now.cells.where((c) => placed().lastIndexWhere((s) => s.cells.contains(c)) == i).firstOrNull;
          if (cell == null) {
            // Another one of its size lies right on it: out of the way.
            final on = now.cells.first;
            await t.dragFrom(at(on), at((on + 45) % 100) - at(on));
            await t.pumpAndSettle();
            break; // and this one first, before that comes back
          }
          if (now.down != to[i].down) {
            await t.tapAt(at(cell));
            await t.pumpAndSettle();
          } else if (now.at != to[i].at) {
            await t.dragFrom(at(cell), at(to[i].cells[now.cells.indexOf(cell)]) - at(cell));
            await t.pumpAndSettle();
          }
        }
      }
      expect(Fleet(placed()).text, fleet);
    }

    await begin(t, 'Battleships');
    await place('a1h.a3h.a5h.a7h.g1v');
    if (shots != null) await _shoot(t, 'game-ships-place');
    // One on top of another can't stay.
    await t.dragFrom(at(60), at(40) - at(60));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Start')).onPressed, isNull);
    await t.dragFrom(at(40), at(60) - at(40));
    await t.pumpAndSettle();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    final first = GameMessage.parse(store.messages(ana).first.body)!;
    expect(Fleet.read(first.word!)!.text, 'a1h.a3h.a5h.a7h.g1v');
    expect(find.text('Ana is placing their ships'), findsWidgets);
    String move(int n, String play) => GameMessage(kind: GameKind.battleships, id: first.id, move: n, play: play).text();
    await play(t, link, move(1, hideWord('a1v.c1v.e1v.g1v.h7v')));
    Future<void> shoot(String cell) async {
      await t.tap(find.bySemanticsLabel(RegExp('^$cell')).first);
      await t.pumpAndSettle();
      expect(GameMessage.parse(store.messages(ana).first.body)!.play, cell);
    }

    await shoot('b2');
    expect(find.text('Missed. Ana\'s turn'), findsWidgets);
    await play(t, link, move(3, 'b1'));
    expect(find.text('Hit! Your turn'), findsWidgets);
    var n = 4;
    for (final (mine, theirs) in [('a1', 'c1'), ('a2', 'h8'), ('a3', 'd6'), ('a4', 'f6')]) {
      await shoot(mine);
      await play(t, link, move(n + 1, theirs));
      n += 2;
    }
    await shoot('a5');
    expect(find.text('The battleship sank! Ana\'s turn'), findsWidgets);
    await play(t, link, move(n + 1, 'a7'));
    await shoot('c2');
    await play(t, link, move(n + 3, 'e3'));
    await t.pumpAndSettle();
    if (shots != null) await _shoot(t, 'game-ships');
    n += 4;
    for (final (mine, theirs) in [('c1', 'h1'), ('c3', 'h2'), ('c4', 'j1'), ('e1', 'h3'), ('e2', 'h4'), ('e3', 'h5'), ('g1', 'h6'), ('g2', 'h7'), ('g3', 'j2'), ('h7', 'f1')]) {
      await shoot(mine);
      await play(t, link, move(n + 1, theirs));
      n += 2;
    }
    await shoot('h8');
    expect(store.messages(ana).first.body, startsWith('🎮 Battleships: I won! 🎉'));
    await t.pumpAndSettle(const Duration(seconds: 1));
    if (shots != null) await _shoot(t, 'game-ships-won');
    await t.tap(find.byTooltip('Close game'));
    await t.pumpAndSettle();

    // One that the other asks for: the ships are placed on the board itself.
    await play(t, link, GameMessage(kind: GameKind.battleships, id: 's2', word: hideWord('a1h.a3h.a5h.a7h.g1v')).text());
    await t.tap(find.text('Battleships: Place your ships').first);
    await t.pumpAndSettle();
    if (shots != null) await _shoot(t, 'game-ships-asked');
    await place('a1v.c1v.e1v.g1v.h7v');
    await t.ensureVisible(find.text('Ready'));
    await t.pumpAndSettle();
    await t.tap(find.text('Ready'));
    await t.pumpAndSettle();
    expect(Fleet.read(GameMessage.parse(store.messages(ana).first.body)!.play!)!.text, 'a1v.c1v.e1v.g1v.h7v');
    expect(find.text('Ana\'s turn'), findsWidgets);
    await t.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('pictures: the games in motion', (t) async {
    await fonts(t);
    t.view
      ..physicalSize = const Size(1840, 940)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    Position after(Position p, String moves) => moves.split(' ').fold(p, (p, m) => p.play(m)!);
    final ships = Fleet.read('b2h.b4h.b6h.f6h.i1v')!.ships;
    Widget sea(int? last, Set<int> hits, {Set<int> sunk = const {}}) =>
        Sea(ships: ships, hits: {for (final c in hits) c: true, ?last: ships.any((s) => s.cells.contains(last))}, sunk: sunk, last: last, mine: true, still: false);
    const sketch = Sketch([
      Stroke(3, 2, [Point(200, 50), Point(202, 52)]),
      Stroke(4, 2, [Point(10, 230), Point(130, 215), Point(245, 230)]),
      Stroke(0, 1, [Point(70, 215), Point(70, 130), Point(150, 130), Point(150, 215)]),
      Stroke(1, 1, [Point(60, 132), Point(110, 85), Point(160, 132), Point(60, 132)]),
    ]);
    final scenes = <(Widget, Widget)>[
      (games.Board(after(TicTacToe(), '5 1 3 9'), still: true), games.Board(after(TicTacToe(), '5 1 3 9 7'))),
      (games.Board(after(FourInARow(), 'd c d c d c')), games.Board(after(FourInARow(), 'd c d c d c d'))),
      (games.Board(after(Chess(), 'e2e4 d7d5 b1c3 a7a6')), games.Board(after(Chess(), 'e2e4 d7d5 b1c3 a7a6 c3d5'))),
      (games.Board(after(Chess(), 'f2f3 e7e5 g2g4')), games.Board(after(Chess(), 'f2f3 e7e5 g2g4 d8h4'))),
      (sea(null, {}), sea(33, {})),
      (sea(52, {51}), sea(53, {51, 52}, sunk: {51, 52, 53})),
      (const SizedBox(), const SketchView(sketch, draws: true)),
    ];
    Widget show(bool then) => ProviderScope(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(const Style(), Brightness.light),
            home: RepaintBoundary(
              child: Material(
                child: GridView.count(
                  crossAxisCount: 4,
                  padding: const EdgeInsets.all(8),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  children: [for (final (a, b) in scenes) Center(child: then ? b : a)],
                ),
              ),
            ),
          ),
        );
    await t.pumpWidget(show(false));
    await t.pumpAndSettle();
    for (var i = 0; i < 50; i++) {
      if (i == 5) await t.pumpWidget(show(true));
      await _shoot(t, 'move-${'$i'.padLeft(2, '0')}');
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pumpAndSettle();
  }, skip: shots == null);

  testWidgets('of a game that is gone, the chat shows the line for people', (t) async {
    final link = await withAna(t);
    await play(t, link, '🎮 Rent day, who dares?\ngame: rent, id: 0a0b0c0d, word: c2VhdHM9Mg');
    await play(t, link, '🕹 Rent day: move 1\ngame: rent, id: 0a0b0c0d, move: 1, play: roll');
    expect(find.text('🎮 Rent day, who dares?'), findsWidgets);
    expect((find.textContaining('game: rent').evaluate().length, find.textContaining('move 1').evaluate().length), (0, 0));
  });

  testWidgets('how well do you know me: answered, guessed and turned over', (t) async {
    final link = await withAna(t);
    GameKind.showAll = true;
    addTearDown(() => GameKind.showAll = false);
    await begin(t, 'How well do you know me?');
    if (shots != null) await _shoot(t, 'know-sets');
    await t.scrollUntilVisible(find.text('Write your own'), 200, scrollable: find.byType(Scrollable).last);
    await t.tap(find.text('Write your own'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Set name'), 'Ours');
    for (var i = 1; i < 4; i++) {
      final field = find.widgetWithText(TextField, 'Question $i');
      await t.ensureVisible(field);
      await t.enterText(field, 'Who is number $i?');
      if (i == 3) break;
      await t.scrollUntilVisible(find.text('Add question'), 200, scrollable: find.byType(Scrollable).last);
      await t.tap(find.text('Add question'));
      await t.pumpAndSettle();
    }
    await t.pumpAndSettle();
    if (shots != null) await _shoot(t, 'know-write');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Ours'), 200, scrollable: find.byType(Scrollable).last);
    await t.tap(find.text('Ours'));
    await t.pumpAndSettle();

    final store = clientOf(t).store;
    final id = GameMessage.parse(store.messages(ana).first.body)!.id;
    for (var i = 0; i < 3; i++) {
      expect(find.text('What do you say?'), findsOneWidget);
      if (shots != null && i == 1) await _shoot(t, 'know-ask');
      await t.tap(find.widgetWithText(FilledButton, 'You'));
      await t.pumpAndSettle();
      expect(find.text('And what does Ana say?'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, i == 0 ? 'You' : 'Ana'));
      await t.pumpAndSettle();
    }
    await t.tap(find.text('Send answers'));
    await t.pumpAndSettle();
    expect(find.textContaining('ll see them once Ana is done'), findsOneWidget);
    // Sides: this one asked, so an answer 0 means this one.
    await play(t, link, GameMessage(kind: GameKind.know, id: id, move: 2, play: const Answers([0, 1, 0], [0, 0, 1]).play, over: true).text('the answers are in! 🎉'));
    await t.pumpAndSettle();
    if (shots != null) await _shoot(t, 'know-turn');
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    await t.tap(find.text('Next'));
    await t.pumpAndSettle();
    await t.tap(find.text('Who won?'));
    await t.pumpAndSettle(const Duration(seconds: 4));
    expect(find.text('You know Ana 67%'), findsOneWidget);
    expect(find.text('Ana knows you 67%'), findsOneWidget);
    expect(find.textContaining('A draw!'), findsOneWidget);
    if (shots != null) await _shoot(t, 'know-end');
    await t.tap(find.byTooltip('Close game'));
    await t.pumpAndSettle();
    expect(find.textContaining('The answers are in'), findsWidgets);
    if (shots != null) await _shoot(t, 'know-card');
  });

  testWidgets('draw and guess: drawn, guessed and won, and once more', (t) async {
    final link = await withAna(t);
    await begin(t, 'Draw and guess', rounds: 1);
    final store = clientOf(t).store;
    Game game() => clientOf(t).games(ana).values.last;
    Drawings round() => game().table!.round! as Drawings;
    Future<void> hers(String move) => play(t, link, GameMessage(kind: GameKind.drawing, id: game().id, move: game().moves + 1, play: move).text());
    expect((round().ofRounds, find.text('Your turn to draw').evaluate().isNotEmpty), (1, true));
    await t.tap(find.text('Draw').last);
    await t.pumpAndSettle();
    // One word for each level, given and not chosen.
    String word(Level l) => thingsToDraw[l]!.singleWhere((w) => find.text(w).evaluate().isNotEmpty);
    final easy = word(Level.easy);
    expect(find.descendant(of: find.byType(DrawPage), matching: find.byType(TextField)), findsNothing);
    await t.tap(find.text('Hard +3'));
    await t.pumpAndSettle();
    final hard = word(Level.hard);
    await t.tap(find.text('Easy +1'));
    await t.pumpAndSettle();
    expect(word(Level.easy), easy);
    await t.tap(find.text('Hard +3'));
    await t.pumpAndSettle();
    final paper = t.getRect(find.descendant(of: find.byType(DrawPage), matching: find.byType(SketchView)));
    await t.dragFrom(paper.center - const Offset(100, 0), const Offset(180, -40));
    await t.pumpAndSettle();
    await t.tap(find.text('Easy +1'), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(find.text(hard), findsOneWidget);
    if (shots != null) await _shoot(t, 'game-drawing');
    await t.tap(find.widgetWithText(FilledButton, 'Send'));
    await t.pumpAndSettle();
    expect((round().now!.word, round().now!.sketch.points > 1, find.text('You drew: $hard').evaluate().length), (hard, true, 1));
    if (shots != null) await _shoot(t, 'game-drawn');
    await hers(round().says('Nonsense'));
    expect(find.text('Ana: Nonsense'), findsOneWidget);
    await hers(round().says(hard));
    expect([round().scores, find.textContaining('It was $hard').evaluate().length], [[3, 4], 1]);
    if (shots != null) await _shoot(t, 'game-draw-waits');
    const sketch = Sketch([
      Stroke(3, 2, [Point(200, 50), Point(202, 52)]),
      Stroke(4, 2, [Point(10, 230), Point(130, 215), Point(245, 230)]),
      Stroke(0, 0, [Point(70, 215), Point(70, 130), Point(150, 130), Point(150, 215)]),
      Stroke(1, 1, [Point(60, 132), Point(110, 85), Point(160, 132), Point(60, 132)]),
    ]);
    await hers(round().draws(Level.easy, 'House', sketch));
    Future<void> guess(String what) async {
      await t.enterText(find.widgetWithText(TextField, 'What is it?'), what);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Guess'));
      await t.pumpAndSettle();
    }

    expect(find.textContaining('5 guesses left'), findsOneWidget);
    await guess('Barn');
    expect(find.textContaining('4 guesses left'), findsOneWidget);
    if (shots != null) await _shoot(t, 'game-draw');
    await guess('house');
    expect([round().scores, game().ending?.winner, find.text('You won').evaluate().isNotEmpty], [[7, 5], 'me@example.org', true]);
    expect(store.messages(ana).first.body, startsWith('🎮 Draw and guess: I won! 🎉'));
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    if (shots != null) await _shoot(t, 'game-draw-won');
    final before = game().id;
    await t.ensureVisible(find.text('Rematch').first);
    await t.tap(find.text('Rematch').first);
    await t.pumpAndSettle();
    expect((game().first.after, game().kind, round().ofRounds, find.text('Your turn to draw').evaluate().isNotEmpty), (before, GameKind.drawing, 1, true));
    await t.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a match, and the games in the chat as one tile from nobody', (t) async {
    final link = await withAna(t);
    await begin(t, 'Tic-tac-toe', rounds: 3);
    Game game() => clientOf(t).games(ana).values.last;
    Future<void> gaveUp() => play(t, link, GameMessage(kind: game().kind, id: game().id, move: 1, play: GameMessage.resign, over: true).text('I give up'));
    expect(find.text('Round 1 of 3 · You 0 · Ana 0'), findsWidgets);
    await gaveUp();
    if (shots != null) await _shoot(t, 'match-one');
    await t.tap(find.text('Next round').first);
    await t.pumpAndSettle();
    expect((game().first.match, find.text('Round 2 of 3 · You 1 · Ana 0').evaluate().isNotEmpty), (1, true));
    await gaveUp();
    expect(find.text('You won the match · You 2 · Ana 0'), findsWidgets);
    await t.tap(find.byTooltip('Close game'));
    await t.pumpAndSettle();
    expect((find.byType(GameTile).evaluate().length, find.textContaining('Wins:').evaluate().length, find.text('Rematch').evaluate().length), (1, 0, 1));
    // Another game, which she wins, in the same tile and the same session.
    await play(t, link, const GameMessage(kind: GameKind.fourInARow, id: 'other').text());
    expect(find.widgetWithText(TextButton, 'Play'), findsOneWidget);
    clientOf(t).playGame(ana, game(), GameMessage.resign);
    await t.pumpAndSettle();
    expect((find.byType(GameTile).evaluate().length, find.text('Wins: You 2 · Ana 1').evaluate().length), (1, 1));
    if (shots != null) await _shoot(t, 'tile-folded');
    await t.tap(find.byIcon(Icons.expand_more));
    await t.pumpAndSettle();
    expect(find.descendant(of: find.byType(GameTile), matching: find.byType(games.Board)), findsNWidgets(3));
    if (shots != null) await _shoot(t, 'tile-open');
    // An older one opens as it ended, not its rematch.
    await t.tap(find.descendant(of: find.byType(GameTile), matching: find.byType(games.Board)).first, warnIfMissed: false);
    await t.pumpAndSettle();
    expect((find.byType(GamePanel).evaluate().length, find.descendant(of: find.byType(GamePanel), matching: find.text('Round 1 of 3 · You 1 · Ana 0')).evaluate().length), (1, 1));
    expect(find.descendant(of: find.byType(GamePanel), matching: find.text('Next round')), findsNothing);
    await t.tap(find.byTooltip('Close game'));
    await t.pumpAndSettle();
    // What is said in between parts them.
    await play(t, link, 'Again?');
    await play(t, link, const GameMessage(kind: GameKind.chess, id: 'third').text());
    expect(find.byType(GameTile), findsNWidgets(2));
    await t.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a live location: goes along, can be stopped, and shows how far', (t) async {
    final link = FakeLink();
    final places = StreamController<Place>.broadcast();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link,
        places: () => places.stream, locator: () async => const Place(48.1, 7.1, within: 15));
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, 'ana@example.net');
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Attach'));
    await t.pumpAndSettle();
    await t.tap(find.text('Location'));
    await t.pumpAndSettle();
    await t.tap(find.text('Share live location'));
    await t.pumpAndSettle();
    await t.tap(find.text('For 15 minutes'));
    await t.pumpAndSettle();
    expect(find.text('Live location'), findsOneWidget);
    expect(find.textContaining('Sharing your live location until'), findsOneWidget);
    final store = clientOf(t).store;
    final container = ProviderScope.containerOf(t.element(find.byType(HomeScreen)));
    Place now() => Place.parse(store.messages('ana@example.net', limit: 50).firstWhere((m) => Place.parse(m.body) != null).body)!;
    expect(now().until!.difference(DateTime.now()).inMinutes, inInclusiveRange(14, 15));
    // Too soon after the last one.
    places.add(const Place(48.2, 7.2));
    await t.pump();
    expect(now().latitude, 48.1);
    final often = LiveNotifier.often;
    LiveNotifier.often = Duration.zero;
    addTearDown(() => LiveNotifier.often = often);
    places.add(const Place(48.10001, 7.10001)); // hardly moved
    await t.pump();
    expect(now().latitude, 48.1);
    places.add(const Place(48.2, 7.2));
    await t.pump();
    expect(now().latitude, 48.2);
    expect(find.text('Live location'), findsOneWidget);
    expect(find.textContaining('edited'), findsNothing);
    expect((await SharedPreferences.getInstance()).getString('live_shares'), contains('ana@example.net'));
    await t.tap(find.text('Stop'));
    await t.pumpAndSettle();
    expect(find.text('Live location ended'), findsOneWidget);
    expect(find.textContaining('Sharing your'), findsNothing);
    expect(places.hasListener, isFalse);
    expect(container.read(liveProvider), isEmpty);

    // One of theirs.
    final soon = DateTime.now().add(const Duration(minutes: 10));
    addSealed(clientOf(t), 'ana@example.net', [const Place(48.109, 7.1).live(until: soon, seen: DateTime.now()).message]);
    await t.pumpAndSettle();
    await t.tap(find.text('How far away?'));
    await t.pumpAndSettle();
    expect(find.text('1.0 km from you'), findsOneWidget);
    await close(t);
  });

  testWidgets('a live location moves on the map, until the map is moved', (t) async {
    if (shots != null) await fonts(t);
    final link = FakeLink()..hasMap = true;
    MapServer? asked;
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link,
        locator: () async => const Place(48.112, 7.1, within: 15),
        tiles: (server) {
          asked = server;
          return _Paper();
        });
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, 'ana@example.net');
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    final soon = DateTime.now().add(const Duration(minutes: 10));
    String at(double latitude) => Place(latitude, 7.1, within: 60).live(until: soon, seen: DateTime.now()).message;
    addSealed(clientOf(t), 'ana@example.net', [at(48.109)]);
    var n = 0;
    void moves(double latitude) {
      clientOf(t).store.addAll([
        Incoming(chat: 'ana@example.net', mine: false, at: DateTime.now().toUtc(), id: 'm${n++}', replaces: 's0', body: at(latitude), secrecy: Secrecy.encrypted),
      ]);
      clientOf(t).write('ana@example.net', '');
    }

    await t.pumpAndSettle();
    await t.tap(find.text('Show on map'));
    await t.pumpAndSettle();
    expect((asked!.tiles, asked!.authorization), ('https://map.example.org/v1/tiles/{z}/{x}/{y}', 'Basic MTc6cHc='));
    expect(find.text('© OpenStreetMap contributors').hitTestable(), findsOneWidget);
    expect(find.textContaining('Updated just now'), findsOneWidget);
    Offset face() => t.getCenter(find.descendant(of: find.byType(MapScreen), matching: find.byType(PersonIcon)));
    MapCamera camera() => MapController.of(t.element(find.byType(TileLayer))).camera;
    final middle = face();
    moves(48.111);
    await t.pump();
    await t.pumpAndSettle();
    expect(camera().center.latitude, closeTo(48.111, 1e-6));
    expect((face() - middle).distance, lessThan(1));

    // Moved by hand, it stays, and the face moves on it.
    await t.drag(find.byType(FlutterMap), const Offset(0, 90));
    await t.pumpAndSettle();
    final before = face();
    moves(48.112);
    await t.pump();
    await t.pumpAndSettle();
    expect(face().dy, lessThan(before.dy - 5));
    await t.tap(find.byTooltip('Follow Ana'));
    await t.pumpAndSettle();
    expect((face() - middle).distance, lessThan(1));
    moves(48.109);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('My location'));
    await t.pumpAndSettle();
    expect(find.textContaining('330 m from you'), findsOneWidget);
    expect(find.bySemanticsLabel('You are here').hitTestable(), findsOneWidget);
    if (shots != null) {
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/map.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }
    await close(t);
  });

  test('a live location is a place to other apps, and is sent again as it moves', () async {
    final p = const Place(48.1, 7.1, within: 5).live(until: DateTime.fromMillisecondsSinceEpoch(1766500000000), seen: DateTime.fromMillisecondsSinceEpoch(1766499000000));
    expect(p.message, 'geo:48.100000,7.100000;u=5;until=1766500000;seen=1766499000');
    final back = Place.parse(p.message)!;
    expect((back.until, back.seen, back.within), (p.until, p.seen, 5));
    expect([distance(4), distance(123), distance(1540), distance(23456)], ['0 m', '120 m', '1.5 km', '23 km']);
  });

  testWidgets('searches the messages, and goes to the one that is tapped', (t) async {
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    clientOf(t).store.addAll([
      for (var i = 0; i < 90; i++)
        Incoming(chat: 'ana@example.net', mine: false, at: DateTime.utc(2026, 1, 1, 0, i), id: 'm$i',
            body: i == 3 ? 'The key is under the Flowerpot' : 'message $i', secrecy: Secrecy.encrypted),
    ]);
    clientOf(t).write('ana@example.net', '');
    await t.pumpAndSettle();
    // It filters the list itself.
    await t.enterText(find.byType(TextField), 'nobody');
    await t.pump();
    expect(find.text('Ana'), findsNothing);
    await t.enterText(find.byType(TextField), 'an');
    await t.pump();
    expect(find.text('Ana'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'nowhere');
    await t.pump();
    expect(find.textContaining('No results for'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'flowerpot');
    await t.pump();
    await t.tap(find.textContaining('Flowerpot', findRichText: true));
    await t.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
    expect(find.textContaining('under the Flowerpot', findRichText: true), findsOneWidget);
    await close(t);
  });

  testWidgets('finds words in a chat, and steps through them', (t) async {
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    clientOf(t).store.addAll([
      for (var i = 0; i < 200; i++)
        Incoming(chat: 'ana@example.net', mine: false, at: DateTime.utc(2026, 1, 1, 0, i), id: 'm$i', secrecy: Secrecy.encrypted,
            body: switch (i) {
              3 => 'The *Key* is here',
              150 => 'key one\n\n${'long\n' * 80}key two\n```\na key in code\n```',
              _ => 'message $i',
            }),
    ]);
    clientOf(t).write('ana@example.net', '');
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Search'));
    await t.pumpAndSettle();
    final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Search in this chat');

    /// The marked words, and the one the arrows are at: is it on the screen?
    (List<String>, bool) marked() {
      final all = <String>[];
      var seen = false;
      for (final e in find.byType(EditableText).evaluate()) {
        RenderEditable? text;
        void visit(RenderObject o) => o is RenderEditable ? text = o : o.visitChildren(visit);
        visit(e.renderObject!);
        var at = 0;
        text!.text!.visitChildren((s) {
          if (s is! TextSpan || s.text == null) return true;
          final colour = s.style?.backgroundColor;
          if (s.style?.color == Colors.black && colour != null) all.add(s.text!);
          if (colour == const Color(0xFFFF9800)) {
            final box = text!.getRectForComposingRange(TextRange(start: at, end: at + s.text!.length))!;
            final y = text!.localToGlobal(box.center).dy;
            seen = y > 60 && y < t.view.physicalSize.height / t.view.devicePixelRatio - 80;
          }
          at += s.text!.length;
          return true;
        });
      }
      return (all, seen);
    }

    await t.enterText(field, 'key');
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('1 of 4'), findsOneWidget);
    expect(marked().$1, ['key', 'key', 'key']);
    expect(marked().$2, isTrue);
    for (final n in [2, 3, 4]) {
      await t.tap(find.byTooltip('Older'));
      await t.pumpAndSettle();
      expect(find.text('$n of 4'), findsOneWidget);
      expect(marked().$2, isTrue, reason: 'place $n is not on the screen');
    }
    expect(marked().$1, ['Key']);
    // And back to the newer ones, past what is on the screen.
    await t.tap(find.byTooltip('Newer'));
    await t.pumpAndSettle();
    expect(find.text('3 of 4'), findsOneWidget);
    expect(marked().$2, isTrue);
    await t.enterText(field, 'nowhere');
    await t.pumpAndSettle();
    expect(find.text('No results'), findsOneWidget);
    // Back ends the search, not the chat.
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(field, findsNothing);
    expect(find.byType(ChatScreen), findsOneWidget);
    await close(t);
  });

  testWidgets('reactions are bubbles below the message, one per emoji', (t) async {
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    clientOf(t).store.addAll([
      Incoming(chat: 'ana@example.net', mine: false, at: DateTime.utc(2026), id: 'q', body: 'Shall we go?', secrecy: Secrecy.encrypted),
      Incoming(chat: 'ana@example.net', mine: false, at: DateTime.utc(2026), reactsTo: 'q', reactions: ['👍', '🎉']),
    ]);
    clientOf(t).write('ana@example.net', '');
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    clientOf(t).react('ana@example.net', 'q', '👍');
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('👍')).dy, greaterThan(t.getBottomLeft(find.textContaining('Shall we go?', findRichText: true)).dy));
    expect(find.text('🎉'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    // A tap shows who, and there one's own can go.
    await t.tap(find.text('🎉'));
    await t.pumpAndSettle();
    expect([for (final w in t.widgetList<ListTile>(find.byType(ListTile))) if (w.trailing case Text(:final data)) data], ['👍', '👍', '🎉']);
    await t.tap(find.text('Tap to remove'));
    await t.pumpAndSettle();
    expect(find.text('2'), findsNothing);
    expect(find.text('👍'), findsOneWidget);
    await close(t);
  });

  testWidgets('a picture becomes a small square, and nothing else of the file', (t) async {
    await t.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 640, 300), Paint()..color = Colors.red);
      final big = await (await recorder.endRecording().toImage(640, 300)).toByteData(format: ui.ImageByteFormat.png);
      final small = await smallSquare(big!.buffer.asUint8List());
      final image = (await (await ui.instantiateImageCodec(small)).getNextFrame()).image;
      expect((image.width, image.height), (192, 192));
    });
  });

  testWidgets('a notification gets the text of a message, once it is here', (t) async {
    final (link, push) = (FakeLink(), FakePush());
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, push: push);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    await t.pumpAndSettle();
    String? text = 'nothing yet';
    unawaited(push.reader('text', {'session': 'ana@example.net', 'id': 's1'}).then((v) => text = v));
    await t.pump(const Duration(milliseconds: 300));
    expect(text, 'nothing yet');
    addSealed(clientOf(t), 'ana@example.net', ['first', 'See you at eight?']);
    await t.pump(const Duration(milliseconds: 200));
    expect(text, 'See you at eight?');
    // One that can't be read, or doesn't come, keeps the server's words.
    clientOf(t).store.addAll([
      Incoming(chat: 'ana@example.net', mine: false, at: DateTime.now().toUtc(), id: 'u', secrecy: Secrecy.unreadable),
    ]);
    unawaited(push.reader('text', {'session': 'ana@example.net', 'id': 'u'}).then((v) => text = v));
    await t.pump(const Duration(milliseconds: 200));
    expect(text, isNull);
    await close(t);
  });

  testWidgets('what is not sent when the app is left goes out behind it', (t) async {
    final (link, push) = (FakeLink(), FakePush());
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, push: push);
    const ana = 'ana@example.net';
    void now(AppLifecycleState state) => t.binding.handleAppLifecycleStateChanged(state);
    now(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(push.unsents.last.$1, isEmpty);
    push.unsents.clear();

    // Nothing to send: nothing to tell.
    now(AppLifecycleState.inactive);
    now(AppLifecycleState.resumed);
    expect([for (final u in push.unsents) u.$1], everyElement(isEmpty));
    // Written before there is a connection.
    clientOf(t).send(ana, 'On my way');
    await t.pump();
    push.unsents.clear();
    now(AppLifecycleState.inactive);
    now(AppLifecycleState.hidden);
    now(AppLifecycleState.paused);
    final (accounts, account, session) = push.unsents.single;
    expect((accounts.single, account, session), (signedIn.address, signedIn.address, ana));

    // Android's job asks for it, too, and waits until the server has it.
    String? said = 'nothing yet';
    unawaited(push.reader('send', {'accounts': signedIn.address}).then((v) => said = v));
    link.online();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect((said, push.unsents.length), ('nothing yet', 1));
    link.listener.onConfirmed(link.sent.singleWhere((s) => s.firstTag('body')?.innerText() == 'On my way').id!);
    await t.pump(const Duration(milliseconds: 300));
    expect((said, push.unsents.last.$1.length), ('sent', 0));

    // Nothing left, whoever asks.
    unawaited(push.reader('send', {'accounts': ''}).then((v) => said = '$v again'));
    await t.pump(const Duration(milliseconds: 300));
    expect(said, 'sent again');
    now(AppLifecycleState.hidden);
    now(AppLifecycleState.inactive);
    now(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    await close(t);
  });

  testWidgets('a notification can be answered and marked as read', (t) async {
    final (link, push) = (FakeLink(), FakePush());
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, push: push);
    const ana = 'ana@example.net';
    String? said = 'nothing yet';
    void ask(String what, Map<String, String> about) {
      said = 'nothing yet';
      unawaited(push.reader(what, {'session': ana, ...about}).then((v) => said = v));
    }

    // Without a connection it is kept.
    await t.pumpAndSettle();
    ask('reply', {'text': 'On my way'});
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
    expect(said, 'nothing yet');
    expect(clientOf(t).store.waiting().single.body, 'On my way');
    link.online();
    await t.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final out = link.sent.where((s) => s.firstTag('body')?.innerText() == 'On my way');
    expect(out, hasLength(1));
    link.listener.onConfirmed(out.single.id!);
    await t.pump(const Duration(milliseconds: 100));
    expect(said, 'sent');

    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': ana, 'name': 'Ana', 'subscription': 'both'}));
    clientOf(t).drafts[ana] = 'half a sentence';
    ask('read', {'id': 'n1'});
    await t.pump(const Duration(milliseconds: 200));
    expect(said, 'nothing yet');
    link.receive("<message from='$ana/x' to='${signedIn.address}' type='chat' id='n1'><body>hi</body></message>");
    expect(clientOf(t).unread(), {ana: 1});
    await t.pump(const Duration(milliseconds: 200));
    expect((said, clientOf(t).drafts[ana]), ('read', 'half a sentence'));
    expect(clientOf(t).unread(), isEmpty);
    await close(t);
  });

  testWidgets('a video is fetched and played when tapped', (t) async {
    final link = FakeLink();
    final video = VideoPlayerPlatform.instance = FakeVideo();
    var missing = true;
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link,
        plain: (_, name) async => File('/nowhere/$name'),
        sounds: (_) async => missing ? throw const SealedFileError('Couldn\'t download the file.') : Uint8List(1));
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, 'ana@example.net');
    clientOf(t).store.addAll([
      Incoming(chat: 'ana@example.net', mine: false, at: DateTime.now().toUtc().subtract(const Duration(seconds: 9)), id: 'v',
          body: 'aesgcm://f.example.org/v.mp4#k', urls: ['aesgcm://f.example.org/v.mp4#k'], secrecy: Secrecy.encrypted),
    ]);
    clientOf(t).write('ana@example.net', '');
    await t.pumpAndSettle();
    expect(find.textContaining('🎬 Video'), findsOneWidget);
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.tap(find.byType(VideoTile));
    await t.pumpAndSettle();
    expect(find.text('Couldn\'t download the file.'), findsOneWidget);
    missing = false;
    await t.tap(find.text('Try again'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(video.did.first, 'open');
    expect(video.did.last, 'play');
    expect(find.textContaining('/ 1:05'), findsOneWidget);
    await t.tap(find.byTooltip('Pause'));
    await t.pump();
    expect(video.did.last, 'pause');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
    expect(video.did.last, 'close');
    await t.tap(find.byTooltip('Attach'));
    await t.pumpAndSettle();
    expect(find.text('Take a photo'), findsOneWidget);
    await close(t);
  });

  testWidgets('against the computer: it answers, wins, and begins the next one', (t) async {
    final link = FakeLink(), thought = <Level>[];
    // Takes the first that is free.
    Future<String> think(Thought now) async {
      thought.add(now.level);
      return now.position!.allowed.first;
    }

    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, more: [thinkProvider.overrideWithValue(think)]);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Your games'));
    await t.pumpAndSettle();
    await t.tap(find.text('Play alone'));
    await t.pumpAndSettle();
    await pickGame(t, 'Tic-tac-toe');
    await look(t, 'computer-levels');
    await t.tap(find.text('Hard'));
    await t.pump();
    await t.tap(find.text('Start'));
    await t.pumpAndSettle();
    Game game() => clientOf(t).games('me@example.org').values.last;
    expect((find.text('Tic-tac-toe · Hard').evaluate().length, find.text('Your turn').evaluate().isNotEmpty), (1, true));
    void play(String move) => clientOf(t).playGame('me@example.org', game(), move);
    play('9');
    await t.pump();
    expect(find.text('The computer\'s turn'), findsWidgets);
    expect(game().moves, 1);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect((game().moves, game().turnOf('me@example.org')), (2, true));
    play('5');
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    play('4');
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    await t.pumpAndSettle();
    await look(t, 'computer-won');
    expect((game().ending?.winner, thought.length, thought.toSet().single), (Game.computer, 3, Level.hard));
    expect(find.text('The computer won'), findsWidgets);
    await t.tap(find.text('Rematch').first);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    // Now it had the first move.
    expect((game().level, game().moves, game().turnOf('me@example.org')), (Level.hard, 1, true));
    await close(t);
  });

  testWidgets('own messages to people can be edited and deleted', (t) async {
    final link = FakeLink();
    final box = find.widgetWithText(TextField, 'Message');
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, 'ana@example.net');
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    // Only my own message can be edited and deleted.
    final mine = find.byType(PressArea).at(1); // the newest is first
    await t.longPress(find.byType(PressArea).first);
    await t.pumpAndSettle();
    expect(find.text('Forward'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    await t.tapAt(const Offset(5, 300));
    await t.pumpAndSettle();
    await t.enterText(box, 'half a sentence');
    Future<void> choose(String what) async {
      await t.longPress(mine);
      await t.pumpAndSettle();
      await t.tap(find.text(what));
      await t.pumpAndSettle();
    }

    String field() => t.widget<TextField>(box).controller!.text;
    await choose('Edit');
    expect(field(), 'Yes! Around eight?');
    await t.tap(find.byTooltip('Cancel edit'));
    await t.pumpAndSettle();
    expect(field(), 'half a sentence');
    await choose('Edit');
    await t.enterText(box, 'Yes! Around nine?');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(find.textContaining('Around nine?'), findsOneWidget);
    expect(find.textContaining('edited'), findsOneWidget);
    expect(find.text('Edit message'), findsNothing);
    expect(field(), 'half a sentence');
    await choose('Delete');
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(find.text('Message deleted'), findsNothing);
    await choose('Delete');
    await t.tap(find.widgetWithText(FilledButton, 'Delete for everyone'));
    await t.pumpAndSettle();
    expect(find.text('Message deleted'), findsOneWidget);
    expect(link.sent.any((m) => m.firstTag('retract') != null), isTrue);
    await close(t);
  });

  testWidgets('deletes here only, shows marks, and lists files and links', (t) async {
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    final client = clientOf(t);
    Incoming m(int n, String body, [List<String> urls = const []]) =>
        Incoming(chat: 'ana@example.net', mine: false, at: DateTime.utc(2026, 1, n), id: 'm$n', body: body, urls: urls);
    client.store.addAll([
      m(1, '*Big* and _soft *both*_ but snake_case_name, 2*3*4 and * this *'),
      m(2, 'https://x.org/a.pdf', ['https://x.org/a.pdf']),
      m(3, 'Look: https://example.org/page.'),
    ]);
    client.write('ana@example.net', '');
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    expect(find.textContaining('Big and soft both but snake_case_name, 2*3*4 and * this *', findRichText: true), findsOneWidget);

    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Media, files and links'));
    await t.pumpAndSettle();
    expect(find.textContaining('No pictures'), findsOneWidget);
    await t.tap(find.text('Files'));
    await t.pumpAndSettle();
    expect(find.text('a.pdf'), findsOneWidget);
    await t.tap(find.text('Links'));
    await t.pumpAndSettle();
    expect(find.text('https://example.org/page'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();

    await t.longPress(find.byType(PressArea).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(find.text('Delete for everyone'), findsNothing);
    await t.tap(find.text('Delete for me'));
    await t.pumpAndSettle();
    expect(client.store.count('ana@example.net'), 2);
    client.store.addAll([m(3, 'Look: https://example.org/page.')]); // from the archive again
    expect(client.store.count('ana@example.net'), 2);
    expect(link.sent.any((m) => m.firstTag('retract') != null), isFalse);
    await close(t);
  });

  for (final name in ['groups', if (shots != null) 'pictures: groups']) {
    testWidgets(name, (t) async {
      final shoot = name == 'groups' ? null : (String what) async {
        final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
        await t.runAsync(() async {
          final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
          await File('$shots/group-$what.png').writeAsBytes(png!.buffer.asUint8List());
        });
      };
      if (shoot != null) {
        await t.runAsync(() async {
          final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
          for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
            await (FontLoader(family)..addFont(File('$fonts/$file').readAsBytes().then(ByteData.sublistView))).load();
          }
        });
        t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      }
      const room = 'r1@groups.example.org';
      final me = signedIn.address;
      final link = FakeLink()
        ..rooms = {room: (name: 'Family', members: {me: 'owner', 'ana@example.net': 'member', 'bo@example.net': 'member'})}
        ..roster.addAll({for (final (n, a) in [('Ana', 'ana'), ('Cleo', 'cleo')]) '$a@example.net': {'name': n, 'subscription': 'both'}});
      await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
      link.online();
      await t.pumpAndSettle();
      final client = clientOf(t);
      Incoming m(int n, String? from, String body, {Quote? quote}) => Incoming(
          chat: room, mine: from == null, sender: from, at: DateTime.now().toUtc().subtract(Duration(minutes: 9 - n)),
          id: 'g$n', body: body, quote: quote, secrecy: Secrecy.encrypted);
      client.store.addAll([
        m(1, null, 'Who brings the cake?'),
        m(2, 'ana@example.net', 'Me!', quote: const Quote(id: 'g1', mine: true, text: 'Who brings the cake?')),
        m(3, 'ana@example.net', 'Chocolate or lemon?'),
        m(4, 'bo@example.net', 'Lemon', quote: const Quote(id: 'g3', mine: false, text: 'Chocolate or lemon?', sender: 'ana@example.net')),
      ]);
      client.write(room, '');
      await t.pumpAndSettle();
      expect(find.text('Family'), findsOneWidget);
      expect(find.text('bo: Lemon'), findsOneWidget);
      await shoot?.call('list');
      await t.tap(find.text('Family'));
      await t.pumpAndSettle();
      expect(find.text('Ana, bo, you'), findsOneWidget);
      expect(find.text('Ana'), findsNWidgets(2)); // her two messages have one name; and a quote
      expect(find.text('bo'), findsOneWidget);
      // Each has their own colour, also where they are quoted.
      Color? of(Finder f) => t.widget<Text>(f).style?.color;
      expect(of(find.text('Ana').first), isNot(of(find.text('bo'))));
      expect({of(find.text('Ana').first), of(find.text('Ana').last), of(find.text('bo'))}, isNot(contains(null)));
      expect(find.widgetWithText(TextField, 'Message'), findsOneWidget);
      await shoot?.call('chat');
      // The lock tells who can read it.
      await t.tap(find.byTooltip('End-to-end encrypted'));
      await t.pumpAndSettle();
      expect(find.text('Only people in this group can read your messages.'), findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();

      // Who has seen one's own message: the double tick needs everybody.
      final at = DateTime.now().toUtc();
      Finder ticks(String label) => find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == label);
      client.store.addAll([
        Incoming(chat: room, mine: false, sender: 'ana@example.net', at: at, got: 'g1'),
        Incoming(chat: room, mine: false, sender: 'ana@example.net', at: at, displayed: 'g3'),
      ]);
      client.write(room, '');
      await t.pumpAndSettle();
      expect(ticks('Delivered'), findsNothing);
      await t.longPress(find.text('Who brings the cake?').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Message details'));
      await t.pumpAndSettle();
      expect(find.text('Read by 1/2'), findsOneWidget);
      expect(find.text('Not known yet'), findsOneWidget);
      // It goes on while one looks.
      client.store.addAll([Incoming(chat: room, mine: false, sender: 'bo@example.net', at: at, got: 'g2')]);
      client.write(room, '');
      await t.pumpAndSettle();
      expect(find.text('Delivered to 1/2'), findsOneWidget);
      expect(find.text('Not known yet'), findsNothing);
      await shoot?.call('details');
      await t.tapAt(const Offset(200, 20));
      await t.pumpAndSettle();
      expect(ticks('Delivered'), findsWidgets);
      client.store.addAll([Incoming(chat: room, mine: false, sender: 'bo@example.net', at: at, displayed: 'g4')]);
      client.write(room, '');
      await t.pumpAndSettle();
      expect(ticks('Read'), findsWidgets);
      // What goes out: that it may be shown, unless receipts are off.
      Stanza marker() => link.sent.lastWhere((s) => s.firstTag('displayed', xmlns: markersNs) != null);
      expect((marker().to, marker().type, marker().firstTag('shown', xmlns: seenNs) != null), (room, 'groupchat', true));

      final photo = base64Encode((await t.runAsync(() async {
        final drawing = ui.PictureRecorder();
        ui.Canvas(drawing).drawRect(const Rect.fromLTWH(0, 0, 480, 252),
            Paint()..shader = const LinearGradient(colors: [Colors.orange, Colors.pink]).createShader(const Rect.fromLTWH(0, 0, 480, 252)));
        return (await (await drawing.endRecording().toImage(480, 252)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      }))!);
      client.store.addAll([
        Incoming(
          chat: room, mine: false, sender: 'ana@example.net', at: DateTime.now().toUtc(), id: 'g5', secrecy: Secrecy.encrypted,
          body: 'This one? https://cakes.example.org/lemon',
          preview: jsonEncode({'url': 'https://cakes.example.org/lemon', 'title': 'Lemon cake in 40 minutes', 'words': 'Fresh, quick, and hard to get wrong.', 'picture': photo}),
        ),
      ]);
      client.write(room, '');
      await t.pumpAndSettle();
      expect(find.text('cakes.example.org'), findsOneWidget);
      if (shoot != null) {
        await t.runAsync(() => precacheImage(MemoryImage(base64Decode(photo)), t.element(find.byType(PreviewCard))));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
        await t.pumpAndSettle();
        await shoot('preview');
      }
      await t.tap(find.byTooltip('Remove the preview'));
      await t.pumpAndSettle();
      expect(find.byType(PreviewCard), findsNothing);
      expect(find.textContaining('This one?'), findsOneWidget);

      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      expect(find.text('Encryption'), findsNothing);
      await t.tap(find.text('Group info'));
      await t.pumpAndSettle();
      await shoot?.call('people');
      await t.tap(find.text('Add people'));
      await t.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsOneWidget); // Ana is in it
      await t.tap(find.text('Cleo'));
      await t.pump();
      await t.tap(find.widgetWithText(FilledButton, 'Add'));
      await t.pumpAndSettle();
      expect(link.rooms![room]!.members['cleo@example.net'], 'member');
      expect(link.sent.where((s) => s.to == 'cleo@example.net' && s.firstTag('x', xmlns: inviteNs)?.attributes['jid'] == room), hasLength(1));
      await t.tap(find.byTooltip('Remove bo'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Remove'));
      await t.pumpAndSettle();
      expect(link.rooms![room]!.members.keys, isNot(contains('bo@example.net')));
      // This server has no pictures for groups. The next one does.
      expect(find.text('Choose a picture'), findsNothing);
      final square = base64Encode((await t.runAsync(() async {
        final drawing = ui.PictureRecorder();
        ui.Canvas(drawing).drawColor(Colors.teal, BlendMode.src);
        return (await (await drawing.endRecording().toImage(8, 8)).toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      }))!);
      link.roomPictures = {room: ('h1', square)};
      void news() => link.receive("<message from='$room' to='$me' type='groupchat'><x xmlns='http://jabber.org/protocol/muc#user'><status code='104'/></x></message>");
      news();
      await t.pumpAndSettle();
      expect(find.text('Change'), findsOneWidget);
      expect((client.store.picture(room)?.hash, base64Encode(client.picture(room)!)), ('h1', square));
      await shoot?.call('picture');
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      expect((link.roomPictures!.length, client.picture(room), client.store.picture(room)), (0, null, null));
      expect(find.text('Choose a picture'), findsOneWidget);
      await client.setGroupPicture(room, base64Decode(square));
      expect(link.roomPictures![room]!.$2, square);
      // Taken away by someone else.
      link.roomPictures!.clear();
      news();
      await t.pumpAndSettle();
      expect(client.picture(room), isNull);
      // Only whoever made the group may.
      link.rooms![room]!.members[me] = 'member';
      news();
      await t.pumpAndSettle();
      expect(find.text('Choose a picture'), findsNothing);
      expect(find.byTooltip('Remove bo'), findsNothing);
      await close(t);
    });
  }

  testWidgets('a group is on top while nobody has written in it', (t) async {
    final link = FakeLink()
      ..rooms = {'r1@groups.example.org': (name: 'Family', members: {signedIn.address: 'owner'})}
      ..roster.addAll({for (final n in ['Ana', 'Bo']) '${n.toLowerCase()}@example.net': {'name': n, 'subscription': 'both'}});
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    final client = clientOf(t);
    Future<void> write(String id, Duration from) async {
      client.store.addAll([Incoming(chat: 'bo@example.net', mine: false, at: DateTime.now().toUtc().add(from), id: id, body: id, secrecy: Secrecy.encrypted)]);
      client.write('bo@example.net', '');
      await t.pumpAndSettle();
    }

    List<String> order() => ['Family', 'Ana', 'Bo']..sort((a, b) => t.getTopLeft(find.text(a)).dy.compareTo(t.getTopLeft(find.text(b)).dy));
    await write('before', const Duration(minutes: -5));
    expect(order(), ['Family', 'Bo', 'Ana']);
    await write('after', const Duration(minutes: 5));
    expect(order(), ['Bo', 'Family', 'Ana']);
  });

  testWidgets('people in a group are named with an @', (t) async {
    const room = 'r1@groups.example.org';
    final me = signedIn.address;
    final link = FakeLink()
      ..rooms = {room: (name: 'Family', members: {me: 'owner', 'ana@example.net': 'member', 'bo@example.net': 'member'})}
      ..names.addAll({'ana@example.net': 'Ana B.', 'bo@example.net': 'Bob'})
      ..roster['ana@example.net'] = {'name': 'Mum', 'subscription': 'both'};
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    final client = clientOf(t);
    Incoming m(int n, String? from, String body) => Incoming(
        chat: room, mine: from == null, sender: from, at: DateTime.now().toUtc().subtract(Duration(minutes: 9 - n)),
        id: 'g$n', body: body, secrecy: Secrecy.encrypted);
    client.store.addAll([m(1, 'bo@example.net', 'Ask @ana, she knows')]);
    client.write(room, '');
    await t.pumpAndSettle();
    // Ours for Ana, and his own for Bo, who is no contact.
    expect(find.text('Bob: Ask @Mum, she knows'), findsOneWidget);
    await t.tap(find.text('Family'));
    await t.pumpAndSettle();
    expect(find.text('Bob, Mum, you'), findsOneWidget);
    expect(find.textContaining('Ask @Mum, she knows', findRichText: true), findsOneWidget);

    final box = find.widgetWithText(TextField, 'Message');
    await t.enterText(box, 'Thanks @');
    await t.pump();
    expect(find.byType(Suggestions), findsOneWidget);
    expect(t.widget<Suggestions>(find.byType(Suggestions)).rows.map((r) => r.words), ['Bob', 'Mum']);
    await t.enterText(box, 'Thanks @mu');
    await t.pump();
    await t.tap(find.descendant(of: find.byType(Suggestions), matching: find.text('Mum')));
    await t.pump();
    expect(client.drafts[room], 'Thanks @Mum ');
    expect(find.byType(Suggestions), findsNothing);
    client.send(room, client.drafts[room]!);
    await t.pumpAndSettle();
    final sent = client.store.messages(room, limit: 1).single;
    expect(sent.body, 'Thanks @ana', reason: 'she must not see what we call her');
    expect(find.textContaining('Thanks @Mum', findRichText: true), findsWidgets);
    // To change it, it reads as before.
    client.startEdit(room, sent);
    expect(client.drafts[room], 'Thanks @Mum');
    client.endEdit(room, 'Thank you @Mum');
    expect(client.store.messages(room, limit: 1).single.body, 'Thank you @ana');

    client.store.addAll([m(8, 'bo@example.net', 'And @${me.split('@').first}?'), m(9, 'bo@example.net', 'me@${me.split('@').last}')]);
    expect([for (final m in client.store.messages(room, limit: 9)) if (client.namesMe(room, m)) m.id], ['g8']);
    await close(t);
  });

  testWidgets('one says how one is called', (t) async {
    final link = FakeLink()
      ..names['ana@example.net'] = 'Ana B.'
      ..roster.addAll({for (final a in ['ana', 'cleo']) '$a@example.net': {'subscription': 'both'}});
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    final client = clientOf(t);
    expect(client.person('ana@example.net')!.title, 'Ana B.');
    expect(client.person('cleo@example.net')!.title, 'cleo');
    void news(String from, String name) => link.receive("<message from='$from'><event xmlns='http://jabber.org/protocol/pubsub#event'>"
        "<items node='$nickNs'><item id='current'><nick xmlns='$nickNs'>$name</nick></item></items></event></message>");
    news('cleo@example.net', ' Cleo\u202E\n@the Great ');
    news('stranger@example.net', 'Mum');
    expect(client.person('cleo@example.net')!.title, 'Cleo the Great');
    expect(client.store.chosenNames().keys.toSet(), {'ana@example.net', 'cleo@example.net'});
    // A name the user gave goes first.
    await client.addPerson('cleo@example.net', name: 'C');
    expect(client.person('cleo@example.net')!.title, 'C');

    unawaited(t.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => Scaffold(body: OwnName(client)))));
    await t.pumpAndSettle();
    expect(find.byTooltip('Save'), findsNothing);
    await t.enterText(find.byType(TextField), ' Scott  M ');
    await t.pump();
    await t.tap(find.byTooltip('Save'));
    await t.pumpAndSettle();
    expect((link.names[''], client.ownName, client.me.title), ('Scott M', 'Scott M', 'Scott M (You)'));
    expect(find.byTooltip('Save'), findsNothing);
    await close(t);
  });

  testWidgets('a group gets an emoji as its picture', (t) async {
    const room = 'r1@groups.example.org';
    final link = FakeLink()
      ..rooms = {room: (name: 'Notes', members: {signedIn.address: 'owner', 'ana@example.net': 'member'})}
      ..roomPictures = {};
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.text('Notes'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Group info'));
    await t.pumpAndSettle();
    await t.tap(find.text('Use an emoji'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Search emojis'), 'memo');
    await t.pumpAndSettle();
    await t.tap(find.text('📝').last);
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Color 6'));
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.text('Use'));
      await t.pump(const Duration(seconds: 1));
      for (var i = 0; i < 200 && link.roomPictures!.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await t.pump();
      }
    });
    await t.pumpAndSettle();
    final png = base64Decode(link.roomPictures![room]!.$2);
    final picture = await t.runAsync(() async => (await (await ui.instantiateImageCodec(png)).getNextFrame()).image);
    expect((picture!.width, picture.height), (192, 192));
    final corner = (await t.runAsync(picture.toByteData))!;
    expect(Color.fromARGB(255, corner.getUint8(0), corner.getUint8(1), corner.getUint8(2)), emojiColors[5]);
    // In the middle, whatever the font does.
    bool plain(int x, int y) => corner.getUint32((y * 192 + x) * 4) == corner.getUint32(0);
    int gap(bool Function(int) empty) => Iterable<int>.generate(192).takeWhile(empty).length;
    bool row(int y) => Iterable<int>.generate(192).every((x) => plain(x, y));
    bool column(int x) => Iterable<int>.generate(192).every((y) => plain(x, y));
    expect(gap(row), closeTo(gap((y) => row(191 - y)), 2));
    expect(gap(column), closeTo(gap((x) => column(191 - x)), 2));
    expect(clientOf(t).picture(room), png);
    await close(t);
  });

  testWidgets('a note to oneself', (t) async {
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    final client = clientOf(t);
    expect(find.text('Me (You)'), findsNothing); // nothing in it yet
    await t.tap(find.text('Add contact').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Me (You)'));
    await t.pumpAndSettle();
    expect(find.text('Me (You)'), findsOneWidget);
    expect(find.text('Only you'), findsOneWidget);
    expect(find.text('Message'), findsOneWidget);
    client.send(client.account, 'Buy milk');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    expect(find.text('Pin'), findsOneWidget);
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Remove'), findsNothing);
    expect(find.text('Mute'), findsNothing);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Me (You)'), findsOneWidget);
    expect(find.text('Buy milk'), findsOneWidget);
    // One's own address leads there too.
    await t.tap(find.byTooltip('Add contact'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Address'), 'me@example.org');
    await t.tap(find.widgetWithText(FilledButton, 'Add'));
    await t.pumpAndSettle();
    expect(find.text('Message'), findsOneWidget);
    expect(link.roster, isEmpty);
    await close(t);
  });

  testWidgets('one note stands for all messages from before this device', (t) async {
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    const ana = 'ana@example.net';
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': ana, 'name': 'Ana', 'subscription': 'both'}));
    final client = clientOf(t);
    if (client.store.keys.id == null) client.store.keys.create(NewKeys.make());
    final since = client.store.keys.since!;
    expect(DateTime.now().toUtc().difference(since).inMinutes.abs(), lessThan(2));
    Incoming m(int n, DateTime at, [String body = '']) =>
        Incoming(chat: ana, mine: n.isOdd, at: at, id: 'm$n', body: body, secrecy: body.isEmpty ? Secrecy.unreadable : Secrecy.encrypted);
    client.store.addAll([
      m(1000, since.subtract(const Duration(days: 9)), 'From a backup'),
      for (var i = 0; i < 150; i++) m(i, since.subtract(Duration(hours: 151 - i))),
      m(1001, since.add(const Duration(minutes: 1)), 'Hello again'),
      m(1002, since.add(const Duration(minutes: 2))), // something went wrong
    ]);
    client.write(ana, '');
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    expect(find.textContaining('messages from before it was added'), findsOneWidget);
    expect(find.text('This message can\'t be read on this device.'), findsOneWidget);
    expect(find.text('Hello again'), findsOneWidget);
    expect(find.text('From a backup'), findsOneWidget); // behind more than one page of them
    await t.tap(find.text('Restore backup'));
    await t.pumpAndSettle();
    expect(find.text('Restore backup'), findsOneWidget);
    await close(t);
  });

  testWidgets('a chat can be pinned, muted and archived', (t) async {
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    for (final name in ['Ana', 'Bo']) {
      link.listener.onContact(XMLNode(
          tag: 'item', attributes: {'jid': '${name.toLowerCase()}@example.net', 'name': name, 'subscription': 'both'}));
    }
    await t.pumpAndSettle();
    double top(String name) => t.getTopLeft(find.text(name)).dy;
    Future<void> choose(String name, String what) async {
      await t.longPress(find.text(name));
      await t.pumpAndSettle();
      await t.tap(find.text(what));
      await t.pumpAndSettle();
    }

    expect(top('Ana'), lessThan(top('Bo')));
    await choose('Bo', 'Pin');
    expect(top('Bo'), lessThan(top('Ana')));
    await choose('Bo', 'Unpin');
    expect(top('Ana'), lessThan(top('Bo')));

    Future<Map<String, Object?>> noted() async =>
        jsonDecode((await SharedPreferences.getInstance()).getString('muted_chats')!) as Map<String, Object?>;
    await choose('Ana', 'Mute');
    await t.tap(find.text('8 hours'));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
    expect((await noted()).keys, ['me@example.org']);
    expect((await noted())['me@example.org'], contains('ana@example.net'));
    await choose('Ana', 'Unmute');
    expect(find.byIcon(Icons.notifications_off_outlined), findsNothing);
    expect(await noted(), {'me@example.org': isEmpty});

    await choose('Ana', 'Archive');
    expect(find.text('Ana'), findsNothing);
    await t.tap(find.text('Archived (1)'));
    await t.pumpAndSettle();
    await choose('Ana', 'Unarchive');
    expect(find.text('Archived (1)'), findsNothing);
    expect(find.text('Ana'), findsOneWidget);
    await close(t);
  });

  testWidgets('a password that was changed elsewhere is asked for', (t) async {
    final link = FakeLink();
    const before = ChatAccount(address: 'me@example.org', password: 'old');
    await open(t, store: MemoryStore(), account: MemoryAccount(before), link: link);
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await t.tap(find.text('me@example.org'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Password'), findsNothing);
    link.listener.onState(LinkState.refused);
    await t.pumpAndSettle();
    final first = clientOf(t);
    Future<void> signIn(String password) async {
      await t.enterText(find.widgetWithText(TextField, 'Password'), password);
      await t.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await t.pumpAndSettle();
    }

    await signIn('wrong');
    expect(find.text('Refused.'), findsOneWidget);
    expect(clientOf(t), same(first));
    await signIn('pw');
    expect(find.widgetWithText(TextField, 'Password'), findsNothing);
    expect(find.text('Change password'), findsOneWidget);
    // With the new password, and nobody signed out.
    final now = ProviderScope.containerOf(t.element(find.byType(AccountScreen))).read(accountsProvider).value!;
    expect((now.single.address, now.single.password), ('me@example.org', 'pw'));
    expect(clientOf(t), isNot(same(first)));
    await close(t);
  });

  testWidgets('a message can be starred, found again, and forwarded', (t) async {
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    for (final name in ['Ana', 'Bo']) {
      link.listener.onContact(XMLNode(
          tag: 'item', attributes: {'jid': '${name.toLowerCase()}@example.net', 'name': name, 'subscription': 'both'}));
    }
    final client = clientOf(t);
    client.store.addAll([
      Incoming(chat: 'ana@example.net', mine: false, at: DateTime.utc(2026), id: 'p', body: 'Bring the blue box'),
      Incoming(chat: 'bo@example.net', mine: false, at: DateTime.utc(2025), id: 's', body: 'A secret', secrecy: Secrecy.encrypted),
    ]);
    client.write('ana@example.net', '');
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    Future<void> choose(String what) async {
      await t.longPress(find.byType(PressArea));
      await t.pumpAndSettle();
      await t.tap(find.text(what));
      await t.pumpAndSettle();
    }

    await choose('Star');
    expect(client.store.starred({'ana@example.net'}).single.message.id, 'p');
    expect(client.store.starred({'bo@example.net'}), isEmpty);
    await choose('Forward');
    await t.tap(find.widgetWithText(ListTile, 'Bo').last);
    await t.pumpAndSettle();
    expect(find.text('Forwarded to Bo'), findsOneWidget);
    expect(client.store.messages('bo@example.net').first.body, 'Bring the blue box');

    // What was encrypted does not go where it would not be.
    final secret = client.store.messages('bo@example.net').last;
    expect(await client.forward('ana@example.net', [secret]), isFalse);
    expect(client.store.count('ana@example.net'), 1);

    // Unless one wants it to: the files are then uploaded again, as they are.
    final file = 'aesgcm://files.example.org/1/cat.png#${'ab' * 44}';
    final opened = <String>[];
    Future<Uint8List> openFile(String url) async {
      opened.add(url);
      return Uint8List(3);
    }

    client.store.addAll([Incoming(chat: 'bo@example.net', mine: false, at: DateTime.utc(2024), id: 'x', body: file, urls: [file], secrecy: Secrecy.encrypted)]);
    final picture = client.store.messages('bo@example.net').last;
    expect(await client.forward('ana@example.net', [picture]), isFalse);
    expect(link.uploaded, isEmpty);
    expect(await client.forward('ana@example.net', [secret, picture], open: openFile), isTrue);
    expect((opened.single, link.uploaded.single), (file, 'cat.png'));
    final [last, before, ...] = client.store.messages('ana@example.net');
    expect(before.body, 'A secret');
    expect(last.body, 'https://files.example.org/1/cat.png');
    expect(last.urls, ['https://files.example.org/1/cat.png']);
    expect(last.secrecy, Secrecy.plain);
    await t.pumpAndSettle();
    await close(t);
  });

  testWidgets('pictures of an agent are forwarded to another, as one message', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    final client = clientOf(t);
    const one = 'https://files.example.org/up/1/a.png', two = 'https://files.example.org/up/2/b.png';
    client.store.addAll([
      for (final (i, url) in [one, two].indexed)
        Incoming(chat: client.address('home'), mine: false, at: DateTime.utc(2026, 1, 1, 0, 0, i), id: 'f$i', body: url, urls: [url]),
    ]);
    client.write(client.address('home'), '');
    await t.pumpAndSettle();
    await t.longPress(find.byType(PressArea).last);
    await t.pumpAndSettle();
    await t.tap(find.text('Forward'));
    await t.pumpAndSettle();
    // Not to itself.
    expect(find.widgetWithText(ListTile, 'Home'), findsNothing);
    await t.tap(find.widgetWithText(ListTile, 'Get Chops'));
    await t.pumpAndSettle();
    expect(find.text('Forwarded to Get Chops'), findsOneWidget);
    final got = client.store.messages(client.address('getchops'));
    expect(got.single.body, 'Forwarded from Home:\n$one\n$two');
    expect(got.single.urls, [one, two]);
    await close(t);
  });

  testWidgets('something encrypted goes to an agent when one says so', (t) async {
    final link = FakeLink();
    final file = 'aesgcm://files.example.org/1/cat.png#${'ab' * 44}';
    final feed = await open(t, size: const Size(1200, 800), account: MemoryAccount(signedIn), link: link, files: (_) async => Uint8List(3));
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    final client = clientOf(t);
    final secret = Incoming(chat: 'bo@example.net', mine: false, at: DateTime.utc(2025), id: 's', body: file, urls: [file], secrecy: Secrecy.encrypted);
    client.store.addAll([secret]);
    final messages = client.store.messages('bo@example.net'), context = t.element(find.byType(Scaffold).first);
    Future<void> choose(String answer) async {
      unawaited(forward(context, client, messages, from: 'Bo', agents: board().sessions));
      await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextField, 'Search').last, 'chops');
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ListTile, 'Get Chops').last);
      await t.pumpAndSettle();
      expect(find.textContaining('the chat with Get Chops isn\'t'), findsOneWidget);
      await t.tap(find.widgetWithText(answer == 'Cancel' ? TextButton : FilledButton, answer));
      await t.pumpAndSettle();
    }

    await choose('Cancel');
    expect(client.store.messages(client.address('getchops')), isEmpty);
    await choose('Forward');
    expect(client.store.messages(client.address('getchops')).single.body, 'Forwarded from Bo:\nhttps://files.example.org/1/cat.png');
    expect(find.text('Forwarded to Get Chops'), findsOneWidget);
    await close(t);
  });

  testWidgets('a GIF from the keyboard is added as a file, and moves', (t) async {
    final link = FakeLink();
    final feed = await open(t, size: const Size(1200, 760), account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    final gif = base64Decode('R0lGODlhCAAGAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAACAAGAAAIDgABCBxIsKDBgwgTDgwIACH5BAEKAAEALAAAAAAIAAYAgQAA/wAAAAAAAAAAAAgOAAEIHEiwoMGDCBMODAgAOw==');
    await t.showKeyboard(messageField);
    await t.runAsync(() async {
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/textinput',
          const JSONMethodCodec().encodeMethodCall(MethodCall('TextInputClient.performAction', [
            -1,
            'TextInputAction.commitContent',
            {'mimeType': 'image/gif', 'uri': 'content://keyboard/1', 'data': gif},
          ])),
          (_) {});
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump();
    expect(find.byTooltip('Remove image.gif'), findsOneWidget);
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pump(const Duration(milliseconds: 100));
    expect(link.uploaded, ['image.gif']);

    // The way a chat shows pictures keeps every frame.
    final frames = await t.runAsync(() async {
      final seen = <ImageInfo>[];
      final two = Completer<void>();
      final stream = ResizeImage(MemoryImage(gif), width: 1200).resolve(ImageConfiguration.empty);
      final listener = ImageStreamListener((i, _) {
        seen.add(i);
        if (seen.length == 2) two.complete();
      });
      stream.addListener(listener);
      // Frames come with the screen's.
      while (!two.isCompleted && seen.length < 2) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        t.binding.scheduleFrame();
        await t.pump(const Duration(milliseconds: 120));
      }
      stream.removeListener(listener);
      return seen.length;
    }).timeout(const Duration(seconds: 20));
    expect(frames, greaterThanOrEqualTo(2));
    await close(t);
  });

  testWidgets('notifications: registers, tries again, and mutes per kind', (t) async {
    final push = FakePush();
    final asked = <(String, Map<String, Object>?)>[];
    var status = 503;
    final feed = await open(t, push: push, registrar: (_, id, wants) async {
      asked.add((id, wants));
      return status;
    });
    await send(t, feed, board());
    push.token.add('T1');
    await t.pump();
    await t.pump();
    expect(asked, hasLength(1));
    expect(asked.last.$2, {'platform': 'android', 'token': 'T1', 'sessions': true, 'alerts': true, 'people': true, 'system': 'android', 'version': '0.5.0'});
    status = 204;
    await t.pump(const Duration(seconds: 31));
    expect(asked, hasLength(2));
    await t.pump(const Duration(minutes: 10));
    expect(asked, hasLength(2));
    push.ringToken.add('V1');
    await t.pump();
    await t.pump();
    expect((asked.length, asked.last.$2!['voip']), (3, 'V1'));

    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    expect(find.text('Chat account'), findsOneWidget);
    expect(find.text('board.example.org'), findsOneWidget);
    expect(find.text('0.5.0 (42) · 0.10.0 available'), findsOneWidget);
    await t.tap(find.text('About'));
    await t.pumpAndSettle();
    expect(find.text('0.5.0 (42) · 0.10.0 available').hitTestable(), findsOneWidget);
    expect(find.text('0.4.9 (abc1234) · up to date'), findsOneWidget);
    expect(find.text('0.9.0 (def5678) · 0.10.0 available'), findsOneWidget);
    expect(find.text('Agent server'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Notifications'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(SwitchListTile, 'Alerts'));
    await t.pumpAndSettle();
    expect(asked.last.$2, containsPair('alerts', false));
    expect(asked.last.$2, containsPair('sessions', true));
    await t.tap(find.widgetWithText(SwitchListTile, 'Agents'));
    await t.pumpAndSettle();
    expect(asked.last.$2, containsPair('people', true));
    await t.tap(find.widgetWithText(SwitchListTile, 'People'));
    await t.pumpAndSettle();
    expect(asked.last.$2, isNull);
    expect({for (final a in asked) a.$1}, hasLength(1));
    await close(t);
  });

  test('a version is behind, up to date or not known', () {
    expect(newsOf('0.9.0 (5)', '0.10.0'), '0.10.0 available');
    expect(newsOf('0.10.0', '0.9.9'), 'up to date'); // a build of our own
    expect(newsOf('0.9.0', ''), isNull);
    expect(newsOf('dev', '0.9.0'), isNull);
    expect(newsOf('Not connected', '0.9.0'), isNull);
  });

  testWidgets('a tapped notification opens its chat, or the alerts', (t) async {
    final push = FakePush()..allowed = false;
    final feed = await open(t, account: MemoryAccount(signedIn), push: push);
    // Before the board is there: the tap started the app.
    push.tap.add((kind: 'prompt', session: 'home', account: ''));
    await t.pump();
    expect(find.byType(ChatScreen), findsNothing);
    await send(t, feed, board());
    await t.pumpAndSettle();
    expect(t.widget<ChatScreen>(find.byType(ChatScreen)).peer.key, 'home');
    expect(push.shown.last, 'home');
    push.tap.add((kind: 'alert', session: '', account: ''));
    await t.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);
    expect(find.text('PodCrashLooping'), findsOneWidget);
    expect(push.shown.last, isEmpty); // those of the alerts go away
    // The device does not let the app show any.
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    expect(find.text('Blocked by this device'), findsOneWidget);
    await t.tap(find.text('Notifications'));
    await t.pumpAndSettle();
    expect(find.textContaining('are off in your device settings'), findsOneWidget);
    await close(t);
  });

  group('two accounts', () {
    const work = ChatAccount(address: 'work@example.org', password: 'pw');
    late FakeLink mine, theirs;
    late FakePush push;
    late MemoryAccount accounts;
    late List<(String, Map<String, Object>?)> asked;
    late FakeSystem system;

    ProviderContainer container(WidgetTester t) => ProviderScope.containerOf(t.element(find.byType(ClientApp)));

    Future<StreamController<Board>> two(WidgetTester t, {Size size = const Size(390, 844)}) async {
      if (shots != null) await fonts(t);
      mine = FakeLink()..roster['ana@example.net'] = {'subscription': 'both', 'name': 'Ana'};
      theirs = FakeLink()..roster['bo@example.net'] = {'subscription': 'both', 'name': 'Bo'};
      push = FakePush();
      asked = [];
      system = FakeSystem();
      accounts = MemoryAccount(signedIn, work);
      // As the app keeps the last one: the account knows its agents while it is not in front.
      final last = jsonEncode({
        'server': '${config.url}',
        'at': ago(1).toIso8601String(),
        'board': {
          'now': ago(1).toIso8601String(),
          'chat_domain': board().chatDomain,
          'sessions_source': {'at': ago(1).toIso8601String()},
          'alerts_source': {'at': ago(1).toIso8601String()},
          'sessions': [{'name': 'home', 'title': 'Home', 'state': 'idle'}],
        },
      });
      final feed = await open(t, size: size, account: accounts, links: {signedIn.address: mine, work.address: theirs}, push: push, kept: {'last_board': last},
          registrar: (_, id, wants) async {
        asked.add((id, wants));
        return 204;
      }, more: [
        callSystemProvider.overrideWithValue(system),
        ringerProvider.overrideWithValue(FakeRinger((_) {})),
        callMediaProvider.overrideWithValue(FakeSound.new),
      ]);
      await send(t, feed, board());
      await t.pump();
      mine.online();
      theirs.online();
      await t.pumpAndSettle();
      return feed;
    }

    void writes(FakeLink to, String from, String account, String text, int n) => to.receive(
        '<message xmlns="jabber:client" from="$from/x" to="$account" type="chat" id="n$n"><body>$text</body>'
        '<stanza-id xmlns="urn:xmpp:sid:0" id="n$n" by="$account"/></message>');

    testWidgets('a notification of Windows comes back as its link', (t) async {
      const channel = MethodChannel('dispatch/push');
      final asked = <MethodCall>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        asked.add(call);
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
      final device = ChannelPush(), taps = <PushTap>[];
      device.taps.listen(taps.add);
      const about = (kind: 'person', session: 'a&b+c d@example.net', account: 'me@example.org');
      await device.note(title: 'A', body: 'B', kind: about.kind, session: about.session, account: about.account);
      final link = (asked.single.arguments as Map)['link'] as String;
      expect(link, startsWith('com.scme0.dispatch:note?'));
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(channel.name, channel.codec.encodeMethodCall(MethodCall('tapped', link)), (_) {});
      await t.pump();
      expect(taps, [about]);
    });

    testWidgets('on Windows the app shows the notifications itself', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      void now(AppLifecycleState state) => t.binding.handleAppLifecycleStateChanged(state);
      final feed = await two(t, size: const Size(1200, 760));
      final all = container(t)..listen(notesProvider, (_, _) {});
      now(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(push.notes, isEmpty);

      // For both accounts, also with the app in front.
      writes(mine, 'ana@example.net', signedIn.address, 'Hi there', 1);
      writes(theirs, 'bo@example.net', work.address, 'And here', 2);
      await t.pumpAndSettle();
      expect(push.notes, [
        (title: 'Ana', body: 'Hi there', kind: 'person', session: 'ana@example.net', account: signedIn.address),
        (title: 'Bo', body: 'And here', kind: 'person', session: 'bo@example.net', account: work.address),
      ]);
      push.notes.clear();

      // Tapping it opens the chat. What comes there is seen, until the app is left.
      push.tap.add((kind: 'person', session: 'ana@example.net', account: signedIn.address));
      await t.pumpAndSettle();
      writes(mine, 'ana@example.net', signedIn.address, 'Seen', 3);
      await t.pumpAndSettle();
      expect(push.notes, isEmpty);
      now(AppLifecycleState.inactive);
      now(AppLifecycleState.hidden);
      writes(mine, 'ana@example.net', signedIn.address, 'Not seen', 4);
      await t.pumpAndSettle();
      expect(push.notes.single.body, 'Not seen');
      push.notes.clear();

      // Read on another device: its notification goes.
      push.unreads.clear();
      all.read(chatsProvider)[signedIn.address]!.markRead('ana@example.net');
      await t.pumpAndSettle();
      expect((push.unreads.single.$1, push.unreads.single.$2.length), (signedIn.address, 0));

      // What was missed while there was no connection comes once.
      mine.listener.onState(LinkState.lost);
      mine.online();
      await t.pumpAndSettle();
      expect(push.notes, isEmpty);

      // Not from a muted chat, nor when they are switched off.
      final client = all.read(chatsProvider)[signedIn.address]!;
      client.arrange('ana@example.net', mutedUntil: DateTime.utc(9999));
      writes(mine, 'ana@example.net', signedIn.address, 'Quiet', 5);
      await t.pumpAndSettle();
      expect(push.notes, isEmpty);
      await all.read(pushProvider.notifier).want(people: false);
      writes(theirs, 'bo@example.net', work.address, 'Off', 6);
      await t.pumpAndSettle();
      expect(push.notes, isEmpty);

      // An alert that is new, but not those from before.
      Board firing(List<String> names) => Board.fromJson({
            'now': '2026-12-29T12:00:00Z', 'chat_domain': board().chatDomain, 'sessions': <Object>[],
            'alerts': [for (final n in names) {'id': n, 'name': n, 'summary': '$n is down'}],
          });
      await send(t, feed, firing(['Disk']));
      await t.pumpAndSettle();
      push.notes.clear();
      await send(t, feed, firing(['Disk', 'Door']));
      await t.pumpAndSettle();
      expect((push.notes.single.title, push.notes.single.body, push.notes.single.kind), ('Door', 'Door is down', 'alert'));
      now(AppLifecycleState.inactive);
      now(AppLifecycleState.resumed);
      debugDefaultTargetPlatformOverride = null;
      await close(t);
    });

    testWidgets('a server that is out of reach does not hold up the other account', (t) async {
      const nas = ChatAccount(address: 'me@dispatch.tail1234.ts.net', password: 'pw');
      mine = FakeLink()..roster['ana@example.net'] = {'subscription': 'both', 'name': 'Ana'};
      theirs = FakeLink();
      push = FakePush();
      final feed = await open(t, account: MemoryAccount(nas, signedIn), links: {signedIn.address: mine, nas.address: theirs}, push: push);
      await send(t, feed, board());
      await t.pump();
      const words = 'Not connected. Is Tailscale on? Messages will be sent later.';
      mine.online();
      await t.pumpAndSettle();
      await t.tap(find.text('Chats').last);
      theirs.listener.onState(LinkState.lost);
      await t.pumpAndSettle();
      expect(find.text(words), findsNothing); // it may be back at once
      await t.pump(const Duration(seconds: 11));
      expect(find.text(words), findsOneWidget);
      // It stays while it is tried again, and again.
      theirs.listener.onState(LinkState.connecting);
      await t.pump();
      expect(find.text(words), findsOneWidget);
      theirs.listener.onState(LinkState.lost);
      await t.pump();
      expect(find.text(words), findsOneWidget);

      // The other one has nothing of it.
      await container(t).read(accountsProvider.notifier).show(signedIn.address);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 11));
      expect(find.textContaining('Not connected'), findsNothing);
      writes(mine, 'ana@example.net', signedIn.address, 'Hi there', 1);
      await t.pumpAndSettle();
      expect(find.text('Hi there'), findsOneWidget);
      await t.tap(find.text('Ana'));
      await t.pumpAndSettle();
      await t.enterText(messageField, 'Hello');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pumpAndSettle();
      expect(mine.sent.last.to, 'ana@example.net');
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      expect(find.text('${nas.address}\nNot connected'), findsOneWidget);
      expect(find.text(signedIn.address), findsWidgets);

      theirs.online();
      await t.pumpAndSettle();
      expect(find.textContaining('Not connected'), findsNothing);
      await close(t);
    });

    testWidgets('the board server goes to the account that the agents chat with', (t) async {
      final feed = await two(t);
      final here = container(t);
      String? whose() => here.read(boardAccountProvider).value;
      Future<ServerConfig?> of(ChatAccount a) => here.read(configOfProvider(a.address).future);
      expect(whose(), signedIn.address);
      // A server that doesn't say: both are on its chat server.
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => SetupScreen(current: config))));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.block), findsNothing);
      Future<void> choose(String address) async {
        await t.tap(find.byType(DropdownButton<String>));
        await t.pumpAndSettle();
        await t.tap(find.text(address).last);
        await t.pumpAndSettle();
      }

      await choose(work.address);
      expect((whose(), await of(signedIn), (await of(work))?.url), (work.address, null, config.url));

      // One that knows: it goes back by itself, and the other can't be chosen.
      agentsWith = {signedIn.address};
      addTearDown(() => agentsWith = null);
      here.invalidate(boardProvider);
      await t.pump();
      await send(t, feed, board());
      await t.pumpAndSettle();
      expect((whose(), await of(work), (await of(signedIn))?.url), (signedIn.address, null, config.url));
      await send(t, feed, board());
      await t.pumpAndSettle();
      expect(find.textContaining('The board server isn\'t set up for'), findsNothing);
      await choose(work.address);
      expect(whose(), signedIn.address);
      expect(find.text('The board server isn\'t set up for ${work.address}.'), findsOneWidget);
      if (shots != null) await _shoot(t, 'agents-account');
      await t.tap(find.byType(DropdownButton<String>));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.block), findsWidgets);
      if (shots != null) await _shoot(t, 'agents-account-open');
      await t.tap(find.text(signedIn.address).last);
      await t.pumpAndSettle();
      expect(find.textContaining('The board server isn\'t set up for'), findsNothing);
      await close(t);
    });

    testWidgets('one is shown at a time, and the button says what is new in the other', (t) async {
      final feed = await two(t);
      expect(find.text('Home'), findsOneWidget); // the agents of the first
      writes(theirs, 'bo@example.net', work.address, 'Lunch?', 1);
      writes(theirs, 'bo@example.net', work.address, 'At noon', 2);
      await t.pumpAndSettle();
      expect(find.descendant(of: find.byTooltip('Settings'), matching: find.text('2')), findsOneWidget);
      if (shots != null) await _shoot(t, 'accounts-badge');

      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.check), findsOneWidget);
      expect(find.text('Add an account'), findsOneWidget);
      if (shots != null) await _shoot(t, 'accounts-settings');
      await t.tap(find.text('work@example.org'));
      await t.pumpAndSettle();
      // Its chats. The agents of the other one stay, on their own tab.
      expect(accounts.account!.address, work.address);
      expect(find.text('Bo'), findsOneWidget);
      expect(find.text('At noon'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Ana'), findsNothing);
      if (shots != null) await _shoot(t, 'accounts-other');
      await t.tap(find.text('Bo'));
      await t.pumpAndSettle();
      expect(find.byType(ChatScreen), findsOneWidget);

      // Something new for the first, which stayed connected.
      writes(mine, 'ana@example.net', signedIn.address, 'Hi', 3);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.descendant(of: find.byTooltip('Settings'), matching: find.text('1')), findsOneWidget);
      // Held, the button goes there.
      await t.pump(const Duration(seconds: 3));
      await t.longPress(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      expect(accounts.account!.address, signedIn.address);
      await send(t, feed, board());
      expect(find.text('Ana'), findsOneWidget);
      await t.tap(find.text('Agents'));
      await t.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      expect(find.descendant(of: find.byTooltip('Settings'), matching: find.byType(Text)), findsNothing);
      await t.pump(const Duration(seconds: 3));
      await close(t);
    });

    for (final (where, size) in [('phone', const Size(390, 844)), ('tablet', const Size(1200, 760))]) {
      testWidgets('the agents of one are beside the people of the other, on a $where', (t) async {
        final feed = await two(t, size: size);
        final here = container(t);
        await here.read(accountsProvider.notifier).show(work.address);
        await t.pumpAndSettle();
        await send(t, feed, board());
        // Both at work, whoever is in front.
        expect([mine.away, theirs.away], everyElement(isNot(true)));
        // The agents' messages are on their tab, not also in the settings' number.
        writes(mine, 'home@agents.example.org', signedIn.address, 'Merged', 1);
        writes(theirs, 'bo@example.net', work.address, 'Lunch?', 2);
        await t.pumpAndSettle();
        expect(find.descendant(of: find.byTooltip('Settings'), matching: find.byType(Text)), findsNothing);
        expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsNWidgets(3)); // both tabs, and the agent's card

        await t.tap(find.text('Agents'));
        await t.pumpAndSettle();
        if (shots != null) await _shoot(t, 'apart-agents-$where');
        await t.tap(find.text('Home'));
        await t.pumpAndSettle();
        expect(find.text('Merged'), findsWidgets);
        await t.enterText(find.byType(TextField).last, 'Thanks');
        await t.pump();
        await t.tap(find.byTooltip('Send'));
        await t.pumpAndSettle();
        expect(mine.sent.map((m) => m.toXml()).join(), contains('Thanks'));
        expect(theirs.sent.map((m) => m.toXml()).join(), isNot(contains('Thanks')));
        expect(accounts.account!.address, work.address);
        if (shots != null) await _shoot(t, 'apart-chat-$where');

        here.read(openChatProvider.notifier).close();
        await t.pumpAndSettle();
        await t.tap(find.text('Chats'));
        await t.pumpAndSettle();
        expect(find.text('Bo'), findsOneWidget);
        expect(find.text('Ana'), findsNothing);
        if (shots != null) await _shoot(t, 'apart-chats-$where');
        // A tapped notification about an agent leaves the people in front.
        push.tap.add((kind: 'message', session: 'home', account: signedIn.address));
        await t.pumpAndSettle();
        expect(t.widget<ChatScreen>(find.byType(ChatScreen)).peer.key, 'home');
        expect(accounts.account!.address, work.address);
        await close(t);
      });
    }

    testWidgets('a board server without notifications leaves them to the chat server', (t) async {
      mine = FakeLink();
      push = FakePush();
      final asked = <Map<String, Object>?>[];
      final feed = await open(t, account: MemoryAccount(signedIn), link: mine, push: push, registrar: (_, _, wants) async {
        asked.add(wants);
        return 404;
      });
      await send(t, feed, board());
      mine.online();
      await t.pumpAndSettle();
      push.token.add('ab12');
      await t.pumpAndSettle();
      expect(asked, hasLength(1));
      expect(mine.notified.single, containsPair('token', 'ab12'));
      // Off for the agents: then nothing comes from there.
      await container(t).read(pushProvider.notifier).want(sessions: false);
      await t.pumpAndSettle();
      expect(mine.notified.last.keys, ['id']);
      await close(t);
    });

    testWidgets('an open chat closes with its account', (t) async {
      await two(t, size: const Size(1200, 760));
      await t.tap(find.text('Home'));
      await t.pumpAndSettle();
      expect(find.byType(ChatScreen), findsOneWidget);
      await t.longPress(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      expect(find.byType(ChatScreen), findsNothing);
      expect(container(t).read(openChatProvider), isNull);
      await t.pump(const Duration(seconds: 3));
      await close(t);
    });

    testWidgets('both get notifications, and a tapped one goes to its account', (t) async {
      await two(t);
      push.token.add('ab12');
      await t.pumpAndSettle();
      expect(asked.single.$2, allOf(containsPair('address', signedIn.address), containsPair('token', 'ab12')));
      expect(theirs.notified.single, allOf(containsPair('id', asked.single.$1), containsPair('token', 'ab12')));
      expect(mine.notified, isEmpty);

      push.tap.add((kind: 'person', session: 'bo@example.net', account: work.address));
      await t.pumpAndSettle();
      expect(accounts.account!.address, work.address);
      expect(t.widget<ChatScreen>(find.byType(ChatScreen)).peer.key, 'bo@example.net');
      push.tap.add((kind: 'person', session: 'ana@example.net', account: signedIn.address));
      await t.pumpAndSettle();
      expect(accounts.account!.address, signedIn.address);
      expect(t.widget<ChatScreen>(find.byType(ChatScreen)).peer.key, 'ana@example.net');
      // Signed out meanwhile.
      push.tap.add((kind: 'person', session: 'bo@example.net', account: 'gone@example.org'));
      await t.pumpAndSettle();
      expect(t.widget<ChatScreen>(find.byType(ChatScreen)).peer.key, 'ana@example.net');
      // Switching is no reason to register again.
      expect((asked.length, theirs.notified.length), (1, 1));
      await close(t);
    });

    testWidgets('one signs out, and the other one stays', (t) async {
      await two(t);
      push.token.add('ab12');
      await t.pumpAndSettle();
      final id = asked.single.$1;
      final first = clientOf(t);
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('me@example.org'));
      await t.pumpAndSettle();
      await t.tap(find.text('Sign out'));
      await t.pumpAndSettle();
      expect(asked.last, (id, null));
      expect([for (final a in accounts.accounts) a.address], [work.address]);
      expect(find.text('Bo'), findsOneWidget);
      expect(clientOf(t), isNot(first));
      expect(theirs.notified.where((n) => n.length == 1), isEmpty);
      await close(t);
    });

    testWidgets('one more is added, and shown', (t) async {
      if (shots != null) await fonts(t);
      final link = FakeLink();
      accounts = MemoryAccount(signedIn);
      final feed = await open(t, account: accounts, links: {signedIn.address: FakeLink(), work.address: link});
      await send(t, feed, board());
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await t.tap(find.text('Add an account'));
      await t.pumpAndSettle();
      if (shots != null) await _shoot(t, 'accounts-add');
      await t.enterText(find.byType(TextField).first, work.address);
      await t.enterText(find.byType(TextField).last, 'pw');
      await t.tap(find.text('Sign in'));
      await t.pumpAndSettle();
      expect([for (final a in accounts.accounts) a.address], [work.address, signedIn.address]);
      expect(find.byType(AccountScreen), findsNothing);
      expect(find.byType(PeopleView), findsOneWidget);
      expect(clientOf(t).account, work.address);
      await close(t);
    });

    testWidgets('a call to the other account rings elsewhere, not here', (t) async {
      await two(t);
      final here = container(t)
        ..listen(callsProvider, (_, _) {})
        ..listen(otherCallsProvider, (_, _) {});
      await t.pumpAndSettle();
      final calls = here.read(callsProvider)!;
      final other = here.read(chatsProvider)[work.address]!;
      Future<void> rings(ChatClient client, String chat, String id) async {
        client.onCall!(chat, false, {
          'id': id, 'what': 'call', 'by': 'x', 'at': DateTime.now().toUtc().toIso8601String(), 'sdp': 'offer', //
        });
        await t.pump();
        await t.pump(const Duration(seconds: 1));
      }

      await rings(here.read(chatsProvider)[signedIn.address]!, work.address, '1');
      expect(calls.call?.id, '1');
      // To say that it is busy it first asks for the caller's keys.
      theirs.askedOf.clear();
      await rings(other, signedIn.address, '1');
      expect(theirs.askedOf, isNot(contains(signedIn.address)));
      expect((accounts.account!.address, calls.call?.id), (signedIn.address, '1'));
      await rings(other, signedIn.address, '2');
      expect(theirs.askedOf, contains(signedIn.address));
      calls.end();
      await t.pumpAndSettle();
      await close(t);
    });

    testWidgets('a call for the other account brings it in front, until it is over', (t) async {
      await two(t);
      final container0 = container(t);
      container0
        ..listen(callsProvider, (_, _) {})
        ..listen(otherCallsProvider, (_, _) {});
      await t.pumpAndSettle();
      await t.tap(find.text('Home'));
      await t.pumpAndSettle();
      final other = container0.read(chatsProvider)[work.address]!;
      Map<String, Object?> says(String what, String id) => {
            'id': id, 'what': what, 'by': 'x', 'at': DateTime.now().toUtc().toIso8601String(), 'sdp': 'offer', 'sees': 'true', 'why': 'missed',
          };
      other.onCall!('bo@example.net', false, says('call', '1'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(accounts.account!.address, work.address);
      final calls = container0.read(callsProvider)!;
      expect((calls.call?.id, calls.call?.chat, calls.call?.phase), ('1', 'bo@example.net', CallPhase.ringing));
      expect(find.text('Incoming call'), findsOneWidget);
      expect(find.text('work@example.org'), findsWidgets);
      if (shots != null) await _shoot(t, 'accounts-call');
      // A notification of the first doesn't end it.
      push.tap.add((kind: 'person', session: 'ana@example.net', account: signedIn.address));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect((accounts.account!.address, calls.busy), (work.address, true));
      calls.end();
      await t.pumpAndSettle();
      expect(accounts.account!.address, signedIn.address);
      expect(t.widget<ChatScreen>(find.byType(ChatScreen)).peer.key, 'home');
      // Said once more before the end of it got there.
      other.onCall!('bo@example.net', false, says('call', '1'));
      await t.pumpAndSettle();
      expect(accounts.account!.address, signedIn.address);

      // The phone opened the app for one.
      system.opened = (id: '2', chat: 'bo@example.net', account: work.address, answer: true, locked: false, declined: false);
      system.onOpened!();
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(accounts.account!.address, work.address);
      expect(container0.read(callsProvider)!.call?.phase, CallPhase.arriving);
      container0.read(callsProvider)!.end();
      await t.pumpAndSettle();
      expect(accounts.account!.address, signedIn.address);
      await close(t);
    });
  });

  testWidgets('a board server without alerts has no tab for them', (t) async {
    if (shots != null) await fonts(t);
    final feed = await open(t, account: MemoryAccount(signedIn), link: FakeLink());
    await send(t, feed, Board.fromJson({
      'now': ago(0).millisecondsSinceEpoch ~/ 1000,
      'chat_domain': 'agents.example.org',
      'no_alerts': true,
      'sessions_source': {'at': ago(0).millisecondsSinceEpoch ~/ 1000},
      'sessions': [{'name': 'home', 'title': 'Home', 'state': 'idle'}],
    }));
    await t.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Alerts'), findsNothing);
    if (shots != null) await _shoot(t, 'no-alerts');
    await t.tap(find.text('Chats'));
    await t.pumpAndSettle();
    expect(find.byType(PeopleView), findsOneWidget);
    await settings(t, 'Notifications');
    expect(find.text('Alerts'), findsNothing);
    expect(find.widgetWithText(SwitchListTile, 'Agents'), findsOneWidget);
    await close(t);
  });

  testWidgets('a tapped notification opens the chat with a person', (t) async {
    final push = FakePush();
    final link = FakeLink()..roster['ana@example.net'] = {'subscription': 'both', 'name': 'Ana'};
    final feed = await open(t, account: MemoryAccount(signedIn), push: push, link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    push.tap.add((kind: 'person', session: 'ana@example.net', account: ''));
    await t.pumpAndSettle();
    expect(t.widget<ChatScreen>(find.byType(ChatScreen)).peer.key, 'ana@example.net');
    expect(push.shown.last, 'ana@example.net');
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Ana'), findsOneWidget); // on the Chats tab
    push.tap.add((kind: 'person', session: 'gone@example.net', account: ''));
    await t.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);
    await close(t);
  });

  for (final (where, size) in [('phone', const Size(390, 844)), ('tablet', const Size(1200, 760))]) {
    testWidgets('a tapped notification brings its chat to the front, on a $where', (t) async {
      final push = FakePush();
      final link = FakeLink()..roster['ana@example.net'] = {'subscription': 'both', 'name': 'Ana'};
      final feed = await open(t, size: size, account: MemoryAccount(signedIn), push: push, link: link);
      await send(t, feed, board());
      await t.pump();
      link.online();
      await t.pumpAndSettle();
      Future<void> tap(String kind, String session) async {
        push.tap.add((kind: kind, session: session, account: ''));
        await t.pumpAndSettle();
      }

      void inFront(String key) {
        expect(t.widget<ChatScreen>(find.byType(ChatScreen)).peer.key, key);
        expect(messageOrPerson.hitTestable(), findsOneWidget);
      }

      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await tap('message', 'home');
      inFront('home');
      // From one chat to another, with something open on top.
      await t.tap(find.byTooltip('Emoji'));
      await t.pumpAndSettle();
      await tap('person', 'ana@example.net');
      inFront('ana@example.net');
      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove'));
      await t.pumpAndSettle();
      await tap('prompt', 'getchops');
      inFront('getchops');
      // The chat that is open already, behind something else.
      await t.tap(find.byTooltip('Emoji'));
      await t.pumpAndSettle();
      await tap('message', 'getchops');
      inFront('getchops');
      if (where == 'phone') await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await tap('alert', '');
      expect(find.text('PodCrashLooping').hitTestable(), findsOneWidget);
      expect(link.roster, isNotEmpty);
      await close(t);
    });
  }

  testWidgets('searches the list by name and last message', (t) async {
    final feed = await open(t);
    await send(t, feed, board());
    final field = find.widgetWithText(TextField, 'Search agents');
    Future<void> type(String s) async {
      await t.enterText(field, s);
      await t.pumpAndSettle();
    }

    await type('cook');
    expect(find.text('Cooking'), findsOneWidget); // offline
    expect(find.byType(SessionCard), findsNothing);
    await type('TESTFLIGHT chops ');
    expect(find.widgetWithText(SessionCard, 'Get Chops'), findsOneWidget);
    expect(find.byType(SessionCard), findsOneWidget);
    // Still there after a look at the alerts, and when the board changes.
    await t.tap(find.text('Alerts'));
    await t.pumpAndSettle();
    await t.tap(find.text('Agents'));
    await t.pumpAndSettle();
    await send(t, feed, board());
    expect(find.byType(SessionCard), findsOneWidget);
    await type('nothing like it');
    expect(find.text('No agents match “nothing like it”.'), findsOneWidget);
    await t.tap(find.byTooltip('Clear'));
    await t.pumpAndSettle();
    expect(find.text('General'), findsOneWidget);
    await close(t);
  });

  testWidgets('emojis: by name while typing, and from the picker', (t) async {
    if (shots != null) await fonts(t);
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    String typed() => t.widget<TextField>(messageField).controller!.text;

    await t.enterText(messageField, 'Nice :tad');
    await t.pumpAndSettle();
    await t.tap(find.text(':tada:'));
    await t.pumpAndSettle();
    expect(typed(), 'Nice 🎉');
    expect(find.byType(EmojiSuggestions), findsNothing);
    await t.enterText(messageField, 'Nice 🎉 :rocket');
    await t.enterText(messageField, 'Nice 🎉 :rocket:');
    await t.pumpAndSettle();
    expect(typed(), 'Nice 🎉 🚀');

    // Goes where the cursor is.
    t.widget<TextField>(messageField).controller!.selection = const TextSelection.collapsed(offset: 4);
    await t.tap(find.byTooltip('Emoji'));
    await t.pumpAndSettle();
    expect(find.text('Recent'), findsOneWidget);
    // The chat stays in sight, and the panel open.
    expect(messageField.hitTestable(), findsOneWidget);
    await t.tap(find.byTooltip('Search emojis'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Search emojis'), 'thumbs');
    await t.pumpAndSettle();
    await t.tap(find.text('👍'));
    await t.pumpAndSettle();
    expect(typed(), 'Nice👍 🎉 🚀');
    await t.tap(find.byTooltip('All emojis'));
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('Flags'));
    await t.pumpAndSettle();
    await t.tap(find.text('🏁'));
    await t.pumpAndSettle();
    expect(typed(), 'Nice👍🏁 🎉 🚀');
    await t.tap(find.bySemanticsLabel('Delete'));
    await t.tap(find.bySemanticsLabel('Delete'));
    await t.pumpAndSettle();
    expect(typed(), 'Nice 🎉 🚀');

    // The keyboard takes its place, at the same height.
    final field = t.getRect(messageField).bottom;
    await t.tap(find.byTooltip('Keyboard').first);
    t.view.viewInsets = FakeViewPadding(bottom: 300 * t.view.devicePixelRatio);
    addTearDown(t.view.resetViewInsets);
    await t.pump();
    expect(t.getRect(messageField).bottom, field);
    await t.pumpAndSettle(const Duration(milliseconds: 700));
    expect(find.byTooltip('Emoji'), findsOneWidget);
    expect(t.getRect(messageField).bottom, field);
    await t.tap(find.byTooltip('Emoji'));
    t.view.viewInsets = FakeViewPadding.zero;
    await t.pumpAndSettle();
    expect(t.getRect(messageField).bottom, field);
    if (shots != null) {
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/emoji-keyboard.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }
    // Also while the keyboard is on its way, which takes it a few steps.
    await t.tap(find.byTooltip('Keyboard').first);
    for (final height in [0, 40, 120, 160, 200, 240, 280, 300]) {
      t.view.viewInsets = FakeViewPadding(bottom: height * t.view.devicePixelRatio);
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getRect(messageField).bottom, field, reason: 'keyboard at $height');
    }
    await t.pump(const Duration(milliseconds: 200));
    expect((find.byTooltip('Emoji').evaluate().length, t.getRect(messageField).bottom), (1, field));
    await t.tap(find.byTooltip('Emoji'));
    for (final height in [300, 240, 160, 80, 0]) {
      t.view.viewInsets = FakeViewPadding(bottom: height * t.view.devicePixelRatio);
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getRect(messageField).bottom, field, reason: 'keyboard going, at $height');
    }
    await t.pumpAndSettle();
    // The back button closes it before the chat.
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect((find.byTooltip('Emoji').evaluate().length, messageField.evaluate().length), (1, 1));
    expect(t.getRect(messageField).bottom, greaterThan(field));
    await close(t);
  });

  testWidgets('the bar at the top keeps its colour while the emojis open and scroll', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    for (var i = 0; i < 30; i++) {
      link.receive("<message from='ana@example.net/x' to='me@example.org' type='chat' id='m$i'><body>Message $i</body></message>");
    }
    await t.pumpAndSettle();
    await t.tap(find.text('Chats').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    Color? bar() => t.widget<Material>(find.descendant(of: find.byType(AppBar).last, matching: find.byType(Material)).first).color;
    final colour = bar();
    await t.tap(find.byTooltip('Emoji'));
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 16));
      expect(bar(), colour, reason: 'frame $i');
    }
    await t.drag(find.byType(EmojiList), const Offset(0, -400));
    await t.pumpAndSettle();
    await t.drag(find.byType(EmojiList), const Offset(0, 800));
    await t.pumpAndSettle();
    expect(bar(), colour);
    await close(t);
  });

  testWidgets('a sticker is sent by itself, has no bubble, and one from others can be kept', (t) async {
    if (shots != null) await fonts(t);
    final folder = (await t.runAsync(() => Directory.systemTemp.createTemp('stickers')))!;
    addTearDown(() => folder.deleteSync(recursive: true));
    final icon = File('../design/icon/icon-192.png').readAsBytesSync();
    File('${folder.path}/mine.png').writeAsBytesSync(icon);
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, files: (_) async => icon, stickers: folder);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    addSealed(clientOf(t), 'ana@example.net', ['Look at you', 'theirs$stickerEnd']);
    await t.pumpAndSettle();
    expect(find.text('Sticker'), findsOneWidget); // in the list of chats
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    await t.tap(find.byType(StickerView));
    await settle();
    await t.tap(find.text('Add to my stickers'));
    await settle();
    expect(folder.listSync(), hasLength(2));

    await t.tap(find.byTooltip('Emoji'));
    await t.pumpAndSettle();
    await t.tap(find.text('Stickers'));
    await settle();
    expect(find.text('New'), findsNothing); // this device can't cut
    await t.tap(find.bySemanticsLabel('Sticker 1'));
    await settle();
    expect(link.uploaded.single, endsWith(stickerEnd));
    expect(find.byType(StickerView), findsNWidgets(2));
    if (shots != null) await _shoot(t, 'sticker-chat');
    await close(t);
  });

  testWidgets('GIFs: trending, searched for with Enter, held and sent', (t) async {
    if (shots != null) await fonts(t);
    final asked = <String>[];
    var limit = false;
    String url(String id) => 'https://media1.giphy.com/media/v1.a/${id.replaceAll(' ', '-')}/giphy-downsized.gif?cid=1&rid=giphy-downsized.gif';
    final web = MockClient((r) async {
      asked.add('${r.url.path} ${r.url.queryParameters['q'] ?? ''} ${r.url.queryParameters['offset']}');
      expect((r.url.host, r.url.queryParameters['api_key'], r.url.queryParameters['rating']), ('api.giphy.com', 'k', 'pg-13'));
      if (limit) return http.Response('{}', 429);
      final word = r.url.queryParameters['q'] ?? 'trend';
      final from = int.parse(r.url.queryParameters['offset']!);
      return http.Response(jsonEncode({
        'data': [
          for (var i = from; i < (from == 0 ? 30 : 40); i++)
            {
              'title': '$word $i',
              'images': {
                'downsized': {'url': url('$word$i')},
                'fixed_height': {'webp': 'https://media1.giphy.com/$word$i/200.webp', 'width': '${200 + i % 3 * 60}', 'height': '200'},
              },
            },
        ],
      }), 200);
    });
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link, gifs: web);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    await t.pumpAndSettle();
    // An agent has no use for them.
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Emoji'));
    await t.pumpAndSettle();
    expect((find.text('Recent').evaluate().length + find.text('Smileys').evaluate().length > 0, find.text('GIFs').evaluate().length), (true, 0));
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Chats').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Emoji'));
    await t.pumpAndSettle();
    expect(asked, isEmpty);
    await t.tap(find.text('GIFs'));
    await t.pumpAndSettle();
    expect(asked, ['/v1/gifs/trending  0']);
    expect(find.text('Powered by GIPHY'), findsOneWidget);
    if (shots != null) await _shoot(t, 'gifs');
    // The next page comes by scrolling, and then there is no more.
    await t.drag(find.byType(GifPicker), const Offset(0, -3000));
    await t.pumpAndSettle();
    await t.drag(find.byType(GifPicker), const Offset(0, -3000));
    await t.pumpAndSettle();
    expect(asked, ['/v1/gifs/trending  0', '/v1/gifs/trending  30']);

    await t.tap(find.text('Search GIPHY'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Search GIPHY'), 'happy cat');
    await t.pumpAndSettle();
    expect(asked, hasLength(2));
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(asked.last, '/v1/gifs/search happy cat 0');
    // The text field does not bring the keyboard back.
    expect(t.testTextInput.isVisible, isFalse);

    final first = find.bySemanticsLabel('happy cat 0');
    final hold = await t.startGesture(t.getCenter(first));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump();
    final large = find.byWidgetPredicate((w) => w is PictureView && w.url.endsWith('/happy cat0/200.webp'));
    expect(large, findsNWidgets(2));
    await hold.up();
    await t.pumpAndSettle();
    expect(large, findsOneWidget);
    final before = link.sent.length;
    await t.tap(first);
    await t.pumpAndSettle();
    expect(link.sent.length, before + 1);
    expect(t.widget<GifView>(find.byType(GifView)).url, url('happy cat0'));
    expect(find.textContaining('giphy.com'), findsNothing);

    await t.tap(find.byTooltip('Trending'));
    limit = true;
    await t.pumpAndSettle();
    expect(find.textContaining('Try again later'), findsOneWidget);
    await t.tap(find.text('Emojis'));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.textContaining(RegExp(r'GIF$')), findsOneWidget);
    await close(t);
  });

  testWidgets('emojis: the keys choose, and Escape closes, on a Mac', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final link = FakeLink();
    final feed = await open(t, size: const Size(1200, 760), account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    String typed() => t.widget<TextField>(messageField).controller!.text;
    await t.enterText(messageField, 'A first message');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    final sent = link.sent.length;

    final field = t.getRect(messageField);
    final message = t.getRect(find.text('A first message'));
    await t.enterText(messageField, ':smil');
    await t.pumpAndSettle();
    // Over the messages, right above the field, which stays where it is.
    expect(t.getRect(messageField), field);
    expect(t.getRect(find.text('A first message')), message);
    final popup = t.getRect(find.byType(EmojiSuggestions));
    expect(popup.bottom, lessThanOrEqualTo(field.top));
    expect(popup.bottom, greaterThan(field.top - 20));
    final second = t.widget<EmojiSuggestions>(find.byType(EmojiSuggestions)).emojis[1].text;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(typed(), second);
    expect(link.sent, hasLength(sent)); // not sent
    await t.enterText(messageField, ':smil');
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byType(EmojiSuggestions), findsNothing);
    await t.enterText(messageField, ':smile');
    await t.pumpAndSettle();
    expect(find.byType(EmojiSuggestions), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(link.sent.last.firstTag('body')?.innerText(), ':smile');
    debugDefaultTargetPlatformOverride = null;
    await close(t);
  });

  testWidgets('smileys become emojis while typing, and backspace undoes it', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    String typed() => t.widget<TextField>(messageField).controller!.text;
    Future<void> type(String s) async {
      for (final c in s.split('')) {
        await t.enterText(messageField, typed() + c);
        await t.pump();
      }
    }

    await type('Hi :D');
    expect(typed(), 'Hi 😄');
    await t.enterText(messageField, 'Hi '); // backspace
    await t.pump();
    expect(typed(), 'Hi :D');
    await type(' and :p');
    expect(typed(), 'Hi :D and :p');
    await type(' ');
    expect(typed(), 'Hi :D and 😛 ');
    await type('<3');
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(link.sent.last.firstTag('body')?.innerText(), 'Hi :D and 😛 ❤️');
    // Given back at the very end, it stays as well.
    await type(':)');
    await t.enterText(messageField, '');
    await t.pump();
    expect(typed(), ':)');
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    expect(link.sent.last.firstTag('body')?.innerText(), ':)');
    await close(t);
  });

  for (final platform in [TargetPlatform.macOS, TargetPlatform.windows, TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('the keys for words, on ${platform.name}', (t) async {
      debugDefaultTargetPlatformOverride = platform;
      final feed = await open(t, size: const Size(1200, 760));
      await send(t, feed, board());
      final field = find.widgetWithText(TextField, 'Search agents');
      Future<void> press(LogicalKeyboardKey key, {bool shift = false}) async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyEvent(key);
        if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await t.pump();
      }

      await t.tap(field);
      await t.enterText(field, 'one two three');
      await t.pump(); // the keys go by the words as drawn
      final text = t.widget<TextField>(field).controller!;
      await press(LogicalKeyboardKey.keyW);
      expect(text.text, 'one two ');
      await press(LogicalKeyboardKey.arrowLeft);
      expect(text.selection, const TextSelection.collapsed(offset: 4));
      await press(LogicalKeyboardKey.arrowRight, shift: true);
      expect(text.selection.textInside(text.text), 'two');
      await press(LogicalKeyboardKey.arrowLeft);
      await press(LogicalKeyboardKey.keyK);
      expect(text.text, 'one ');
      await press(LogicalKeyboardKey.keyU);
      expect(text.text, isEmpty);
      debugDefaultTargetPlatformOverride = null;
      await close(t);
    });
  }

  for (final platform in [TargetPlatform.macOS, TargetPlatform.iOS]) {
    testWidgets('Option moves and deletes by words in a message, on ${platform.name}', (t) async {
      debugDefaultTargetPlatformOverride = platform;
      final link = FakeLink();
      final feed = await open(t, size: const Size(1200, 760), account: MemoryAccount(signedIn), link: link);
      await send(t, feed, board());
      await t.pump();
      link.online();
      await t.pumpAndSettle();
      await t.tap(find.text('Home'));
      await t.pumpAndSettle();
      await t.enterText(messageField, 'one two three');
      await t.pump();
      final text = t.widget<TextField>(messageField).controller!;
      Future<void> press(LogicalKeyboardKey key) async {
        await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await t.sendKeyEvent(key);
        await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await t.pump();
      }

      await press(LogicalKeyboardKey.arrowLeft);
      expect(text.selection.baseOffset, 8);
      await press(LogicalKeyboardKey.arrowLeft);
      expect(text.selection.baseOffset, 4);
      await press(LogicalKeyboardKey.arrowRight);
      expect(text.selection.baseOffset, 7);
      await press(LogicalKeyboardKey.backspace);
      expect(text.text, 'one  three');
      debugDefaultTargetPlatformOverride = null;
      await close(t);
    });
  }

  testWidgets('an upright tablet has the two columns in line, and the settings', (t) async {
    final feed = await open(t, size: const Size(834, 1194));
    await send(t, feed, board());
    Finder agent(String s) => find.widgetWithText(SessionCard, s);
    expect(t.getTopLeft(agent('Get Chops')).dx, t.getTopLeft(agent('General')).dx);
    expect(t.getTopRight(agent('Get Chops')).dx, t.getTopRight(agent('General')).dx);
    // The offline ones too, in rows.
    expect(t.getTopLeft(find.text('Cooking')).dy, t.getTopLeft(find.text('Webcam Keeper')).dy);
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(t.takeException(), isNull);
    await close(t);
  });

  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets('the list beside a chat can be made wider, up to two columns, by ${kind.name}', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final feed = await open(t, size: const Size(1200, 760), account: MemoryAccount(signedIn), link: FakeLink());
      await send(t, feed, board());
      await t.pumpAndSettle();
      await t.tap(find.text('Home'));
      await t.pumpAndSettle();
      Finder agent(String s) => find.widgetWithText(SessionCard, s);
      double chat() => t.getTopLeft(find.byType(ChatScreen)).dx;
      expect(chat(), 81 + 381); // after the bar
      expect(find.text('Active'), findsNothing);

      Future<void> drag(double from, double by) async {
        await t.dragFrom(Offset(from, 400), Offset(by, 0), kind: kind);
        await t.pumpAndSettle();
      }

      await drag(466, 370);
      expect(chat(), closeTo(837, 1));
      expect(find.text('Active'), findsOneWidget);
      expect(t.getTopLeft(agent('Get Chops')).dx, greaterThan(t.getTopLeft(agent('Home')).dx));
      expect((await SharedPreferences.getInstance()).getDouble('list_width'), closeTo(755, 1));
      // Not so far that one of them has no room.
      await drag(839, 400);
      expect(chat(), 841);
      await drag(845, -800);
      expect(chat(), 81 + 301);
      expect(t.takeException(), isNull);
      // Closing the chat is still possible beside the line.
      await t.tap(find.byTooltip('Close chat'));
      await t.pumpAndSettle();
      expect(find.byType(ChatScreen), findsNothing);
      debugDefaultTargetPlatformOverride = null;
      await close(t);
    });
  }

  for (final (size, list) in const [(Size(1180, 820), twoColumns), (Size(1133, 744), twoColumns), (Size(1024, 1366), 377.2), (Size(834, 1194), 301.2)]) {
    testWidgets('a tablet of ${size.width} has a fixed list', (t) async {
      // Not even what was kept.
      final feed = await open(t, size: size, account: MemoryAccount(signedIn), link: FakeLink(), watch: _Watch(), kept: {'list_width': 500.0});
      await send(t, feed, board(canWatch: true));
      await t.pumpAndSettle();
      await t.tap(find.text('Home'));
      await t.pumpAndSettle();
      double width() => t.getSize(find.byType(SessionsView)).width;
      expect(width(), closeTo(list, 0.1));
      expect(find.text('Active'), list == twoColumns ? findsOneWidget : findsNothing);
      await t.dragFrom(Offset(81 + list + 4, 400), const Offset(-80, 0));
      await t.pumpAndSettle();
      expect(width(), closeTo(list, 0.1));
      if (size.width >= 1000) {
        await t.tap(find.byType(StepsLine));
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect((width() <= 360, find.text('Active').evaluate().length, find.byType(StepsView).evaluate().length), (true, 0, 1));
      }
      await close(t);
    });
  }

  group('shared from another app', () {
    const channel = MethodChannel('dispatch/share');
    late Directory folder;
    Map<String, Object?>? waiting;
    setUp(() {
      folder = Directory.systemTemp.createTempSync();
      waiting = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
        final given = waiting;
        waiting = null;
        return given;
      });
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      folder.deleteSync(recursive: true);
    });
    Map<String, Object?> plan() {
      final file = File('${folder.path}/plan.txt')..writeAsStringSync('A plan');
      return {'text': 'Look at this', 'files': [{'path': file.path, 'mime': 'text/plain'}]};
    }

    // Reading files takes real time.
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 5; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pumpAndSettle();
      }
    }

    testWidgets('goes to the chosen agent, with room for a message', (t) async {
      waiting = plan(); // started the app
      final link = FakeLink();
      final feed = await open(t, account: MemoryAccount(signedIn), link: link);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Send to'), findsOneWidget);
      await send(t, feed, board());
      link.online();
      await t.pumpAndSettle();
      expect(find.text('plan.txt, Look at this'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Search'), 'chops');
      await t.pump();
      expect(find.text('Home'), findsNothing);
      await t.tap(find.text('Get Chops'));
      await settle(t);
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.text('plan.txt'), findsOneWidget);
      TextField field() => t.widget<TextField>(messageField);
      expect(field().controller!.text, 'Look at this');
      expect(folder.listSync(), isEmpty); // the copy is gone

      // Once more, to the chat that is open, after what is written there.
      waiting = {'text': 'https://example.org', 'files': const <Object>[]};
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
          channel.name, channel.codec.encodeMethodCall(const MethodCall('shared')), (_) {});
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(ListTile, 'Get Chops'));
      await settle(t);
      expect(field().controller!.text, 'Look at this\nhttps://example.org');
      expect(find.text('plan.txt'), findsOneWidget);
      await close(t);
    });

    testWidgets('from the settings, the chat comes to the front', (t) async {
      final link = FakeLink();
      final feed = await open(t, account: MemoryAccount(signedIn), link: link);
      await send(t, feed, board());
      link.online();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      waiting = plan();
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
          channel.name, channel.codec.encodeMethodCall(const MethodCall('shared')), (_) {});
      await t.pumpAndSettle();
      await t.tap(find.text('Me (You)'));
      await settle(t);
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.text('Settings'), findsNothing);
      expect(messageField.hitTestable(), findsOneWidget);
      expect(find.text('plan.txt'), findsOneWidget);
      await close(t);
    });

    testWidgets('goes nowhere when closed', (t) async {
      waiting = plan();
      final link = FakeLink();
      final feed = await open(t, account: MemoryAccount(signedIn), link: link);
      await send(t, feed, board());
      await t.pumpAndSettle();
      await t.tap(find.byType(CloseButton));
      await settle(t);
      expect(find.byType(ChatScreen), findsNothing);
      expect(folder.listSync(), isEmpty);
      await close(t);
    });
  });

  group('people', () {
    const friend = 'ana@example.net';
    Future<(FakeLink, StreamController<Board>)> chats(WidgetTester t, {Size size = const Size(390, 844), bool known = true}) async {
      final link = FakeLink();
      if (known) link.roster[friend] = {'subscription': 'both', 'name': 'Ana'};
      final feed = await open(t, size: size, account: MemoryAccount(signedIn), link: link);
      await send(t, feed, board());
      await t.pump();
      link.online();
      await t.pumpAndSettle();
      await t.tap(find.text('Chats').last);
      await t.pumpAndSettle();
      return (link, feed);
    }

    testWidgets('adds someone by address and writes, marked as not encrypted', (t) async {
      final (link, _) = await chats(t, known: false);
      expect(find.textContaining('No chats yet'), findsOneWidget);
      await t.tap(find.byTooltip('Add contact'));
      await t.pumpAndSettle();
      Future<void> add(String address) async {
        await t.enterText(find.widgetWithText(TextField, 'Address'), address);
        await t.tap(find.widgetWithText(FilledButton, 'Add'));
        await t.pumpAndSettle();
      }

      await add('ana');
      expect(find.text('Enter the address as name@example.org.'), findsOneWidget);
      await add('home@agents.example.org');
      expect(find.textContaining('That\'s an agent.'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Name (optional)'), 'Ana');
      await add('Ana@Example.net');
      expect(link.roster[friend], containsPair('name', 'Ana'));
      // In the chat with them.
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.text('Hasn\'t accepted yet'), findsOneWidget);
      final field = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Message');
      // Open, and a tap tells why.
      await t.tap(find.byTooltip('Not encrypted'));
      await t.pumpAndSettle();
      expect(find.textContaining('needs an app with OMEMO encryption'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.enterText(field, 'Hello');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pumpAndSettle();
      expect(link.sent.last.to, friend);
      link.receive("<message from='$friend/x' to='me@example.org' type='chat' id='p1'><body>$prompt</body></message>");
      await t.pumpAndSettle();
      // Each message says so, and nobody but an agent can ask for a permission.
      expect(find.text('Not encrypted'), findsNWidgets(2));
      expect(find.widgetWithText(FilledButton, 'Yes'), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Ana'), findsOneWidget);
      await close(t);
    });

    testWidgets('an encrypted chat marks only what is out of the ordinary, and keys can be compared', (t) async {
      final (link, _) = await chats(t);
      final client = ProviderScope.containerOf(t.element(find.byType(HomeScreen))).read(chatProvider)!;
      encryptedChat(client, link, friend);
      await t.pumpAndSettle();
      await t.tap(find.text('Ana'));
      await t.pumpAndSettle();
      expect(find.byTooltip('End-to-end encrypted'), findsOneWidget);
      expect(find.text('Dinner on Friday?'), findsOneWidget);
      expect(find.text('Not encrypted'), findsOneWidget);
      expect(find.textContaining('messages from before it was added'), findsOneWidget);
      expect(find.textContaining(' added '), findsNothing);

      await t.tap(find.byTooltip('More'));
      await t.pumpAndSettle();
      await t.tap(find.text('Encryption'));
      await t.pumpAndSettle();
      expect(find.text('End-to-end encrypted'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      await t.tap(find.text('Devices and security codes'));
      await t.pumpAndSettle();
      expect(find.textContaining('0a0a0a0a 0a0a0a0a'), findsOneWidget);
      List<bool> on() => [for (final s in t.widgetList<Switch>(find.byType(Switch))) s.value];
      expect(on(), [true, true, true]); // all, and each
      await t.tap(find.byType(Switch).at(1));
      await t.pumpAndSettle();
      expect(on(), [false, false, true]);
      expect(find.text('Some of their devices don\'t get your messages'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.text('Devices'));
      await t.pumpAndSettle();
      await t.tap(find.text('All devices')); // open at once
      await t.pumpAndSettle();
      expect(on(), [true, true, true]);
      await t.tap(find.text('All devices'));
      await t.pumpAndSettle();
      expect(on(), [false, false, false]);
      expect(find.text('Ana can\'t read your messages'), findsOneWidget);
      await t.tap(find.text('All devices'));
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.textContaining('You switched off some'), findsNothing);

      // Two more devices, below the last message.
      client.store.keys.setListed(friend, [10, 171, 7, 8]);
      client.write(friend, '');
      await t.pumpAndSettle();
      final news = find.text('Ana added 2 devices');
      expect(t.getTopLeft(news).dy, greaterThan(t.getBottomLeft(find.textContaining('Perfect, see you there')).dy));
      await t.tap(news);
      await t.pumpAndSettle();
      expect(on(), List.filled(5, true));
      await close(t);
    });

    testWidgets('the picture bot keeps its time when its chat is cleared', (t) async {
      const bot = 'images@chat.merlot.family';
      final link = FakeLink()
        ..roster[bot] = {'subscription': 'both', 'name': 'Images'}
        ..clears = [];
      final feed = await open(t, account: MemoryAccount(signedIn), link: link);
      await send(t, feed, board());
      link.online();
      await t.pumpAndSettle();
      link.receive("<message from='$bot/x' to='me@example.org' type='chat' id='1'><body>Your picture</body>"
          "<delay xmlns='urn:xmpp:delay' from='example.org' stamp='${ago(125).toIso8601String()}'/></message>");
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Images'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('2 h '), findsOneWidget);
      final client = ProviderScope.containerOf(t.element(find.text('Images'))).read(chatProvider)!;
      client.setPictureOptions(bot, PictureKind.fresh, const PictureOptions(steps: 9));
      await client.clearChat(bot);
      await t.pumpAndSettle();
      expect(find.text('Your picture'), findsNothing);
      expect(find.textContaining('2 h '), findsOneWidget);
      await close(t);
    });

    testWidgets('a bot is hidden on this device, and brought back', (t) async {
      if (shots != null) await fonts(t);
      const bot = 'images@chat.merlot.family';
      final push = FakePush();
      final asked = <Map<String, Object>?>[];
      final link = FakeLink()..roster[bot] = {'subscription': 'both', 'name': 'Images'};
      final feed = await open(t, account: MemoryAccount(signedIn), link: link, push: push, registrar: (_, _, wants) async {
        asked.add(wants);
        return 204;
      });
      await send(t, feed, board());
      push.token.add('T1');
      link.online();
      await t.pumpAndSettle();
      void hear(String id) => link.receive("<message from='$bot/x' to='me@example.org' type='chat' id='$id'><body>Your picture $id</body></message>");
      hear('1');
      await t.pumpAndSettle();
      Future<void> settings() async {
        await t.tap(find.byTooltip('Settings').first);
        await t.pumpAndSettle();
        await t.longPress(find.descendant(of: find.byType(AppBar), matching: find.text('Settings')));
        await t.pumpAndSettle();
      }

      await settings();
      expect(find.text('Hidden on this device'), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Images'), 200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('Images'));
      await t.pumpAndSettle();
      await t.tap(find.byType(PersonMenu));
      await t.pumpAndSettle();
      await t.tap(find.text('Hide on this device'));
      await t.pumpAndSettle();
      await picture(t, 'hide');
      await t.tap(find.text('Hide'));
      await t.pumpAndSettle();
      final client = clientOf(t);
      expect(client.store.count(bot), 0);
      expect(asked.last!['hidden'], [bot]);
      hear('2');
      await t.pumpAndSettle();
      expect((client.store.count(bot), client.unread().length), (0, 0));
      expect(find.text('Images', skipOffstage: false), findsNothing);
      await settings();
      expect(find.text('Hidden on this device'), findsOneWidget);
      await picture(t, 'hidden');
      await t.tap(find.text('Show'));
      await t.pumpAndSettle();
      expect(asked.last!.containsKey('hidden'), isFalse);
      hear('3');
      await t.pumpAndSettle();
      expect([for (final m in client.store.messages(bot)) m.body], ['Your picture 3']);
      await close(t);
    });

    for (final (where, size) in [('phone', const Size(390, 844)), ('tablet', const Size(1200, 760))]) {
      testWidgets('the picture bot is with the agents, on a $where', (t) async {
        const bot = 'images@chat.merlot.family';
        final (link, _) = await chats(t, size: size);
        final bar = find.byType(where == 'phone' ? NavigationBar : NavigationRail);
        Finder inBar(String text) => find.descendant(of: bar, matching: find.text(text));
        Future<void> tab(String name) async {
          await t.tap(inBar(name));
          await t.pumpAndSettle();
        }

        link.listener.onAsked(bot, 'subscribe');
        await t.pumpAndSettle();
        expect(find.text('Wants to chat with you'), findsNothing);
        expect(inBar('1'), findsOneWidget);
        await tab('Agents');
        expect(find.text('Wants to chat with you'), findsOneWidget);
        await t.tap(find.widgetWithText(FilledButton, 'Accept'));
        await t.pumpAndSettle();
        // A contact like any other, but for where it is listed.
        expect(t.widget<ChatScreen>(find.byType(ChatScreen)).peer, isA<PersonPeer>());
        final client = ProviderScope.containerOf(t.element(find.byType(ChatScreen))).read(chatProvider)!;
        expect(client.isAgent(bot), isFalse);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.byType(ChatScreen), findsNothing);
        expect(inBar('1'), findsNothing);

        link.receive("<message from='$bot/x' to='me@example.org' type='chat' id='1'><body>Your picture</body>"
            "<delay xmlns='urn:xmpp:delay' from='example.org' stamp='${ago(11).toIso8601String()}'/></message>");
        await t.pumpAndSettle();
        expect(inBar('1'), findsOneWidget);
        // Done long ago: a plain row among the offline ones.
        expect(find.widgetWithText(SessionCard, 'images'), findsNothing);
        await t.scrollUntilVisible(find.text('images'), 200, scrollable: find.byType(Scrollable).first);
        expect(find.byType(Unread), findsOneWidget);
        expect(find.text(bot), findsNothing);

        // While it works it says that it is writing, also with its messages.
        link.receive("<message from='$bot/x' to='me@example.org' type='chat'><composing xmlns='http://jabber.org/protocol/chatstates'/></message>");
        await t.pumpAndSettle();
        await t.enterText(find.widgetWithText(TextField, 'Search agents', skipOffstage: false), 'images');
        await t.pumpAndSettle();
        final card = find.widgetWithText(SessionCard, 'images');
        expect(card, findsOneWidget);
        expect(find.descendant(of: card, matching: find.text('Busy for <1m')), findsOneWidget);
        expect(find.descendant(of: card, matching: find.text('Your picture')), findsOneWidget);
        expect(find.text('4 busy'), findsOneWidget);
        await t.tap(card);
        await t.pumpAndSettle();
        expect(find.text('Working on your message…'), findsOneWidget);
        link.receive("<message from='$bot/x' to='me@example.org' type='chat' id='2'><body>Another</body></message>");
        await t.pumpAndSettle();
        expect(find.text('Working on your message…'), findsNothing);
        // Done just now, which shows for a while.
        expect(find.textContaining('Idle for'), findsNWidgets(where == 'phone' ? 1 : 3)); // its card is beside the chat, and General's
        expect(find.text(bot), findsNothing);
        // It can't be removed: nothing would show the way back.
        await t.tap(find.byTooltip('More'));
        await t.pumpAndSettle();
        expect(find.text('Rename'), findsOneWidget);
        expect(find.text('Remove'), findsNothing);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.descendant(of: card, matching: find.text('Idle for <1m')), findsOneWidget);
        expect(find.text('3 busy'), findsOneWidget);

        await tab('Chats');
        expect(find.text('Ana'), findsOneWidget);
        expect(find.text('Your picture'), findsNothing);
        await close(t);
      });
    }

    testWidgets('a picture that is being made changes in place', (t) async {
      const bot = 'images@chat.merlot.family';
      String address(String n) => 'aesgcm://files.example.org/$n.png#${'ab' * 44}';
      final next = Completer<Uint8List>();
      final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
      final link = FakeLink()..roster[bot] = {'subscription': 'both', 'name': 'Images'};
      await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link,
          files: (url) => url.contains('/one') ? Future.value(png) : next.future);
      await t.pumpAndSettle();
      link.online();
      await t.pumpAndSettle();
      final client = ProviderScope.containerOf(t.element(find.byType(PeopleView))).read(chatProvider)!;
      Incoming says(String id, String body, {List<String> urls = const [], String? replaces}) => Incoming(
          chat: bot, mine: false, at: ago(0), id: id, body: body, urls: urls, replaces: replaces, secrecy: Secrecy.encrypted);
      client.store.addAll([says('s', 'Step 2/8\n${address('one')}', urls: [address('one')])]);
      await t.tap(find.text('Images'));
      await t.pumpAndSettle();
      final shown = find.descendant(of: find.byType(SealedFileView), matching: find.byType(Image));
      expect(find.textContaining('Step 2/8'), findsOneWidget);
      expect(shown, findsOneWidget);
      // An answer to it is not about a picture yet.
      client.answerTo(bot, client.store.messages(bot).single);
      expect(client.nextPicture(bot), PictureKind.fresh);

      client.store.addAll([says('t', 'Step 4/8\n${address('two')}', urls: [address('two')], replaces: 's')]);
      expect(client.store.takeDropped(), [address('one')]);
      client.answerTo(bot, null);
      await t.pump();
      expect(find.textContaining('Step 4/8'), findsOneWidget);
      expect(shown, findsOneWidget); // the one before, while this one loads
      expect(find.byType(CircularProgressIndicator), findsNothing);
      next.complete(png);
      await t.pumpAndSettle();
      expect(shown, findsOneWidget);

      client.store.addAll([says('u', 'Done with krea in 20 s, seed 7', replaces: 's')]);
      client.answerTo(bot, null);
      await t.pumpAndSettle();
      expect(shown, findsNothing);
      expect(find.textContaining('Done with krea'), findsWidgets);
      await close(t);
    });

    testWidgets('a picture in work has a bar, the time left and a way to cancel it', (t) async {
      if (shots != null) await fonts(t);
      const bot = 'images@chat.merlot.family';
      final link = FakeLink()..roster[bot] = {'subscription': 'both', 'name': 'Images'};
      final feed = await open(t, account: MemoryAccount(signedIn), link: link);
      final now = board();
      await send(t, feed, Board(
        now: now.now, chatDomain: now.chatDomain, usage: now.usage, sessionsSource: now.sessionsSource, alertsSource: now.alertsSource,
        sessions: now.sessions,
        projects: const [Project(repo: 'home', agent: 'home')],
        projectsSource: Source(at: ago(0)),
      ));
      link.online();
      await t.pumpAndSettle();
      final client = clientOf(t);
      Incoming says(String id, String body, {String? replaces}) =>
          Incoming(chat: bot, mine: false, at: ago(0), id: id, body: body, replaces: replaces, secrecy: Secrecy.encrypted);
      client.store.addAll([says('s', 'Step 2/8, about 1 min 5 s left'), says('q', 'Queued (1 ahead)')]);
      expect(client.pictureInWork(bot)?.$1.id, 's');
      // On the bot's row in the list too, as long as it works.
      expect(find.byType(PictureJobView), findsNothing);
      link.receive("<message from='$bot/x' to='me@example.org' type='chat'><composing xmlns='http://jabber.org/protocol/chatstates'/></message>");
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await picture(t, 'picture-row');
      expect(find.descendant(of: find.byType(PictureJobView), matching: find.textContaining('Step 2/8 · 1 min')), findsOneWidget);
      await t.tap(find.text('Images'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      final cards = find.byType(PictureJobView);
      expect(cards, findsNWidgets(2));
      expect(find.text('Step 2/8'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^about 1 min \d s left$')), findsOneWidget);
      expect(find.text('Queued, 1 ahead'), findsOneWidget);
      expect(t.widget<LinearProgressIndicator>(find.descendant(of: cards, matching: find.byType(LinearProgressIndicator))).value, 0.25);
      await picture(t, 'picture-job');
      // This server knows no keys of the bot, so it can't be asked.
      await t.tap(find.descendant(of: cards, matching: find.text('Cancel')).first);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.text('The bot didn\'t cancel it.'), findsOneWidget);
      client.store.addAll([says('t', 'Cancelled', replaces: 's'), says('u', 'Cancelled', replaces: 'q')]);
      client.answerTo(bot, null);
      await t.pumpAndSettle();
      expect(cards, findsNothing);
      expect(find.text('Cancelled'), findsNWidgets(2));
      expect(client.pictureInWork(bot), isNull);
      await close(t);
    });

    testWidgets('an area of a picture is marked for the picture bot', (t) async {
      if (shots != null) await fonts(t);
      const bot = 'images@chat.merlot.family';
      String address(String n) => 'aesgcm://files.example.org/$n.png#${'ab' * 44}';
      Future<Uint8List> drawn(void Function(Canvas) draw) async => (await t.runAsync(() async {
            final recorder = ui.PictureRecorder();
            draw(Canvas(recorder));
            final image = await recorder.endRecording().toImage(400, 500);
            return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
          }))!;
      final photo = await drawn((c) => c
        ..drawColor(const Color(0xffa8d5f0), BlendMode.src)
        ..drawRect(const Rect.fromLTWH(0, 330, 400, 170), Paint()..color = const Color(0xff7cb36a))
        ..drawCircle(const Offset(320, 80), 40, Paint()..color = const Color(0xffffd54f))
        ..drawRect(const Rect.fromLTWH(110, 220, 170, 170), Paint()..color = const Color(0xffc96f4a))
        ..drawPath(Path()..addPolygon([const Offset(90, 220), const Offset(195, 130), const Offset(300, 220)], true), Paint()..color = const Color(0xff5d4037)));
      final mask = await drawn((c) => c
        ..drawColor(Colors.black, BlendMode.src)
        ..drawCircle(const Offset(195, 180), 80, Paint()..color = Colors.white));
      final link = FakeLink()..roster[bot] = {'subscription': 'both', 'name': 'Images'};
      await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, files: (url) async => url.contains('/mask') ? mask : photo);
      await t.pumpAndSettle();
      link.online();
      await t.pumpAndSettle();
      final client = clientOf(t);
      client.store.addAll([Incoming(chat: bot, mine: true, at: ago(3), id: 'p', body: address('one'), urls: [address('one')], secrecy: Secrecy.encrypted)]);
      await t.tap(find.text('Images'));
      await t.pumpAndSettle();
      // To one's own from before.
      client.answerTo(bot, client.store.messages(bot).single);
      await t.pumpAndSettle();
      expect(find.byTooltip('Mark an area'), findsNothing); // its models can't
      client.store.setPictureMenu(bot, '{"worker":"M4","ready":true,"can":["upscale"],"models":[{"name":"qwen","makes":["edit"],"usual":["edit"],"mask":true,"extend":true,"loras":[]}]}');
      client.answerTo(bot, client.store.messages(bot).single);
      await t.pumpAndSettle();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpAndSettle();
      await picture(t, 'mask-answer');
      await t.runAsync(() async {
        await t.tap(find.byTooltip('Mark an area'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      final area = t.getRect(find.byType(RawImage).last);
      await t.dragFrom(area.topLeft + Offset(area.width * 0.35, area.height * 0.4), Offset(area.width * 0.3, 0));
      await t.pumpAndSettle();
      await picture(t, 'mask-page');
      await t.runAsync(() async {
        await t.tap(find.text('Done'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await t.pumpAndSettle();
      expect(find.byType(MaskPage), findsNothing);
      expect((client.marked(bot) != null, client.answering(bot)?.id, client.nextPicture(bot)), (true, 'p', PictureKind.edit));
      expect(find.widgetWithText(InputChip, 'Marked area'), findsOneWidget);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpAndSettle();
      await picture(t, 'mask-chosen');
      await t.pump(const Duration(seconds: 2));
      await t.tap(find.byTooltip('Without Marked area'));
      await t.pumpAndSettle();
      expect((client.marked(bot), find.byType(InputChip).evaluate().length), (null, 0));

      // One that is to be sent: only the first, and not beside an answer.
      client
        ..attach(bot, Attachment(name: 'a.png', bytes: photo, mime: 'image/png'))
        ..attach(bot, Attachment(name: 'b.png', bytes: photo, mime: 'image/png'))
        ..answerTo(bot, client.store.messages(bot).single);
      await t.pumpAndSettle();
      expect(client.toMark(bot), isNull);
      expect(find.byTooltip('Mark an area'), findsOneWidget);
      client.answerTo(bot, null);
      await t.pumpAndSettle();
      expect(find.byTooltip('Mark an area'), findsOneWidget);
      // Of the others too it can make a larger one.
      expect((find.byTooltip('Extend').evaluate().length, find.byTooltip('Upscale').evaluate().length), (2, 2));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpAndSettle();
      await picture(t, 'tools');
      await t.tap(find.byTooltip('Extend').first);
      await t.pumpAndSettle();
      expect(find.byType(ExtendSheet), findsOneWidget);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpAndSettle();
      await picture(t, 'extend');
      await t.tapAt(const Offset(10, 60));
      await t.pumpAndSettle();
      client.mark(bot, mask);
      await t.pumpAndSettle();
      // There has to be a text with it.
      await t.tap(find.byTooltip('Send'));
      await t.pumpAndSettle();
      expect(find.text('Write what should be in the marked area.'), findsOneWidget);
      expect(client.store.messages(bot), hasLength(1));
      for (final f in [...client.attached(bot)]) {
        client.detach(bot, f);
      }
      await t.pumpAndSettle(const Duration(seconds: 5));

      // From the answer, which is over then.
      client.answerTo(bot, client.store.messages(bot).single);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Upscale'));
      await t.pumpAndSettle();
      await t.tap(find.text('2×'));
      await t.pumpAndSettle();
      final order = client.store.messages(bot).first;
      expect((order.body, order.quote?.id, client.answering(bot)), ('upscale 2x', 'p', null));

      // What was sent shows the part.
      client.answerTo(bot, null);
      client.store.addAll([Incoming(chat: bot, mine: true, at: ago(1), id: 'm', body: 'a red roof --seed 7 --mask ${address('mask')}',
          quote: Quote(id: 'p', mine: true, text: '📷 Photo'), secrecy: Secrecy.encrypted)]);
      client.answerTo(bot, null);
      await t.pumpAndSettle();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpAndSettle();
      expect(t.widget<MarkedPicture>(find.byType(MarkedPicture)).picture, address('one'));
      expect(find.text('a red roof'), findsOneWidget);
      expect(find.textContaining('aesgcm'), findsNothing);
      await picture(t, 'mask-sent');

      // Also when the photo went with it, in a message of its own.
      client.store.addAll([
        Incoming(chat: bot, mine: true, at: ago(0), id: 'n', body: 'a blue door --mask ${address('mask')}', secrecy: Secrecy.encrypted),
        Incoming(chat: bot, mine: true, at: ago(0), id: 'o', body: address('two'), urls: [address('two')], secrecy: Secrecy.encrypted),
      ]);
      client.answerTo(bot, null);
      await t.pumpAndSettle();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpAndSettle();
      expect([for (final m in t.widgetList<MarkedPicture>(find.byType(MarkedPicture))) m.picture], unorderedEquals([address('one'), address('two')]));
      await picture(t, 'mask-with');
      await close(t);
    });

    testWidgets('options for the picture bot are chosen, shown and sent', (t) async {
      if (shots != null) await fonts(t);
      const bot = 'images@chat.merlot.family';
      final link = FakeLink()..roster[bot] = {'subscription': 'both', 'name': 'Images'};
      await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
      await t.pumpAndSettle();
      link.online();
      await t.pumpAndSettle();
      final client = ProviderScope.containerOf(t.element(find.byType(PeopleView))).read(chatProvider)!;
      client.store.setPictureMenu(bot, '{"worker":"M4","ready":true,"can":["previews"],"models":['
          '{"name":"krea","title":"Krea 2","makes":["new"],"usual":["new"],"steps":8,"loras":[{"name":"film","strength":0.8,"own":{"title":"Old cinema"}}]},'
          '{"name":"zimage","makes":["new"],"usual":[],"loras":[]},'
          '{"name":"qwen","makes":["edit"],"usual":["edit"],"loras":[]}]}');
      await t.tap(find.text('Images'));
      await t.pumpAndSettle();
      expect(find.byType(InputChip), findsNothing);
      await t.tap(find.byTooltip('Picture options'));
      await t.pumpAndSettle();
      expect(find.text('New pictures'), findsOneWidget);
      // This server knows no keys of the bot, so it can't be asked.
      expect(find.text('The bot isn\'t answering. Showing its last list.'), findsOneWidget);
      expect(find.text('Default (Krea 2)'), findsOneWidget);
      expect(find.text('qwen'), findsNothing);
      await t.tap(find.text('Old cinema'));
      await t.pumpAndSettle();
      expect(find.text('0.8'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Seed (next picture only)'), '7');
      await t.pumpAndSettle();
      expect(client.pictureOptions(bot, PictureKind.fresh).toJson(), {'loras': {'film': 0.8}, 'seed': 7});
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Old cinema 0.8'), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'Seed 7'), findsOneWidget);
      await t.enterText(messageOrPerson, 'a café');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pumpAndSettle();
      expect(client.store.messages(bot).single.body, 'a café --lora film:0.8 --seed 7');
      expect(find.text('a café'), findsOneWidget);
      expect(find.descendant(of: find.byType(SentOptions), matching: find.text('seed 7')), findsOneWidget);
      expect(find.descendant(of: find.byType(SentOptions), matching: find.text('Old cinema 0.8')), findsOneWidget);
      // The seed was for one time.
      expect(find.widgetWithText(InputChip, 'Seed 7'), findsNothing);
      await t.tap(find.byTooltip('Without Old cinema 0.8'));
      await t.pumpAndSettle();
      expect(find.byType(InputChip), findsNothing);

      // Another model has other LoRAs.
      client.setPictureOptions(bot, PictureKind.fresh, const PictureOptions(loras: {'film': 1}));
      await t.tap(find.byTooltip('Picture options'));
      await t.pumpAndSettle();
      await t.tap(find.text('zimage'));
      await t.pumpAndSettle();
      expect(find.text('LoRAs'), findsNothing);
      expect(client.pictureOptions(bot, PictureKind.fresh).toJson(), {'model': 'zimage'});
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();

      // It can show a picture while it makes it.
      await t.tap(find.byTooltip('Picture options'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Every 2 steps'));
      await t.tap(find.text('Every 2 steps'));
      await t.pumpAndSettle();
      expect(client.pictureOptions(bot, PictureKind.fresh).toJson(), {'model': 'zimage', 'preview': 2});
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Preview every 2 steps'), findsOneWidget);

      // Those for a picture that is changed can be chosen before there is one.
      await t.tap(find.byTooltip('Picture options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Editing pictures'));
      await t.pumpAndSettle();
      expect(find.text('Default (qwen)'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Seed (next picture only)'), '9');
      await t.pumpAndSettle();
      await picture(t, 'options-kinds');
      await t.tap(find.text('New pictures'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(TextField, '9'), findsNothing);
      expect(client.pictureOptions(bot, PictureKind.fresh).toJson(), {'model': 'zimage', 'preview': 2});
      expect(client.pictureOptions(bot, PictureKind.edit).toJson(), {'seed': 9});
      client.setPictureOptions(bot, PictureKind.edit, const PictureOptions());

      // Then a prompt without one isn't sent, but what needs none is.
      await t.tap(find.text('Editing pictures'));
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      final sent = client.store.messages(bot).length;
      await t.enterText(messageOrPerson, 'a red hat');
      await t.pump();
      await t.tap(find.byTooltip('Send'));
      await t.pumpAndSettle();
      expect(find.text('Add a picture to edit, or reply to one.'), findsOneWidget);
      expect((client.store.messages(bot).length, find.text('a red hat').evaluate().length), (sent, 1));
      expect([for (final text in ['again', 'loras', 'a hat']) client.lacksPicture(bot, text)], [false, false, true]);
      await picture(t, 'options-editing');
      await t.pumpAndSettle(const Duration(seconds: 5));
      await t.tap(find.byTooltip('Without Editing pictures'));
      await t.pumpAndSettle();
      expect((client.lacksPicture(bot, 'a hat'), client.nextPicture(bot)), (false, PictureKind.fresh));
      await t.enterText(messageOrPerson, '');
      await t.pumpAndSettle();

      // With a picture other models count.
      client.attach(bot, Attachment(name: 'a.png', bytes: Uint8List(0), mime: 'image/png'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'zimage'), findsNothing);
      expect(client.nextPicture(bot), PictureKind.edit);
      await close(t);
    });

    testWidgets('"again" goes with the options for what it repeats', (t) async {
      const bot = 'images@chat.merlot.family';
      final link = FakeLink()..roster[bot] = {'subscription': 'both', 'name': 'Images'};
      await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
      await t.pumpAndSettle();
      link.online();
      await t.pumpAndSettle();
      final client = ProviderScope.containerOf(t.element(find.byType(PeopleView))).read(chatProvider)!;
      client.store.setPictureMenu(bot, '{"worker":"M4","ready":true,"models":['
          '{"name":"krea","makes":["new"],"usual":["new"],"loras":[]},'
          '{"name":"both","makes":["new","edit"],"usual":[],"loras":[]},'
          '{"name":"qwen","makes":["edit"],"usual":["edit"],"loras":[]}]}');
      const fresh = PictureKind.fresh, edit = PictureKind.edit;
      var n = 0;
      final start = DateTime.now().toUtc().subtract(const Duration(hours: 1));
      Quote about(String id, {bool mine = false}) => Quote(id: id, mine: mine, text: '');
      void add(String id, String body, {bool mine = false, bool picture = false, Quote? quote, int after = 60}) {
        n += after;
        client.store.addAll([
          Incoming(chat: bot, mine: mine, at: start.add(Duration(seconds: n)), id: id, body: body,
              urls: [if (picture) body], quote: quote, secrecy: Secrecy.encrypted),
        ]);
      }

      PictureKind again([Quote? quote]) {
        client.answerTo(bot, quote == null ? null : client.store.messages(bot, limit: 99).firstWhere((m) => (m.mine, m.id) == (quote.mine, quote.id)));
        return client.kindOfPrompt(bot, 'again');
      }

      String png(String name) => 'aesgcm://f.example.org/$name.png#k';
      expect(again(), fresh);
      add('p1', 'a boat --model krea', mine: true);
      add('s1', 'Done with krea in 9 s, seed 1');
      add('i1', png('i1'), picture: true);
      expect([again(), again(about('s1')), again(about('i1'))], [fresh, fresh, fresh]);
      expect(client.kindOfPrompt(bot, 'bluer'), edit); // an answer to it that is a prompt
      add('p2', 'bluer', mine: true, quote: about('i1'));
      add('s2', 'Done with both in 9 s, seed 2');
      add('i2', png('i2'), picture: true);
      expect([again(), again(about('i2')), again(about('s1'))], [edit, edit, fresh]);
      // Through an earlier one, and orders are no jobs.
      add('p3', 'again same seed --model krea', mine: true, quote: about('i1'));
      add('p4', 'loras', mine: true);
      add('s4', 'krea: none');
      expect(again(), fresh);
      add('p5', 'Again.', mine: true, quote: about('s2'));
      add('p6', 'again', mine: true);
      expect(again(), edit);
      add('p7', 'a car', mine: true);
      expect(again(), fresh);
      // With a picture of its own, right behind it or before it.
      add('p8', 'a hat on it', mine: true);
      add('f8', png('f8'), mine: true, picture: true, after: 0);
      expect(again(), edit);
      add('p9', 'a tree', mine: true);
      expect(again(), fresh);
      add('f10', png('f10'), mine: true, picture: true);
      add('p10', 'greener', mine: true);
      expect(again(), edit);

      // The options of that kind are sent, and the seed is left for later.
      client.answerTo(bot, null);
      client.setPictureOptions(bot, fresh, const PictureOptions(model: 'krea'));
      client.setPictureOptions(bot, edit, const PictureOptions(model: 'qwen', seed: 7));
      expect(client.withPictureOptions(bot, 'again same seed'), 'again same seed --model qwen');
      expect(client.pictureOptions(bot, edit).seed, 7);
      expect(client.withPictureOptions(bot, 'again'), 'again --model qwen --seed 7');
      expect(client.pictureOptions(bot, edit).seed, isNull);
      await close(t);
    });

    testWidgets('a finished picture is repeated with a button', (t) async {
      if (shots != null) await fonts(t);
      const bot = 'images@chat.merlot.family';
      final link = FakeLink()..roster[bot] = {'subscription': 'both', 'name': 'Images'};
      final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
      await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, files: (_) async => png);
      await t.pumpAndSettle();
      link.online();
      await t.pumpAndSettle();
      final client = ProviderScope.containerOf(t.element(find.byType(PeopleView))).read(chatProvider)!;
      client.store.setPictureMenu(bot, '{"worker":"M4","ready":true,"can":["upscale"],"models":[{"name":"krea","makes":["new"],"usual":["new"],"loras":[]},'
          '{"name":"qwen","makes":["edit"],"usual":["edit"],"extend":true,"loras":[]}]}');
      String address(String n) => 'aesgcm://files.example.org/$n.png#${'ab' * 44}';
      Incoming one(String id, String body, int at, {bool mine = false, bool picture = false}) => Incoming(
          chat: bot, mine: mine, at: ago(at), id: id, body: body, urls: [if (picture) body.split('\n').last], secrecy: Secrecy.encrypted);
      client.store.addAll([
        one('m0', address('mine'), 9, mine: true, picture: true),
        one('p1', 'a boat', 8, mine: true),
        one('s1', 'Done with krea in 9 s, seed 1', 7),
        one('i1', address('i1'), 6, picture: true),
        one('v', 'Step 2/8\n${address('v')}', 1, picture: true),
      ]);
      client
        ..setPictureOptions(bot, PictureKind.fresh, const PictureOptions(model: 'krea', seed: 7))
        ..setPictureOptions(bot, PictureKind.edit, const PictureOptions(model: 'qwen'));
      await t.tap(find.text('Images'));
      await t.pumpAndSettle();
      // Not for one's own, nor for one that is not finished.
      expect(find.text('Same seed'), findsOneWidget);
      if (shots != null) {
        final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
        await t.runAsync(() async {
          final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
          await File('$shots/repeat.png').writeAsBytes(png!.buffer.asUint8List());
        });
      }
      // Larger, when the bot can, and with none of what is chosen for prompts.
      await t.ensureVisible(find.text('Upscale'));
      await t.tap(find.text('Upscale'));
      await t.pumpAndSettle();
      await picture(t, 'upscale');
      await t.tap(find.text('3×'));
      await t.pumpAndSettle();
      final larger = client.store.messages(bot).firstWhere((m) => m.body.startsWith('upscale'));
      expect((larger.body, larger.quote?.id), ('upscale 3x', 'i1'));

      // Larger on some sides, with what could be there.
      await t.ensureVisible(find.text('Extend'));
      await t.tap(find.text('Extend'));
      await t.pumpAndSettle();
      await t.tap(find.text('Left side'));
      await t.tap(find.text('Bottom'));
      await t.tap(find.text('+50 %'));
      await t.pumpAndSettle();
      await picture(t, 'extend');
      await t.tap(find.widgetWithText(FilledButton, 'Extend'));
      await t.pumpAndSettle();
      final wider = client.store.messages(bot).firstWhere((m) => m.body.startsWith('extend'));
      expect((wider.body, wider.quote?.id), ('extend --model qwen --extend right:50,bottom:50', 'i1'));
      expect(PicturePrompt.parse(wider.body).words(), ['qwen', 'Right side +50 %', 'Bottom +50 %']);
      client.extend(bot, ChatClient.quoteOf(client.store.messages(bot).firstWhere((m) => m.id == 'i1')), {PictureSide.top}, 10, ' a tall tree ');
      expect(client.store.messages(bot).first.body, 'a tall tree --model qwen --extend top:10');
      client.answerTo(bot, client.store.messages(bot).firstWhere((m) => m.id == 's1'));
      await t.enterText(messageOrPerson, 'half a thought');
      await t.pumpAndSettle();
      for (final how in ['Same settings', 'Same seed', 'Again']) {
        await t.ensureVisible(find.text(how));
        await t.tap(find.text(how));
        await t.pumpAndSettle();
      }
      final sent = client.store.messages(bot).where((m) => m.mine && m.body.startsWith('again')).toList().reversed;
      expect([for (final m in sent) (m.body, m.quote!.id)],
          [('again same settings', 'i1'), ('again same seed --model krea', 'i1'), ('again --model krea --seed 7', 'i1')]);
      expect(client.pictureOptions(bot, PictureKind.fresh).seed, isNull);
      expect((t.widget<TextField>(messageOrPerson).controller!.text, client.answering(bot)!.id), ('half a thought', 's1'));
      await close(t);
    });

    testWidgets('many LoRAs are searched and chosen in a list of their own', (t) async {
      debugDisableShadows = shots == null;
      if (shots != null) await fonts(t);
      const bot = 'images@chat.merlot.family';
      final link = FakeLink()..roster[bot] = {'subscription': 'both', 'name': 'Images'};
      await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
      await t.pumpAndSettle();
      link.online();
      await t.pumpAndSettle();
      final client = ProviderScope.containerOf(t.element(find.byType(PeopleView))).read(chatProvider)!;
      final names = [
        for (final n in ['realism', 'phone', 'snapshot', 'portrait']) 'photo-$n',
        for (final n in ['grain', 'still', 'technicolor']) 'film-$n',
        for (final n in ['pixel-art', 'anime', 'clay', 'pencil-sketch']) 'style-$n',
        for (var i = 0; i < 300; i++) 'Mine_v$i',
      ];
      client.store.setPictureMenu(bot, jsonEncode({
        'worker': 'M4',
        'ready': true,
        'models': [
          {'name': 'krea', 'title': 'Krea 2', 'makes': ['new'], 'usual': ['new'], 'steps': 8, 'loras': [
            for (final n in names) {'name': n, if (n == 'style-pixel-art') ...{'strength': 0.7, 'words': 'Pixel art style'}},
          ]},
        ],
      }));
      await t.tap(find.text('Images'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Picture options'));
      await t.pumpAndSettle();
      expect(find.text('Live preview'), findsNothing); // this bot can't
      expect(find.byType(CheckboxListTile), findsNothing);
      await t.tap(find.text('Add LoRAs (311)'));
      await t.pumpAndSettle();
      Future<void> shot(String name) async {
        if (shots == null) return;
        final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
        await t.runAsync(() async {
          final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
          await File('$shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
        });
      }

      // Within a group its name is not said again.
      expect(find.widgetWithText(CheckboxListTile, 'Phone'), findsOneWidget);
      await shot('loras');
      await t.tap(find.widgetWithText(ChoiceChip, 'Film'));
      await t.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsNWidgets(3));
      await t.tap(find.text('Grain'));
      await t.tap(find.widgetWithText(ChoiceChip, 'All'));
      final search = find.widgetWithText(TextField, 'Search');
      await t.enterText(search, 'ART pixel');
      await t.pumpAndSettle();
      expect(find.descendant(of: find.byType(LoraSheet), matching: find.byType(CheckboxListTile)), findsOneWidget);
      await t.tap(find.text('Pixel art'));
      await t.pumpAndSettle();
      expect(find.text('LoRAs, 2 selected'), findsOneWidget);
      await shot('loras-search');
      await t.enterText(find.byType(TextField).last, 'nothing like it');
      await t.pumpAndSettle();
      expect(find.text('Nothing found.'), findsOneWidget);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(client.pictureOptions(bot, PictureKind.fresh).toJson(), {'loras': {'film-grain': 1.0, 'style-pixel-art': 0.7}});
      // Only those, with how strong.
      expect(find.byType(Slider), findsNWidgets(2));
      expect(find.text('Style pixel art'), findsOneWidget);
      expect(find.text('Trigger words: Pixel art style'), findsOneWidget);
      await shot('loras-chosen');
      await t.tap(find.text('Film grain'));
      await t.pumpAndSettle();
      expect(find.byType(Slider), findsOneWidget);
      debugDisableShadows = true;
      await close(t);
    });

    testWidgets('LoRAs are renamed, put in groups, hidden and brought back', (t) async {
      if (shots != null) await fonts(t);
      const bot = 'images@chat.merlot.family';
      final link = FakeLink()
        ..clears = []
        ..roster[bot] = {'subscription': 'both', 'name': 'Images'};
      await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
      await t.pumpAndSettle();
      link.online();
      await t.pumpAndSettle();
      final client = clientOf(t);
      client.store.setPictureMenu(bot, '{"worker":"M4","ready":true,"can":["arrange","delete","add"],"models":[{"name":"krea","makes":["new"],"usual":["new"],"loras":['
          '{"name":"film-grain","own":{"title":"Old film","pinned":true}},{"name":"style-clay","own":{"group":"Favourites"}},{"name":"style-ink"},'
          '{"name":"photo-phone","own":{"hidden":true}},{"name":"photo-night","own":{"hidden":true,"title":"Night","group":"After dark"}}]}]}');
      await t.tap(find.text('Images'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Picture options'));
      await t.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsNWidgets(3));
      await t.ensureVisible(find.text('Manage LoRAs'));
      await t.tap(find.text('Manage LoRAs'));
      await t.pumpAndSettle();
      Finder chip(String text) => find.widgetWithText(ChoiceChip, text);
      Finder row(String text) => find.descendant(of: find.byType(LoraSheet), matching: find.widgetWithText(CheckboxListTile, text));
      for (final group in ['Pinned', 'Style', 'Favourites']) {
        expect(chip(group), findsOneWidget, reason: group);
      }
      expect((chip('After dark').evaluate().length, row('Night').evaluate().length), (0, 0));
      await picture(t, 'loras-arranged');
      // Holding the title puts the hidden ones on the list, and away again.
      Future<void> hold() async {
        await t.longPress(find.descendant(of: find.byType(LoraSheet), matching: find.textContaining('LoRAs')));
        await t.pumpAndSettle();
      }

      await hold();
      expect(chip('After dark'), findsOneWidget);
      await t.tap(row('Night'));
      await t.pumpAndSettle();
      await t.tap(row('Old film'));
      await t.pumpAndSettle();
      await picture(t, 'loras-hidden');
      Iterable<String> chosen() => client.pictureOptions(bot, PictureKind.fresh).loras.keys;
      expect(chosen(), ['photo-night', 'film-grain']);
      await hold();
      expect((row('Night').evaluate().length, chosen().join()), (0, 'film-grain'));
      // So does clearing the chat, with all that is chosen.
      await hold();
      expect(row('Night'), findsOneWidget);
      await client.clearChat(bot);
      await t.pumpAndSettle();
      expect((row('Night').evaluate().length, chosen().length), (0, 0));
      // This server knows no keys of the bot, so it can't be told.
      await t.tap(find.byTooltip('Options for Old film'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Old film'), findsOneWidget);
      await t.tap(find.descendant(of: find.byType(LoraDialog), matching: chip('Favourites')));
      await t.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Favourites'), findsOneWidget);
      await picture(t, 'loras-dialog');
      expect((find.text('Sensitive').evaluate().length, find.text('After dark').evaluate().length), (0, 0));
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(find.descendant(of: find.byType(LoraDialog), matching: find.text('Not saved: the bot isn\'t answering.')), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      // One is only marked while the others are shown.
      await hold();
      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
      await t.tap(find.byTooltip('Options for Night'));
      await t.pumpAndSettle();
      expect(t.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, 'Sensitive')).value, isTrue);
      await picture(t, 'loras-sensitive');
      await t.ensureVisible(find.text('Delete…'));
      await t.tap(find.text('Delete…'));
      await t.pumpAndSettle();
      expect(find.text('Delete Night?'), findsOneWidget);
      await picture(t, 'loras-delete');
      await t.tap(find.text('Delete'));
      await t.pumpAndSettle();
      expect(find.text('It may not be deleted: there was no answer.'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      // A new one gets all of it at once.
      final add = find.descendant(of: find.byType(LoraSheet), matching: find.text('Add'));
      Future<void> press() async {
        await t.tap(find.descendant(of: find.byType(LoraDialog), matching: find.text('Add')));
        await t.pumpAndSettle();
      }

      await t.tap(add);
      await t.pumpAndSettle();
      expect((find.text('Sensitive').evaluate().length, find.text('Delete…').evaluate().length), (1, 0));
      await press();
      expect(find.text('Paste the link to a LoRA on Civitai.'), findsOneWidget);
      await t.enterText(find.widgetWithText(TextField, 'Link on Civitai'), ' https://civitai.com/models/12/film?modelVersionId=3 ');
      await t.enterText(find.widgetWithText(TextField, 'Name'), 'Dusk');
      await picture(t, 'loras-add');
      await press();
      expect(find.text('Not added: the bot isn\'t answering.'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      await hold();
      await t.tap(add);
      await t.pumpAndSettle();
      expect(find.text('Sensitive'), findsNothing);
      await close(t);
    });

    testWidgets('the LoRAs of all models are managed from the menu of the chat', (t) async {
      if (shots != null) await fonts(t);
      const bot = 'images@chat.merlot.family';
      final link = FakeLink()..roster[bot] = {'subscription': 'both', 'name': 'Images'};
      await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
      await t.pumpAndSettle();
      link.online();
      await t.pumpAndSettle();
      final client = clientOf(t);
      client.store.setPictureMenu(bot, '{"worker":"M4","ready":true,"can":["arrange","delete","add"],"models":['
          '{"name":"krea","title":"Krea 2","makes":["new"],"usual":["new"],"loras":[{"name":"film-grain"},{"name":"style-clay"}]},'
          '{"name":"flux","title":"Flux","makes":["edit"],"usual":["edit"],"loras":[{"name":"film-grain"},{"name":"edit-relight"},{"name":"photo-night","own":{"hidden":true}}]}]}');
      await t.tap(find.text('Images'));
      await t.pumpAndSettle();
      await t.tap(find.byType(PersonMenu));
      await t.pumpAndSettle();
      await t.tap(find.text('Manage LoRAs'));
      await t.pumpAndSettle();
      Finder row(String text) => find.descendant(of: find.byType(LoraSheet), matching: find.widgetWithText(ListTile, text));
      expect(find.descendant(of: row('Grain'), matching: find.text('Krea 2, Flux')), findsOneWidget);
      // Also one that only changes pictures, and nothing to choose.
      expect(find.descendant(of: row('Relight'), matching: find.text('Flux')), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsNothing);
      expect(row('Night'), findsNothing);
      expect(find.text('The bot isn\'t answering. Showing its last list.'), findsOneWidget);
      await t.tap(find.widgetWithText(ChoiceChip, 'Krea 2'));
      await t.pumpAndSettle();
      expect((row('Relight').evaluate().length, row('Grain').evaluate().length, row('Clay').evaluate().length), (0, 1, 1));
      await picture(t, 'loras-manager');
      await t.tap(find.widgetWithText(ChoiceChip, 'All models'));
      await t.pumpAndSettle();
      expect(row('Relight'), findsOneWidget);
      await t.longPress(find.descendant(of: find.byType(LoraSheet), matching: find.text('LoRAs')));
      await t.pumpAndSettle();
      expect(row('Night'), findsOneWidget);
      await t.tap(row('Relight'));
      await t.pumpAndSettle();
      expect(find.descendant(of: find.byType(LoraDialog), matching: find.text('Delete…')), findsOneWidget);
      await close(t);
    });

    testWidgets('without agents the picture bot is with the people', (t) async {
      final link = FakeLink()..roster['images@chat.merlot.family'] = {'subscription': 'both', 'name': 'Images'};
      await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
      await t.pumpAndSettle();
      link.online();
      await t.pumpAndSettle();
      expect(find.byType(PeopleView), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'Images'), findsOneWidget);
      await close(t);
    });

    testWidgets('requests: accept opens the chat, refuse takes it away', (t) async {
      final (link, _) = await chats(t, known: false);
      link.listener
        ..onAsked(friend, 'subscribe')
        ..onAsked('spam@example.net', 'subscribe');
      await t.pumpAndSettle();
      expect(find.text('Wants to chat with you'), findsNWidgets(2));
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('2')), findsNWidgets(2)); // and the alerts
      await t.tap(find.widgetWithText(TextButton, 'Decline').last);
      await t.pumpAndSettle();
      expect(find.text('spam@example.net'), findsNothing);
      await t.tap(find.widgetWithText(FilledButton, 'Accept'));
      await t.pumpAndSettle();
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(link.roster.keys, [friend]);
      await close(t);
    });

    testWidgets('the list has the last message and what is unread', (t) async {
      final (link, _) = await chats(t);
      expect(find.text(friend), findsOneWidget);
      link.receive("<message from='$friend/x' to='me@example.org' type='chat' id='1'><body>See you at eight</body></message>");
      await t.pumpAndSettle();
      expect(find.text('See you at eight'), findsOneWidget);
      expect(find.byType(Unread), findsOneWidget);
      await t.tap(find.text('Ana'));
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.byType(Unread), findsNothing);
      await close(t);
    });

    testWidgets('renames and removes', (t) async {
      final (link, _) = await chats(t);
      await t.tap(find.text('Ana'));
      await t.pumpAndSettle();
      Future<void> menu(String item) async {
        await t.tap(find.byTooltip('More'));
        await t.pumpAndSettle();
        await t.tap(find.text(item));
        await t.pumpAndSettle();
      }

      await menu('Rename');
      await t.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Ana M');
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(find.text('Ana M'), findsOneWidget);
      await menu('Remove');
      expect(link.roster, isNotEmpty);
      await t.tap(find.widgetWithText(FilledButton, 'Remove'));
      await t.pumpAndSettle();
      expect(link.roster, isEmpty);
      expect(find.byType(ChatScreen), findsNothing);
      await close(t);
    });

    testWidgets('with room the tabs are on the left, the chat stays open beside any list', (t) async {
      await chats(t, size: const Size(1200, 760));
      expect(find.byType(NavigationBar), findsNothing);
      await t.tap(find.text('Ana'));
      await t.pumpAndSettle();
      await t.tap(find.text('Alerts').last);
      await t.pumpAndSettle();
      expect(find.text('PodCrashLooping'), findsOneWidget);
      expect(t.widget<ChatScreen>(find.byType(ChatScreen)).peer.key, friend);
      await close(t);
    });
  });

  group('pictures sent together', () {
    final at = DateTime.utc(2026, 12, 23, 12);
    ChatMessage m(String id, int seconds, {bool mine = false, List<String>? urls, String? body, Secrecy secrecy = Secrecy.encrypted,
        Delivery delivery = Delivery.read, Quote? quote, List<String> reactions = const []}) {
      urls ??= ['aesgcm://files.example.org/$id.jpg#k'];
      return ChatMessage(id: id, mine: mine, at: at.add(Duration(seconds: seconds)), body: body ?? urls.join('\n'), urls: urls,
          secrecy: secrecy, delivery: delivery, quote: quote, reactions: reactions);
    }

    List<String> ids(List<ChatMessage> oldestFirst) =>
        [for (final row in groupMessages(oldestFirst.reversed.toList())) row.reversed.map((m) => m.id).join('+')];

    test('are one row, others are not', () {
      expect(ids([m('a', 0), m('b', 5), m('c', 100), m('d', 400)]), ['d', 'a+b+c']);
      expect(ids([m('a', 0), m('b', 1, mine: true)]), ['b', 'a']);
      expect(ids([m('a', 0), m('t', 1, urls: [], body: 'Look'), m('b', 2), m('c', 3)]), ['b+c', 't', 'a']);
      expect(ids([m('a', 0, body: 'Look\naesgcm://files.example.org/a.jpg#k'), m('b', 2)]), ['b', 'a']);
      expect(ids([m('a', 0), m('f', 1, urls: ['aesgcm://files.example.org/f.pdf#k']), m('b', 2)]), ['b', 'f', 'a']);
      expect(ids([m('a', 0), m('b', 1, secrecy: Secrecy.plain)]), ['b', 'a']);
      expect(ids([m('a', 0), m('b', 1, delivery: Delivery.failed), m('c', 2)]), ['c', 'b', 'a']);
      expect(ids([m('a', 0), m('b', 1, quote: const Quote(id: 'x', mine: true, text: '')), m('c', 2)]), ['b+c', 'a']);
    });

    test('show the least that all of them got, and every reaction', () {
      final one = merged([m('b', 1, delivery: Delivery.sent), m('a', 0, reactions: ['❤️'])]);
      expect(one.id, 'b');
      expect(one.urls, ['aesgcm://files.example.org/a.jpg#k', 'aesgcm://files.example.org/b.jpg#k']);
      expect(one.delivery, Delivery.sent);
      expect(one.reactions, ['❤️']);
      expect(textWithoutFiles(one), isEmpty);
    });

    testWidgets('are a block, and open large to swipe through', (t) async {
      final link = FakeLink();
      final png = File('../design/icon/icon-192.png').readAsBytesSync();
      await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, files: (_) async => png);
      link.online();
      await t.pumpAndSettle();
      link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
      addSealed(clientOf(t), 'ana@example.net', [for (var i = 1; i <= 6; i++) '$i.png']);
      await t.pumpAndSettle();
      await t.tap(find.text('Ana'));
      await t.pumpAndSettle();
      expect(find.byType(PictureGrid), findsOneWidget);
      expect(find.text('+2'), findsOneWidget);
      // One menu for all of them.
      await t.longPress(find.bySemanticsLabel('Picture 2 of 6'));
      await t.pumpAndSettle();
      expect(find.byTooltip('React with 👍'), findsOneWidget);
      expect(find.text('Forward'), findsOneWidget);
      expect(find.text('Copy'), findsNothing);
      await t.tapAt(const Offset(5, 300));
      await t.pumpAndSettle();
      await t.tap(find.bySemanticsLabel('Picture 2 of 6'));
      await t.pumpAndSettle();
      expect(find.text('2 of 6'), findsOneWidget);
      await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await t.pumpAndSettle();
      expect(find.text('3 of 6'), findsOneWidget);

      // Close up, a finger moves the picture and not the page.
      final middle = t.getCenter(find.byType(PageView));
      final (a, b) = (await t.startGesture(middle - const Offset(20, 0)), await t.startGesture(middle + const Offset(20, 0)));
      await t.pump();
      for (var i = 0; i < 5; i++) {
        await a.moveBy(const Offset(-20, 0));
        await b.moveBy(const Offset(20, 0));
        await t.pump();
      }
      await a.up();
      await b.up();
      await t.pumpAndSettle();
      await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await t.pumpAndSettle();
      expect(find.text('3 of 6'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      expect(find.text('4 of 6'), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byType(PictureGrid), findsOneWidget);
      expect(find.byType(PictureScreen), findsNothing);
      await close(t);
    });
  });

  testWidgets('Android back closes a chat on a phone', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.ensureVisible(find.text('Get Chops'));
    await t.pump();
    await t.tap(find.text('Get Chops'));
    await t.pumpAndSettle();
    expect(find.byType(ChatScreen), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byType(ChatScreen), findsNothing);
    expect(find.byType(SessionsView), findsOneWidget);
    await close(t);
  });

  testWidgets('no chats when the server does not say where they are', (t) async {
    final feed = await open(t, size: const Size(390, 1500));
    await send(t, feed, Board(now: DateTime.now().toUtc(), sessionsSource: Source(at: ago(0)), sessions: const [
      Session(name: 'home', title: 'Home', state: SessionState.idle),
    ]));
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    expect(find.text('Chat account'), findsNothing);
    expect(find.text('Server'), findsOneWidget);
    await t.tap(find.text('About'));
    await t.pumpAndSettle();
    expect(find.text('Unknown'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    await close(t);
  });

  for (final (name, size) in [('phone', const Size(390, 844)), ('tablet', const Size(834, 1112)), ('wide', const Size(1200, 800))]) {
    testWidgets('projects have their builds, on a $name', (t) async {
      if (shots != null) await fonts(t);
      final asked = <String>[];
      final merged = <int>[];
      String? why = 'it has changed since';
      var fails = false;
      final link = FakeLink();
      final feed = await open(t, size: size, account: MemoryAccount(signedIn), link: link, more: [
        projectPageProvider.overrideWithValue((repo) async {
          asked.add(repo);
          if (fails) throw const ServerFailure('no');
          return ProjectPage.fromJson({
            'can_merge': true,
            'open': [
              {'number': 339, 'title': 'chore: version packages', 'author': 'github-actions', 'release': true, 'state': 'passed', 'sha': 'def', 'updated': 1, 'versions': [{'name': 'app', 'version': '1.6.0'}, {'name': 'server', 'version': '0.4.0'}]},
              if (!merged.contains(13)) {'number': 13, 'title': 'Fix it', 'author': 'me', 'state': 'passed', 'sha': 'abc', 'updated': 1},
              {'number': 14, 'title': 'New runner', 'author': 'renovate', 'state': 'passed', 'sha': 'abc', 'workflows': true, 'updated': 1},
              {'number': 12, 'title': 'Update a package', 'author': 'renovate', 'draft': true, 'state': 'failed', 'updated': 1},
            ],
            'builds': [
              {'name': 'Tests', 'title': 'A change', 'branch': 'main', 'state': 'running', 'at': ago(4).millisecondsSinceEpoch ~/ 1000},
              for (var i = 0; i < 12; i++) {'name': 'Tests', 'title': 'Older $i', 'branch': 'main', 'state': 'passed', 'at': 1, 'end': 3},
              {'name': 'Release', 'title': 'Another', 'branch': 'main', 'state': 'failed', 'at': 1, 'end': 2},
            ],
            'released': [
              {'name': 'server', 'version': '0.3.0', 'at': 2},
              {'name': 'app', 'version': '1.5.2', 'at': 1, 'url': 'https://example.org'},
              {'name': 'app', 'version': '1.5.1', 'at': 1},
            ],
          });
        }),
        mergeProvider.overrideWithValue((repo, pull) async {
          if (why == null) merged.add(pull.number);
          return why;
        }),
      ]);
      final b = board();
      await send(t, feed, Board(
        now: b.now, chatDomain: b.chatDomain, usage: b.usage, sessionsSource: b.sessionsSource, alertsSource: b.alertsSource,
        sessions: [
          ...b.sessions,
          Session(name: 'charts', title: 'Charts', state: SessionState.offline, since: ago(500), repo: 'home'),
        ],
        projects: [
          Project(repo: 'home', agent: 'home', pulls: 3, build: Build(name: 'Checks', state: BuildState.passed, at: ago(30))),
          Project(repo: 'Stitches', agent: 'stitches', build: Build(name: 'Tests', state: BuildState.running, at: ago(4)), versions: const [Version('1.5.2')]),
          Project(repo: 'camkeeper', agent: 'camkeeper', build: Build(name: 'Release', state: BuildState.failed, at: ago(60)), versions: const [Version('1.2.0')], sites: [Uri.https('cam.example.org'), Uri.https('www.example.com', '/cam')]),
          const Project(repo: 'ci-images', versions: [Version('3.50.4', name: 'flutter')]),
        ],
        projectsSource: Source(at: ago(0)),
      ));
      link.online();
      await t.pumpAndSettle();
      expect(find.text('Projects'), findsOneWidget);
      expect(find.text('Agents'), findsNothing);
      expect(t.takeException(), isNull);
      if (shots != null) await _shoot(t, 'projects-$name');
      expect(find.widgetWithText(ProjectLine, '1.5.2'), findsOneWidget);
      final list = find.descendant(of: find.byType(SessionsView), matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down));
      await t.scrollUntilVisible(find.text('Other repositories'), 200, scrollable: list.last);
      expect(find.text('Charts · home'), findsOneWidget);
      // The times line up, with a build or without.
      double end(String row) => t.getTopRight(find.descendant(of: find.ancestor(of: find.text(row), matching: find.byType(InkWell)).first, matching: find.byType(Text)).last).dx;
      if (name == 'phone') expect(end('Charts · home'), end('Webcam Keeper'));
      expect(find.text('ci-images'), findsNothing);
      await t.ensureVisible(find.text('Other repositories'));
      await t.pumpAndSettle();
      await t.tap(find.text('Other repositories'));
      await t.pumpAndSettle();
      if (shots != null) await _shoot(t, 'projects-other-$name');
      await t.ensureVisible(find.text('ci-images'));
      await t.pumpAndSettle();
      await t.tap(find.text('ci-images'));
      await t.pumpAndSettle();
      expect([...asked, find.text('Open chat').evaluate().length], ['ci-images', 0]);
      await t.pageBack();
      await t.pumpAndSettle();

      // Of an agent that is closed, from the list, and on to its chat.
      await t.tap(find.byTooltip('Project').first);
      await t.pumpAndSettle();
      expect(asked.last, 'camkeeper');
      expect(find.text('Release app 1.6.0, server 0.4.0'), findsOneWidget);
      // The first page has what fits, and what matters most is on it.
      expect((find.text('cam.example.org').evaluate().length, find.text('example.com/cam').evaluate().length), (1, 1));
      expect((find.text('App 1.5.2').evaluate().length, find.text('Server 0.3.0').evaluate().length, find.text('1.5.1').evaluate().length), (1, 1, 0));
      expect((find.text('A change').evaluate().length, find.text('Another').evaluate().length), (1, 1));
      expect(t.getTopLeft(find.text('Another')).dy, lessThan(t.getTopLeft(find.text('Older 0')).dy));
      final screen = find.byType(ProjectScreen);
      final page = t.state<ScrollableState>(find.descendant(of: screen, matching: find.byType(Scrollable)).first);
      expect(page.position.maxScrollExtent, 0);
      if (shots != null) await _shoot(t, 'project-$name');
      // The rest is a page further.
      await t.tap(find.text('All 14'));
      await t.pumpAndSettle();
      if (shots != null) await _shoot(t, 'project-builds-$name');
      await t.scrollUntilVisible(find.text('Older 11'), 200, scrollable: find.byType(Scrollable).last);
      await t.pageBack();
      await t.pumpAndSettle();
      await t.tap(find.text('All 3'));
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text('1.5.1')).dy, lessThan(t.getTopLeft(find.text('Server')).dy));
      expect((find.text('App').evaluate().length, find.text('0.3.0').evaluate().length), (1, 1));
      await t.pageBack();
      await t.pumpAndSettle();
      Offset at(String header) => t.getTopLeft(find.descendant(of: find.byType(ProjectScreen), matching: find.text(header)));
      final (pulls, builds, versions) = (at('Pull requests'), at('Builds'), at('Versions'));
      expect((builds.dy == pulls.dy, versions.dy == pulls.dy, versions.dx == pulls.dx), switch (name) {
        'phone' => (false, false, true),
        'tablet' => (true, false, true),
        _ => (true, true, false),
      });
      // Merging works on both pages: on a phone the rest of the pull requests is a page further.
      if (name == 'phone') {
        await t.tap(find.text('All 4'));
        await t.pumpAndSettle();
      }
      expect(find.text('Merge'), findsOneWidget);
      expect(find.byTooltip('Merge on GitHub'), findsOneWidget);
      Future<void> merge(String press) async {
        await t.tap(find.text('Merge'));
        await t.pumpAndSettle();
        expect(find.text('Merge #13?'), findsOneWidget);
        await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text(press)));
        await t.pumpAndSettle();
      }

      await merge('Cancel');
      expect(merged, isEmpty);
      await merge('Merge');
      expect(find.text('Can\'t merge #13: it has changed since.'), findsOneWidget);
      why = null;
      ScaffoldMessenger.of(t.element(find.byType(ProjectScreen, skipOffstage: false))).clearSnackBars();
      await t.pumpAndSettle();
      await merge('Merge');
      expect(find.text('Merged #13.'), findsOneWidget);
      expect(find.text('Fix it'), findsNothing);
      await t.tap(find.text('Publish'));
      await t.pumpAndSettle();
      if (shots != null) await _shoot(t, 'project-publish-$name');
      expect(find.text('Publish app 1.6.0, server 0.4.0?'), findsOneWidget);
      await t.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Publish')));
      await t.pumpAndSettle();
      expect(merged, [13, 339]);
      expect(find.text('Publish'), findsNothing, reason: 'it was asked for');
      fails = true;
      await t.pump(const Duration(seconds: 21));
      await t.pump();
      expect(find.text('Can\'t read the project: no.'), findsOneWidget);
      if (name == 'phone') {
        await t.pageBack();
        await t.pumpAndSettle();
      }
      expect(find.text('App 1.5.2'), findsOneWidget, reason: 'what was known stays');
      await t.tap(find.text('Open chat'));
      await t.pumpAndSettle();
      expect(find.descendant(of: find.byType(ChatScreen), matching: find.byType(ProjectPill)), findsOneWidget);
      if (shots != null) await _shoot(t, 'project-chat-$name');
      await t.tap(find.descendant(of: find.byType(ChatScreen), matching: find.byType(ProjectPill)));
      await t.pumpAndSettle();
      expect(find.byType(ProjectScreen), findsOneWidget);
      expect(find.text('App 1.5.2'), findsOneWidget, reason: 'it was read before');
      expect(find.text('Open chat'), findsNothing, reason: 'the way back leads there');
      await close(t);
    });
  }

  test('the short lists of a project', () {
    expect([shareRows(6, 4, 14), shareRows(6, 1, 14), shareRows(7, 9, 2), shareRows(6, 9, 9), shareRows(0, 9, 9), shareRows(9, 0, 0)],
        [(3, 3), (1, 5), (5, 2), (3, 3), (1, 1), (1, 1)]);
    Build of(String title, String name, BuildState state) => Build(title: title, name: name, branch: 'main', state: state, at: DateTime(2026));
    expect(
        [
          for (final b in urgentFirst([
            of('1', 'Tests', BuildState.passed), of('2', 'Tests', BuildState.failed), of('3', 'Release', BuildState.failed), of('4', 'App', BuildState.running),
          ])) b.title,
        ],
        ['4', '3', '1', '2'], reason: 'the second one passed since');
  });

  testWidgets('the settings have pages, beside the list where there is room', (t) async {
    if (shots != null) await fonts(t);
    final link = FakeLink()..accounts = (asked) => asked.tag == 'about' ? "<about xmlns='urn:merlot:accounts:0' privacy='https://example.org/privacy'/>" : throw const LinkError('forbidden');
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    link.online();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    for (final page in ['Appearance', 'Notifications', 'Privacy', 'Chats and calls', 'Server', 'About']) {
      await t.tap(find.text(page));
      await t.pumpAndSettle();
      expect(find.widgetWithText(AppBar, page), findsOneWidget);
      expect(t.takeException(), isNull);
      expect(find.text('Privacy policy'), page == 'Privacy' ? findsOneWidget : findsNothing);
      if (shots != null) await _shoot(t, 'settings-$page');
      if (page == 'About') {
        await t.tap(find.text('Report a problem'));
        await t.pumpAndSettle();
        await t.pump(const Duration(seconds: 4));
        await t.pump(const Duration(seconds: 4));
        await t.enterText(find.byType(TextField), 'No messages since ten');
        await t.pumpAndSettle();
        if (shots != null) await _shoot(t, 'report');
        String? copied;
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
          return null;
        });
        await t.tap(find.text('Copy'));
        await t.pumpAndSettle();
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
        expect(copied, allOf(startsWith('No messages since ten\n'), contains('account 1: online, 0 messages wait'), isNot(contains(signedIn.address))));
        await t.pageBack();
        await t.pumpAndSettle();
      }
      if (page == 'Chats and calls') {
        addTearDown(() => lessData.value = LessData.mobile);
        await t.tap(find.text('On mobile data'));
        await t.pumpAndSettle();
        await t.tap(find.text('Always'));
        await t.pumpAndSettle();
        expect((lessData.value, find.text('Always').evaluate().length), (LessData.always, 1));
        await lessData.load();
        expect(lessData.value, LessData.always);
      }
      await t.pageBack();
      await t.pumpAndSettle();
    }
    t.view.physicalSize = const Size(1200, 760) * 2;
    await t.pumpAndSettle();
    expect(find.text('Theme'), findsOneWidget);
    await t.tap(find.text('Privacy'));
    await t.pumpAndSettle();
    expect((find.text('Theme').evaluate().length, find.text('Read receipts').evaluate().length), (0, 1));
    if (shots != null) await _shoot(t, 'settings-wide');
    expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
    await close(t);
  });

  testWidgets('large text fits', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final feed = await open(t, size: const Size(320, 640));
    await send(t, feed, board());
    expect(t.takeException(), isNull);
    t.view.physicalSize = const Size(1200, 760) * 2;
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await close(t);
  });

  // Pictures to look at: SHOTS=<folder> flutter test --name pictures
  for (final (name, size, dark, tab) in [
    ('phone', const Size(390, 844), true, 0),
    ('phone-alerts', const Size(390, 844), true, 1),
    ('phone-light', const Size(390, 844), false, 0),
    ('mac', const Size(1200, 760), true, 0),
    ('tablet', const Size(834, 1194), false, 0),
    ('chat', const Size(390, 844), true, 2),
    ('status', const Size(390, 844), true, 3),
    ('status-light', const Size(390, 844), false, 3),
    ('chat-light', const Size(390, 844), false, 2),
    ('chat-mac', const Size(1200, 760), true, 2),
    ('chat-tablet', const Size(834, 1194), false, 2),
    ('chat-wide', const Size(1440, 860), true, 2),
    ('settings', const Size(390, 844), true, 4),
    ('settings-mac', const Size(1200, 760), false, 4),
    ('emoji', const Size(390, 844), true, 5),
    ('emoji-typed', const Size(1200, 760), true, 6),
    ('people', const Size(390, 844), true, 7),
    ('people-chat', const Size(390, 844), false, 8),
    ('people-mac', const Size(1200, 760), true, 8),
    ('people-encrypted', const Size(390, 844), true, 9),
    ('people-keys', const Size(390, 844), false, 10),
    ('people-devices', const Size(390, 844), true, 11),
    ('tablet-small', const Size(744, 1133), true, 0),
    ('picked', const Size(390, 844), true, 12),
    ('picked-mac', const Size(1200, 760), true, 12),
  ]) {
    testWidgets('pictures: $name', (t) async {
      await fonts(t);
      t.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      debugDisableShadows = false;
      if (name == 'chat-mac') debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      final link = FakeLink();
      if (tab == 0) link.roster['images@chat.merlot.family'] = {'subscription': 'both', 'name': 'Images'};
      final feed = await open(t, size: size, link: link, account: MemoryAccount(signedIn));
      final icon = File('../design/icon/icon-192.png').readAsBytesSync();
      for (final s in ['getchops', 'stitches']) {
        link.pictures['$s@agents.example.org'] = base64Encode(icon);
      }
      await send(t, feed, board(canWrapUp: tab == 12));
      await t.pump();
      link.online();
      await t.pump();
      await t.runAsync(() => precacheImage(MemoryImage(icon), t.element(find.byType(Scaffold))));
      link.receive(from('home', '1', 'one'));
      if (tab == 2) {
        await t.ensureVisible(find.text('Get Chops'));
    await t.pump();
    await t.tap(find.text('Get Chops'));
        await t.pumpAndSettle();
        link.receive(from('getchops', 'a', 'Release 0.9.0 is on TestFlight.\nhttps://github.com/example/getchops/releases/tag/v0.9.0'));
        await t.enterText(messageField, 'Great. Can you build the next one with the new tuner?');
        await t.pump();
        await t.tap(find.byTooltip('Send'));
        await t.pump();
        final id = link.sent.last.id!;
        link.listener.onConfirmed(id);
        link
          ..receive("<message from='getchops@agents.example.org' to='me@example.org' type='chat'>"
              "<displayed xmlns='urn:xmpp:chat-markers:0' id='$id'/></message>")
          ..receive("<message from='getchops@agents.example.org/s' to='me@example.org' type='chat' id='b'>"
              '<body>&gt; Great. Can you build the next one with the new tuner?\nOn it. The tests pass, so I am starting the build.</body>'
              "<reply xmlns='urn:xmpp:reply:0' id='$id' to='me@example.org'/><fallback xmlns='urn:xmpp:fallback:0' for='urn:xmpp:reply:0'>"
              "<body start='0' end='56'/></fallback></message>")
          ..receive(from('getchops', 'k', 'Then run `sync.sh` on the Mac:\n```shell\nP=example\n# Newest build only\nfor f in build/*.ipa; do\n  echo &quot;Uploading \$f&quot;\n  ./upload.sh --project \$P &quot;\$f&quot;\ndone\n```'))
          ..receive(from('getchops', 'c', prompt));
        await t.pumpAndSettle();
        if (name == 'chat-mac') {
          // With files waiting to go.
          final chat = t.widget<ChatScreen>(find.byType(ChatScreen));
          final client = ProviderScope.containerOf(t.element(find.byWidget(chat))).read(chatProvider)!;
          client
            ..attach('getchops@agents.example.org', Attachment(name: 'tuner.png', bytes: icon, mime: 'image/png'))
            ..attach('getchops@agents.example.org', Attachment(name: 'Notes for the tuner.pdf', bytes: icon, mime: 'application/pdf'));
          await t.enterText(messageField, 'This is how it should look');
          await t.tapAt(t.getCenter(find.byType(PressArea).at(1)), buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
          await t.pumpAndSettle();
          await t.tap(find.text('Reply'));
          await t.pumpAndSettle();
          await t.runAsync(() => precacheImage(ResizeImage(MemoryImage(icon), height: 192), t.element(find.byType(ChatScreen))));
        } else if (name == 'chat-wide') {
          await t.dragFrom(const Offset(466, 400), const Offset(365, 0), kind: PointerDeviceKind.mouse);
        } else {
          await t.longPress(find.byType(PressArea).at(1));
        }
        await t.pumpAndSettle();
      }
      if (tab == 3) await t.tap(find.text('3 busy'));
      if (tab == 12) {
        await t.longPress(find.text('Home'));
        await t.pumpAndSettle();
        await t.tap(find.text('Get Chops'));
      }
      if (tab == 4) await t.tap(find.byTooltip('Settings'));
      if (tab >= 7 && tab < 12) {
        for (final (address, name) in [('ana@example.net', 'Ana'), ('max@example.net', 'Max'), ('lee@example.org', '')]) {
          link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': address, 'name': name, 'subscription': name.isEmpty ? 'none' : 'both'}));
        }
        void say(String who, String id, String text) =>
            link.receive("<message from='$who/x' to='me@example.org' type='chat' id='$id'><body>$text</body></message>");
        say('max@example.net', 'm1', 'The tickets are in your mailbox');
        say('ana@example.net', 'a1', 'Dinner on Friday?');
        await t.tap(find.text('Chats').last);
        await t.pumpAndSettle();
        if (tab >= 9) {
          final client = ProviderScope.containerOf(t.element(find.byType(HomeScreen))).read(chatProvider)!;
          encryptedChat(client, link, 'ana@example.net');
          await t.pumpAndSettle();
        }
        if (tab == 11) {
          await settings(t, 'Privacy');
          await t.tap(find.text('Your devices'));
        } else if (tab >= 9) {
          await t.tap(find.text('Ana'));
          await t.pumpAndSettle();
          if (tab == 10) {
            await t.tap(find.byTooltip('More'));
            await t.pumpAndSettle();
            await t.tap(find.text('Encryption'));
          }
        } else if (tab == 7) {
          link.listener.onAsked('sam@example.net', 'subscribe');
        } else {
          await t.tap(find.text('Ana'));
          await t.pumpAndSettle();
          await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Message'), 'Yes! Around eight?');
          await t.pump();
          await t.tap(find.byTooltip('Send'));
          await t.pump();
          link.listener.onConfirmed(link.sent.last.id!);
          say('ana@example.net', 'a2', 'Perfect, see you there 🎉');
        }
      }
      if (tab == 5 || tab == 6) {
        await t.tap(find.text('Home'));
        await t.pumpAndSettle();
        await t.enterText(messageField, 'Looks great :thu');
        await t.pumpAndSettle();
        if (tab == 5) await t.tap(find.byTooltip('Emoji'));
      }
      if (tab == 1) {
        await t.tap(find.text('Alerts'));
        await t.pumpAndSettle();
        await t.tap(find.text('PodCrashLooping'));
      }
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
      debugDisableShadows = true;
      debugDefaultTargetPlatformOverride = null;
      await close(t);
    }, skip: shots == null);
  }

  testWidgets('the look is chosen in the settings, and kept', (t) async {
    await open(t, account: MemoryAccount(signedIn));
    await settings(t, 'Appearance');
    await t.tap(find.text('Theme'));
    await t.pumpAndSettle();
    ThemeData theme() => Theme.of(t.element(find.text('Light')));
    expect(theme().brightness, Brightness.light);
    await t.tap(find.text('Dark'));
    await t.pumpAndSettle();
    expect(theme().brightness, Brightness.dark);
    await t.tap(find.text('Aurora').first);
    await t.pumpAndSettle();
    expect(theme().extension<ChatLook>()!.tail, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect((prefs.getString('look_style'), prefs.getString('look_mode')), ('{"look":"aurora"}', 'dark'));
    await close(t);
  });

  testWidgets('the list of themes says where each is used, and some go at once', (t) async {
    if (shots != null) await fonts(t);
    const mint = '{"look":"aurora","bubbles":"mint"}', paws = '{"look":"paper","motif":"paws"}', birds = '{"look":"nordic","motif":"birds"}';
    final feed = await open(t, account: MemoryAccount(signedIn), kept: {
      'look_style': mint,
      'look_chats': '{"home":$paws,"general":$mint}',
      'look_own': '[{"name":"Fresh","style":$mint},{"name":"House blueprint","style":$paws},{"name":"Pigeon post","style":$birds}]',
    });
    await send(t, feed, board());
    await t.pumpAndSettle();
    await settings(t, 'Appearance');
    await t.tap(find.text('Theme'));
    await t.pumpAndSettle();
    if (shots != null) await _shoot(t, 'themes-page');
    await t.tap(find.text('Manage'));
    await t.pumpAndSettle();
    expect([for (final u in ['Used in all chats, General', 'Used in Home', 'Not used']) find.text(u).evaluate().length], [1, 1, 1]);
    // Edited from here, it changes where it is used.
    await t.tap(find.byTooltip('Edit House blueprint'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Blueprint');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect((find.text('House blueprint').evaluate().length, find.text('Used in Home').evaluate().length), (0, 1));
    await t.tap(find.text('Fresh'));
    await t.tap(find.text('Blueprint'));
    await t.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    if (shots != null) await _shoot(t, 'themes-manage');
    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect([find.text('Fresh').evaluate().length, find.text('Pigeon post').evaluate().length, find.text('My themes').evaluate().length], [0, 1, 1]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('look_style'), mint);
    expect(jsonDecode(prefs.getString('look_chats')!), {'home': containsPair('motif', 'paws'), 'general': jsonDecode(mint)});
    await t.pageBack();
    await t.pumpAndSettle();
    // Still used, it can come back.
    expect(find.text('Current theme'), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
    if (shots != null) await _shoot(t, 'themes-unsaved');
    await t.tap(find.text('Add to my themes'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextFormField, 'Name'), ' ');
    if (shots != null) await _shoot(t, 'themes-name');
    await t.tap(find.text('Add'));
    await t.pumpAndSettle();
    expect((find.text('Current theme').evaluate().length, find.text('Edit').evaluate().length), (0, 1));
    expect([for (final o in jsonDecode(prefs.getString('look_own')!) as List) (o as Map)['name']], ['Pigeon post', 'My theme']);
    await close(t);
  });

  testWidgets('a theme is sent to someone, and one that came is used here', (t) async {
    if (shots != null) await fonts(t);
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link, kept: {
      'look_style': '{"look":"ocean","motif":"fish"}',
      'look_own': '[{"name":"Beach","style":{"look":"ocean","motif":"fish"}}]',
    });
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    await t.pumpAndSettle();
    await settings(t, 'Appearance');
    await t.tap(find.text('Theme'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Share'));
    await t.pumpAndSettle();
    await t.tap(find.text('Ana').last);
    await t.pumpAndSettle();
    expect(clientOf(t).store.messages('ana@example.net').single.body, '🎨 Beach\ntheme: ocean, motif: fish');
    await t.pageBack();
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();

    const home = 'home@agents.example.org';
    link.receive("<message from='$home/x' to='me@example.org' type='chat' id='t1'><body>🎨 Beach\ntheme: Forest, bubbles: mint, motif: paws, font: rounded</body></message>");
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    ChatLook look() => Theme.of(t.element(find.text('🎨 Beach'))).extension<ChatLook>()!;
    expect(look().pattern, Pattern.fish);
    // Not a chat within the chat.
    expect(find.text('The build is ready'), findsNothing);
    if (shots != null) await _shoot(t, 'theme-card');
    final prefs = await SharedPreferences.getInstance();
    List<Object?> names() => [for (final o in jsonDecode(prefs.getString('look_own')!) as List) (o as Map)['name']];
    await t.tap(find.text('Use here'));
    await t.pumpAndSettle();
    expect(find.text('Used here'), findsOneWidget);
    expect((look().pattern, look().lettering), (Pattern.paws, Lettering.rounded));
    if (shots != null) await _shoot(t, 'theme-used');
    // That puts nothing on the list.
    expect(names(), ['Beach']);
    await t.tap(find.text('Add to my themes'));
    await t.pumpAndSettle();
    expect(find.text('In your themes'), findsOneWidget);
    expect(names(), ['Beach', 'Beach 2']);
    await close(t);
  });

  testWidgets('the theme of a chat goes straight to that person, on the list or not', (t) async {
    if (shots != null) await fonts(t);
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link, kept: {
      'look_chats': '{"ana@example.net":{"look":"ocean","motif":"fish"}}',
    });
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    await t.pumpAndSettle();
    await t.tap(find.text('Chats'));
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Theme'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Share'));
    await t.pumpAndSettle();
    expect(find.text('Send Ocean to Ana?'), findsOneWidget);
    if (shots != null) await _shoot(t, 'theme-share');
    // Closed without an answer, nothing goes.
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(clientOf(t).store.messages('ana@example.net'), isEmpty);
    await t.tap(find.byTooltip('Share'));
    await t.pumpAndSettle();
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    expect(clientOf(t).store.messages('ana@example.net').single.body, '🎨 Ocean\ntheme: ocean, motif: fish');
    await close(t);
  });

  testWidgets('a theme chosen here is on the other devices, and the other way round', (t) async {
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    expect(link.themesPut, 0);
    await settings(t, 'Appearance');
    await t.tap(find.text('Theme'));
    await t.pumpAndSettle();
    await t.tap(find.text('Aurora'));
    await t.pumpAndSettle();
    expect(jsonDecode(link.themes!), {'style': {'look': 'aurora'}, 'chats': {}, 'own': []});
    expect(link.themesPrivate, isTrue);
    ChatLook look() => Theme.of(t.element(find.text('Aurora'))).extension<ChatLook>()!;
    expect(look().pattern, Pattern.stars);
    link.changeThemes('{"style":{"look":"forest"},"chats":{},"own":[{"name":"A & <b>","style":{"look":"forest","motif":"fish"}}]}');
    await t.pumpAndSettle();
    expect((look().pattern, link.themesPut), (Pattern.trees, 1)); // and not said again
    // Offline it waits.
    link.down = true;
    await t.tap(find.text('Paper'));
    await t.pumpAndSettle();
    expect(link.themes, contains('forest'));
    link
      ..down = false
      ..online(resumed: true);
    await t.pumpAndSettle();
    expect(jsonDecode(link.themes!), containsPair('style', {'look': 'paper'}));
    expect(link.themes, contains('A & <b>'));
    await close(t);
  });

  testWidgets('what an agent said when it wrapped up is in its chat and in the list', (t) async {
    if (shots != null) await fonts(t);
    final link = FakeLink();
    final feed = await open(t, account: MemoryAccount(signedIn), link: link);
    Future<void> now(String outcome) => send(t, feed, Board.fromJson({
          'now': ago(0).toIso8601String(),
          'chat_domain': 'agents.example.org',
          'sessions_source': {'at': ago(0).toIso8601String()},
          'alerts_source': {'at': ago(0).toIso8601String()},
          'sessions': [
            {
              'name': 'cooking', 'title': 'Cooking', 'since': ago(9).millisecondsSinceEpoch ~/ 1000,
              'state': outcome == 'busy' ? 'busy' : 'offline',
              'wrapped': {'at': ago(10).millisecondsSinceEpoch ~/ 1000, 'outcome': outcome, 'note': 'The menu is merged. Waits for your pick of a dessert.'},
            },
          ],
          'alerts': <Object>[],
        }));
    await now('waiting');
    await t.pump();
    link.online();
    await t.pumpAndSettle();
    expect(find.text('The menu is merged. Waits for your pick of a dessert.'), findsOneWidget);
    if (shots != null) await _shoot(t, 'wrapped-list');
    void says(String text, int minutes) => link.receive("<message from='cooking@agents.example.org/x' to='me@example.org' type='chat' id='c$minutes'>"
        "<body>$text</body><delay xmlns='urn:xmpp:delay' stamp='${ago(minutes).toUtc().toIso8601String()}'/></message>");
    says('Here are three desserts', 20);
    await t.pumpAndSettle();
    await t.tap(find.text('Cooking'));
    await t.pumpAndSettle();
    final line = find.textContaining(RegExp('^Wrapped up .* · The menu is merged'), findRichText: true);
    double y(Finder f) => t.getCenter(f).dy;
    expect(y(find.text('Here are three desserts')), lessThan(y(line)));
    // It stays where it happened.
    says('Tiramisu it is', 2);
    await t.pumpAndSettle();
    expect(y(line), lessThan(y(find.text('Tiramisu it is'))));
    if (shots != null) await _shoot(t, 'wrapped-chat');
    await now('busy');
    await t.pumpAndSettle();
    expect(find.textContaining(RegExp('^Stays open'), findRichText: true), findsOneWidget);
    await close(t);
  });

  testWidgets('a chat has a look of its own, made of parts', (t) async {
    if (shots != null) await fonts(t);
    // From before there were parts.
    final feed = await open(t, account: MemoryAccount(signedIn), kept: {'look': 'paper'});
    await send(t, feed, board());
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    ChatLook look(Type inside) => Theme.of(t.element(find.byType(inside).first)).extension<ChatLook>()!;
    final paper = look(ChatScreen);
    expect(paper.pattern, Pattern.rules);
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Theme'));
    await t.pumpAndSettle();
    expect(find.text('Theme for Home'), findsOneWidget);
    expect(find.text('Dark'), findsNothing);
    Future<void> choose(String row, String tile) async {
      final part = find.widgetWithText(ChoiceChip, row);
      if (part.evaluate().isNotEmpty) await t.tap(part);
      await t.pumpAndSettle();
      // Those that go well with the rest are there twice.
      final it = find.descendant(of: find.byType(ListView).last, matching: find.text(tile)).last;
      await t.ensureVisible(it);
      await t.pumpAndSettle();
      await t.tap(it);
      await t.pumpAndSettle();
    }

    await choose('Built-in themes', 'Ocean');
    final prefs = await SharedPreferences.getInstance();
    Object? kept(String key) => switch (prefs.getString(key)) { final text? => jsonDecode(text), _ => null };
    // Untouched, it is still a ready one.
    await t.tap(find.text('Edit'));
    await t.pumpAndSettle();
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    expect(kept('look_chats'), {'home': {'look': 'ocean'}});
    // Changed for this chat, without a name and not on the list.
    await t.tap(find.text('Edit'));
    await t.pumpAndSettle();
    expect((find.text('Theme for Home').evaluate().length, find.byType(TextField).evaluate().length), (1, 0));
    await choose('Buttons and bars', 'Candy');
    if (shots != null) await _shoot(t, 'look-here');
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    expect(kept('look_chats'), {'home': containsPair('look', 'candy')});
    expect(kept('look_own'), isEmpty);
    expect((find.text('Current theme').evaluate().length, find.text('Add to my themes').evaluate().length), (1, 1));
    if (shots != null) await _shoot(t, 'look-set');
    // It isn't lost by looking at another one.
    await choose('Built-in themes', 'Ocean');
    expect(kept('look_chats'), {'home': {'look': 'ocean'}});
    await t.tap(find.text('Undo'));
    await t.pumpAndSettle();
    expect(kept('look_chats'), {'home': containsPair('look', 'candy')});
    await choose('Built-in themes', 'Ocean');
    await t.pumpAndSettle(const Duration(seconds: 6));
    await choose('My themes', 'New');
    // It begins as the one that was chosen.
    await t.enterText(find.byType(TextField), 'Beach');
    await choose('Bubbles', 'Candy');
    await choose('Shape', 'Square');
    await t.tap(find.text('Background'));
    await t.pumpAndSettle();
    expect(find.text('Goes well with the bubbles'), findsOneWidget);
    if (shots != null) await _shoot(t, 'look-suits');
    await choose('Background', 'Forest');
    // Emojis as the motif, for a while.
    await t.tap(find.widgetWithText(ChoiceChip, 'Pattern'));
    await t.pumpAndSettle();
    await t.tap(find.text('Choose'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Search emojis'), 'taco');
    await t.pumpAndSettle();
    await t.tap(find.text('🌮').last);
    await t.pumpAndSettle();
    expect((find.text('🌮').evaluate().length, find.text('Add').evaluate().length), (1, 1));
    if (shots != null) await _shoot(t, 'look-emojis');
    await t.tap(find.text('Remove'));
    await t.pumpAndSettle();
    expect(find.text('Choose'), findsOneWidget);
    await choose('Pattern', 'Paw prints');
    await choose('Font', 'Rounded');
    if (shots != null) await _shoot(t, 'look-edit');
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    final beach = {'look': 'ocean', 'bubbles': 'candy', 'background': 'forest', 'motif': 'paws', 'shape': 'square', 'font': 'rounded'};
    expect(kept('look_chats'), {'home': beach});
    expect(kept('look_own'), [{'name': 'Beach', 'style': beach}]);
    if (shots != null) await _shoot(t, 'look-chat');
    // Changed for this chat, the one on the list stays as it is.
    await t.tap(find.text('Edit'));
    await t.pumpAndSettle();
    await choose('Buttons and bars', 'Mono');
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    expect(kept('look_chats'), {'home': {...beach, 'look': 'mono'}});
    expect(kept('look_own'), [{'name': 'Beach', 'style': beach}]);
    await t.pageBack();
    await t.pumpAndSettle();
    final own = look(ChatScreen);
    expect((own.radius, own.pattern, own.mine.length), (2, Pattern.paws, 2));
    await t.pageBack();
    await t.pumpAndSettle();
    // Not the rest of the app, nor other chats.
    expect(look(SessionsView).pattern, Pattern.rules);
    await t.tap(find.text('General'));
    await t.pumpAndSettle();
    expect(look(ChatScreen).pattern, Pattern.rules);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.text('Home'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Theme'));
    await t.pumpAndSettle();
    await t.tap(find.text('Custom theme for this chat'));
    await t.pumpAndSettle();
    // Until the way back is gone.
    await t.pumpAndSettle(const Duration(seconds: 6));
    // It is on the list still. Deleted, it stays where it is used.
    await choose('My themes', 'Beach');
    await t.tap(find.byTooltip('Delete'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await t.pumpAndSettle();
    expect(kept('look_chats'), {'home': beach});
    expect(kept('look_own'), isEmpty);
    await t.drag(find.byType(ListView).last, const Offset(0, 2000));
    await t.pumpAndSettle();
    await t.tap(find.text('Custom theme for this chat'));
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();
    expect((look(ChatScreen).pattern, prefs.getString('look_chats')), (Pattern.rules, '{}'));
    await close(t);
  });

  for (final mode in ['light', 'dark']) {
    testWidgets('a chat with a theme of its own shows it in the list, $mode', (t) async {
      if (shots != null) await fonts(t);
      final link = FakeLink();
      final feed = await open(t, link: link, account: MemoryAccount(signedIn), kept: {
        'look_mode': mode,
        'look_chats': '{"ana@example.net":{"look":"candy","background":"hearts"},"home":{"look":"ocean","background":"waves"},"cy@example.net":{"look":"forest"}}',
      });
      await send(t, feed, board());
      await t.pump();
      link.online();
      await t.pump();
      for (final name in ['Ana', 'Bo', 'Cy', 'Di']) {
        final jid = '${name.toLowerCase()}@example.net';
        link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': jid, 'name': name, 'subscription': 'both'}));
        link.receive("<message from='$jid/x' to='me@example.org' type='chat' id='$name'><body>Hello from $name</body></message>");
      }
      await t.pumpAndSettle();
      Motif? worn(String title) => t
          .widgetList<DressedRow>(find.ancestor(of: find.text(title), matching: find.byType(DressedRow)))
          .where((r) => r.style != null)
          .map((_) => Theme.of(t.element(find.text(title))).extension<ChatLook>()!.pattern)
          .firstOrNull;
      expect((worn('Home'), worn('General')), (Pattern.waves, null));
      if (shots != null) await _shoot(t, 'list-agents-$mode');
      await t.tap(find.text('Chats').last);
      await t.pumpAndSettle();
      expect((worn('Ana'), worn('Bo'), worn('Cy')), (Pattern.hearts, null, Pattern.trees));
      expect((t.getTopLeft(find.text('Ana')).dx, t.getTopRight(find.byType(Unread).at(1)).dx), (t.getTopLeft(find.text('Bo')).dx, t.getTopRight(find.byType(Unread).at(2)).dx));
      if (shots != null) await _shoot(t, 'list-chats-$mode');
      await close(t);
    });
  }

  for (final look in Look.values) {
    for (final mode in ['light', 'dark']) {
      testWidgets('pictures: look ${look.name} $mode', (t) async {
        await fonts(t);
        debugDisableShadows = false;
        final link = FakeLink();
        final feed = await open(t, link: link, account: MemoryAccount(signedIn), kept: {'look': look.name, 'look_mode': mode});
        await send(t, feed, board());
        await t.pump();
        link.online();
        await t.pump();
        link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
        await t.pump();
        final client = clientOf(t);
        final at = DateTime.now().toUtc().subtract(const Duration(minutes: 30));
        client.store.addAll([
          for (final (i, (min, mine, text)) in [
            (0, false, 'Are we still on for Friday?'),
            (1, false, 'I found a place by the river, they have live music from nine'),
            (6, true, 'Yes! Sounds perfect'),
            (7, true, 'Shall I book a table for four?'),
            (12, false, 'Please do. Max is coming too, so make it five 🎉'),
            (15, true, 'Done, eight o\'clock. The menu is at https://example.org/menu'),
            (18, false, 'You are the best'),
          ].indexed)
            Incoming(chat: 'ana@example.net', mine: mine, at: at.add(Duration(minutes: min)), id: 'l$i', body: text, secrecy: Secrecy.encrypted),
        ]);
        client.write('ana@example.net', '');
        await t.pump();
        await t.tap(find.text('Chats').last);
        await t.pumpAndSettle();
        await t.tap(find.text('Ana'));
        await t.pumpAndSettle();
        final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
        Future<void> shoot(String name) => t.runAsync(() async {
              final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
              await File('$shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
            });
        await shoot('look-${look.name}-$mode');
        if (look == Look.classic) {
          await t.pageBack();
          await t.pumpAndSettle();
          await settings(t, 'Appearance');
          await t.tap(find.text('Theme'));
          await t.pumpAndSettle();
          await shoot('look-page-$mode');
        }
        debugDisableShadows = true;
        await close(t);
      }, skip: shots == null);
    }
  }

  for (final (i, style) in [
    const Style(look: Look.forest),
    const Style(look: Look.nordic),
    const Style(look: Look.candy),
    const Style(look: Look.ocean),
    const Style(look: Look.sunset),
    const Style(look: Look.aurora),
    const Style(bubbles: Tint.sunflower, background: Scene.dawn, motif: Pattern.flowers, lettering: Lettering.rounded),
    const Style(bubbles: Tint.cocoa, background: Scene.stripes, motif: Pattern.paws, lettering: Lettering.handwritten),
    const Style(bubbles: Tint.teal, background: Scene.bubbles, motif: Pattern.fish),
    const Style(bubbles: Tint.lime, background: Look.forest, motif: Pattern.leaves, lettering: Lettering.serif),
    const Style(bubbles: Tint.royal, background: Scene.stars, motif: Pattern.moons),
    const Style(bubbles: Tint.berry, background: Scene.hearts, motif: Pattern.trees),
    const Style(bubbles: Tint.grape, background: Scene.dawn, motif: Pattern.notes, lettering: Lettering.rounded),
    const Style(bubbles: Tint.royal, background: Scene.northern, motif: Pattern.birds),
    const Style(bubbles: Tint.grape, background: Scene.dawn, motif: Pattern.cats),
    const Style(bubbles: Tint.royal, background: Scene.blue),
    const Style(bubbles: Look.sunset, background: Scene.dawn, motif: Pattern.film),
    const Style(bubbles: Look.nordic, background: Scene.northern, motif: Pattern.cameras),
    const Style(bubbles: Tint.rainbow, background: Scene.dawn, motif: Pattern.paint),
    const Style(bubbles: Tint.peach, background: Scene.northern, motif: Pattern.kitchen),
    const Style(bubbles: Tint.cocoa, background: Scene.dawn, motif: Pattern.tools),
    const Style(bubbles: Tint.sky, background: Scene.northern, motif: Pattern.houses),
    const Style(bubbles: Tint.cherry, background: Scene.dawn, motif: Pattern.stitches),
    const Style(bubbles: Tint.mint, background: Scene.northern, motif: Pattern.ticks),
    const Style(bubbles: Tint.lime, background: Look.forest, motif: Pattern.recycle),
    const Style(bubbles: Tint.royal, background: Scene.blue, motif: Pattern.charts),
    const Style(bubbles: Tint.sunflower, background: Scene.honeycomb, motif: Pattern.brass),
    const Style(bubbles: Tint.cocoa, background: Scene.stripes, motif: Pattern.documents),
    const Style(bubbles: Tint.sky, background: Scene.waves, motif: Pattern.folders),
    const Style(bubbles: Tint.cherry, background: Scene.hearts, motif: Pattern.popcorn),
    const Style(bubbles: Tint.grape, background: Scene.zigzag, motif: Pattern.chat),
    const Style(bubbles: Tint.teal, background: Scene.bubbles, motif: Pattern.servers),
    Style(bubbles: Tint.coral, background: Scene.dawn, motif: Emojis(const ['🌮', '🌶️', '🥑'])),
    Style(bubbles: Tint.royal, background: Scene.stars, motif: Emojis(const ['🚀', '🪐', '👽', '🛰️'])),
    Style(bubbles: Tint.mint, background: Look.forest, motif: Emojis(const ['🦊', '🍄', '🦔', '🌰'])),
    Style(bubbles: Tint.grape, background: Scene.zigzag, motif: Emojis(const ['🦄'])),
  ].indexed) {
    testWidgets('pictures: parts $i', (t) async {
      await fonts(t);
      t.view
        ..physicalSize = const Size(800, 480)
        ..devicePixelRatio = 2;
      addTearDown(t.view.reset);
      Widget half(Brightness b) => Theme(
            data: appTheme(style, b),
            child: Builder(builder: (context) {
              final chat = ChatLook.of(context);
              Widget said(String text, {bool mine = false}) => Align(
                    alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.all(5),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: chat.bubble(mine: mine, last: true),
                      child: Text(text, style: chat.text(chat.ink(mine: mine))),
                    ),
                  );
              return Material(
                color: Theme.of(context).colorScheme.surface,
                child: ChatBackground(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    said('Are we on for Friday?'),
                    said('Yes! Sounds perfect', mine: true),
                    said('You are the best'),
                  ]),
                ),
              );
            }),
          );
      await t.pumpWidget(RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Row(children: [for (final b in Brightness.values.reversed) Expanded(child: half(b))]),
        ),
      ));
      await t.pumpAndSettle();
      await _shoot(t, 'parts-$i');
    }, skip: shots == null);
  }

  testWidgets('games have the colours of the chat, and two sides that differ', (t) async {
    for (final bubbles in <BubbleColours>[...Look.values, ...Tint.values]) {
      for (final b in Brightness.values) {
        await t.pumpWidget(Theme(
          data: appTheme(bubbles is Look ? Style(look: bubbles) : Style(bubbles: bubbles), b),
          child: Builder(builder: (context) {
            final c = games.gameColors(context);
            final where = '$bubbles $b';
            expect(c.mine, hasLength(ChatLook.of(context).mine.length));
            for (final piece in [...c.mine, ...c.theirs]) {
              for (final other in [c.cell, c.rack, if (c.mine.contains(piece)) ...c.theirs]) {
                expect(contrast(piece, other), greaterThan(1.4), reason: where);
              }
            }
            return const SizedBox();
          }),
        ));
      }
    }
  });

  testWidgets('pictures: games', (t) async {
    await fonts(t);
    t.view
      ..physicalSize = const Size(2200, 1840)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Position after(Position p, String moves) => moves.split(' ').fold(p, (p, m) => p.play(m)!);
    Widget card(Look look, Brightness b) => Theme(
          data: appTheme(Style(look: look), b),
          child: Builder(builder: (context) => Material(
                color: Theme.of(context).colorScheme.surface,
                child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  Text(look.title),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    for (final mine in [false, true])
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: ChatLook.of(context).bubble(mine: mine, last: true),
                        child: Text(mine ? 'Mine' : 'Theirs', style: ChatLook.of(context).text(ChatLook.of(context).ink(mine: mine))),
                      ),
                  ]),
                  SizedBox(width: 170, child: games.Board(after(TicTacToe(), '5 1 3 7 4'), still: true)),
                  SizedBox(width: 200, child: games.Board(after(FourInARow(), 'd d c e e c b d f a'), still: true)),
                  SizedBox(width: 200, child: games.Board(after(Chess(), 'e2e4 e7e5 g1f3'), still: true)),
                ]),
              )),
        );
    await t.pumpWidget(RepaintBoundary(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Column(children: [
          for (final b in Brightness.values)
            Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final l in Look.values) Expanded(child: card(l, b))])),
        ]),
      ),
    ));
    await t.pumpAndSettle();
    await _shoot(t, 'game-colours');
  }, skip: shots == null);

  testWidgets('pictures: motifs', (t) async {
    await fonts(t);
    final all = [for (final p in Pattern.values) for (final (i, d) in (drawingsOf(p) ?? const <Path>[]).indexed) (i == 0 ? p.title : '', d)];
    const across = 8, down = 5;
    t.view
      ..physicalSize = const Size(across * 230, down * 230)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (var page = 0; page * across * down < all.length; page++) {
      await t.pumpWidget(RepaintBoundary(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Material(
            color: const Color(0xFFFBF3E4),
            child: Wrap(children: [
              for (final (title, path) in all.skip(page * across * down).take(across * down))
                SizedBox.square(dimension: 230, child: CustomPaint(painter: _Large(path), child: Text(' $title', style: const TextStyle(fontSize: 20)))),
            ]),
          ),
        ),
      ));
      await _shoot(t, 'motifs-$page');
    }
  }, skip: shots == null);

  testWidgets('confetti for a party, once, and reactions pop', (t) async {
    if (shots != null) await fonts(t);
    final link = FakeLink();
    final feed = await open(t, link: link, account: MemoryAccount(signedIn));
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    void say(String id, String inside) =>
        link.receive("<message from='ana@example.net/x' to='me@example.org' type='chat' id='$id'>$inside</message>");
    say('a1', '<body>Are you there?</body>');
    await t.pump();
    await t.tap(find.text('Chats').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    Finder falling() => find.descendant(of: find.byType(Celebration), matching: find.byType(CustomPaint));
    expect(falling(), findsNothing);
    say('a2', '<body>We got the house 🎉</body>');
    await t.pump();
    await t.pump(const Duration(milliseconds: 1200));
    expect(falling(), findsOneWidget);
    if (shots != null) {
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/confetti.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }
    await t.pumpAndSettle();
    expect(falling(), findsNothing);

    await t.enterText(messageOrPerson, 'Wow');
    await t.pump();
    await t.tap(find.byTooltip('Send'));
    await t.pumpAndSettle();
    final id = link.sent.lastWhere((m) => m.firstTag('body')?.innerText() == 'Wow').id!;
    link.listener.onConfirmed(id);
    say('r1', "<reactions id='$id' xmlns='urn:xmpp:reactions:0'><reaction>👍</reaction></reactions>");
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byType(Pop), findsOneWidget);
    expect(t.hasRunningAnimations, isTrue);
    await t.pumpAndSettle();
    await close(t);
  });

  testWidgets('a video is looked over, cut, muted and sent', (t) async {
    if (shots != null) await fonts(t);
    final (link, video) = (FakeLink(), FakeVideo());
    VideoPlayerPlatform.instance = video;
    final folder = Directory.systemTemp.createTempSync();
    addTearDown(() => folder.deleteSync(recursive: true));
    final icon = File('../design/icon/icon-192.png').readAsBytesSync();
    Map<Object?, Object?>? asked;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => folder.path);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('dispatch/video'), (call) async {
      if (call.method == 'frames') return List.filled((call.arguments as Map)['count']! as int, icon);
      asked = call.arguments as Map;
      File(asked!['to']! as String).writeAsBytesSync([1, 2, 3]);
      return true;
    });
    final feed = await open(t, link: link, account: MemoryAccount(signedIn), plain: (_, name) async => File('/nowhere/$name'));
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    link.receive("<message from='ana@example.net/x' to='me@example.org' type='chat' id='a1'><body>Send it!</body></message>");
    await t.pump();
    await t.tap(find.text('Chats').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    final beach = File('${folder.path}/beach.mov')..writeAsBytesSync(List.filled(9, 1));
    // A second one, to swipe to.
    clientOf(t)
      ..attach('ana@example.net', Attachment.video(name: 'beach.mov', video: WaitingVideo(beach, 9), mime: 'video/quicktime'))
      ..attach('ana@example.net', Attachment(name: 'sand.png', bytes: icon, mime: 'image/png'))
      ..lookOver('ana@example.net');
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.text('Add a caption'), findsOneWidget, reason: 'opens by itself');
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Turn the sound off'));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.volume_off), findsOneWidget);

    Future<void> shoot(String name) async {
      if (shots == null) return;
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    final bar = t.getRect(find.byType(TrimBar));
    final finger = await t.startGesture(bar.centerLeft + const Offset(24, 0));
    await finger.moveBy(const Offset(30, 0));
    await finger.moveBy(Offset(bar.width / 3 - 30, 0));
    await t.pump();
    expect(find.byType(VideoPlayer), findsNWidgets(2), reason: 'a preview above the line');
    expect(video.did.where((d) => d.startsWith('seek')), isNotEmpty);
    await shoot('look-trim');
    await finger.up();
    await t.pumpAndSettle();
    expect(find.byType(VideoPlayer), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Add a caption'), 'The beach');
    await t.pumpAndSettle();
    await shoot('look-video');

    await t.tap(find.bySemanticsLabel('sand.png').last);
    await t.pumpAndSettle();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
    expect(find.byTooltip('Crop'), findsOneWidget);
    expect(find.byTooltip('Turn the sound on'), findsNothing);
    await shoot('look-picture');
    Attachment sand() => clientOf(t).attached('ana@example.net').last;
    await t.runAsync(() async {
      await t.tap(find.byTooltip('Rotate'));
      for (var i = 0; i < 100 && identical(sand().bytes, icon); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await t.pumpAndSettle();
    expect((sand().name, listEquals(sand().bytes, icon)), ('sand.png', false), reason: 'turned right there');
    // All buttons fit on a narrow phone.
    final wide = t.view.physicalSize;
    t.view.physicalSize = Size(320 * t.view.devicePixelRatio, wide.height);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(t.getRect(find.byTooltip('Crop')).left, greaterThanOrEqualTo(48));
    t.view.physicalSize = wide;
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Remove sand.png'));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.byTooltip('Send'));
      // Until it is up, also on a busy machine.
      for (var i = 0; i < 200 && clientOf(t).attached('ana@example.net').isNotEmpty; i++) {
        await t.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    });
    await t.pumpAndSettle();
    expect(asked!['mute'], isTrue);
    expect(asked!['start'], greaterThan(10000));
    expect(asked!['end'], 65000);
    expect(link.uploaded.last, endsWith('.mp4'));
    expect(clientOf(t).attached('ana@example.net'), isEmpty);
    expect(beach.existsSync(), isFalse, reason: 'the copy goes once it is sent');
    await close(t);
  });

  testWidgets('an emoji that is held is sent big', (t) async {
    if (shots != null) await fonts(t);
    final link = FakeLink();
    final feed = await open(t, link: link, account: MemoryAccount(signedIn));
    await send(t, feed, board());
    await t.pump();
    link.online();
    await t.pump();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    link.receive("<message from='ana@example.net/x' to='me@example.org' type='chat' id='a1'><body>It is done!</body></message>");
    await t.pump();
    await t.tap(find.text('Chats').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    Iterable<String?> sent() => link.sent.map((m) => m.firstTag('body')?.innerText());
    await t.tap(find.byTooltip('Emoji'));
    await t.pumpAndSettle();
    Future<TestGesture> hold() async {
      final g = await t.startGesture(t.getCenter(find.text('😀')));
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 2000));
      return g;
    }

    // Sliding away cancels.
    var g = await hold();
    expect(find.byType(DrawnEmoji), findsOneWidget);
    await g.moveBy(const Offset(0, -200));
    await t.pump();
    expect(find.byType(DrawnEmoji), findsNothing);
    await g.up();
    await t.pumpAndSettle();
    expect(sent().where((b) => b?.startsWith('😀') ?? false), isEmpty);

    g = await hold();
    // On its way to its place, and then there.
    final flying = find.byType(DrawnEmoji);
    final held = t.getCenter(flying);
    await g.up();
    await t.pump();
    await t.pump();
    expect(t.widget<Visibility>(find.descendant(of: find.byType(BigEmojiView), matching: find.byType(Visibility))).visible, isFalse);
    await t.pump(const Duration(milliseconds: 339));
    final place = t.getCenter(find.byType(BigEmojiView));
    expect((t.getCenter(flying.last) - place).distance, lessThan(3));
    expect((held - place).distance, greaterThan(20));
    await t.pumpAndSettle();
    expect(flying, findsOneWidget);
    expect(sent().last, const BigEmoji('😀', BigEmoji.most).message);
    expect(t.widget<BigEmojiView>(find.byType(BigEmojiView)).emoji.size, BigEmoji.most);
    // It stays open for the next one, and what moves is a picture.
    expect(find.byTooltip('Keyboard'), findsWidgets);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    expect(find.descendant(of: find.byType(BigEmojiView), matching: find.byType(RawImage)), findsOneWidget);
    if (shots != null) {
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/emoji-panel.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }
    await t.tap(find.byType(BigEmojiView));
    await t.pump(const Duration(milliseconds: 100));
    expect(t.hasRunningAnimations, isTrue);
    await t.pumpAndSettle();
    await close(t);
  });

  testWidgets('pictures: alone', (t) async {
    await t.runAsync(() async {
      final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(family)..addFont(File('$fonts/$file').readAsBytes().then(ByteData.sublistView))).load();
      }
    });
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final link = FakeLink();
    Future<void> shoot(String name) async {
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/alone-$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    await open(t, store: MemoryStore(), account: MemoryAccount(), link: link);
    await shoot('start');
    await t.enterText(find.widgetWithText(TextField, 'Address'), 'me@example.org');
    await t.enterText(find.widgetWithText(TextField, 'Password'), 'pw');
    await t.tap(find.text('Sign in'));
    await t.pumpAndSettle();
    link.online();
    await t.pumpAndSettle();
    for (final (address, name, text) in [('ana@example.net', 'Ana', 'Dinner on Friday?'), ('max@example.net', 'Max', 'The tickets are in your mailbox')]) {
      link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': address, 'name': name, 'subscription': 'both'}));
      link.receive("<message from='$address/x' to='me@example.org' type='chat' id='$name'><body>$text</body></message>");
    }
    await shoot('chats');
    await t.tap(find.byTooltip('Settings'));
    await shoot('settings');
    await close(t);
  }, skip: shots == null);

  testWidgets('pictures: options', (t) async {
    await t.runAsync(() async {
      final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(family)..addFont(File('$fonts/$file').readAsBytes().then(ByteData.sublistView))).load();
      }
    });
    const bot = 'images@chat.merlot.family';
    final link = FakeLink()..roster[bot] = {'subscription': 'both', 'name': 'Images'};
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    await t.pumpAndSettle();
    link.online();
    await t.pumpAndSettle();
    final client = ProviderScope.containerOf(t.element(find.byType(PeopleView))).read(chatProvider)!;
    client.store
      ..setPictureMenu(bot, '{"worker":"M4","ready":true,"models":['
          '{"name":"krea","title":"Krea 2 Turbo","makes":["new"],"usual":["new"],"steps":8,"loras":[{"name":"film"},{"name":"grain"},{"name":"watercolor"}]},'
          '{"name":"zimage","title":"Z-Image Turbo","makes":["new"],"usual":[],"steps":9,"loras":[]}]}')
      ..addAll([
        Incoming(chat: bot, mine: true, at: ago(3), id: '1', body: 'A woman in a café, morning light --model krea --lora film:0.8, grain:0.5 --steps 12', secrecy: Secrecy.encrypted),
        Incoming(chat: bot, mine: false, at: ago(2), id: '2', body: 'Done with krea in 41 s, seed 1234', secrecy: Secrecy.encrypted),
      ]);
    client.setPictureOptions(bot, PictureKind.fresh, const PictureOptions(model: 'krea', loras: {'film': 0.8, 'grain': 0.5}, size: (832, 1216)));
    await t.tap(find.text('Images'));
    Future<void> shoot(String name) async {
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/options-$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    await shoot('chat');
    await t.tap(find.byTooltip('Picture options'));
    await shoot('sheet');
    await close(t);
  }, skip: shots == null);

  testWidgets('pictures: grouped', (t) async {
    await t.runAsync(() async {
      final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(family)..addFont(File('$fonts/$file').readAsBytes().then(ByteData.sublistView))).load();
      }
    });
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final link = FakeLink();
    Future<Uint8List> file(String url) async => File('$shots/sample/${Uri.parse(url).pathSegments.last}').readAsBytesSync();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link, files: file);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    addSealed(clientOf(t), 'ana@example.net', [
      'The lights in town', for (var i = 1; i < 4; i++) '$i.png',
      'And the walk after', for (var i = 4; i < 10; i++) '$i.png',
    ]);
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate().toList()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    Future<void> shoot(String name) async {
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/grouped-$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    await shoot('chat');
    await t.tap(find.bySemanticsLabel('Picture 2 of 3'));
    await t.pumpAndSettle();
    await t.runAsync(() => precacheImage(t.widget<Image>(find.byType(Image).last).image, t.element(find.byType(PictureScreen))));
    await shoot('large');
    await close(t);
  }, skip: shots == null);

  testWidgets('pictures: video', (t) async {
    await t.runAsync(() async {
      final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(family)..addFont(File('$fonts/$file').readAsBytes().then(ByteData.sublistView))).load();
      }
    });
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final link = FakeLink();
    VideoPlayerPlatform.instance = FakeVideo();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link,
        plain: (_, name) async => File('/nowhere/$name'),
        sounds: (_) async => Uint8List(1));
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, 'ana@example.net');
    clientOf(t).store.addAll([
      Incoming(chat: 'ana@example.net', mine: false, at: DateTime.now().toUtc().subtract(const Duration(seconds: 9)), id: 'v',
          body: 'aesgcm://f.example.org/v.mp4#k', urls: ['aesgcm://f.example.org/v.mp4#k'], secrecy: Secrecy.encrypted),
    ]);
    clientOf(t).write('ana@example.net', '');
    await t.pumpAndSettle();
    Future<void> shoot(String name) async {
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/video-$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Attach'));
    await shoot('menu');
    await t.tapAt(const Offset(300, 100));
    await t.pumpAndSettle();
    await t.tap(find.byType(VideoTile));
    await shoot('play');
    await t.pump(const Duration(milliseconds: 500));
    await shoot('play');
    await close(t);
  }, skip: shots == null);

  testWidgets('pictures: voice', (t) async {
    await t.runAsync(() async {
      final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(family)..addFont(File('$fonts/$file').readAsBytes().then(ByteData.sublistView))).load();
      }
    });
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final (link, player) = (FakeLink(), FakePlayer());
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link,
        recorder: FakeRecorder(), player: player, sounds: (_) async => Uint8List(1));
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, 'ana@example.net');
    await t.pumpAndSettle();
    Future<void> shoot(String name) async {
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/voice-$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    clientOf(t).store.addAll([
      for (final (i, n) in ['one', 'two'].indexed)
        Incoming(chat: 'ana@example.net', mine: i == 1, at: DateTime.now().toUtc().subtract(Duration(seconds: 9 - i)), id: 'v$n',
            body: 'aesgcm://f.example.org/$n.m4a#k', urls: ['aesgcm://f.example.org/$n.m4a#k'], secrecy: Secrecy.encrypted),
    ]);
    clientOf(t).write('ana@example.net', '');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Play').first);
    await t.pump();
    await t.pump();
    player.long.add(const Duration(seconds: 23));
    player.at.add(const Duration(seconds: 9));
    await t.pump();
    await shoot('play');
    await t.tap(find.byTooltip('Record a voice message'));
    await t.pump();
    await t.pump();
    await shoot('record');
    await close(t);
  }, skip: shots == null);

  testWidgets('pictures: live', (t) async {
    await t.runAsync(() async {
      final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(family)..addFont(File('$fonts/$file').readAsBytes().then(ByteData.sublistView))).load();
      }
    });
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link,
        locator: () async => const Place(48.10713, 7.123456, within: 15));
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, 'ana@example.net');
    await t.pumpAndSettle();
    Future<void> shoot(String name) async {
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/live-$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Attach'));
    await t.pumpAndSettle();
    await t.tap(find.text('Location'));
    await t.pumpAndSettle();
    await t.tap(find.text('Share live location'));
    await shoot('ask');
    await t.tapAt(const Offset(200, 100));
    await t.pumpAndSettle();
    if (find.text('Cancel').evaluate().isNotEmpty) await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    final until = DateTime.now().add(const Duration(minutes: 50));
    addSealed(clientOf(t), 'ana@example.net', ['On my way home, bags are heavy!',
        const Place(48.1123, 7.1254, within: 8).live(until: until, seen: DateTime.now()).message]);
    await t.pumpAndSettle();
    await t.tap(find.text('How far away?'));
    await shoot('theirs');
    await close(t);
  }, skip: shots == null);

  testWidgets('pictures: location', (t) async {
    await t.runAsync(() async {
      final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(family)..addFont(File('$fonts/$file').readAsBytes().then(ByteData.sublistView))).load();
      }
    });
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link,
        locator: () async => const Place(48.10713, 7.123456, within: 15));
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, 'ana@example.net');
    await t.pumpAndSettle();
    Future<void> shoot(String name) async {
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/loc-$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Attach'));
    await shoot('menu');
    await t.tap(find.text('Location'));
    await shoot('ask');
    await t.tap(find.text('Cancel'));
    addSealed(clientOf(t), 'ana@example.net', ['Where are you?', 'I am here:', 'geo:48.107130,7.123456;u=15']);
    await shoot('sent');
    await close(t);
  }, skip: shots == null);

  testWidgets('pictures: search', (t) async {
    await t.runAsync(() async {
      final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(family)..addFont(File('$fonts/$file').readAsBytes().then(ByteData.sublistView))).load();
      }
    });
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link,
        locator: () async => const Place(48.10713, 7.123456, within: 15));
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'max@example.net', 'name': 'Max', 'subscription': 'both'}));
    addSealed(clientOf(t), 'max@example.net', ['The train tickets are in your mailbox']);
    addSealed(clientOf(t), 'ana@example.net', ['Which train do you take?', 'The one at ten.\nThe next train is at noon, and that *train* is always full.', 'See you there!']);
    final client = clientOf(t);
    final ids = [for (final m in client.store.messages('ana@example.net')) m.id];
    client.store.addAll([
      Incoming(chat: 'ana@example.net', mine: false, at: DateTime.utc(2026), reactsTo: ids[0], reactions: ['👍', '🎉']),
      Incoming(chat: 'ana@example.net', mine: false, at: DateTime.utc(2026), reactsTo: ids[1], reactions: ['❤️']),
    ]);
    client.react('ana@example.net', ids[0], '👍');
    Future<void> shoot(String name) async {
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/search-$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'train');
    await shoot('list');
    await t.enterText(find.byType(TextField), '');
    await t.pumpAndSettle();
    await t.tap(find.text('Ana'));
    await shoot('reactions');
    await t.tap(find.text('👍').last);
    await shoot('who');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Search'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Search in this chat'), 'train');
    await t.pumpAndSettle(const Duration(milliseconds: 300));
    await shoot('chat');
    await close(t);
  }, skip: shots == null);

  testWidgets('pictures: edit', (t) async {
    await t.runAsync(() async {
      final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(family)..addFont(File('$fonts/$file').readAsBytes().then(ByteData.sublistView))).load();
      }
    });
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link,
        locator: () async => const Place(48.10713, 7.123456, within: 15));
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, 'ana@example.net');
    await t.pumpAndSettle();
    Future<void> shoot(String name) async {
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/edit-$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    await t.tap(find.text('Ana'));
    await t.pumpAndSettle();
    await t.longPress(find.byType(PressArea).at(1));
    await shoot('menu');
    await t.tap(find.text('Edit'));
    await t.pumpAndSettle();
    await shoot('edit');
    await t.tap(find.byTooltip('Cancel edit'));
    await t.pumpAndSettle();
    await t.longPress(find.byType(PressArea).at(1));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete'));
    await shoot('delete');
    await close(t);
  }, skip: shots == null);

  testWidgets('pictures: encryption', (t) async {
    await t.runAsync(() async {
      final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
      for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
        await (FontLoader(family)..addFont(File('$fonts/$file').readAsBytes().then(ByteData.sublistView))).load();
      }
    });
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
    final link = FakeLink();
    await open(t, store: MemoryStore(), account: MemoryAccount(signedIn), link: link);
    link.online();
    await t.pumpAndSettle();
    link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': 'ana@example.net', 'name': 'Ana', 'subscription': 'both'}));
    encryptedChat(clientOf(t), link, 'ana@example.net');
    clientOf(t).store.keys.setListed(signedIn.address, [94, 200, 17, 133]);
    await t.pumpAndSettle();
    Future<void> shoot(String name) async {
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/enc-$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
    }

    clientOf(t).store.keys.setListed('ana@example.net', [10, 171, 7]);
    await t.tap(find.text('Ana'));
    await shoot('added');
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Encryption'));
    await shoot('person');
    await t.tap(find.text('Devices and security codes'));
    await shoot('codes');
    await t.tap(find.byType(Switch).at(1));
    await shoot('off');
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await settings(t, 'Privacy');
    await t.tap(find.text('Your devices'));
    await shoot('mine');
    await close(t);
  }, skip: shots == null);
}
