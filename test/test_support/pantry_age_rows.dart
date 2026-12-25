import 'package:butlery/models/pantry/pantry_item.dart';

/// The fixed "now" of the pantry age tests, in local time as the app reads it.
final kPantryNow = DateTime(2026, 12, 20, 12);

/// A pantry row bought [daysAgo] calendar days before [kPantryNow]; null is a
/// row without a stored date.
PantryItem agedRow(
  String name, {
  String? id,
  double? quantity,
  String unit = 'st',
  int? daysAgo = 0,
  DateTime? addedAt,
  DateTime? expiry,
  PantryLocation location = PantryLocation.pantry,
  String? ingredientId,
  bool isStaple = false,
}) {
  final at =
      addedAt ??
      (daysAgo == null
          ? kPantryNow
          : DateTime(
              kPantryNow.year,
              kPantryNow.month,
              kPantryNow.day - daysAgo,
              12,
            ));
  return PantryItem(
    id: id ?? 'p-$name',
    ingredientName: name,
    ingredientId: ingredientId,
    quantity: quantity,
    unit: unit,
    location: location,
    addedAt: at,
    addedAtKnown: addedAt != null || daysAgo != null,
    expiryDate: expiry,
    isStaple: isStaple,
  );
}
