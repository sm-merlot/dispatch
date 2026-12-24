import '../api/models.dart';

/// "5 min", "2 h 10 min", "3 d". Never negative: clocks differ a little.
String span(Duration d) {
  if (d.inMinutes < 1) return 'less than a minute';
  if (d.inHours < 1) return '${d.inMinutes} min';
  if (d.inDays < 1) {
    final m = d.inMinutes % 60;
    return m == 0 ? '${d.inHours} h' : '${d.inHours} h $m min';
  }
  return '${d.inDays} d';
}

/// "5m", "2h", "3d", for where there is little room.
String shortSpan(Duration d) => d.inHours < 1
    ? '${d.inMinutes.clamp(0, 59)}m'
    : d.inDays < 1
        ? '${d.inHours}h'
        : '${d.inDays}d';

String _word(Session s) => switch (s.state) {
      SessionState.busy => s.background ? 'Background work' : 'Busy',
      SessionState.idle => 'Idle',
      SessionState.offline => 'Offline',
    };

String stateWords(Session s, DateTime now) =>
    s.since == null ? _word(s) : '${_word(s)} for ${span(now.difference(s.since!))}';

/// "Idle for 3m, closes in 41m": the state, and when the agent will close if
/// it is going to, on one line of a card.
String cardWords(Session s, DateTime now) {
  String short(Duration d) => d.inMinutes < 1 ? '<1m' : shortSpan(d);
  final state = s.since == null ? _word(s) : '${_word(s)} for ${short(now.difference(s.since!))}';
  if (s.state == SessionState.offline) return state;
  if (s.wrapupSent != null) return '$state, closing';
  return s.wrapupAt == null ? state : '$state, closes in ${short(s.wrapupAt!.difference(now))}';
}

/// What came of asking agents to wrap up: each with why it can't, or null.
String wrapUpWords(List<(Session, String?)> asked) {
  bool working(Session s) => s.state == SessionState.busy && !s.background;
  final fine = [for (final (s, why) in asked) if (why == null) s];
  return [
    if (fine.length == 1)
      working(fine.single)
          ? '${fine.single.title} finishes what it does, then it wraps up.'
          : '${fine.single.title} is asked to wrap up.',
    if (fine.length > 1)
      '${fine.length} agents are asked to wrap up.${fine.any(working) ? ' Busy ones first finish what they do.' : ''}',
    for (final (s, why) in asked) if (why != null) 'Can\'t wrap up ${s.title}: $why.',
  ].join('\n');
}
