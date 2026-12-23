import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:client/api/board_client.dart';
import 'package:client/api/models.dart';
import 'package:client/main.dart';
import 'package:client/state.dart';
import 'package:client/ui/board_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryStore implements ConfigStore {
  MemoryStore([this.config]);
  ServerConfig? config;
  @override
  Future<ServerConfig?> load() async => config;
  @override
  Future<void> save(ServerConfig c) async => config = c;
}

DateTime ago(int minutes) => DateTime.now().toUtc().subtract(Duration(minutes: minutes));

Board board({Source sessions = const Source(), Source alerts = const Source(), List<Alert>? firing}) => Board(
      now: DateTime.now().toUtc(),
      sessionsSource: sessions.pending ? Source(at: ago(0)) : sessions,
      alertsSource: alerts.pending ? Source(at: ago(0)) : alerts,
      usage: '🤖 Claude: 5h 5% (resets 1h59m) · 7d 3% (resets 6d7h)',
      sessions: [
        Session(name: 'general', title: 'General', state: SessionState.idle, since: ago(3), wrapupAt: ago(-42),
            status: 'Started the new project. Its session is open in its own chat.'),
        Session(name: 'getchops', title: 'Get Chops', state: SessionState.idle, since: ago(38), wrapupAt: ago(-7),
            status: 'Release 0.9.0 is on TestFlight.'),
        Session(name: 'home', title: 'Home', state: SessionState.busy, since: ago(12),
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

Future<StreamController<Board>> open(WidgetTester t, {Size size = const Size(390, 844), MemoryStore? store}) async {
  t.view
    ..physicalSize = size * 2
    ..devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final feed = StreamController<Board>.broadcast();
  await t.pumpWidget(ProviderScope(
    overrides: [
      configStoreProvider.overrideWithValue(store ?? MemoryStore(config)),
      boardConnectorProvider.overrideWithValue((_) => feed.stream),
    ],
    child: const RepaintBoundary(child: ClientApp()),
  ));
  await t.pump();
  await t.pump();
  return feed;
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

void main() {
  testWidgets('general is first and larger, then the others, then offline', (t) async {
    final feed = await open(t);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await send(t, feed, board());
    double top(String s) => t.getTopLeft(find.text(s)).dy;
    expect(top('General'), lessThan(top('Get Chops')));
    expect(top('Get Chops'), lessThan(top('Home')));
    final large = t.getSize(find.ancestor(of: find.text('General'), matching: find.byType(SessionCard)));
    final small = t.getSize(find.ancestor(of: find.text('Get Chops'), matching: find.byType(SessionCard)));
    expect(large.height, greaterThan(small.height));
    expect(find.text('Packs up in 41 min'), findsOneWidget);
    expect(find.text('Busy for 12 min'), findsOneWidget);
    expect(find.text('Background work for 2 min'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Cooking'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('3 d'), findsOneWidget);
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
    await t.tap(find.text('PodCrashLooping'));
    await t.pumpAndSettle();
    expect(find.text('Check the logs of the previous run.'), findsOneWidget);
    await send(t, feed, board(firing: []));
    expect(find.text('Nothing is firing.'), findsOneWidget);
    await close(t);
  });

  testWidgets('never says nothing is firing when the alerts could not be read', (t) async {
    final feed = await open(t);
    await send(t, feed, board(firing: [], alerts: Source(at: ago(9), error: 'Can\'t reach Alertmanager')));
    await t.tap(find.text('Alerts'));
    await t.pumpAndSettle();
    expect(find.text('Can\'t reach Alertmanager. This is from 9 min ago.'), findsOneWidget);
    expect(find.text('Nothing is firing.'), findsNothing);
    await close(t);
  });

  testWidgets('a lost connection says so, keeps the board and comes back', (t) async {
    final feed = await open(t);
    await send(t, feed, board());
    feed.addError(const ServerFailure('gone'));
    await t.pump();
    await t.pump();
    expect(find.textContaining('Not connected. This is from'), findsOneWidget);
    expect(find.text('General'), findsOneWidget);
    await t.pump(const Duration(seconds: 2)); // the first retry
    await send(t, feed, board());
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
    expect(find.text('The server refused this token.'), findsOneWidget);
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

  testWidgets('large text fits', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final feed = await open(t, size: const Size(320, 640));
    await send(t, feed, board());
    expect(t.takeException(), isNull);
    await close(t);
  });

  // Pictures to look at: SHOTS=<folder> flutter test --name pictures
  final shots = Platform.environment['SHOTS'];
  for (final (name, size, dark, tab) in [
    ('phone', const Size(390, 844), true, 0),
    ('phone-alerts', const Size(390, 844), true, 1),
    ('phone-light', const Size(390, 844), false, 0),
    ('mac', const Size(1200, 760), true, 0),
  ]) {
    testWidgets('pictures: $name', (t) async {
      await t.runAsync(() async {
        final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
        final roboto = FontLoader('Roboto');
        for (final w in ['Regular', 'Medium']) {
          roboto.addFont(File('$fonts/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView));
        }
        await roboto.load();
        await (FontLoader('MaterialIcons')
              ..addFont(File('$fonts/MaterialIcons-Regular.otf').readAsBytes().then(ByteData.sublistView)))
            .load();
      });
      t.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      debugDisableShadows = false;
      final feed = await open(t, size: size);
      await send(t, feed, board());
      if (tab == 1) await t.tap(find.text('Alerts'));
      await t.pumpAndSettle();
      final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      await t.runAsync(() async {
        final png = await (await box.toImage(pixelRatio: 2)).toByteData(format: ui.ImageByteFormat.png);
        await File('$shots/$name.png').writeAsBytes(png!.buffer.asUint8List());
      });
      debugDisableShadows = true;
      await close(t);
    }, skip: shots == null);
  }
}
