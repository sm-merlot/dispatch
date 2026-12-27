import 'dart:convert';
import 'dart:math';

import 'cards.dart';

/// Where a card lies in [Solitaire]: on the waste, on one of the four
/// foundations or in one of the seven columns, with how many lie on it.
sealed class Spot {
  const Spot();
}

class OnWaste extends Spot {
  const OnWaste();
}

class OnFoundation extends Spot {
  const OnFoundation(this.suit);
  final int suit;
}

class InColumn extends Spot {
  const InColumn(this.column, this.index);
  final int column, index;
}

/// Klondike. It never changes, each move gives a new one.
class Solitaire {
  const Solitaire._(this.draws, this.stock, this.waste, this.foundations, this.columns, this.shut);

  factory Solitaire.deal(int draws, [Random? random]) {
    final cards = [for (var c = 0; c < Cards.count; c++) c]..shuffle(random);
    final columns = [for (var i = 0; i < 7; i++) [for (var n = 0; n <= i; n++) cards.removeLast()]];
    return Solitaire._(draws, cards, const [], const [0, 0, 0, 0], columns, [for (var i = 0; i < 7; i++) i]);
  }

  /// How many cards are turned at once: 1 or 3.
  final int draws;

  /// The top is at the end.
  final List<int> stock, waste;

  /// How many of each suit are there: they come from the ace up.
  final List<int> foundations;
  final List<List<int>> columns;

  /// How many of each column are face down.
  final List<int> shut;

  bool get won => foundations.every((n) => n == 13);

  /// All lie open, so nothing can go wrong any more.
  bool get clear => stock.isEmpty && waste.isEmpty && shut.every((n) => n == 0);

  static Solitaire? read(String? kept) {
    if (kept == null) return null;
    final m = jsonDecode(kept) as Map<String, Object?>;
    List<int> ints(Object? o) => (o! as List).cast<int>().toList();
    return Solitaire._(m['draws']! as int, ints(m['stock']), ints(m['waste']), ints(m['foundations']), [for (final c in m['columns']! as List) ints(c)], ints(m['shut']));
  }

  String get text => jsonEncode({'draws': draws, 'stock': stock, 'waste': waste, 'foundations': foundations, 'columns': columns, 'shut': shut});

  Solitaire _with({List<int>? stock, List<int>? waste, List<int>? foundations, List<List<int>>? columns, List<int>? shut}) =>
      Solitaire._(draws, stock ?? this.stock, waste ?? this.waste, foundations ?? this.foundations, columns ?? this.columns, shut ?? this.shut);

  /// Turns cards from the stock, or the waste back over. Null when there are none.
  Solitaire? draw() {
    if (stock.isEmpty) return waste.isEmpty ? null : _with(stock: waste.reversed.toList(), waste: const []);
    final n = min(draws, stock.length);
    return _with(stock: stock.sublist(0, stock.length - n), waste: [...waste, ...stock.sublist(stock.length - n).reversed]);
  }

  /// The cards that move when the one at [from] is taken. Empty when it can't be.
  List<int> held(Spot from) => switch (from) {
        OnWaste() => [if (waste.isNotEmpty) waste.last],
        OnFoundation(:final suit) => [if (foundations[suit] > 0) suit * 13 + foundations[suit] - 1],
        // What lies open in a column is always in order.
        InColumn(:final column, :final index) => index < shut[column] || index >= columns[column].length ? const [] : columns[column].sublist(index),
      };

  Solitaire _taken(Spot from) {
    switch (from) {
      case OnWaste():
        return _with(waste: waste.sublist(0, waste.length - 1));
      case OnFoundation(:final suit):
        return _with(foundations: [...foundations]..[suit] -= 1);
      case InColumn(:final column, :final index):
        return _with(
          columns: [...columns]..[column] = columns[column].sublist(0, index),
          // The one below turns over.
          shut: index > 0 && shut[column] == index ? ([...shut]..[column] = index - 1) : shut,
        );
    }
  }

  /// To its foundation. Null when it doesn't fit.
  Solitaire? up(Spot from) {
    final cards = held(from);
    if (cards.length != 1 || from is OnFoundation) return null;
    final suit = Cards.suit(cards.single);
    if (foundations[suit] != Cards.rank(cards.single)) return null;
    return _taken(from)._with(foundations: [...foundations]..[suit] += 1);
  }

  /// To another column. Null when it doesn't fit.
  Solitaire? across(Spot from, int column) {
    final cards = held(from);
    if (cards.isEmpty || from is InColumn && from.column == column) return null;
    final on = columns[column].lastOrNull;
    final fits = on == null ? Cards.rank(cards.first) == 12 : Cards.rank(on) == Cards.rank(cards.first) + 1 && Cards.red(on) != Cards.red(cards.first);
    if (!fits) return null;
    final next = _taken(from);
    return next._with(columns: [...next.columns]..[column] = [...next.columns[column], ...cards]);
  }

  /// Where a tap sends it: up when it can, or else to a column. A king on the
  /// ground stays there, as nothing would come of it.
  Solitaire? sent(Spot from) {
    if (up(from) case final next?) return next;
    if (from is OnFoundation) return null;
    final useless = from is InColumn && from.index == 0;
    final able = [for (var c = 0; c < 7; c++) if (!(useless && columns[c].isEmpty)) (column: c, next: across(from, c))].where((a) => a.next != null).toList()
      ..sort((a, b) => (columns[a.column].isEmpty ? 1 : 0) - (columns[b.column].isEmpty ? 1 : 0));
    return able.firstOrNull?.next;
  }

  /// One step of the rest, when all is [clear].
  Solitaire? finish() => [for (var c = 0; c < 7; c++) if (columns[c].isNotEmpty) up(InColumn(c, columns[c].length - 1))].nonNulls.firstOrNull;
}
