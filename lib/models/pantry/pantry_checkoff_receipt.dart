import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show immutable;

import 'package:butlery/models/pantry/pantry_item.dart';

/// One pantry row a purchase or an answer to "Har du hemma?" wrote: what is
/// stored, and what it takes to undo exactly that (BUT-2491).
@immutable
class PantryRowChange {
  /// [before] became [after] by [changes]. [amount] is what the purchase or
  /// answer put in its quantity, 0 when nothing.
  const PantryRowChange.changed(
    PantryItem this.before,
    PantryItem this.after, {
    required this.changes,
    this.amount = 0,
  });

  /// [after] was added.
  PantryRowChange.created(PantryItem this.after)
    : before = null,
      changes = const {},
      amount = after.quantity ?? 0;

  /// [before] was removed whole ("Slut").
  const PantryRowChange.removed(PantryItem this.before)
    : after = null,
      changes = const {},
      amount = 0;

  /// Null for a row that was added.
  final PantryItem? before;

  /// Null for a row that was removed. Its `addedAt` is when this was written.
  final PantryItem? after;

  /// The update that was written to the row.
  final Map<String, Object> changes;
  final double amount;

  String get itemId => (before ?? after)!.id;

  /// The update that undoes this on a row whose stored `addedAt` is
  /// [storedAt]; null deletes the row. A row bought or confirmed again since
  /// keeps that, and only loses [amount].
  Map<String, Object>? takeBackChanges(DateTime? storedAt) {
    final untouched =
        storedAt != null && storedAt.isAtSameMomentAs(after!.addedAt);
    if (!untouched) return amount == 0 ? const {} : {'quantity': _less};
    final before = this.before;
    if (before == null) return null;
    final stored = before.toFirestore();
    return {
      for (final MapEntry(:key, :value) in changes.entries)
        // An added amount is taken off again, so cooking in between counts;
        // a replaced one comes back as it was.
        key:
            key == 'quantity' &&
                value is FieldValue &&
                amount != 0 &&
                before.quantity != null
            ? _less
            : stored[key] ?? FieldValue.delete(),
    };
  }

  FieldValue get _less => FieldValue.increment(-amount);
}

/// What one check-off or one answer did to the pantry, so Ångra can take
/// exactly that back (H-39, "på från start, med Ångra").
@immutable
class PantryCheckoffReceipt {
  const PantryCheckoffReceipt(this.rows, {this.household = false});

  final List<PantryRowChange> rows;

  /// Whether the household's pantry was written, rather than the person's own.
  final bool household;
}
