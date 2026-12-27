import 'package:client/chat/state.dart';
import 'package:client/games/game.dart';
import 'package:client/usage/usage.dart';
import 'package:client/xmpp/link.dart' show ChatAccount;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts implements AccountStore {
  @override
  Future<List<ChatAccount>> load() async => const [ChatAccount(address: 'ana@example.org', password: ''), ChatAccount(address: 'ben@example.org', password: '')];
  @override
  Future<void> save(List<ChatAccount> all) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<Map<String, Object>> sent;
  var works = true;

  Future<ProviderContainer> open() async {
    final c = ProviderContainer(overrides: [
      accountStoreProvider.overrideWithValue(_Accounts()),
      usageSenderProvider.overrideWithValue((report) async {
        if (works) sent.add(report);
        return works;
      }),
    ]);
    addTearDown(c.dispose);
    c.listen(usageProvider, (_, _) {});
    await pumpEventQueue();
    return c;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(appName: 'Dispatch', packageName: 'x', version: '0.78.0', buildNumber: '1', buildSignature: '');
    sent = [];
    works = true;
  });

  final now = DateTime.now();
  DateTime days(double n) => now.add(Duration(minutes: (n * 24 * 60).round()));

  test('sends the numbers once a day, and nothing else', () async {
    final c = await open(), usage = c.read(usageProvider.notifier);
    used(Feature.sticker);
    used(Feature.sticker);
    usedGame(GameKind.chess, finished: false);
    // Not on the first day.
    await usage.send(now: days(0.9));
    expect(sent, isEmpty);
    await usage.send(now: days(1.1));
    expect(sent.single.keys, ['system', 'language', 'version', 'counts', 'servers']);
    // A code for the chat server, once, and not its name.
    expect(sent.single['servers'], ['bfab']);
    expect(sent.single['counts'], {'sticker': 2, 'game_chess_started': 1});
    used(Feature.poll);
    await usage.send(now: days(1.5));
    expect(sent, hasLength(1));
    await usage.send(now: days(2.2));
    expect(sent.last['counts'], {'poll': 1});
  });

  test('keeps count over a restart and when it can\'t be sent', () async {
    var c = await open();
    used(Feature.gif);
    works = false;
    await c.read(usageProvider.notifier).send(now: days(2));
    await pumpEventQueue();
    c.dispose();
    // Nobody counts now.
    used(Feature.gif);
    c = await open();
    works = true;
    used(Feature.gif);
    await c.read(usageProvider.notifier).send(now: days(3));
    expect(sent.single['counts'], {'gif': 2});
  });

  test('turned off it counts and sends nothing, also from before', () async {
    var c = await open();
    used(Feature.call);
    await c.read(usageProvider.notifier).set(false);
    used(Feature.call);
    await c.read(usageProvider.notifier).send(now: days(5));
    await pumpEventQueue();
    c.dispose();
    c = await open();
    expect(c.read(usageProvider), false);
    used(Feature.call);
    await c.read(usageProvider.notifier).send(now: days(9));
    expect(sent, isEmpty);
    await c.read(usageProvider.notifier).set(true);
    used(Feature.star);
    await c.read(usageProvider.notifier).send(now: days(10));
    expect(sent.single['counts'], {'star': 1});
  });
}
