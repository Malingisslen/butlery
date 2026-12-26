// lib/services/shopping/week_list_reconciler.dart

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/shopping_repository.dart'
    show PersonalMergeWrite;
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/utils/text/unit_definitions.dart';

/// The two places the week menu writes a week's list from. Both write into
/// the same list, so each only keeps its own rows in step.
enum ShoppingRowOrigin {
  /// The calendar: the week plan, scaled to who is home.
  plan,

  /// The generated menu in list mode, at its authored amounts.
  menu,
}

/// Keeps one source's rows on a week's list in step with that source, so
/// that syncing twice never doubles a row, and the user's own work survives:
/// a row they changed, a row they ticked and a row they typed are never
/// touched.
///
/// Pure: the caller reads the list and writes the plan.
abstract final class WeekListReconciler {
  /// The values a user can see and change on a row. A row whose fingerprint
  /// no longer equals its `generatedAs` was changed after the sync wrote it.
  ///
  /// BUT-2485: a row's `origins` and `pantryMark` are not in it. The user
  /// cannot change either, and a dish moved to another day changes the
  /// origins, which must not read as the user's edit. [reconcile] compares
  /// them on their own.
  static String fingerprint(UnifiedShoppingItem item) => [
    _key(item),
    _amount(item.amount),
    item.category,
    item.note.orEmpty(),
  ].join('|');

  /// [fresh] stamped as rows [origin] wrote, ready to compare and store.
  static List<UnifiedShoppingItem> stamp(
    List<UnifiedShoppingItem> fresh,
    ShoppingRowOrigin origin,
  ) => [
    for (final item in fresh)
      item.copyWith(generatedFrom: origin.name, generatedAs: fingerprint(item)),
  ];

  /// [listRows] are the rows the list's `menuItemIds` names; any other row is
  /// the user's own and is not passed in. [fresh] are [origin]'s rows as
  /// [stamp] returns them.
  ///
  /// [neededParts] names the food that does not keep all week and the parts
  /// of it the week asks for, one that is at home included (BUT-2545). A row
  /// answers for its own part, and for another only when the week no longer
  /// needs its own.
  static PersonalMergeWrite reconcile({
    required List<UnifiedShoppingItem> listRows,
    required List<UnifiedShoppingItem> fresh,
    required ShoppingRowOrigin origin,
    Map<String, Set<int>> neededParts = const {},
  }) {
    final own = <String, List<UnifiedShoppingItem>>{};
    // Rows written before rows carried their origin, from either source.
    final legacy = <String, List<UnifiedShoppingItem>>{};
    for (final row in listRows) {
      if (row.generatedFrom == origin.name) {
        // Known by what it was written as, so a row the user renamed still
        // answers for its ingredient and is not added again beside it.
        (own[_matchKey(_writtenKey(row), neededParts)] ??= []).add(row);
      } else if (row.generatedFrom == null) {
        (legacy[_matchKey(_key(row), neededParts)] ??= []).add(row);
      }
    }

    final add = <UnifiedShoppingItem>[];
    final update = <UnifiedShoppingItem>[];
    for (final next in fresh) {
      final key = _matchKey(_key(next), neededParts);
      final needed = neededParts[_nameOf(key)];
      final row = _takeFor(next, own[key], needed);
      if (row != null) {
        if (isUntouched(row) && !row.bought && _differs(row, next)) {
          update.add(_overwrite(row, next));
        }
        continue;
      }
      final old = _takeFor(next, legacy[key], needed);
      if (old != null) {
        // Its amount is what the sync would write, so nobody changed it:
        // from now on it is this source's row. Otherwise it is left alone,
        // and no second row is added beside it.
        if (old.amount == next.amount &&
            _matchKey(_key(old)) == _matchKey(_key(next))) {
          update.add(
            old.copyWith(
              generatedFrom: origin.name,
              generatedAs: fingerprint(old),
            ),
          );
        }
        continue;
      }
      add.add(next);
    }

    final remove = [
      for (final rows in own.values)
        for (final row in rows)
          if (isUntouched(row) && !row.bought) row,
    ];
    return PersonalMergeWrite(
      add: List.unmodifiable(add),
      update: List.unmodifiable(update),
      remove: List.unmodifiable(remove),
    );
  }

  /// Takes the row that answers for [next] out of [rows]. [needed] is null
  /// for food that keeps, whose rows answer in the order they stand.
  static UnifiedShoppingItem? _takeFor(
    UnifiedShoppingItem next,
    List<UnifiedShoppingItem>? rows,
    Set<int>? needed,
  ) {
    if (rows == null || rows.isEmpty) return null;
    if (needed == null) return rows.removeAt(0);
    final part = _partOf(next);
    final samePart = rows.where((row) => _partOf(row) == part);
    final row = samePart.isNotEmpty
        ? _first(samePart, (row) => _duplicateRank(row, next))
        : _first(
            rows.where((row) => !needed.contains(_partOf(row))),
            (row) => isUntouched(row) && !row.bought ? 0 : 1,
          );
    if (row != null) rows.remove(row);
    return row;
  }

  static UnifiedShoppingItem? _first(
    Iterable<UnifiedShoppingItem> rows,
    int Function(UnifiedShoppingItem row) rank,
  ) {
    UnifiedShoppingItem? best;
    for (final row in rows) {
      if (best == null || rank(row) < rank(best)) best = row;
    }
    return best;
  }

  /// Two rows for one part, as when two phones wrote it at once: the ticked
  /// one answers, so the other comes off. With "Slå samman dubbletter" off
  /// they are different dishes instead, and a row answers for its own.
  static int _duplicateRank(UnifiedShoppingItem row, UnifiedShoppingItem next) {
    final dishes = {...?row.origins?.entries.map((dish) => dish.recipeId)};
    final sameDishes =
        next.origins?.entries.every((d) => dishes.contains(d.recipeId)) ?? true;
    return (sameDishes ? 0 : 2) + (row.bought ? 0 : 1);
  }

  static int _partOf(UnifiedShoppingItem row) => row.origins?.part ?? 1;

  /// [MenuShoppingSource.boughtParts], from [origin]'s rows on [list].
  static Map<String, Map<int, DateTime?>> boughtParts(
    UnifiedShoppingList list,
    ShoppingRowOrigin origin,
  ) {
    final parts = <String, Map<int, DateTime?>>{};
    for (final row in _weekRows(list, origin)) {
      if (!row.bought) continue;
      final ticks = parts[_nameOf(_writtenKey(row))] ??= {};
      ticks.update(
        _partOf(row),
        (first) => row.purchasedAt == null || first == null
            ? null
            : (row.purchasedAt!.isBefore(first) ? row.purchasedAt : first),
        ifAbsent: () => row.purchasedAt,
      );
    }
    return parts;
  }

  /// [MenuShoppingSource.openParts], from [origin]'s rows on [list].
  static Map<String, Set<int>> openParts(
    UnifiedShoppingList list,
    ShoppingRowOrigin origin,
  ) {
    final parts = <String, Set<int>>{};
    for (final row in _weekRows(list, origin)) {
      if (row.bought) continue;
      (parts[_nameOf(_writtenKey(row))] ??= {}).add(_partOf(row));
    }
    return parts;
  }

  static Iterable<UnifiedShoppingItem> _weekRows(
    UnifiedShoppingList list,
    ShoppingRowOrigin origin,
  ) {
    final menuIds = (list.menuItemIds ?? const <String>[]).toSet();
    return list.items.where(
      (row) =>
          menuIds.contains(row.id) &&
          (row.generatedFrom == null || row.generatedFrom == origin.name),
    );
  }

  /// The other parts of [item]'s food that the same source wrote for the same
  /// week among [rows].
  static List<UnifiedShoppingItem> otherParts(
    UnifiedShoppingItem item,
    Iterable<UnifiedShoppingItem> rows,
  ) {
    if (item.generatedFrom == null) return const [];
    final name = _nameOf(_writtenKey(item));
    return [
      for (final row in rows)
        if (row.generatedFrom == item.generatedFrom &&
            row.origins?.week == item.origins?.week &&
            _partOf(row) != _partOf(item) &&
            _nameOf(_writtenKey(row)) == name)
          row,
    ];
  }

  /// Whether [list] holds a row an earlier sync of [origin] wrote, or with
  /// [orLegacy] a row written before rows carried their origin.
  static bool holdsRowsFrom(
    UnifiedShoppingList list,
    ShoppingRowOrigin origin, {
    bool orLegacy = false,
  }) {
    final menuIds = (list.menuItemIds ?? const <String>[]).toSet();
    return list.items.any(
      (item) =>
          menuIds.contains(item.id) &&
          (item.generatedFrom == origin.name ||
              (orLegacy && item.generatedFrom == null)),
    );
  }

  static String _key(UnifiedShoppingItem item) =>
      '${IngredientIdentity.nameKey(item.name)}|'
      '${UnitDefinitions.canonical(item.unit)}';

  /// [key] with "st" read as no unit, since both count pieces (BUT-2639). For
  /// food in [neededParts] also one unit per measurement family: a split
  /// moves 1.4 kg to 600 g, and both are the same food to buy (BUT-2545).
  /// For the comparison only: [fingerprint] is stored on every row, so a
  /// change there would read as the user's edit.
  static String _matchKey(
    String key, [
    Map<String, Set<int>> neededParts = const {},
  ]) {
    final name = _nameOf(key);
    final unit = key.substring(name.length + 1);
    if (unit == 'st') return '$name|';
    if (!neededParts.containsKey(name)) return key;
    return '$name|${UnitDefinitions.baseFactor(unit)?.$2 ?? unit}';
  }

  static String _nameOf(String key) => key.split('|').first;

  static String _writtenKey(UnifiedShoppingItem row) {
    final written = row.generatedAs;
    if (written == null) return _key(row);
    return written.split('|').take(2).join('|');
  }

  /// Whole amounts without a decimal, so the fingerprint reads the same on
  /// the web, where `2.0.toString()` is "2".
  static String _amount(double amount) =>
      amount == amount.roundToDouble() && amount.isFinite
      ? amount.toInt().toString()
      : amount.toString();

  /// Whether [row] still holds the values the sync wrote: nobody changed it.
  static bool isUntouched(UnifiedShoppingItem row) =>
      row.generatedAs == fingerprint(row);

  static bool _differs(UnifiedShoppingItem row, UnifiedShoppingItem next) =>
      row.generatedAs != next.generatedAs ||
      row.name != next.name ||
      row.unit != next.unit ||
      row.ingredientId != next.ingredientId ||
      row.origins != next.origins ||
      row.pantryMark != next.pantryMark;

  /// [row] with [next]'s values, keeping its id, tick and history.
  static UnifiedShoppingItem _overwrite(
    UnifiedShoppingItem row,
    UnifiedShoppingItem next,
  ) => row.copyWith(
    name: next.name,
    amount: next.amount,
    unit: next.unit,
    category: next.category,
    note: next.note,
    clearNote: next.note == null,
    ingredientId: next.ingredientId,
    generatedFrom: next.generatedFrom,
    generatedAs: next.generatedAs,
    origins: next.origins,
    clearOrigins: next.origins == null,
    pantryMark: next.pantryMark,
    clearPantryMark: next.pantryMark == null,
  );
}
