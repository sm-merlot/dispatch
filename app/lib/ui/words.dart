import '../api/models.dart';
import '../words/tr.dart';

/// "5 min", "2 h 10 min", "3 d". Never negative: clocks differ a little.
String span(Duration d) {
  if (d.inMinutes < 1) return tr('less than a minute');
  if (d.inHours < 1) return tr('{0} min', [d.inMinutes]);
  if (d.inDays < 1) {
    final m = d.inMinutes % 60;
    return m == 0 ? '${d.inHours} h' : tr('{0} h {1} min', [d.inHours, m]);
  }
  return tr('{0} d', [d.inDays]);
}

/// "5m", "2h", "3d", for where there is little room.
String shortSpan(Duration d) => d.inHours < 1
    ? '${d.inMinutes.clamp(0, 59)}m'
    : d.inDays < 1
        ? '${d.inHours}h'
        : tr('{0}d', [d.inDays]);

String _word(Session s) => switch (s.state) {
      SessionState.busy => s.background ? tr('Background work') : tr('Busy'),
      SessionState.idle => tr('Idle'),
      SessionState.offline => tr('Offline'),
    };

String stateWords(Session s, DateTime now) =>
    s.since == null ? _word(s) : tr('{0} for {1}', [_word(s), span(now.difference(s.since!))]);

/// "Idle for 3m, closes in 41m": the state, and when the agent will close if
/// it is going to, on one line of a card.
String cardWords(Session s, DateTime now) {
  String short(Duration d) => d.inMinutes < 1 ? '<1m' : shortSpan(d);
  final state = s.since == null ? _word(s) : tr('{0} for {1}', [_word(s), short(now.difference(s.since!))]);
  if (s.state == SessionState.offline) return state;
  if (s.wrapupSent != null) return tr('{0}, closing', [state]);
  return s.wrapupAt == null ? state : tr('{0}, closes in {1}', [state, short(s.wrapupAt!.difference(now))]);
}

/// What came of asking agents to wrap up: each with why it can't, or null.
String wrapUpWords(List<(Session, String?)> asked) {
  bool working(Session s) => s.state == SessionState.busy && !s.background;
  final fine = [for (final (s, why) in asked) if (why == null) s];
  return [
    if (fine.length == 1)
      working(fine.single)
          ? tr('{0} finishes what it does, then it wraps up.', [fine.single.title])
          : tr('{0} is asked to wrap up.', [fine.single.title]),
    if (fine.length > 1)
      '${tr('{0} agents are asked to wrap up.', [fine.length])}${fine.any(working) ? ' ${tr('Busy ones first finish what they do.')}' : ''}',
    for (final (s, why) in asked) if (why != null) tr('Can\'t wrap up {0}: {1}.', [s.title, why]),
  ].join('\n');
}
