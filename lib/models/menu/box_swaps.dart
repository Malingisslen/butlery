/// The swaps the food in a box was cooked with (BUT-2488).
library;

import 'package:butlery/models/menu/entry_variant.dart';

/// Stored form of a box's `swaps`: which row, the row's hash, and the whole
/// row as it was cooked. No reason and no person: a box says what is in it.
abstract final class BoxSwaps {
  /// `firestore.rules` bounds `swaps` on a meal box to this many.
  static const int maxRows = kMaxWeekVariants;

  /// Food cooked with a swap the app cannot name. A dish read with it is free
  /// of nothing.
  static const EntryVariant unreadable = EntryVariant.unreadable({
    'unreadable': true,
  });

  static const _keys = {'ingredientIndex', 'lineHash', 'chosen'};

  static List<Map<String, dynamic>> toList(List<EntryVariant> swaps) => [
    if (swaps.length > maxRows)
      unreadable.raw!
    else
      for (final s in swaps)
        s.raw ??
            {
              'ingredientIndex': s.ingredientIndex,
              'lineHash': s.lineHash,
              'chosen': s.chosen,
            },
  ];

  /// Anything stored that is not a list of whole rows reads as [unreadable],
  /// never as no swap.
  static List<EntryVariant> fromList(Object? raw) {
    if (raw == null) return const [];
    if (raw is! List) return const [unreadable];
    return List.unmodifiable([for (final row in raw) _read(row)]);
  }

  static EntryVariant _read(Object? row) {
    if (row is! Map) return unreadable;
    final index = row['ingredientIndex'];
    final hash = row['lineHash'];
    final chosen = row['chosen'];
    if (row.length == _keys.length &&
        index is int &&
        hash is String &&
        chosen is String) {
      final swap = EntryVariant(
        ingredientIndex: index,
        lineHash: hash,
        chosen: chosen,
        kind: EntryVariantKind.swap,
      );
      if (swap.isWithinBounds) return swap;
    }
    return EntryVariant.unreadable({
      for (final e in row.entries) '${e.key}': e.value,
    });
  }
}
