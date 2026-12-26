import 'package:client/api/board_client.dart';
import 'package:client/chat/state.dart';
import 'package:client/state.dart';
import 'package:client/xmpp/link.dart' show ChatAccount;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const me = ChatAccount(address: 'me@x', password: 'a'), work = ChatAccount(address: 'work@x', password: 'b');
  Future<List<(String, String)>> kept() async => [for (final a in await DeviceAccountStore().load()) (a.address, a.password)];
  ServerConfig board(String host) => ServerConfig(url: Uri.parse('https://$host'), token: host);

  test('the account of an earlier version stays signed in, and others join it', () async {
    SharedPreferences.setMockInitialValues({'chat_address': 'me@x'});
    FlutterSecureStorage.setMockInitialValues({'chat_password': 'a'});
    final store = DeviceAccountStore();
    expect(await kept(), [('me@x', 'a')]);
    await store.save([work, me]);
    expect(await kept(), [('work@x', 'b'), ('me@x', 'a')]);
    await store.save([me, work]);
    expect(await kept(), [('me@x', 'a'), ('work@x', 'b')]);
    // One leaves, with its password.
    await store.save([work]);
    expect(await kept(), [('work@x', 'b')]);
    expect(await const FlutterSecureStorage().readAll(), {'chat_password:work@x': 'b'});
    await store.save([]);
    expect(await kept(), isEmpty);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
  });

  test('the board of an earlier version belongs to the account that is there', () async {
    SharedPreferences.setMockInitialValues({'server_url': 'https://one.example'});
    FlutterSecureStorage.setMockInitialValues({'server_token': 'one.example'});
    final store = DeviceConfigStore();
    Future<String?> of(String? account) async => (await store.load(account))?.url.host;
    expect(await of('me@x'), 'one.example');
    expect(await of('work@x'), isNull);
    await store.save('work@x', board('two.example'));
    expect((await of('me@x'), await of('work@x')), ('one.example', 'two.example'));
    // Without any account it is there for the next one to come.
    expect(await of(null), 'one.example');
    expect(await of('new@x'), 'one.example');
  });
}
