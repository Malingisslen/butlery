import 'package:butlery/services/pantry/pantry_unit_factor.dart';

/// BUT-2630: nobody buys 1.25 onions, so a list row counted in pieces or
/// garlic cloves is rounded up to a whole number. Every other unit keeps its
/// amount.
///
/// For the written list row only, after the pantry has been subtracted: the
/// amount a dish uses, and what cooking takes out of the pantry, stay exact.
double? wholePieceAmount(double? amount, String unit) {
  if (amount == null || amount <= 0) return amount;
  if (!PantryUnitFactor.isCount(unit) && unit != 'klyfta') return amount;
  // Scaling and summing leave 2 as 2.0000000001, which is still two.
  final nearest = amount.roundToDouble();
  if (nearest > 0 && (amount - nearest).abs() < 1e-6) return nearest;
  return amount.ceilToDouble();
}
