import 'package:butlery/models/pantry/pantry_checkoff_receipt.dart';
import 'package:butlery/models/pantry/pantry_item.dart';

/// A receipt for a check-off that added one row.
PantryCheckoffReceipt createdReceipt({bool household = false}) =>
    PantryCheckoffReceipt([
      PantryRowChange.created(
        PantryItem(
          id: 'p1',
          ingredientName: 'Mjölk',
          quantity: 1,
          unit: 'l',
          location: PantryLocation.fridge,
          addedAt: DateTime.utc(2026, 12, 24, 12),
        ),
      ),
    ], household: household);
