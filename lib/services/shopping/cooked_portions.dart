// lib/services/shopping/cooked_portions.dart

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';

/// How many portions [entry] is cooked in: those who eat the meal and, for a
/// middag, what [boxes] adds to it. The shopping list buys by this number.
/// Null when the dish is cooked as the recipe is written, because the recipe
/// has no portions or, at övrigt, because nobody has said how many eat.
int? cookedPortionsFor(
  WeeklyMenuPlan plan,
  WeeklyMenuPlanEntry entry,
  Recipe recipe,
  LunchboxShoppingPortions boxes,
) {
  final portions = recipe.portions;
  if (portions == null || portions <= 0) return null;
  if (entry.slot.isMulti && plan.eaterCountFor(entry.day, entry.slot) == null) {
    return null;
  }
  final eaten = plan.servingsFor(entry.day, entry.slot, fallback: portions);
  final extra = entry.slot == MealSlot.middag
      ? boxes.extraMiddagPortions[entry.day] ?? 0
      : 0;
  return eaten + extra;
}

/// [cookedPortionsFor] for a middag an evening of leftovers comes from
/// (BUT-2540), so the food is cooked for both evenings; null for every other
/// dish. [recipe] is [entry]'s.
int? leftoverBatchPortions(
  WeeklyMenuPlan plan,
  WeeklyMenuPlanEntry entry,
  Recipe recipe, {
  required int? householdSize,
}) {
  final cooksForLater =
      entry.slot == MealSlot.middag &&
      plan.entryAt(entry.day, MealSlot.middag)?.id == entry.id &&
      plan.leftoverEvenings.values.any((box) => box.fromDay == entry.day);
  if (!cooksForLater) return null;
  return cookedPortionsFor(
    plan,
    entry,
    recipe,
    LunchboxShoppingPortions.of(
      plan,
      // Only this middag's own portions are asked for.
      (id) => id == recipe.id ? recipe : null,
      householdSize: householdSize,
    ),
  );
}
