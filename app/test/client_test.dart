import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:client/api/board_client.dart';
import 'package:client/api/models.dart';
import 'package:client/state.dart';
import 'package:client/ui/words.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('server address', () {
    String? parse(String s) => ServerConfig.parseUrl(s)?.toString();
    expect(parse(' board.example.org/ '), 'https://board.example.org');
    expect(parse('https://example.org/board/'), 'https://example.org/board');
    expect(parse('http://localhost:8080'), 'http://localhost:8080');
    for (final bad in ['', 'http://board.example.org', 'ftp://x', 'https://']) {
      expect(parse(bad), isNull, reason: bad);
    }
    final c = ServerConfig(url: Uri.parse('https://example.org/board'), token: 't');
    expect(c.endpoint('/v1/stream').toString(), 'https://example.org/board/v1/stream');
  });

  test('retries back off to 30 seconds', () {
    expect([for (var i = 0; i < 7; i++) BoardNotifier.retryDelay(i).inSeconds], [1, 2, 4, 8, 16, 30, 30]);
  });

  group('words', () {
    final now = DateTime.utc(2026, 12, 23, 12);
    Session s(SessionState state, {int? since, int? at, bool sent = false, bool background = false}) => Session(
          name: 'x',
          title: 'X',
          state: state,
          background: background,
          since: since == null ? null : now.subtract(Duration(minutes: since)),
          wrapupAt: at == null ? null : now.add(Duration(minutes: at)),
          wrapupSent: sent ? now : null,
        );
    test('state', () {
      expect(stateWords(s(SessionState.busy, since: 0), now), 'Busy for less than a minute');
      expect(stateWords(s(SessionState.busy, since: 5, background: true), now), 'Background work for 5 min');
      expect(stateWords(s(SessionState.idle, since: 130), now), 'Idle for 2 h 10 min');
      expect(stateWords(s(SessionState.offline, since: 60 * 50), now), 'Offline for 2 d');
      expect(stateWords(s(SessionState.idle), now), 'Idle');
    });
    test('on a card', () {
      expect(cardWords(s(SessionState.idle, at: 32), now), 'Idle, closes in 32m');
      expect(cardWords(s(SessionState.idle, since: 130, at: -10), now), 'Idle for 2h, closes in <1m');
      expect(cardWords(s(SessionState.busy, sent: true), now), 'Busy, closing');
      expect(cardWords(s(SessionState.busy, since: 0), now), 'Busy for <1m');
      expect(cardWords(s(SessionState.offline, sent: true), now), 'Offline');
    });
  });

  group('stream', () {
    late HttpServer server;
    late void Function(HttpRequest) answer;
    ServerConfig config() => ServerConfig(url: Uri.parse('http://127.0.0.1:${server.port}'), token: 'good');
    setUp(() async {
      server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((r) => answer(r));
    });
    tearDown(() => server.close(force: true));

    void events(HttpRequest r) {
      r.response.bufferOutput = false;
      r.response.headers.contentType = ContentType('text', 'event-stream');
    }

    test('reads boards, even cut in the middle of a letter', () async {
      answer = (r) async {
        expect(r.uri.path, '/v1/stream');
        expect(r.headers.value('authorization'), 'Bearer good');
        events(r);
        final bytes = utf8.encode('event: board\ndata: ${jsonEncode({
              'now': 1000,
              'sessions': [
                {'name': 'general', 'title': 'Général', 'state': 'idle', 'since': 900, 'wrapup_at': 3600},
                {'name': 'new', 'state': 'hibernating'},
              ],
              'sessions_source': {'at': 1000},
              'alerts': [],
              'alerts_source': {'error': 'Can\'t reach Alertmanager'},
            })}\n\n');
        final cut = bytes.indexOf(0xc3) + 1;
        r.response.add(bytes.sublist(0, cut));
        await r.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        r.response.add(bytes.sublist(cut));
        await r.response.close();
      };
      final boards = await boardStream(config()).toList();
      final b = boards.single;
      expect(b.sessions.first.title, 'Général');
      expect(b.sessions.first.wrapupAt!.millisecondsSinceEpoch, 3600000);
      expect(b.sessions.last.title, 'new');
      expect(b.sessions.last.state, SessionState.busy);
      expect(b.sessionsSource.error, isNull);
      expect(b.alertsSource.error, isNotNull);
    });

    test('a refused token is told apart', () {
      answer = (r) {
        r.response.statusCode = 401;
        r.response.close();
      };
      expect(boardStream(config()).toList(), throwsA(isA<WrongToken>()));
    });

    test('a login page or a redirect is not a board', () async {
      answer = (r) {
        r.response.write('<html>');
        r.response.close();
      };
      await expectLater(boardStream(config()).toList(), throwsA(isA<ServerFailure>()));
      answer = (r) => r.response.redirect(Uri.parse('https://example.org/'));
      await expectLater(boardStream(config()).toList(), throwsA(isA<ServerFailure>()));
    });

    test('asks for a wrap-up, and says why not', () async {
      var (status, body) = (202, '');
      answer = (r) {
        expect((r.method, r.uri.path, r.headers.value('authorization')), ('POST', '/v1/agents/get-chops/wrapup', 'Bearer good'));
        r.response
          ..statusCode = status
          ..write(body)
          ..close();
      };
      final here = config();
      Future<String?> asked() => askToWrapUp(here, 'get-chops');
      expect(await asked(), isNull);
      (status, body) = (409, 'it is already closed\n');
      expect(await asked(), 'it is already closed');
      // An older server has no such path.
      (status, body) = (502, '<html>');
      expect(await asked(), 'the server answered 502');
      await server.close(force: true);
      expect(await asked(), 'the server can\'t be reached');
    });

    test('keeps reminders', () async {
      final asked = <String>[];
      var (status, body) = (200, '{"reminders":[{"id":3,"text":"é","agent":"home","by":"home","at":100,"every":"week","start":true,"notify":false,"trouble":"busy","last":50}]}');
      answer = (r) async {
        asked.add('${r.method} ${r.uri.path} ${await utf8.decodeStream(r)}'.trim());
        r.response.headers.contentType = ContentType.json;
        r.response
          ..statusCode = status
          ..write(body)
          ..close();
      };
      final list = ReminderList(config());
      final r = (await list.read()).single;
      expect((r.id, r.text, r.agent, r.by, r.every, r.start, r.notify, r.trouble, r.done), (3, 'é', 'home', 'home', Every.week, true, false, 'busy', false));
      expect(r.last!.isBefore(r.at), isTrue);
      await list.put(r);
      await list.put(Reminder(text: 'Bins', at: DateTime.fromMillisecondsSinceEpoch(200000)));
      await list.delete(3);
      expect(asked, [
        'GET /v1/reminders',
        'PUT /v1/reminders/3 {"text":"é","agent":"home","at":100,"every":"week","start":true,"notify":false}',
        'POST /v1/reminders {"text":"Bins","agent":"","at":200,"every":"","start":false,"notify":true}',
        'DELETE /v1/reminders/3',
      ]);
      (status, body) = (422, 'that time is over');
      await expectLater(list.put(r), throwsA(isA<ServerFailure>().having((e) => e.message, 'why', 'that time is over')));
    });

    test('reads what an agent did, and stops it', () async {
      final asked = <String>[];
      answer = (r) {
        asked.add('${r.method} ${r.uri} ${r.headers.value('authorization')}');
        r.response.headers.contentType = ContentType.json;
        r.response
          ..statusCode = r.method == 'POST' ? 202 : 200
          ..write(switch (r.uri.pathSegments.last) {
            'steps' => jsonEncode({
                'steps': [
                  {'id': 'a', 'kind': 'did', 'title': 'Run the tests', 'at': 100, 'end': 160, 'failed': true},
                  {'id': 'b', 'kind': 'later', 'title': 'é', 'at': 170, 'running': true, 'background': true},
                ],
                'subagents': [{'id': 's', 'title': 'Look', 'kind': 'Explore', 'running': true, 'at': 5}],
              }),
            _ => '{"title":"x","input":"go test","output":"ok"}',
          })
          ..close();
      };
      final watch = AgentWatch(config());
      final all = await watch.steps('get-chops', sub: 'a&b');
      expect([for (final s in all.steps) (s.id, s.kind, s.title, s.running, s.background, s.failed)],
          [('a', StepKind.did, 'Run the tests', false, false, true), ('b', StepKind.did, 'é', true, true, false)]);
      expect(all.steps.first.end!.difference(all.steps.first.at), const Duration(minutes: 1));
      expect((all.subagents.single.kind, all.subagents.single.running), ('Explore', true));
      expect((await watch.step('get-chops', 'a/b')).output, 'ok');
      expect(await watch.stop('get-chops'), isNull);
      expect(asked, [
        'GET /v1/agents/get-chops/steps?sub=a%26b Bearer good',
        'GET /v1/agents/get-chops/steps/a%2Fb Bearer good',
        'POST /v1/agents/get-chops/stop Bearer good',
      ]);
      answer = (r) {
        r.response
          ..statusCode = 409
          ..write('it is closed')
          ..close();
      };
      await expectLater(watch.steps('x'), throwsA(isA<ServerFailure>().having((e) => e.message, 'message', 'it is closed')));
    });

    test('asks whether the agents chat with an account', () async {
      final asked = <String>[];
      var (status, body) = (200, '{"agents":true}');
      answer = (r) {
        asked.add('${r.method} ${r.uri} ${r.headers.value('authorization')}');
        r.response
          ..statusCode = status
          ..write(body)
          ..close();
      };
      expect(await askAboutAccount(config(), 'sam@example.org'), isTrue);
      expect(asked, ['GET /v1/chat/accounts/sam%40example.org Bearer good']);
      body = '{"agents":false}';
      expect(await askAboutAccount(config(), 'x@example.org'), isFalse);
      // An older server.
      (status, body) = (404, '404 page not found');
      expect(await askAboutAccount(config(), 'x@example.org'), isNull);
      for (final other in [(502, ''), (200, '<html>')]) {
        (status, body) = other;
        await expectLater(askAboutAccount(config(), 'x@example.org'), throwsA(isA<ServerFailure>()));
      }
    });

    test('silence ends the connection', () {
      answer = (r) {
        events(r);
        r.response.write(': hello\n\n');
      };
      expect(
        boardStream(config(), silence: const Duration(milliseconds: 100)).toList(),
        throwsA(isA<TimeoutException>()),
      );
    });
  });
}
