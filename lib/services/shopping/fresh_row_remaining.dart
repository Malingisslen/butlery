part of 'fresh_row_split.dart';

/// What is left to buy of each part. What is at home goes first to the parts
/// [bought] whose purchase reached the pantry, and then to the earliest part
/// still to buy. A purchase that never reached it ("Lägg köpta varor i skafferiet" off)
/// takes nothing from the others.
Map<int, MenuShoppingMergeLine> _linesOf(
  MenuShoppingPantryRow passed,
  Map<int, AggregatedShoppingItem> parts,
  Map<int, DateTime?>? bought,
  Set<int> open, {
  Set<String> usedUpIds = const {},
}) {
  final (:row, :line, :taken, :staple, :atHome) = passed;
  final ticks = bought ?? const <int, DateTime?>{};
  final ticked = parts.keys.where(ticks.containsKey);
  final reached = {
    for (final part in ticked)
      if (_reachedPantry(ticks[part], parts[part]!, atHome)) part,
  };
  if (staple) return const {};
  // With a part that reached it, food at home nobody can count is that
  // purchase.
  if (line == null && reached.isEmpty) {
    if (_isCounted(passed, parts.values)) return const {};
    return {
      for (final part in _stillToBuy(parts.keys, open, ticks.keys))
        part: MenuShoppingPantryDeduction.lineOf(
          _named(row, parts[part]!),
          parts[part]!.amount,
        ),
    };
  }

  // BUT-2786: when parts use incompatible units, the whole-week row carries
  // extraAmounts and cannot fold pantry stock into a single scalar in
  // row.unit. Deduct each single-unit part against remaining compatible stock
  // instead so answering "Har hemma" on one part still covers that part.
  if (row.extraAmounts.isNotEmpty) {
    return _linesOfMixedUnits(
      passed,
      parts,
      reached,
      ticks,
      ticked,
      usedUpIds,
    );
  }

  var left = taken;
  final toBuy = <int, double?>{};
  for (final part in [
    ...reached,
    ...parts.keys.where((part) => !ticks.containsKey(part)),
    ...ticked.where((part) => !reached.contains(part)),
  ]) {
    final need = parts[part]!.amount;
    if (need == null || need <= 0) {
      if (left <= _nothing) toBuy[part] = need;
      continue;
    }
    final per = left <= _nothing
        ? null
        : PantryUnitFactor.unitsOfToPerFrom(row.unit, parts[part]!.unit);
    final used = per == null ? 0.0 : (left * per < need ? left * per : need);
    if (per != null) left -= used / per;
    if (need - used > _nothing) toBuy[part] = need - used;
  }
  return {
    for (final MapEntry(key: part, value: of) in parts.entries)
      if (toBuy.containsKey(part))
        part: MenuShoppingPantryDeduction.lineOf(
          _named(row, of),
          toBuy[part],
          mark: line?.mark ?? MenuShoppingPantryMark.none,
          uncertain: line?.uncertain ?? false,
        ),
  };
}

/// Deducts counted pantry stock across [parts] when the combined row holds
/// incompatible units (e.g. `2 msk` on Monday and `1 kruka` on Sunday).
Map<int, MenuShoppingMergeLine> _linesOfMixedUnits(
  MenuShoppingPantryRow passed,
  Map<int, AggregatedShoppingItem> parts,
  Set<int> reached,
  Map<int, DateTime?> ticks,
  Iterable<int> ticked,
  Set<String> usedUpIds,
) {
  final (:row, :line, taken: _, staple: _, :atHome) = passed;
  final counted = [
    for (final item in atHome)
      if (!usedUpIds.contains(item.id) &&
          item.expiryStatus != PantryExpiryStatus.expired &&
          !FoodKeeping.isPastFresh(item))
        item,
  ];
  final stock = [
    for (final item in counted)
      if (item.quantity != null && item.quantity! > 0)
        (item: item, left: item.quantity!),
  ];
  final toBuy = <int, double?>{};
  for (final part in [
    ...reached,
    ...parts.keys.where((part) => !ticks.containsKey(part)),
    ...ticked.where((part) => !reached.contains(part)),
  ]) {
    final of = parts[part]!;
    final need = of.amount;
    if (of.extraAmounts.isNotEmpty) {
      toBuy[part] = need;
      continue;
    }
    if (need == null || need <= 0) {
      if (counted.isEmpty) toBuy[part] = need;
      continue;
    }
    var missing = need;
    for (var i = 0; i < stock.length && missing > _nothing; i++) {
      final entry = stock[i];
      if (entry.left <= _nothing) continue;
      final per = MenuShoppingPantryDeduction.perUnitOf(entry.item, of.unit);
      if (per == null) continue;
      final have = entry.left * per;
      final used = have < missing ? have : missing;
      missing -= used;
      stock[i] = (item: entry.item, left: entry.left - used / per);
    }
    if (missing > _nothing) toBuy[part] = missing;
  }
  return {
    for (final MapEntry(key: part, value: of) in parts.entries)
      if (toBuy.containsKey(part))
        part: MenuShoppingPantryDeduction.lineOf(
          _named(row, of),
          toBuy[part],
          mark: line?.mark ?? MenuShoppingPantryMark.none,
          uncertain: line?.uncertain ?? false,
        ),
  };
}

/// Whether what is at home was measured against every one of [parts], so
/// that none of them is covered by food nobody can count.
bool _isCounted(
  MenuShoppingPantryRow passed,
  Iterable<AggregatedShoppingItem> parts,
) =>
    passed.row.extraAmounts.isEmpty &&
    parts.every((part) => (part.amount ?? 0) > 0) &&
    passed.taken >= passed.row.amount! - _nothing;

/// The rows that food at home nobody can count leaves on the list. A part
/// that is gone from it while another is [open] may be the one answered
/// "Har hemma", which says nothing of the open one: buying one too many is
/// the safe side. With every part open the food covers them all.
Iterable<int> _stillToBuy(
  Iterable<int> parts,
  Set<int> open,
  Iterable<int> ticked,
) {
  final waiting = parts.where(
    (part) => open.contains(part) && !ticked.contains(part),
  );
  return waiting.length == parts.length ? const [] : waiting;
}

/// Whether a tick at [at] put [part] in the pantry. The phone that ticks
/// stamps the pantry row right after, so a purchase that arrived left a row
/// at least as new, without an amount or in a unit [part] can be counted in.
/// A tick without a time counts as arrived: buying one too many is the safe
/// side.
bool _reachedPantry(
  DateTime? at,
  AggregatedShoppingItem part,
  List<PantryItem> atHome,
) =>
    at == null ||
    atHome.any(
      (item) =>
          item.addedAtKnown &&
          !item.addedAt.isBefore(at) &&
          ((part.amount ?? 0) <= 0 ||
              item.quantity == null ||
              MenuShoppingPantryDeduction.perUnitOf(item, part.unit) != null),
    );

/// A remainder this small is rounding, not food to buy.
const _nothing = 1e-6;

/// [part] under the name, aisle and registry id of the whole [row].
AggregatedShoppingItem _named(
  AggregatedShoppingItem row,
  AggregatedShoppingItem part,
) => AggregatedShoppingItem(
  name: row.name,
  amount: part.amount,
  unit: part.unit,
  category: row.category,
  sourceCount: part.sourceCount,
  recipeCount: part.recipeCount,
  extraAmounts: part.extraAmounts,
  ingredientId: row.ingredientId,
  origins: part.origins,
);
