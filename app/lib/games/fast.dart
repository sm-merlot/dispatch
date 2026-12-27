/// For the eyes and ears only: something happened, and how hard. [out] is the
/// loudest. [seat] says whose color it has.
typedef Bang = ({int x, int y, int power, bool out, int seat});

/// A game that goes on by itself, sixty times a second. Only whole numbers, and
/// everything follows from what is pressed: so devices that know the same
/// presses see the same game, and one can go back to a [copy] when a press
/// arrives late.
abstract class Fast {
  static const perSecond = 60;

  /// Instead of what somebody presses who isn't there any more.
  static const gone = 0xffff;

  /// What the last step did.
  List<Bang> get bangs;
  bool get over;

  /// To see whether two devices still agree.
  int get check;

  /// Whether this person isn't playing just now, and will be back maybe.
  bool away(int seat);

  /// One frame, with what each presses.
  void step(List<int> presses);
  Fast copy();
}

/// Whose part the computer takes for a while: of those whose connection is gone,
/// until it is back, and of those who press nothing for long, until they do.
class Standins {
  Standins(int seats, {this.idle = true}) : _still = List.filled(seats, 0);
  Standins._(this._still, this.idle);
  static const patience = 15 * Fast.perSecond, _left = patience + 1;

  /// Whether pressing nothing is enough.
  final bool idle;
  final List<int> _still;

  bool away(int seat) => seat < _still.length && _still[seat] >= patience;

  /// Once for each frame. Who has nothing to do now isn't [busy].
  void see(List<int> presses, {bool Function(int seat)? busy}) {
    for (var s = 0; s < _still.length; s++) {
      if (presses[s] == Fast.gone) {
        _still[s] = _left;
      } else if (presses[s] != 0 || _still[s] == _left) {
        _still[s] = 0;
      } else if (idle && _still[s] < patience && (busy?.call(s) ?? true)) {
        _still[s]++;
      }
    }
  }

  int get check => _still.fold(0, (n, s) => (n * 31 + s) & 0x3fffffff);
  Standins copy() => Standins._([..._still], idle);
}
