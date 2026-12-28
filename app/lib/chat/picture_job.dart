/// What the picture bot says of a job that is not over, in a message that it
/// keeps changing (imagebot, README).
class PictureJob {
  const PictureJob(this.stage, {this.model = '', this.nth = '', this.ahead = 0, this.step = 0, this.steps = 0, this.left});
  final PictureStage stage;

  /// The model and '1/2', when it is one of several.
  final String model, nth;

  /// How many come before it.
  final int ahead;
  final int step, steps;

  /// From when that was said. Null when the bot can't tell.
  final Duration? left;

  /// Between 0 and 1. Null when there is none to tell.
  double? get done => steps > 0 ? (step / steps).clamp(0, 1).toDouble() : null;

  bool get waits => stage == PictureStage.queued || stage == PictureStage.off;

  static final _said = RegExp(r'^(?:(\S+) \((\d+) of (\d+)\): )?'
      r'(?:(Starting)|Queued \((\d+) ahead\)|(Loading model)|Step (\d+)/(\d+)|(The .+ is off\. This waits until it is on\.))'
      r'(?:, about (?:(\d+) min )?(\d+) s left)?$');

  /// Null for anything else, also for a job that is over.
  static PictureJob? parse(String body) {
    final m = _said.firstMatch(body.split('\n').first.trim());
    if (m == null) return null;
    int number(int group) => int.tryParse(m[group] ?? '') ?? 0;
    return PictureJob(
      m[4] != null
          ? PictureStage.starting
          : m[5] != null
              ? PictureStage.queued
              : m[6] != null
                  ? PictureStage.loading
                  : m[7] != null
                      ? PictureStage.drawing
                      : PictureStage.off,
      model: m[1] ?? '',
      nth: m[1] == null ? '' : '${m[2]}/${m[3]}',
      ahead: number(5),
      step: number(7),
      steps: number(8),
      left: m[11] == null ? null : Duration(minutes: number(10), seconds: number(11)),
    );
  }
}

enum PictureStage { queued, off, starting, loading, drawing }
