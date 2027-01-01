part of 'week_list_reconciler.dart';

typedef _Purchase = (String, int, ShoppingWeeks?);

/// A dish on a ticked row, and when the row was ticked.
typedef TickedDish = ({ShoppingItemOrigin dish, DateTime? at});

/// Whether [a] and [b] are one recipe on one day and meal. A week that either
/// leaves out is not compared.
bool isSameDishSlot(ShoppingItemOrigin a, ShoppingItemOrigin b) =>
    a.dishKey == b.dishKey &&
    a.day == b.day &&
    a.meal == b.meal &&
    (a.week == null || b.week == null || a.week == b.week);

/// The dishes on [row], each with the week it is for.
List<ShoppingItemOrigin> _slotsOf(UnifiedShoppingItem row) => [
  for (final dish in row.origins?.entries ?? const <ShoppingItemOrigin>[])
    dish.withWeek(dish.week ?? row.origins?.week),
];

bool _hasSlots(UnifiedShoppingItem row, UnifiedShoppingItem next) {
  final its = _slotsOf(row);
  final asked = _slotsOf(next);
  return asked.isNotEmpty &&
      asked.every((dish) => its.any((own) => isSameDishSlot(own, dish)));
}

/// For each of the [held] rows, which of the week's [slots] it was bought
/// for: the same day and meal, else the recipe's slot that nothing else
/// claims, as after a dish was moved. With a row for each dish a slot that
/// has an open row is still to buy, and no moved dish's.
List<Set<int>> _claims(
  List<UnifiedShoppingItem> held,
  List<ShoppingItemOrigin> slots,
  List<ShoppingItemOrigin> open, {
  required bool rowPerDish,
}) {
  final claims = [for (final _ in held) <int>{}];
  final taken = <int>{};
  final moved = <(int, ShoppingItemOrigin)>[];
  void claim(int row, ShoppingItemOrigin dish, Iterable<int> among) {
    int rank(int i) =>
        (taken.contains(i) ? 2 : 0) +
        (slots[i].amount == dish.amount && slots[i].unit == dish.unit ? 0 : 1);
    final best = among.reduce((a, b) => rank(b) < rank(a) ? b : a);
    claims[row].add(best);
    taken.add(best);
  }

  for (final (n, row) in held.indexed) {
    for (final dish in _slotsOf(row)) {
      final exact = [
        for (final (i, slot) in slots.indexed)
          if (isSameDishSlot(dish, slot)) i,
      ];
      exact.isEmpty ? moved.add((n, dish)) : claim(n, dish, exact);
    }
  }
  for (final (n, dish) in moved) {
    final free = [
      for (final (i, slot) in slots.indexed)
        if (slot.dishKey == dish.dishKey &&
            !taken.contains(i) &&
            !(rowPerDish && open.any((o) => isSameDishSlot(o, slot))))
          i,
    ];
    if (free.isNotEmpty) claim(n, dish, free);
  }
  return claims;
}

/// Reserve bought and hand-edited quantities before matching the remaining
/// demand to open rows. An existing remainder can then change or disappear
/// without touching a purchase, even if Firestore returns the rows reversed.
///
/// A purchase counts against the row of the dish it was bought for. [asked]
/// holds every dish of the week, so that a purchase whose own dish needs no
/// row (the food is at home) is not counted against another dish's (BUT-2735).
(List<UnifiedShoppingItem>, List<UnifiedShoppingItem>) _remainingRows(
  List<UnifiedShoppingItem> existing,
  List<UnifiedShoppingItem> fresh,
  ShoppingRowOrigin origin,
  Map<String, Set<int>> parts, {
  bool together = false,
  String? listWeek,
  Map<String, List<ShoppingItemOrigin>> asked = const {},
  bool rowPerDish = false,
  bool Function(UnifiedShoppingItem row)? inPantry,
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

  final open = <_Purchase, List<ShoppingItemOrigin>>{};
  for (final item in existing) {
    if (item.generatedFrom != origin.name ||
        WeekListReconciler.isSettled(item)) {
      continue;
    }
    (open[key(item)] ??= []).addAll(_slotsOf(item));
  }
  final fixed = <String, List<UnifiedShoppingItem>>{};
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
    (fixed[WeekListReconciler.foodOf(row)] ??= []).add(row);
  }
  if (fixed.isEmpty) return (existing, fresh);

  final counts = <_Purchase, int>{};
  for (final row in fresh) {
    counts.update(key(row), (n) => n + 1, ifAbsent: () => 1);
  }
  final reserved = <String>{};
  final covering = <int, List<UnifiedShoppingItem>>{};
  for (final MapEntry(key: food, value: held) in fixed.entries) {
    final mine = [
      for (final (i, row) in fresh.indexed)
        if (WeekListReconciler.foodOf(row) == food) i,
    ];
    final slots = asked[food] ?? [for (final i in mine) ..._slotsOf(fresh[i])];
    final claims = _claims(held, slots, [
      for (final MapEntry(key: purchase, value: dishes) in open.entries)
        if (purchase.$1.split('|').first == food) ...dishes,
    ], rowPerDish: rowPerDish);
    for (final (n, row) in held.indexed) {
      final claimed = [for (final i in claims[n]) slots[i]];
      bool holds(int i) => _slotsOf(
        fresh[i],
      ).any((dish) => claimed.any((slot) => isSameDishSlot(slot, dish)));
      // Its dishes need no row of their own: the food is at home.
      if (claimed.isNotEmpty && !mine.any(holds)) {
        reserved.add(row.id);
        continue;
      }
      if (claimed.isEmpty &&
          _slotsOf(row).isNotEmpty &&
          (inPantry?.call(row) ?? false)) {
        reserved.add(row.id);
        continue;
      }
      final same = mine.where((i) => key(fresh[i]) == key(row));
      var among = same.where(holds);
      if (claimed.isEmpty && counts[key(row)] == 1) {
        among = same.where((i) {
          final dishes = _slotsOf(fresh[i]);
          final answered = open[key(row)] ?? const [];
          return dishes.isEmpty ||
              !dishes.every(
                (dish) => answered.any(
                  (other) => rowPerDish
                      ? isSameDishSlot(other, dish)
                      : other.dishKey == dish.dishKey,
                ),
              );
        });
      }
      if (among.isEmpty) continue;
      int rank(int i) =>
          (covering.containsKey(i) ? 2 : 0) +
          (_gross(fresh[i], row.unit) == _gross(row, row.unit) ? 0 : 1);
      final best = among.reduce((a, b) => rank(b) < rank(a) ? b : a);
      (covering[best] ??= []).add(row);
    }
  }

  final pending = <UnifiedShoppingItem>[];
  for (final (i, row) in fresh.indexed) {
    final held = covering[i];
    final left = held == null || row.amount <= 0 ? null : _uncovered(row, held);
    if (left == null) {
      pending.add(row);
      continue;
    }
    reserved.addAll(held!.map((item) => item.id));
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

/// A row for the very day and meal answers before any row of the recipe
/// (BUT-2734), so those are handed out first. Takes them out of [own].
Map<String, UnifiedShoppingItem> _takeSameSlot(
  List<UnifiedShoppingItem> fresh,
  Map<String, List<UnifiedShoppingItem>> own,
  Map<String, Set<int>> neededParts,
) {
  final taken = <String, UnifiedShoppingItem>{};
  for (final next in fresh) {
    final key = WeekListReconciler._matchKey(
      WeekListReconciler._key(next),
      neededParts,
    );
    final parted = neededParts.containsKey(WeekListReconciler._nameOf(key));
    final row = WeekListReconciler._first(
      (own[key] ?? const []).where(
        (row) =>
            _hasSlots(row, next) &&
            (!parted ||
                WeekListReconciler._partOf(row) ==
                    WeekListReconciler._partOf(next)),
      ),
      (row) => WeekListReconciler._duplicateRank(row, next),
    );
    if (row == null) continue;
    own[key]!.remove(row);
    taken[next.id] = row;
  }
  return taken;
}

/// [MenuShoppingSource.ticked], from [rows].
Map<String, List<TickedDish>> tickedOf(Iterable<UnifiedShoppingItem> rows) {
  final ticked = <String, List<TickedDish>>{};
  for (final row in rows) {
    if (!row.bought) continue;
    for (final dish in _slotsOf(row)) {
      (ticked[WeekListReconciler.foodOf(row)] ??= []).add((
        dish: dish,
        at: row.purchasedAt,
      ));
    }
  }
  return ticked;
}

/// As [_duplicateRank], and a row in another kind of unit last: with "Slå
/// samman dubbletter" off one dish can have two rows of the food.
int _weekRank(UnifiedShoppingItem row, UnifiedShoppingItem next) {
  String unitOf(UnifiedShoppingItem item) {
    final key = WeekListReconciler._writtenKey(item);
    return WeekListReconciler._matchKey(key, {
      WeekListReconciler._nameOf(key): const {},
    });
  }

  final settled = row.bought || !WeekListReconciler.isUntouched(row);
  return WeekListReconciler._duplicateRank(row, next) * 4 +
      (unitOf(row) == unitOf(next) ? 0 : 2) +
      (settled ? 0 : 1);
}

/// Takes the row that answers for [next] out of [rows]. [needed] is null
/// for food that keeps, whose rows answer in the order they stand.
UnifiedShoppingItem? _takeFor(
  UnifiedShoppingItem next,
  List<UnifiedShoppingItem>? rows,
  Set<int>? needed,
) {
  if (rows == null || rows.isEmpty) return null;
  if (needed == null) return rows.removeAt(0);
  final part = WeekListReconciler._partOf(next);
  final samePart = rows.where((row) => WeekListReconciler._partOf(row) == part);
  final row = samePart.isNotEmpty
      ? WeekListReconciler._first(
          samePart,
          (row) => WeekListReconciler._duplicateRank(row, next),
        )
      : WeekListReconciler._first(
          rows.where(
            (row) => !needed.contains(WeekListReconciler._partOf(row)),
          ),
          (row) => WeekListReconciler.isUntouched(row) && !row.bought ? 0 : 1,
        );
  if (row != null) rows.remove(row);
  return row;
}
