import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/food_keeping.dart';
import 'package:butlery/services/pantry/pantry_unit_factor.dart';
import 'package:butlery/services/shopping/menu_shopping_pantry_deduction.dart';
import 'package:butlery/services/shopping/shopping_line_cleaner.dart';
import 'package:butlery/utils/text/unit_definitions.dart';

/// What a check-off and the answer "Har hemma" write to the pantry rows that
/// are already there (BUT-2491). Pure: nothing is read or written.
class PantryPurchase {
  const PantryPurchase._();

  /// Whether [item] is put in the pantry without an amount: 2 tsk of a spice
  /// is a jar, and an amount would be used up by one dish.
  static bool keepsNoAmount(UnifiedShoppingItem item) =>
      item.amount <= 0 ||
      (FoodKeeping.isSpoonUnit(item.unit) &&
          !FoodKeeping.isFresh(item.name, ingredientId: item.ingredientId));

  /// The row a check-off of [item] writes to, or null when it is a new row.
  static PantryRowChange? checkOff(
    UnifiedShoppingItem item,
    List<PantryItem> pantry,
    DateTime now,
  ) {
    // Both sides are read the way the list's pantry deduction reads them, so
    // what covers a row there is what a check-off grows here (BUT-2639).
    final bought = _asTheListReads(item.name, item.unit);
    final sameName = [
      for (final p in pantry)
        if (IngredientIdentity.sameItem(
          _asTheListReads(p.ingredientName, p.unit).name,
          p.ingredientId,
          bought.name,
          item.ingredientId,
        ))
          p,
    ];
    if (sameName.isEmpty) return null;
    final match = sameName
        .where(
          (p) => _asTheListReads(p.ingredientName, p.unit).unit == bought.unit,
        )
        .firstOrNull;

    if (keepsNoAmount(item)) {
      final row =
          sameName.where((p) => p.quantity == null).firstOrNull ??
          match ??
          sameName.first;
      return FoodKeeping.isGone(row)
          ? _replace(row, null, now)
          : _write(row, now);
    }

    // What was bought is added as a relative change, never as a new total
    // computed here: a tick on another device in the meantime is kept.
    if (match != null && match.quantity != null) {
      return FoodKeeping.isGone(match)
          ? _replace(match, item.amount, now)
          : _write(match, now, add: item.amount);
    }

    // A row without an amount ("har hemma") has nothing to add to. Q5-02 = A
    // (produktbeslut 2026-09-24): it takes the bought amount, in the bought
    // unit, since "har hemma" named no unit to keep. Interpretation: that
    // holds for a same-name row in any unit; a row with a known amount in
    // another unit is still a row of its own. Names that are only alike once
    // cleaned must agree on cloves or heads, since the row keeps its own name
    // and takes the bought unit.
    final unknown =
        match ??
        sameName
            .where(
              (p) =>
                  p.quantity == null &&
                  (IngredientIdentity.sameItem(
                        p.ingredientName,
                        p.ingredientId,
                        item.name,
                        item.ingredientId,
                      ) ||
                      (_asTheListReads(p.ingredientName, p.unit).unit ==
                              'klyfta') ==
                          (bought.unit == 'klyfta')),
            )
            .firstOrNull;
    if (unknown == null) return null;
    return _write(unknown, now, add: item.amount, unit: item.unit);
  }

  /// "Har hemma" on [item]: every row the list counts for it is confirmed, a
  /// passed date is taken off, and a known amount too small for what the list
  /// needs is raised. Empty when the item is not in [pantry].
  ///
  /// With [otherParts], the same food's other rows on the list (BUT-2545), the
  /// answer is about this row's amount only: food without an amount would
  /// strike the other rows too. Empty then also when no row can take it.
  static List<PantryRowChange> confirm(
    UnifiedShoppingItem item,
    List<PantryItem> pantry,
    DateTime now, {
    List<UnifiedShoppingItem> otherParts = const [],
  }) {
    final line = ShoppingLineCleaner.clean(
      item.name,
      unit: UnitDefinitions.canonical(item.unit),
    );
    final rows = MenuShoppingPantryDeduction.matching(
      line.name,
      item.ingredientId,
      pantry,
    );
    if (hasOwnAmount(item, otherParts)) {
      return _confirmPart(item, line.unit, otherParts, rows, now);
    }
    final hasExtra = item.origins?.extraAmounts.isNotEmpty ?? false;
    final hasUnknown = rows.any((row) => row.quantity == null);
    final hasMeasuredNeed = item.amount > 0 || hasExtra;
    // BUT-2786: confirming a concrete pantry quantity in an incompatible unit
    // (or against a multi-unit row) no longer covers the list row on the next
    // sync, so let the caller add a quantity-less "Har hemma" row instead.
    if (hasMeasuredNeed &&
        !hasUnknown &&
        (hasExtra || rows.every((row) => _per(row, line.unit) == null))) {
      return const [];
    }
    final short = _shortOf(item, line.unit, rows);
    final raiseId = short == null
        ? null
        : rows.where((row) => _per(row, line.unit) != null).firstOrNull?.id;
    return [
      for (final row in rows)
        _write(
          row,
          now,
          add: row.id == raiseId && short != null
              ? short / _per(row, line.unit)!
              : 0,
        ),
    ];
  }

  /// Whether "Har hemma" on [item] writes its amount, so that [otherParts] of
  /// the same food stay on the list.
  static bool hasOwnAmount(
    UnifiedShoppingItem item,
    List<UnifiedShoppingItem> otherParts,
  ) =>
      otherParts.isNotEmpty &&
      !keepsNoAmount(item) &&
      (item.origins?.extraAmounts.isEmpty ?? true);

  /// [item] as "Har hemma" adds it when no pantry row can take its own amount.
  /// The new row is newer than the ticks of the [otherParts] already bought,
  /// so the list gives them their share of it first: it is in the amount.
  static UnifiedShoppingItem asNewRow(
    UnifiedShoppingItem item,
    List<UnifiedShoppingItem> otherParts,
  ) {
    if (!hasOwnAmount(item, otherParts)) return item;
    final unit = ShoppingLineCleaner.clean(
      item.name,
      unit: UnitDefinitions.canonical(item.unit),
    ).unit;
    return item.copyWith(
      amount: _needWith(item, unit, otherParts.where((part) => part.bought)),
    );
  }

  static List<PantryRowChange> _confirmPart(
    UnifiedShoppingItem item,
    String unit,
    List<UnifiedShoppingItem> otherParts,
    List<PantryItem> rows,
    DateTime now,
  ) {
    final counted = [
      for (final row in rows)
        if (_per(row, unit) != null) row,
    ];
    final need = _needWith(item, unit, otherParts);
    if (counted.isEmpty) {
      final unknown = rows.where((row) => row.quantity == null).firstOrNull;
      return [
        if (unknown != null) _write(unknown, now, add: need, unit: item.unit),
      ];
    }
    final have = counted.fold(
      0.0,
      (total, row) => total + row.quantity! * _per(row, unit)!,
    );
    final short = need - have;
    return [
      for (final (i, row) in counted.indexed)
        _write(
          row,
          now,
          add: i == 0 && short > 1e-6 ? short / _per(row, unit)! : 0,
        ),
    ];
  }

  /// What must be at home in [unit] for [item] to be covered. The list gives
  /// what is at home to the parts already bought, and to an earlier part it
  /// shows with less than its dishes ask for. Their share is not [item]'s.
  static double _needWith(
    UnifiedShoppingItem item,
    String unit,
    Iterable<UnifiedShoppingItem> otherParts,
  ) {
    var need = _needOf(item, unit);
    for (final part in otherParts) {
      final per = PantryUnitFactor.unitsOfToPerFrom(
        UnitDefinitions.canonical(part.unit),
        unit,
      );
      if (per == null) continue;
      final asked = _needOf(part, unit, shown: part.amount * per);
      need += part.bought ? asked : asked - part.amount * per;
    }
    return need;
  }

  /// What [item]'s dishes ask for in [unit], never less than the row shows.
  static double _needOf(
    UnifiedShoppingItem item,
    String unit, {
    double? shown,
  }) {
    final amount = shown ?? item.amount;
    final origins = item.origins;
    final asked = origins == null || origins.entries.isEmpty
        ? null
        : _askedBy(item, unit);
    return asked != null && asked > amount ? asked : amount;
  }

  /// How much [rows] lack of what the list needs in [unit]; null when nothing
  /// does, or when a quantity-less row covers it once confirmed.
  static double? _shortOf(
    UnifiedShoppingItem item,
    String unit,
    List<PantryItem> rows,
  ) {
    if (rows.isEmpty || rows.any((p) => p.quantity == null)) return null;
    final origins = item.origins;
    if (origins != null && origins.extraAmounts.isNotEmpty) return null;
    final convertible = [
      for (final row in rows)
        if (_per(row, unit) != null) row,
    ];
    if (convertible.isEmpty) return null;
    var have = 0.0;
    var counted = 0.0;
    for (final row in convertible) {
      final amount = row.quantity! * _per(row, unit)!;
      have += amount;
      if (!FoodKeeping.isGone(row)) counted += amount;
    }
    // The row can show only what was missing, so the need is what the dishes
    // ask for, or else what is shown on top of what was taken off.
    final asked = origins == null || origins.entries.isEmpty
        ? 0.0
        : _askedBy(item, unit) ?? item.amount + counted;
    final need = asked > item.amount ? asked : item.amount;
    final short = need - have;
    return short > 1e-6 ? short : null;
  }

  /// What the row's dishes ask for in [unit], or null when that is not known
  /// for every one of them.
  static double? _askedBy(UnifiedShoppingItem item, String unit) {
    final origins = item.origins!;
    if (origins.more > 0) return null;
    var sum = 0.0;
    for (final origin in origins.entries) {
      final amount = origin.amount;
      if (amount == null) return null;
      final from = ShoppingLineCleaner.clean(
        item.name,
        unit: UnitDefinitions.canonical(origin.unit),
      ).unit;
      final per = PantryUnitFactor.unitsOfToPerFrom(from, unit);
      if (per == null) return null;
      sum += amount * per;
    }
    return sum;
  }

  static double? _per(PantryItem row, String unit) => row.quantity == null
      ? null
      : MenuShoppingPantryDeduction.perUnitOf(row, unit);

  /// [row] bought or confirmed at [now], with [add] more of it. A passed date
  /// is taken off.
  static PantryRowChange _write(
    PantryItem row,
    DateTime now, {
    double add = 0,
    String? unit,
  }) {
    final expired = row.expiryStatus == PantryExpiryStatus.expired;
    final newUnit = unit != null && unit != row.unit ? unit : null;
    return PantryRowChange.changed(
      row,
      row.copyWith(
        addedAt: now,
        quantity: add == 0 ? null : (row.quantity ?? 0) + add,
        unit: newUnit,
        clearExpiryDate: expired,
      ),
      changes: {
        'addedAt': Timestamp.fromDate(now),
        if (add != 0) 'quantity': FieldValue.increment(add),
        'unit': ?newUnit,
        if (expired) 'expiryDate': FieldValue.delete(),
      },
      amount: add,
    );
  }

  /// What was left of [row] is gone, so what was bought takes its place.
  static PantryRowChange _replace(
    PantryItem row,
    double? amount,
    DateTime now,
  ) => PantryRowChange.changed(
    row,
    row.copyWith(
      addedAt: now,
      quantity: amount,
      clearQuantity: amount == null,
      clearExpiryDate: true,
    ),
    changes: {
      'addedAt': Timestamp.fromDate(now),
      'quantity': amount ?? FieldValue.delete(),
      if (row.expiryDate != null) 'expiryDate': FieldValue.delete(),
    },
    amount: amount ?? 0,
  );

  /// One of the returned unit holds as much as one of [unit], so a bought
  /// amount is added to the row as it is.
  static ({String name, String unit}) _asTheListReads(
    String name,
    String unit,
  ) {
    final clean = ShoppingLineCleaner.clean(
      name,
      unit: UnitDefinitions.canonical(unit),
    );
    return (
      name: clean.name,
      unit: PantryUnitFactor.isCount(clean.unit) ? '' : clean.unit,
    );
  }
}
