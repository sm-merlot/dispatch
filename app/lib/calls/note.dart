import '../voice/voice.dart' show clock;
import '../words/tr.dart';

enum CallOutcome { talked, missed, declined, failed }

/// What became of a call. The one who called sends it when it is over, as an
/// ordinary message: so it is encrypted, kept, on all devices of both, and a
/// missed call gives a notification. Other apps show its text.
class CallNote {
  const CallNote(this.outcome, [this.length = Duration.zero]);
  final CallOutcome outcome;
  final Duration length;

  static const _sign = '📞 ';

  /// Nobody types it, so what is typed is never taken for a call.
  static const _end = '\u{2063}';

  String get message => '$_sign${switch (outcome) {
        CallOutcome.talked => tr('Call · {0}', [clock(length)]),
        CallOutcome.missed => tr('Missed call'),
        CallOutcome.declined => tr('Declined call'),
        CallOutcome.failed => tr('Call didn\'t connect'),
      }}$_end';

  static final _talked = RegExp(r'^Call · (\d{1,4}):([0-5]\d)$');

  static CallNote? parse(String body) {
    if (!body.startsWith(_sign) || !body.endsWith(_end)) return null;
    final text = body.substring(_sign.length, body.length - _end.length);
    if (_talked.firstMatch(text) case final m?) {
      return CallNote(CallOutcome.talked, Duration(minutes: int.parse(m[1]!), seconds: int.parse(m[2]!)));
    }
    for (final o in CallOutcome.values) {
      if (o != CallOutcome.talked && CallNote(o).message == body) return CallNote(o);
    }
    return null;
  }

  /// Who was called already knows of it: they talked, or declined.
  bool get known => outcome == CallOutcome.talked || outcome == CallOutcome.declined;

  /// For the one who called when [mine], else for the other.
  String words({required bool mine, bool toSelf = false}) => switch (outcome) {
        CallOutcome.talked => '${toSelf ? tr('Call') : mine ? tr('Outgoing call') : tr('Incoming call')} · ${clock(length)}',
        CallOutcome.missed => mine && !toSelf ? tr('No answer') : tr('Missed call'),
        CallOutcome.declined => tr('Declined call'),
        CallOutcome.failed => tr('Call didn\'t connect'),
      };
}
