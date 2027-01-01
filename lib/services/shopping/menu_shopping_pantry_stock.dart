part of 'menu_shopping_pantry_deduction.dart';

/// [matches] with the amounts the rows before have not taken. A pantry row
/// with nothing left is not there, also for a row that asks for no amount.
List<PantryItem> _stillThere(
  List<PantryItem> matches,
  Map<String, double> left,
) {
  return [
    for (final item in matches)
      if (left[item.id] case final rest?)
        if (rest > 1e-6) item.copyWith(quantity: rest) else ...[]
      else
        item,
  ];
}

/// Notes in [left] what [row] took out of [stock].
void _take(
  AggregatedShoppingItem row,
  List<PantryItem> stock,
  _Deduction deduction,
  Map<String, double> left,
) {
  var want = switch (deduction) {
    _Covered(:final taken) || _Remaining(:final taken) => taken,
    _Whole() => 0.0,
  };
  final need = row.amount ?? 0;
  if (want > need) want = need;
  for (final item in stock) {
    if (want <= 1e-6) return;
    final quantity = item.quantity;
    final per = quantity == null
        ? null
        : MenuShoppingPantryDeduction.perUnitOf(item, row.unit);
    if (per == null ||
        item.expiryStatus == PantryExpiryStatus.expired ||
        FoodKeeping.isPastFresh(item)) {
      continue;
    }
    final used = quantity! * per < want ? quantity * per : want;
    want -= used;
    left[item.id] = quantity - used / per;
  }
}
