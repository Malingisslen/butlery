import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show immutable;

/// How one check-off changed the pantry.
enum PantryCheckoffKind {
  /// A new row was added.
  created,

  /// The bought amount was added to a row with a known amount.
  added,

  /// A row without an amount ("har hemma") took the bought amount.
  filled,
}

/// What one shopping-list check-off put in the pantry, so Ångra can take
/// exactly that back (H-39, "på från start, med Ångra").
@immutable
class PantryCheckoffReceipt {
  const PantryCheckoffReceipt({
    required this.itemId,
    required this.kind,
    required this.amount,
  });

  final String itemId;
  final PantryCheckoffKind kind;
  final double amount;

  /// The update that undoes [added] or [filled]; [created] is undone by
  /// deleting the row instead.
  Map<String, Object> get takeBackChanges => switch (kind) {
    PantryCheckoffKind.added => {'quantity': FieldValue.increment(-amount)},
    PantryCheckoffKind.filled => {'quantity': FieldValue.delete()},
    PantryCheckoffKind.created => const {},
  };
}
