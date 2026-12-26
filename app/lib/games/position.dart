/// How a game ended. [winner] is 0 or 1, or null when nobody won.
typedef End = ({int? winner, String how});

/// Where a game for two on a board is: it never changes, each move gives a new
/// one. Player 0 begins.
abstract class Position {
  const Position();

  /// Whose move it is.
  int get turn;
  End? get end;

  /// All that the rules allow now.
  List<String> get allowed;

  /// Null when the rules don't allow it. Moves come from others too, so
  /// anything can be in [move].
  Position? play(String move);
}
