/// Makes the pictures for the stores, out of the real app: for each kind of
/// device and each language of the app, in the sizes that the stores want.
///
///     STORE=<folder> EMOJI=<a colour .ttf> flutter test --dart-define='EMOJI_FONT=Noto Color Emoji' test/store/store_shots.dart
///
/// ONLY=iphone,mac makes some of them, and SPEAK=en only one language. It isn't
/// called _test, so that it doesn't run with the tests.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:client/chat/client.dart';
import 'package:client/games/brawl.dart' show Fighter, Contest;
import 'package:client/games/game.dart';
import 'package:client/games/invite.dart';
import 'package:client/omemo/keys.dart';
import 'package:client/ui/brawl/brawl_screen.dart';
import 'package:client/ui/brawl/character.dart';
import 'package:client/ui/brawl/painter.dart' show brawlColors;
import 'package:client/ui/fast/nicknames.dart';
import 'package:client/ui/fast/start_screen.dart';
import 'package:client/ui/looks.dart' show Style;
import 'package:client/ui/theme.dart';
import 'package:client/voice/voice.dart' show stickerEnd;
import 'package:client/words/tr.dart';
import 'package:client/xmpp/message.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libsignal_protocol_dart/libsignal_protocol_dart.dart' show IdentityKey, SignalProtocolAddress;
import 'package:moxxmpp/moxxmpp.dart' show XMLNode;

import '../fake_link.dart';
import '../room_test.dart' show frames;
import '../ui_test.dart' as app;
import 'said.dart';

/// What a store wants, and what the device in the picture is like.
enum Device {
  iphone(TargetPlatform.iOS, Size(1206, 2622), Size(402, 874), EdgeInsets.only(top: 59, bottom: 30)),
  ipad(TargetPlatform.iOS, Size(2064, 2752), Size(834, 1112), EdgeInsets.only(top: 24, bottom: 18)),
  mac(TargetPlatform.macOS, Size(2880, 1800), Size(1080, 640), EdgeInsets.zero),
  android(TargetPlatform.android, Size(1080, 1920), Size(400, 800), EdgeInsets.only(top: 34, bottom: 18)),
  tablet(TargetPlatform.android, Size(1440, 2560), Size(800, 1200), EdgeInsets.only(top: 28, bottom: 18));

  const Device(this.system, this.store, this.screen, this.edges);
  final TargetPlatform system;
  final Size store, screen;
  final EdgeInsets edges;
  bool get wide => store.width > store.height;
}

const _friends = {'Mia': Fighter.twinkle, 'Jonas': Fighter.brick, 'Lea': Fighter.hoop, 'Tom': Fighter.plank, 'Nina': Fighter.dot, 'Paul': Fighter.blob, 'Emma': Fighter.whirl};
const _crew = 'crew@groups.example.org';
String _address(String name) => '${name.toLowerCase()}@example.net';

final _out = Platform.environment['STORE'];
Set<String>? _asked(String name) => Platform.environment[name]?.split(',').toSet();

Future<ui.Image> _drawn(Size size, void Function(Canvas) draw) async {
  final to = ui.PictureRecorder();
  draw(Canvas(to));
  return to.endRecording().toImage(size.width.round(), size.height.round());
}

Future<Uint8List> _png(ui.Image image) async => (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();

/// Somebody's picture, or a sticker without a [back].
Future<Uint8List> _portrait(Fighter who, {Color? back, Pose pose = const Pose()}) async => _png(await _drawn(const Size(256, 256), (canvas) {
      if (back != null) canvas.drawRect(const Rect.fromLTWH(0, 0, 256, 256), Paint()..color = back);
      canvas
        ..translate(122, 142)
        ..scale(who == Fighter.plank ? 1.35 : 1.7);
      paintCharacter(canvas, who, brawlColors[who.index % brawlColors.length], pose);
    }));

void main() {
  if (_out == null) {
    test('the pictures for the stores', () {}, skip: 'STORE says where to');
    return;
  }
  for (final device in Device.values.where((d) => _asked('ONLY')?.contains(d.name) ?? true)) {
    for (final speaks in said.keys.where((l) => _asked('SPEAK')?.contains(l.code) ?? true)) {
      testWidgets('${device.name} ${speaks.code}', (t) async {
        debugDefaultTargetPlatformOverride = device.system;
        debugDisableShadows = false;
        language = speaks;
        t.platformDispatcher.alwaysUse24HourFormatTestValue = speaks != Language.english;
        addTearDown(t.platformDispatcher.clearAlwaysUse24HourTestValue);
        try {
          await _Shoot(t, device, said[speaks]!).all();
        } finally {
          debugDefaultTargetPlatformOverride = null;
          debugDisableShadows = true;
          language = null;
        }
      }, timeout: const Timeout(Duration(minutes: 3)));
    }
  }
}

class _Shoot {
  _Shoot(this.t, this.device, this.say);
  final WidgetTester t;
  final Device device;
  final Said say;
  int _made = 0;
  ui.Image? _dark;
  final _faces = <String, Uint8List>{}, _stickers = <String, Uint8List>{};

  Future<void> all() async {
    await app.fonts(t);
    await t.runAsync(() async {
      for (final MapEntry(key: name, value: who) in _friends.entries) {
        _faces[name] = await _portrait(who, back: HSLColor.fromAHSL(1, (who.index * 47 + 160) % 360, 0.55, 0.78).toColor(), pose: const Pose(lead: Offset(0.1, -0.5)));
      }
      _stickers['happy'] = await _portrait(Fighter.twinkle, pose: const Pose(lead: Offset(0.1, -1.4), other: Offset(-0.1, -1.6), mood: Mood.wild));
    });
    final list = await _chats('light', open: null), chat = await _chats('light', open: _address('Mia')), group = await _chats('dark', open: _crew);
    final games = [await _fight(), await _fast(FastKind.football, 'Spike', 330), await _fast(FastKind.kitchen, 'Twinkle', 200)];
    _dark = group;
    await _poster(say.together, [if (device.wide) chat else list], const [Color(0xff5b6cff), Color(0xffa06bff)]);
    if (!device.wide) await _poster(say.safe, [chat], const [Color(0xff12a594), Color(0xff3b82f6)]);
    await _poster(say.play, device.wide ? [games.first] : games, const [Color(0xffff7a59), Color(0xffffb03a)]);
    if (device.wide) await _poster(say.football, [games[1]], const [Color(0xff2f9e5b), Color(0xff9ccc3c)]);
    await _poster(say.yours, [group], const [Color(0xff2b2350), Color(0xff8a3ffc)]);
    if (device == Device.android) await _banner();
  }

  Future<ui.Image> _shoot() async {
    final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
    return (await t.runAsync(() => box.toImage(pixelRatio: 3)))!;
  }

  void _screen(Size size, EdgeInsets edges) {
    final e = FakeViewPadding(left: edges.left * 2, top: edges.top * 2, right: edges.right * 2, bottom: edges.bottom * 2);
    t.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2
      ..padding = e
      ..viewPadding = e;
  }

  Future<void> _settle() async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 300));
    }
  }

  /// The list of chats, or one of them.
  Future<ui.Image> _chats(String mode, {required String? open}) async {
    final link = FakeLink()
      ..devices.addAll({for (final f in _friends.keys) _address(f): [10]})
      ..rooms = {_crew: (name: say.crew, members: {'me@example.org': 'owner', for (final f in _friends.keys) _address(f): 'member'})}
      ..pictures.addAll({for (final f in _faces.entries) _address(f.key): base64Encode(f.value)});
    await app.open(t, store: app.MemoryStore(), account: app.MemoryAccount(app.signedIn), link: link, size: device.screen, files: (url) async => _stickers['happy']!, kept: {
      'look_mode': mode,
      'look_chats': jsonEncode({_address('Mia'): {'look': 'candy', 'background': 'hearts'}, _crew: {'look': 'aurora', 'background': 'stars'}, _address('Tom'): {'look': 'forest', 'background': 'trees'}}),
    });
    _screen(device.screen, device.edges);
    link.online();
    await t.pumpAndSettle();
    for (final f in _friends.keys) {
      link.listener.onContact(XMLNode(tag: 'item', attributes: {'jid': _address(f), 'name': f, 'subscription': 'both'}));
    }
    await t.pumpAndSettle();
    final client = app.clientOf(t);
    client.store.keys.create(NewKeys.make());
    for (final f in _friends.keys) {
      client.store.keys
        ..setListed(_address(f), [10])
        ..saveIdentity(SignalProtocolAddress(_address(f), 10), IdentityKey.fromBytes(Uint8List.fromList([5, ...List.filled(32, 10)]), 0));
    }
    client.store.keys.commit();
    _fill(client);
    await _settle();
    if (open != null) {
      await t.tap(find.text(open == _crew ? say.crew : 'Mia').first);
      await _settle();
    }
    final image = await _shoot();
    await app.close(t);
    return image;
  }

  void _fill(ChatClient client) {
    var n = 0;
    final now = DateTime.now().toUtc();
    void tell(String chat, List<Line> lines, int last, {bool group = false}) => client.store.addAll([
          for (final (i, line) in lines.indexed)
            Incoming(
              chat: chat,
              mine: line.from == null,
              sender: group && line.from != null ? _address(line.from!) : null,
              at: now.subtract(Duration(minutes: last + (lines.length - i) * 2)),
              id: 's${n++}',
              body: line.text == ':sticker:' ? 'aesgcm://f.example.org/happy$stickerEnd#k' : line.text,
              urls: [if (line.text == ':sticker:') 'aesgcm://f.example.org/happy$stickerEnd#k'],
              secrecy: Secrecy.encrypted,
            ),
        ]);
    tell(_address('Tom'), say.tom, 190);
    tell(_address('Lea'), say.lea, 64);
    tell(_address('Jonas'), say.jonas, 25);
    tell(_address('Nina'), say.nina, 260);
    tell(_address('Paul'), say.paul, 330);
    tell(_address('Emma'), say.emma, 410);
    tell(_address('Mia'), say.mia, 2);
    // A game in the middle of the group's talk.
    const kind = GameKind.fourInARow;
    final moves = ['d', 'e', 'd', 'c', 'e', 'd', 'c', 'b', 'c', 'f'];
    tell(_crew, say.group.take(2).toList(), 40, group: true);
    tell(_crew, [
      (from: null, text: const GameMessage(kind: kind, id: 'g1').text()),
      for (final (i, m) in moves.indexed) (from: i.isEven ? 'Lea' : null, text: GameMessage(kind: kind, id: 'g1', move: i + 1, play: m).text()),
    ], 12, group: true);
    tell(_crew, say.group.skip(2).toList(), 4, group: true);
    for (final chat in [..._friends.keys.map(_address), _crew]) {
      client.write(chat, ''); // shows it
    }
  }

  Size get _lying => switch (device) { Device.mac => const Size(1080, 640), Device.ipad || Device.tablet => const Size(960, 600), _ => const Size(844, 390) };

  Future<ui.Image> _fight() async {
    _screen(_lying, EdgeInsets.zero);
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(theme: appTheme(const Style(), Brightness.light), debugShowCheckedModeBanner: false, home: BrawlFight(
      key: UniqueKey(), contest: Contest.fight, fighters: const [Fighter.spike, Fighter.brick, Fighter.twinkle, Fighter.plank], skill: 2, seed: 8, best: null, onBest: (_) {}, onShare: null, onAgain: () {}, onEnd: () {},
    ))));
    await frames(t, 250);
    final image = await _shoot();
    await t.pumpWidget(const SizedBox());
    return image;
  }

  Future<ui.Image> _fast(FastKind kind, String who, int until) async {
    final link = FakeLink();
    await app.open(t, store: app.MemoryStore(), account: app.MemoryAccount(app.signedIn), link: link, size: _lying);
    _screen(_lying, EdgeInsets.zero);
    link.online();
    await t.pumpAndSettle();
    final client = app.clientOf(t);
    favourite.value = Fighter.values.firstWhere((f) => f.title == who);
    await t.pumpWidget(RepaintBoundary(child: MaterialApp(theme: appTheme(const Style(), Brightness.light), debugShowCheckedModeBanner: false, home: StartScreen(kind, client: client, chat: client.account, seed: 1))));
    await t.pumpAndSettle();
    // Not all of the games ask everything.
    for (final step in [tr('Next'), tr('Alone'), tr('Go!')]) {
      if (find.text(step).evaluate().isEmpty) continue;
      await t.tap(find.text(step));
      await t.pumpAndSettle();
    }
    await frames(t, 95 + until);
    final image = await _shoot();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 40));
    return image;
  }

  /// The words above, the devices below.
  Future<void> _poster((String, String) words, List<ui.Image> screens, List<Color> colors) async {
    final w = device.store.width, h = device.store.height, unit = device.wide ? h / 1.35 : w;
    await _save('${++_made}', device.store, Container(
      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors)),
      padding: EdgeInsets.fromLTRB(w * 0.06, h * 0.045, w * 0.06, h * 0.035),
      child: Column(children: [
        FittedBox(fit: BoxFit.scaleDown, child: Text(words.$1, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Nunito', fontSize: unit * 0.088, height: 1.1, fontWeight: FontWeight.w900, color: Colors.white, decoration: TextDecoration.none))),
        SizedBox(height: unit * 0.018),
        Text(words.$2, textAlign: TextAlign.center, style: TextStyle(fontFamily: 'Nunito', fontSize: unit * 0.041, height: 1.25, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.92), decoration: TextDecoration.none)),
        SizedBox(height: unit * 0.04),
        for (final s in screens)
          Expanded(child: Padding(
            padding: EdgeInsets.only(bottom: s == screens.last ? 0 : unit * 0.03),
            child: Center(child: AspectRatio(aspectRatio: s.width / s.height, child: _framed(s, unit))),
          )),
      ]),
    ));
  }

  Widget _framed(ui.Image screen, double unit) {
    final round = switch (device) { Device.iphone => 0.075, Device.android => 0.055, Device.mac => 0.016, _ => 0.03 } * unit * (screen.width > screen.height && !device.wide ? 0.6 : 1);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(round),
        border: Border.all(color: const Color(0xff16161d), width: unit * (device.wide ? 0.004 : 0.012), strokeAlign: BorderSide.strokeAlignOutside),
        boxShadow: [BoxShadow(color: Colors.black38, blurRadius: unit * 0.05, offset: Offset(0, unit * 0.02))],
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(round), child: CustomPaint(foregroundPainter: _Status(device, dark: screen == _dark, lies: screen.width > screen.height), child: RawImage(image: screen, fit: BoxFit.fill, filterQuality: FilterQuality.high))),
    );
  }

  /// The wide picture at the top of Google's page.
  Future<void> _banner() => _save('banner', const Size(1024, 500), CustomPaint(painter: _Everybody(say.together.$1), size: Size.infinite));

  Future<void> _save(String name, Size size, Widget child) async {
    _screen(size / 2, EdgeInsets.zero);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(RepaintBoundary(child: Directionality(textDirection: TextDirection.ltr, child: child)));
    await t.pump();
    final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
    await t.runAsync(() async {
      final image = await box.toImage();
      expect((image.width, image.height), (size.width.round(), size.height.round()));
      final to = File('$_out/${language.code}/${device.name}/$name.png');
      await to.parent.create(recursive: true);
      await to.writeAsBytes(await _png(image));
    });
    expect(t.takeException(), null);
  }
}

/// The top of a phone: the time, and that all is well.
class _Status extends CustomPainter {
  _Status(this.device, {required this.dark, required this.lies});
  final Device device;
  final bool dark, lies;

  @override
  void paint(Canvas canvas, Size size) {
    if (device.wide || lies) return;
    final one = size.width / device.screen.width, ink = Paint()..color = dark ? Colors.white : const Color(0xff16161d), high = device.edges.top;
    canvas.scale(one);
    final w = device.screen.width, y = device == Device.iphone ? 34.0 : high / 2, edge = device == Device.iphone ? 34.0 : 20.0;
    if (device == Device.iphone) canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w / 2, 30), width: 118, height: 34), const Radius.circular(17)), Paint()..color = Colors.black);
    final time = TextPainter(text: TextSpan(text: '9:41', style: TextStyle(fontFamily: 'Roboto', fontSize: device == Device.iphone ? 17 : 13, fontWeight: FontWeight.w700, color: ink.color)), textDirection: TextDirection.ltr)..layout();
    time.paint(canvas, Offset(edge, y - time.height / 2));
    final right = w - edge;
    canvas
      ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(right - 12, y), width: 24, height: 12), const Radius.circular(3.5)), Paint()..color = ink.color..style = PaintingStyle.stroke..strokeWidth = 1.3)
      ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(right - 12, y), width: 20, height: 8), const Radius.circular(2)), ink);
    for (var i = 0; i < 4; i++) {
      canvas.drawRRect(RRect.fromLTRBR(right - 52 + i * 5, y + 5 - (i + 1) * 2.7, right - 48.6 + i * 5, y + 5, const Radius.circular(1)), ink);
    }
  }

  @override
  bool shouldRepaint(_Status old) => true;
}

class _Everybody extends CustomPainter {
  _Everybody(this.words);
  final String words;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..shader = const LinearGradient(colors: [Color(0xff5b6cff), Color(0xffa06bff)]).createShader(Offset.zero & size));
    void write(String text, double y, double big, FontWeight weight) {
      final p = TextPainter(text: TextSpan(text: text, style: TextStyle(fontFamily: 'Nunito', fontSize: big, fontWeight: weight, color: Colors.white)), textDirection: TextDirection.ltr)..layout();
      p.paint(canvas, Offset((size.width - p.width) / 2, y));
    }

    write('Dispatch', 58, 92, FontWeight.w900);
    write(words, 172, 34, FontWeight.w700);
    final room = (size.width - 60) / Fighter.values.length, big = room / 100;
    for (final f in Fighter.values) {
      canvas
        ..save()
        ..translate(24 + room * (f.index + 0.5), 440 - f.foot * big)
        ..scale(big);
      paintCharacter(canvas, f, brawlColors[f.index % brawlColors.length], f.index.isEven ? const Pose() : const Pose(lead: Offset(0.1, -1.2), mood: Mood.wild), time: f.index * 9);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Everybody old) => true;
}
