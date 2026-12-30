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
    this.repo = '',
    this.sites = const [],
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
        repo: j['repo'] as String? ?? '',
        sites: _sites(j['sites']),
      );

  /// The websites it works on.
  final List<Uri> sites;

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

  /// The project it helps with, which is another agent's.
  final String repo;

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

enum BuildState { running, failed, passed }

/// One run of a workflow.
class Build {
  const Build({required this.name, required this.state, required this.at, this.end, this.title = '', this.branch = '', this.url = ''});

  static Build? parse(Object? raw) => raw is Json ? Build.fromJson(raw) : null;

  factory Build.fromJson(Json j) => Build(
        name: j['name'] as String? ?? '',
        title: j['title'] as String? ?? '',
        branch: j['branch'] as String? ?? '',
        state: _buildState(j['state']) ?? BuildState.passed,
        at: _time(j['at']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        end: _time(j['end']),
        url: j['url'] as String? ?? '',
      );

  final String name, title, branch, url;
  final BuildState state;
  final DateTime at;

  /// Null while it runs.
  final DateTime? end;
}

List<Uri> _sites(Object? raw) => [
      if (raw is List)
        for (final s in raw)
          if (Uri.tryParse('$s') case final site? when (site.isScheme('https') || site.isScheme('http')) && site.host.isNotEmpty) site,
    ];

BuildState? _buildState(Object? raw) => BuildState.values.asNameMap()[raw];

/// A version that was released, of the part [name] of a project.
class Version {
  const Version(this.version, {this.name = '', this.at, this.url = ''});
  factory Version.fromJson(Json j) =>
      Version(j['version'] as String, name: j['name'] as String? ?? '', at: _time(j['at']), url: j['url'] as String? ?? '');
  final String version, name, url;
  final DateTime? at;
}

/// A repository, and the agent who works on it.
class Project {
  const Project({required this.repo, this.url = '', this.agent = '', this.build, this.pulls = 0, this.versions = const [], this.sites = const []});

  factory Project.fromJson(Json j) => Project(
        repo: j['repo'] as String,
        url: j['url'] as String? ?? '',
        agent: j['agent'] as String? ?? '',
        build: Build.parse(j['build']),
        pulls: j['pulls'] as int? ?? 0,
        versions: _list(j['versions'], Version.fromJson),
        sites: _sites(j['sites']),
      );

  /// Its websites.
  final List<Uri> sites;

  final String repo, url;

  /// Its name. Empty when nobody does.
  final String agent;

  /// The one that says how the project is doing.
  final Build? build;

  /// How many pull requests are open.
  final int pulls;

  /// The newest of each part.
  final List<Version> versions;
}

class PullRequest {
  const PullRequest({required this.number, required this.title, required this.updated, this.author = '', this.draft = false, this.release = false, this.workflows = false, this.releasing = false, this.versions = const [], this.state, this.sha = '', this.url = ''});

  factory PullRequest.fromJson(Json j) => PullRequest(
        number: j['number'] as int,
        title: j['title'] as String? ?? '',
        author: j['author'] as String? ?? '',
        draft: j['draft'] == true,
        release: j['release'] == true,
        workflows: j['workflows'] == true,
        releasing: j['releasing'] == true,
        versions: _list(j['versions'], Version.fromJson),
        sha: j['sha'] as String? ?? '',
        state: _buildState(j['state']),
        updated: _time(j['updated']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        url: j['url'] as String? ?? '',
      );

  final int number;
  final String title, author, url;
  final bool draft;

  /// It changes workflows: only GitHub itself can merge it.
  final bool workflows;

  /// The commit that this is about.
  final String sha;

  /// Merging it releases a version.
  final bool release;

  /// Its release was asked for and waits for the tests.
  final bool releasing;

  /// Those that it releases, as far as the server knows.
  final List<Version> versions;

  /// Of its builds; null when it has none.
  final BuildState? state;
  final DateTime updated;

  bool get canBeMerged => !draft && !release && !workflows && sha.isNotEmpty && (state == null || state == BuildState.passed);
}

/// All that a project's page shows.
class ProjectPage {
  const ProjectPage({this.builds = const [], this.open = const [], this.released = const [], this.canMerge = false});
  factory ProjectPage.fromJson(Json j) => ProjectPage(
        builds: _list(j['builds'], Build.fromJson),
        open: _list(j['open'], PullRequest.fromJson),
        released: _list(j['released'], Version.fromJson),
        canMerge: j['can_merge'] == true,
      );
  final List<Build> builds;
  final List<PullRequest> open;
  final List<Version> released;

  /// The server can merge a pull request.
  final bool canMerge;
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

/// How often a reminder comes.
enum Every { once, day, week, month }

/// Something for a later time: it starts an agent, tells the user, or both.
class Reminder {
  const Reminder({
    this.id = 0,
    required this.text,
    this.agent = '',
    this.by = '',
    required this.at,
    this.every = Every.once,
    this.start = false,
    this.notify = true,
    this.trouble = '',
    this.last,
    this.done = false,
  });

  factory Reminder.fromJson(Json j) => Reminder(
        id: j['id'] as int,
        text: j['text'] as String,
        agent: j['agent'] as String? ?? '',
        by: j['by'] as String? ?? '',
        at: _time(j['at'])!,
        every: Every.values.asNameMap()[j['every']] ?? Every.once,
        start: j['start'] == true,
        notify: j['notify'] == true,
        trouble: j['trouble'] as String? ?? '',
        last: _time(j['last']),
        done: j['done'] == true,
      );

  /// What the user can set.
  Json toJson() => {
        'text': text,
        'agent': agent,
        'at': at.millisecondsSinceEpoch ~/ 1000,
        'every': every == Every.once ? '' : every.name,
        'start': start,
        'notify': notify,
      };

  Reminder copyWith({bool? start, bool? notify}) =>
      Reminder(id: id, text: text, agent: agent, by: by, at: at, every: every, start: start ?? this.start, notify: notify ?? this.notify);

  /// 0 for a new one.
  final int id;
  final String text;

  /// Who starts with it, and whose chat it is told in. Empty: General's.
  final String agent;

  /// The agent that set it. Empty: the user.
  final String by;
  final DateTime at;
  final Every every;
  final bool start;
  final bool notify;

  /// Why the agent could not be given it yet.
  final String trouble;

  /// When it came the last time. [done]: and it won't again.
  final DateTime? last;
  final bool done;
}

class Board {
  const Board({
    required this.now,
    this.sessions = const [],
    this.sessionsSource = const Source(),
    this.usage = '',
    this.alerts = const [],
    this.alertsSource = const Source(),
    this.hasAlerts = true,
    this.chatDomain = '',
    this.serverVersion = '',
    this.serverLatest = '',
    this.appLatest = '',
    this.agentVersion = '',
    this.agentLatest = '',
    this.canWrapUp = false,
    this.canWatch = false,
    this.canRemind = false,
    this.projects = const [],
    this.projectsSource = const Source(),
    this.json,
  });

  factory Board.fromJson(Json j) => Board(
        now: _time(j['now']) ?? DateTime.now().toUtc(),
        sessions: _list(j['sessions'], Session.fromJson),
        sessionsSource: Source.fromJson(j['sessions_source'] as Json?),
        usage: j['usage'] as String? ?? '',
        alerts: _list(j['alerts'], Alert.fromJson),
        alertsSource: Source.fromJson(j['alerts_source'] as Json?),
        hasAlerts: j['no_alerts'] != true,
        chatDomain: j['chat_domain'] as String? ?? '',
        serverVersion: j['server_version'] as String? ?? '',
        serverLatest: j['server_latest'] as String? ?? '',
        appLatest: j['app_latest'] as String? ?? '',
        agentVersion: j['agent_version'] as String? ?? '',
        agentLatest: j['agent_latest'] as String? ?? '',
        canWrapUp: j['can_wrap_up'] == true,
        canWatch: j['can_watch'] == true,
        canRemind: j['can_remind'] == true,
        projects: _list(j['projects'], Project.fromJson),
        projectsSource: Source.fromJson(j['projects_source'] as Json?),
        json: j,
      );

  /// The server can ask an agent to wrap up.
  final bool canWrapUp;

  /// The server tells what an agent does, and can stop it.
  final bool canWatch;

  /// The server keeps reminders.
  final bool canRemind;

  /// Empty when the server can't read any.
  final List<Project> projects;
  final Source projectsSource;

  /// The one that an agent works on.
  Project? projectOf(Session s) => projects.where((p) => p.agent == s.name).firstOrNull;

  /// What it was read from, to keep it on the device.
  final Json? json;

  /// The server's clock when it sent this.
  final DateTime now;
  final List<Session> sessions;
  final Source sessionsSource;
  final String usage;
  final List<Alert> alerts;
  final Source alertsSource;

  /// False when the server has none to read, ever.
  final bool hasAlerts;

  /// Where the sessions' chats are: `name@chatDomain`. Empty: no chats.
  final String chatDomain;

  /// Whether [account] is on the chat server that the sessions are on too:
  /// claude.example.org for example.org.
  bool isNear(String account) => '.$chatDomain'.endsWith('.${account.split('@').last}');

  /// Empty from a server older than 0.5.0.
  final String serverVersion;

  /// The newest versions released. Empty when the server doesn't know.
  final String serverLatest;
  final String appLatest;

  /// The agent server's version. Empty from servers that don't tell it.
  final String agentVersion;
  final String agentLatest;
}
