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

  /// One frame, with what each presses.
  void step(List<int> presses);
  Fast copy();
}
