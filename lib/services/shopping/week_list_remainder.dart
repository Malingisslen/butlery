part of 'week_list_reconciler.dart';

typedef _Purchase = (String, int, ShoppingWeeks?);

/// Reserve bought and hand-edited quantities before matching the remaining
/// demand to open rows. An existing remainder can then change or disappear
/// without touching a purchase, even if Firestore returns the rows reversed.
(List<UnifiedShoppingItem>, List<UnifiedShoppingItem>) _remainingRows(
  List<UnifiedShoppingItem> existing,
  List<UnifiedShoppingItem> fresh,
  ShoppingRowOrigin origin,
  Map<String, Set<int>> parts, {
  bool together = false,
  String? listWeek,
}) {
  _Purchase key(UnifiedShoppingItem row) {
    final written = WeekListReconciler._writtenKey(row);
    final food = WeekListReconciler._nameOf(written);
    return (
      WeekListReconciler._matchKey(written, parts),
      parts.containsKey(food) ? WeekListReconciler._partOf(row) : 1,
      together
          ? ShoppingItemOrigins.weeksOf(row.origins, listWeek: listWeek)
          : null,
    );
  }

  final openDishes = <_Purchase, Set<String>>{};
  for (final item in existing) {
    if (item.generatedFrom != origin.name ||
        WeekListReconciler.isSettled(item)) {
      continue;
    }
    for (final dish in item.origins?.entries ?? const []) {
      (openDishes[key(item)] ??= {}).add(dish.dishKey);
    }
  }
  final fixed = <_Purchase, List<UnifiedShoppingItem>>{};
  for (final row in existing) {
    if (row.generatedFrom != origin.name ||
        !WeekListReconciler.isSettled(row)) {
      continue;
    }
    // A rename may be a deliberate substitution. Keep the existing matching
    // policy for such rows and for older rows without a quantity baseline.
    if (WeekListReconciler._writtenKey(row) != WeekListReconciler._key(row)) {
      continue;
    }
    (fixed[key(row)] ??= []).add(row);
  }
  if (fixed.isEmpty) return (existing, fresh);

  final counts = <_Purchase, int>{};
  for (final row in fresh) {
    counts.update(key(row), (n) => n + 1, ifAbsent: () => 1);
  }
  final reserved = <String>{};
  final pending = <UnifiedShoppingItem>[];
  for (final row in fresh) {
    final purchase = key(row);
    final held = fixed[purchase];
    // Multiple unmerged dishes must keep their own row-by-row matching.
    if (held == null || counts[purchase] != 1 || row.amount <= 0) {
      pending.add(row);
      continue;
    }
    final dishes = row.origins?.entries;
    final open = openDishes[purchase];
    // With merging disabled a remaining dish can have its own open row.
    // A check-off for a removed dish must never consume that row.
    if (open != null &&
        dishes != null &&
        dishes.isNotEmpty &&
        dishes.every((dish) => open.contains(dish.dishKey)) &&
        held.every(
          (item) =>
              item.origins?.entries.every(
                (dish) => !open.contains(dish.dishKey),
              ) ==
              true,
        )) {
      pending.add(row);
      continue;
    }
    final left = _uncovered(row, held);
    if (left == null) {
      pending.add(row);
      continue;
    }
    reserved.addAll(held.map((item) => item.id));
    if (left > 1e-6) {
      final extra = row.copyWith(amount: left);
      pending.add(
        extra.copyWith(generatedAs: WeekListReconciler.fingerprint(extra)),
      );
    }
  }
  return (existing.where((r) => !reserved.contains(r.id)).toList(), pending);
}

double? _inUnit(double amount, String from, String to) {
  final a = UnitDefinitions.canonical(from);
  final b = UnitDefinitions.canonical(to);
  if (a == b || (a == 'st' && b.isEmpty) || (b == 'st' && a.isEmpty)) {
    return amount;
  }
  final source = UnitDefinitions.baseFactor(a);
  final target = UnitDefinitions.baseFactor(b);
  if (source == null || target == null || source.$2 != target.$2) return null;
  return amount * source.$1 / target.$1;
}

/// Origins are the recipe quantities *before* pantry deduction. Once a
/// check-off reached the pantry, subtracting it again from the net shopping
/// row would leave too little. A later top-up also carries the full origins.
double? _gross(UnifiedShoppingItem row, String unit) {
  final dishes = row.origins?.entries;
  if (dishes == null || dishes.isEmpty) return null;
  var sum = 0.0;
  for (final dish in dishes) {
    final amount = dish.amount;
    if (amount == null) return null;
    final value = _inUnit(amount, dish.unit, unit);
    if (value == null) return null;
    sum += value;
  }
  return sum;
}

double? _uncovered(UnifiedShoppingItem next, List<UnifiedShoppingItem> held) {
  var covered = 0.0;
  var largestNeed = 0.0;
  for (final row in held) {
    final fields = row.generatedAs?.split('|');
    if (fields == null || fields.length < 3) return null;
    final original = double.tryParse(fields[2]);
    if (original == null || !original.isFinite || original <= 0) return null;
    final base = _inUnit(original, row.unit, next.unit);
    final actual = _inUnit(row.amount, row.unit, next.unit);
    if (base == null || actual == null) return null;
    // A smaller hand-entered amount is intentional, not new demand.
    final accounted = actual > base ? actual : base;
    covered += accounted;
    final gross = _gross(row, next.unit);
    if (gross != null && gross > largestNeed) largestNeed = gross;
  }
  final total = _gross(next, next.unit);
  final need = total != null && largestNeed > 0 ? total : next.amount;
  final left = need - (largestNeed > covered ? largestNeed : covered);
  return left > next.amount ? next.amount : left;
}
