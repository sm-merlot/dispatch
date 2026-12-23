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

String stateWords(Session s, DateTime now) {
  final word = switch (s.state) {
    SessionState.busy => s.background ? 'Background work' : 'Busy',
    SessionState.idle => 'Idle',
    SessionState.offline => 'Offline',
  };
  return s.since == null ? word : '$word for ${span(now.difference(s.since!))}';
}

/// How long until it packs up; null when it isn't going to.
String? packUpWords(Session s, DateTime now) {
  if (s.state == SessionState.offline) return null;
  if (s.wrapupSent != null) return 'Packing up';
  final at = s.wrapupAt;
  if (at == null) return null;
  final left = at.difference(now);
  return left.inMinutes < 1 ? 'Packs up any minute' : 'Packs up in ${span(left)}';
}
