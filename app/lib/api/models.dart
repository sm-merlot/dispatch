import 'dart:convert';
import 'dart:typed_data';

typedef Json = Map<String, dynamic>;

DateTime? _time(Object? epoch) =>
    epoch is int && epoch > 0 ? DateTime.fromMillisecondsSinceEpoch(epoch * 1000, isUtc: true) : null;

List<T> _list<T>(Object? raw, T Function(Json) parse) =>
    [for (final x in (raw as List<dynamic>? ?? const [])) parse(x as Json)];

enum SessionState { busy, idle, offline }

class Session {
  const Session({
    required this.name,
    required this.title,
    required this.state,
    this.background = false,
    this.doing = '',
    this.helpers = 0,
    this.asking,
    this.status = '',
    this.since,
    this.wrapupAt,
    this.wrapupSent,
    this.wrapped,
  });

  factory Session.fromJson(Json j) => Session(
        name: j['name'] as String,
        title: j['title'] as String? ?? j['name'] as String,
        // A state this version doesn't know counts as busy, like the server does.
        state: SessionState.values.asNameMap()[j['state']] ?? SessionState.busy,
        background: j['background'] as bool? ?? false,
        doing: j['doing'] as String? ?? '',
        helpers: j['helpers'] as int? ?? 0,
        asking: Asking.parse(j['asking']),
        status: j['status'] as String? ?? '',
        since: _time(j['since']),
        wrapupAt: _time(j['wrapup_at']),
        wrapupSent: _time(j['wrapup_sent']),
        wrapped: Wrapped.parse(j['wrapped']),
      );

  final String name;
  final String title;
  final SessionState state;

  /// Its turn is over, but something it started still runs.
  final bool background;

  /// What it does now, and how many subagents run for it.
  final String doing;
  final int helpers;

  /// The questions it waits with.
  final Asking? asking;
  final String status;
  final DateTime? since;

  /// When it will be asked to pack up, and when it was.
  final DateTime? wrapupAt;
  final DateTime? wrapupSent;

  /// How its last wrap-up ended.
  final Wrapped? wrapped;

  bool get isGeneral => name == 'general';

  /// What it said when it closed. Not from a time before that.
  String? get closingNote => switch ((wrapped, since)) {
        (final said?, final closed?) when state == SessionState.offline && closed.difference(said.at).inMinutes < 30 => said.note,
        _ => null,
      };

  /// It runs, and was not asked yet.
  bool get canBeWrappedUp => state != SessionState.offline && wrapupSent == null;
}

/// What an agent says at the end of a wrap-up. It is no message: it is there for
/// when the agent is needed again.
class Wrapped {
  const Wrapped(this.at, this.note, {this.stays = false});

  static Wrapped? parse(Object? raw) => switch (raw) {
        {'at': final int at, 'note': final String note, 'outcome': final Object? outcome} when note.isNotEmpty =>
          Wrapped(_time(at)!, note, stays: outcome == 'busy'),
        _ => null,
      };

  final DateTime at;
  final String note;

  /// Something it started still runs, so it stays open.
  final bool stays;
}

/// Questions that an agent wants answered before it goes on.
class Asking {
  const Asking(this.id, this.questions);

  /// Null when there is nothing in it to answer.
  static Asking? parse(Object? raw) {
    if (raw is! Json || raw['id'] is! String) return null;
    final all = _list(raw['questions'], Question.fromJson);
    return all.isEmpty ? null : Asking(raw['id'] as String, all);
  }

  final String id;
  final List<Question> questions;
}

class Question {
  const Question(this.text, this.options, {this.many = false});
  factory Question.fromJson(Json j) => Question(
        j['question'] as String? ?? '',
        _list(j['options'], (o) => (label: o['label'] as String? ?? '', description: o['description'] as String? ?? '')),
        many: j['multiSelect'] == true,
      );
  final String text;
  final List<({String label, String description})> options;

  /// More than one can be chosen.
  final bool many;
}

/// Those in [state], in the order they came; the offline ones with the last to
/// close, or to be heard of, first, and those with no known time at the end.
List<Session> inState(Iterable<Session> sessions, SessionState state) {
  final found = [...sessions.where((s) => s.state == state)];
  if (state != SessionState.offline) return found;
  return found
    ..sort((a, b) {
      final (x, y) = (a.since, b.since);
      final order = x == null ? (y == null ? 0 : 1) : (y == null ? -1 : y.compareTo(x));
      return order != 0 ? order : a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
}

enum StepKind { did, said, asked }

/// Something an agent did, said or was asked.
class AgentStep {
  const AgentStep({required this.id, required this.kind, required this.title, required this.at, this.end, this.running = false, this.background = false, this.failed = false});

  factory AgentStep.fromJson(Json j) => AgentStep(
        id: j['id'] as String,
        kind: StepKind.values.asNameMap()[j['kind']] ?? StepKind.did,
        title: j['title'] as String? ?? '',
        at: _time(j['at']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        end: _time(j['end']),
        running: j['running'] == true,
        background: j['background'] == true,
        failed: j['failed'] == true,
      );

  final String id, title;
  final StepKind kind;
  final DateTime at;
  final DateTime? end;

  /// It goes on, with [background] also when the agent's turn is over.
  final bool running, background, failed;
}

class Subagent {
  const Subagent({required this.id, required this.title, this.kind = '', this.running = false});

  factory Subagent.fromJson(Json j) => Subagent(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        kind: j['kind'] as String? ?? '',
        running: j['running'] == true,
      );

  final String id, title, kind;
  final bool running;
}

/// What an agent did lately, the oldest first, and its subagents.
class Steps {
  const Steps({this.steps = const [], this.subagents = const []});
  factory Steps.fromJson(Json j) =>
      Steps(steps: _list(j['steps'], AgentStep.fromJson), subagents: _list(j['subagents'], Subagent.fromJson));
  final List<AgentStep> steps;
  final List<Subagent> subagents;
}

/// All of one step.
class StepDetail {
  const StepDetail({this.input = '', this.output = '', this.images = const []});
  factory StepDetail.fromJson(Json j) {
    final images = [
      for (final i in j['images'] as List? ?? const [])
        if (i case {'data': final String data}) base64Decode(data),
    ];
    final output = j['output'] as String? ?? '';
    return StepDetail(
      input: j['input'] as String? ?? '',
      // Each has this in its place in the text.
      output: images.isEmpty ? output : output.split('\n').where((l) => l != '[image]').join('\n'),
      images: images,
    );
  }
  final String input, output;
  final List<Uint8List> images;
}

class Alert {
  const Alert({
    required this.id,
    required this.name,
    this.severity = 'none',
    this.summary = '',
    this.description = '',
    this.namespace = '',
    this.since,
  });

  factory Alert.fromJson(Json j) => Alert(
        id: j['id'] as String,
        name: j['name'] as String,
        severity: j['severity'] as String? ?? 'none',
        summary: j['summary'] as String? ?? '',
        description: j['description'] as String? ?? '',
        namespace: j['namespace'] as String? ?? '',
        since: _time(j['since']),
      );

  final String id;
  final String name;
  final String severity;
  final String summary;
  final String description;
  final String namespace;
  final DateTime? since;
}

/// How fresh one half of the board is: [at] is the last good read, and
/// [error] is set while reading fails.
class Source {
  const Source({this.at, this.error});

  factory Source.fromJson(Json? j) => Source(at: _time(j?['at']), error: j?['error'] as String?);

  final DateTime? at;
  final String? error;

  /// The server has just started and has not read this yet.
  bool get pending => at == null && error == null;
}

class Board {
  const Board({
    required this.now,
    this.sessions = const [],
    this.sessionsSource = const Source(),
    this.usage = '',
    this.alerts = const [],
    this.alertsSource = const Source(),
    this.chatDomain = '',
    this.serverVersion = '',
    this.serverLatest = '',
    this.appLatest = '',
    this.agentVersion = '',
    this.agentLatest = '',
    this.canWrapUp = false,
    this.canWatch = false,
    this.json,
  });

  factory Board.fromJson(Json j) => Board(
        now: _time(j['now']) ?? DateTime.now().toUtc(),
        sessions: _list(j['sessions'], Session.fromJson),
        sessionsSource: Source.fromJson(j['sessions_source'] as Json?),
        usage: j['usage'] as String? ?? '',
        alerts: _list(j['alerts'], Alert.fromJson),
        alertsSource: Source.fromJson(j['alerts_source'] as Json?),
        chatDomain: j['chat_domain'] as String? ?? '',
        serverVersion: j['server_version'] as String? ?? '',
        serverLatest: j['server_latest'] as String? ?? '',
        appLatest: j['app_latest'] as String? ?? '',
        agentVersion: j['agent_version'] as String? ?? '',
        agentLatest: j['agent_latest'] as String? ?? '',
        canWrapUp: j['can_wrap_up'] == true,
        canWatch: j['can_watch'] == true,
        json: j,
      );

  /// The server can ask an agent to wrap up.
  final bool canWrapUp;

  /// The server tells what an agent does, and can stop it.
  final bool canWatch;

  /// What it was read from, to keep it on the device.
  final Json? json;

  /// The server's clock when it sent this.
  final DateTime now;
  final List<Session> sessions;
  final Source sessionsSource;
  final String usage;
  final List<Alert> alerts;
  final Source alertsSource;

  /// Where the sessions' chats are: `name@chatDomain`. Empty: no chats.
  final String chatDomain;

  /// Empty from a server older than 0.5.0.
  final String serverVersion;

  /// The newest versions released. Empty when the server doesn't know.
  final String serverLatest;
  final String appLatest;

  /// The agent server's version. Empty from servers that don't tell it.
  final String agentVersion;
  final String agentLatest;
}
