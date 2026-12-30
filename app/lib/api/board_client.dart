import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import '../words/tr.dart';

class ServerConfig {
  const ServerConfig({required this.url, required this.token});

  final Uri url;
  final String token;

  /// What the user typed, as a base address; null when it isn't usable. The
  /// token travels with every request, so plain http is for this machine only.
  static Uri? parseUrl(String typed) {
    var s = typed.trim();
    if (s.isEmpty) return null;
    if (!s.contains('://')) s = 'https://$s';
    final u = Uri.tryParse(s);
    if (u == null || u.host.isEmpty) return null;
    final local = u.host == 'localhost' || u.host == '127.0.0.1';
    if (u.scheme != 'https' && !(u.scheme == 'http' && local)) return null;
    return Uri(
      scheme: u.scheme,
      host: u.host,
      port: u.hasPort ? u.port : null,
      path: u.path.replaceFirst(RegExp(r'/+$'), ''),
    );
  }

  Uri endpoint(String path) => url.replace(path: '${url.path}$path');
}

/// The server refused the token: trying again won't help.
class WrongToken implements Exception {
  const WrongToken();
}

class ServerFailure implements Exception {
  const ServerFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One connection to the server's stream. The stream ends when the server
/// closes it, and fails with a [TimeoutException] when the server goes quiet
/// for [silence]: it sends the board at least every 20 seconds.
Stream<Board> boardStream(
  ServerConfig config, {
  http.Client Function() newClient = http.Client.new,
  Duration silence = const Duration(seconds: 50),
}) async* {
  final client = newClient();
  try {
    final req = http.Request('GET', config.endpoint('/v1/stream'))
      ..followRedirects = false // a redirect would take the token elsewhere
      ..headers['Authorization'] = 'Bearer ${config.token}'
      ..headers['Accept'] = 'text/event-stream';
    final res = await client.send(req).timeout(const Duration(seconds: 15));
    if (res.statusCode == 401) throw const WrongToken();
    final type = res.headers['content-type'] ?? '';
    if (res.statusCode != 200 || !type.startsWith('text/event-stream')) {
      throw ServerFailure(tr('Unexpected answer from the server ({0}).', [res.statusCode]));
    }
    final data = StringBuffer();
    final lines = res.stream.timeout(silence).transform(utf8.decoder).transform(const LineSplitter());
    await for (final line in lines) {
      if (line.startsWith('data:')) {
        data.write(line.substring(5).trimLeft());
      } else if (line.isEmpty && data.isNotEmpty) {
        final board = Board.fromJson(jsonDecode(data.toString()) as Json);
        data.clear();
        yield board;
      }
    }
  } finally {
    client.close();
  }
}

/// Asks the server something about one agent. Throws a [ServerFailure] that says
/// why it won't, in words for the user.
Future<String> _ofAgent(ServerConfig config, String method, String agent, String what, {String? sub, Json? body, required http.Client Function() newClient}) =>
    _ask(config, method, '/v1/agents/${Uri.encodeComponent(agent)}/$what', sub: sub, body: body, newClient: newClient);

Future<String> _ask(ServerConfig config, String method, String path, {String? sub, Json? body, required http.Client Function() newClient}) async {
  final client = newClient();
  try {
    var uri = config.endpoint(path);
    if (sub != null) uri = uri.replace(queryParameters: {'sub': sub});
    final req = http.Request(method, uri)
      ..followRedirects = false // a redirect would take the token elsewhere
      ..headers['Authorization'] = 'Bearer ${config.token}';
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(await client.send(req)).timeout(const Duration(seconds: 20));
    if (res.statusCode == 200 || res.statusCode == 202) return utf8.decode(res.bodyBytes);
    final said = res.body.trim();
    throw ServerFailure(switch (res.statusCode) {
      404 || 409 || 422 || 503 when said.isNotEmpty && said.length < 300 => said,
      _ => tr('the server answered {0}', [res.statusCode]),
    });
  } on ServerFailure {
    rethrow;
  } on Exception {
    throw ServerFailure(tr('the server can\'t be reached'));
  } finally {
    client.close();
  }
}

/// Null when it will be done, else why not.
Future<String?> _why(Future<void> asked) async {
  try {
    await asked;
    return null;
  } on ServerFailure catch (e) {
    return e.message;
  }
}

/// The changelog of the board server, or of the agent server. Throws a
/// [ServerFailure], also when it is too old to have one.
Future<String> serverChangelog(ServerConfig config, {bool agents = false, http.Client Function() newClient = http.Client.new}) async {
  final answer = jsonDecode(await _ask(config, 'GET', agents ? '/v1/agent-server/changelog' : '/v1/changelog', newClient: newClient)) as Json;
  return answer['changelog'] as String;
}

/// The changelog up to the app's newest version, which may not be this one.
Future<String> latestAppChangelog(ServerConfig config, {http.Client Function() newClient = http.Client.new}) async =>
    (jsonDecode(await _ask(config, 'GET', '/v1/app/changelog', newClient: newClient)) as Json)['changelog'] as String;

/// The page of a project. Throws a [ServerFailure].
Future<ProjectPage> projectPage(ServerConfig config, String repo, {http.Client Function() newClient = http.Client.new}) async =>
    ProjectPage.fromJson(jsonDecode(await _ask(config, 'GET', '/v1/projects/${Uri.encodeComponent(repo)}', newClient: newClient)) as Json);

/// Merges a pull request, or asks for its release if it stands for one, as it was
/// at the commit that the user saw. Null when that was done, else why not.
Future<String?> mergePull(ServerConfig config, String repo, PullRequest pull, {http.Client Function() newClient = http.Client.new}) =>
    _why(_ask(config, 'POST', '/v1/projects/${Uri.encodeComponent(repo)}/pulls/${pull.number}/${pull.release ? 'release' : 'merge'}', body: {'sha': pull.sha}, newClient: newClient));

/// Whether the server's agents chat with [account]. Null when the server doesn't
/// know: one before 0.36, or one that was not told. Throws a [ServerFailure].
Future<bool?> askAboutAccount(ServerConfig config, String account, {http.Client Function() newClient = http.Client.new}) async {
  final client = newClient();
  try {
    final answer = await client.get(config.endpoint('/v1/chat/accounts/${Uri.encodeComponent(account)}'),
        headers: {'Authorization': 'Bearer ${config.token}'}).timeout(const Duration(seconds: 10));
    if (answer.statusCode == 404) return null;
    if (answer.statusCode != 200) throw ServerFailure('the server answered ${answer.statusCode}');
    return (jsonDecode(answer.body) as Json)['agents'] == true;
  } on ServerFailure {
    rethrow;
  } on Exception {
    throw const ServerFailure('the server can\'t be reached');
  } finally {
    client.close();
  }
}

/// Asks an agent to wrap up. Null when it will be asked, else why not.
Future<String?> askToWrapUp(ServerConfig config, String agent, {http.Client Function() newClient = http.Client.new}) =>
    _why(_ofAgent(config, 'POST', agent, 'wrapup', newClient: newClient));

/// The reminders on the server. Each answers with the list as it is then, or
/// throws a [ServerFailure].
class ReminderList {
  const ReminderList(this.config, {this.newClient = http.Client.new});
  final ServerConfig config;
  final http.Client Function() newClient;

  Future<List<Reminder>> _all(String method, String path, [Json? body]) async {
    final answer = jsonDecode(await _ask(config, method, '/v1/reminders$path', body: body, newClient: newClient)) as Json;
    return [for (final r in answer['reminders'] as List) Reminder.fromJson(r as Json)];
  }

  Future<List<Reminder>> read() => _all('GET', '');
  Future<List<Reminder>> put(Reminder r) => r.id == 0 ? _all('POST', '', r.toJson()) : _all('PUT', '/${r.id}', r.toJson());
  Future<List<Reminder>> delete(int id) => _all('DELETE', '/$id');
}

/// Looks at what agents do. Reading throws a [ServerFailure].
class AgentWatch {
  const AgentWatch(this.config, {this.newClient = http.Client.new});
  final ServerConfig config;
  final http.Client Function() newClient;

  Future<Json> _get(String agent, String what, String? sub) async =>
      jsonDecode(await _ofAgent(config, 'GET', agent, what, sub: sub, newClient: newClient)) as Json;

  /// What it did lately, or with [sub] what that subagent did.
  Future<Steps> steps(String agent, {String? sub}) async => Steps.fromJson(await _get(agent, 'steps', sub));
  Future<StepDetail> step(String agent, String id, {String? sub}) async =>
      StepDetail.fromJson(await _get(agent, 'steps/${Uri.encodeComponent(id)}', sub));

  /// Answers what it asks, by the text of each question. Null when it has them,
  /// else why not.
  Future<String?> reply(String agent, String id, Map<String, String> answers) =>
      _why(_ofAgent(config, 'POST', agent, 'reply', body: {'id': id, 'answers': answers}, newClient: newClient));

  /// Null when it was stopped, else why not.
  Future<String?> stop(String agent) => _why(_ofAgent(config, 'POST', agent, 'stop', newClient: newClient));
}
