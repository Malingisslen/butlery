import 'package:butlery/models/pantry/pantry_item.dart';

/// A pantry row as it is stored: the id names the registry's ingredient and
/// is never the Swedish name.
PantryItem pantryRow(
  String name, {
  double? quantity,
  String unit = 'st',
  DateTime? expiry,
  String? ingredientId,
}) => PantryItem(
  id: 'p_$name',
  ingredientName: name,
  ingredientId: ingredientId ?? 'registry_$name',
  quantity: quantity,
  unit: unit,
  location: PantryLocation.pantry,
  addedAt: DateTime(2026, 1, 1),
  expiryDate: expiry,
);
