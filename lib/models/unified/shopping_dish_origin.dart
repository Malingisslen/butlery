import 'package:flutter/foundation.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;

/// Which meal of the week a dish was planned for. [lunchbox] is a box cooked
/// as its own dish (BUT-2486), not leftovers from a middag.
enum ShoppingOriginMeal { lunch, middag, ovrigt, lunchbox }

/// One dish a shopping row is for: which recipe, on which day and meal, and
/// how much of the row that dish asks for, in the unit its recipe wrote.
///
/// Holds no user id and no display name. On a shared list the row sits in a
/// document every member reads, and the GDPR export and the erasure cascade
/// only scrub the named attribution fields of each row.
@immutable
class ShoppingItemOrigin {
  const ShoppingItemOrigin({
    required this.recipeId,
    required this.recipeName,
    this.day,
    this.meal,
    this.amount,
    this.unit = '',
    this.insteadOf,
    this.week,
  });

  /// Empty for a dish that is no recipe of anyone's to open (BUT-681).
  final String recipeId;
  final String recipeName;

  /// What tells one dish from another.
  String get dishKey => recipeId.isEmpty ? 'name:$recipeName' : recipeId;

  /// Null for a dish not placed on a day: the generated menu in list mode,
  /// or a recipe added from its own page.
  final DayOfWeek? day;
  final ShoppingOriginMeal? meal;

  /// Null when the recipe line states no amount ("salt").
  final double? amount;
  final String unit;

  /// What the recipe names first where the dish has another alternative
  /// chosen ("smör" on a margarine row), null when this row is what the recipe
  /// asks for. States the swap only: never why, or for whom.
  final String? insteadOf;

  /// The ISO week of [day] where it is not the row's own first week
  /// (`ShoppingItemOrigins.week`), as on a row for two weeks (BUT-2548).
  final String? week;

  ShoppingItemOrigin withoutSwap() =>
      insteadOf == null ? this : _with(insteadOf: null, week: week);

  ShoppingItemOrigin withWeek(String? week) =>
      week == this.week ? this : _with(insteadOf: insteadOf, week: week);

  ShoppingItemOrigin _with({
    required String? insteadOf,
    required String? week,
  }) => ShoppingItemOrigin(
    recipeId: recipeId,
    recipeName: recipeName,
    day: day,
    meal: meal,
    amount: amount,
    unit: unit,
    insteadOf: insteadOf,
    week: week,
  );

  Map<String, dynamic> toMap() => {
    'recipeId': recipeId,
    'recipeName': recipeName,
    'day': day?.name,
    'meal': meal?.name,
    'amount': amount,
    'unit': unit,
    'insteadOf': ?insteadOf,
    'week': ?week,
  };

  @override
  bool operator ==(Object other) =>
      other is ShoppingItemOrigin &&
      other.recipeId == recipeId &&
      other.recipeName == recipeName &&
      other.day == day &&
      other.meal == meal &&
      other.amount == amount &&
      other.unit == unit &&
      other.insteadOf == insteadOf &&
      other.week == week;

  @override
  int get hashCode => Object.hash(
    recipeId,
    recipeName,
    day,
    meal,
    amount,
    unit,
    insteadOf,
    week,
  );
}
