/// Cards are numbers from 0 to 51: first the thirteen spades from the ace up,
/// then hearts, diamonds and clubs. In a move they are written as "Th", "As".
abstract final class Cards {
  static const count = 52, _ranks = 'A23456789TJQK', _suits = 'shdc';
  static int rank(int card) => card % 13;
  static int suit(int card) => card ~/ 13;
  static bool red(int card) => suit(card) == 1 || suit(card) == 2;

  static String nameOf(int card) => '${_ranks[rank(card)]}${_suits[suit(card)]}';
  static int? read(String name) {
    if (name.length != 2) return null;
    final r = _ranks.indexOf(name[0]), s = _suits.indexOf(name[1]);
    return r < 0 || s < 0 ? null : s * 13 + r;
  }
}
