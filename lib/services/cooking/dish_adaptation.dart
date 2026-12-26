/// What `DishAdaptations` answers with (BUT-2488).
library;

/// A food that can stand on a row instead of the recipe's.
class SwapOption {
  const SwapOption({
    required this.name,
    required this.row,
    this.atHome = false,
    this.apart = false,
    this.note,
  });

  final String name;

  /// The whole new row, amount included.
  final String row;
  final bool atHome;

  /// The table says it can be cooked for one portion beside the rest.
  final bool apart;

  /// How it behaves in cooking.
  final String? note;
}

/// A row of the dish and what it can be swapped for, best first.
class SwappableRow {
  const SwappableRow({
    required this.index,
    required this.food,
    required this.row,
    this.options = const [],
  });

  final int index;

  /// The food the recipe names there, without its amount.
  final String food;

  /// The recipe's row to swap: as written, or in grams when it counts pieces.
  final String row;
  final List<SwapOption> options;
}

/// What is known of a dish with its swaps made, for the needs asked about.
enum AdaptedVerdict {
  /// Free of all of them: "Mjölkfri".
  free,

  /// Nothing found, and not every row could be read: "Ej kontrollerat".
  unchecked,

  /// It still holds one of them.
  contains,
}

/// Ready-made swaps that make a dish fit [keys].
class DishAdaptation {
  const DishAdaptation({
    required this.keys,
    required this.rows,
    required this.verdict,
    this.blocked = const [],
  });

  /// Allergen and diet keys.
  final Set<String> keys;
  final List<SwappableRow> rows;

  /// Of the dish with the first option on every row.
  final AdaptedVerdict verdict;

  /// Foods nothing good can stand in for. Then there is nothing to use.
  final List<String> blocked;

  bool get usable =>
      blocked.isEmpty && rows.isNotEmpty && verdict != AdaptedVerdict.contains;

  Map<int, String> get firstChoice => {
    for (final row in rows) row.index: row.options.first.row,
  };
}

class DishAdaptationOffer {
  const DishAdaptationOffer({this.first = const [], this.more = const []});

  /// What the people eating need, shown at once.
  final List<DishAdaptation> first;

  /// Everything else, under "Fler".
  final List<DishAdaptation> more;
}
