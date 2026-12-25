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
    this.status = '',
    this.since,
    this.wrapupAt,
    this.wrapupSent,
  });

  factory Session.fromJson(Json j) => Session(
        name: j['name'] as String,
        title: j['title'] as String? ?? j['name'] as String,
        // A state this version doesn't know counts as busy, like the server does.
        state: SessionState.values.asNameMap()[j['state']] ?? SessionState.busy,
        background: j['background'] as bool? ?? false,
        status: j['status'] as String? ?? '',
        since: _time(j['since']),
        wrapupAt: _time(j['wrapup_at']),
        wrapupSent: _time(j['wrapup_sent']),
      );

  final String name;
  final String title;
  final SessionState state;

  /// Its turn is over, but something it started still runs.
  final bool background;
  final String status;
  final DateTime? since;

  /// When it will be asked to pack up, and when it was.
  final DateTime? wrapupAt;
  final DateTime? wrapupSent;

  bool get isGeneral => name == 'general';

  /// It runs, and was not asked yet.
  bool get canBeWrappedUp => state != SessionState.offline && wrapupSent == null;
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
        json: j,
      );

  /// The server can ask an agent to wrap up.
  final bool canWrapUp;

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
