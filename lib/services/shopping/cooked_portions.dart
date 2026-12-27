// lib/services/shopping/cooked_portions.dart

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';

/// How many portions [entry] is cooked in: those who eat the meal and, for a
/// middag, what [boxes] adds to it. The shopping list buys by this number.
/// When nobody is home it is what lunchboxes and leftover evenings take from
/// the dish. Null when the dish is cooked as the recipe is written, because the
/// recipe has no portions or, at övrigt, because nobody has said how many eat,
/// and for a dish [cooksNothing] leaves out.
int? cookedPortionsFor(
  WeeklyMenuPlan plan,
  WeeklyMenuPlanEntry entry,
  Recipe recipe,
  LunchboxShoppingPortions boxes,
) {
  final portions = recipe.portions;
  if (portions == null || portions <= 0) return null;
  if (entry.meal.isMulti && plan.eaterCountFor(entry.day, entry.meal) == null) {
    return null;
  }
  if (plan.nobodyHome(entry.day, entry.meal)) {
    final taken = _takenFrom(plan, entry);
    return taken == 0 ? null : taken;
  }
  final eaten = plan.servingsFor(entry.day, entry.meal, fallback: portions);
  final extra = entry.slot == MealSlot.middag
      ? boxes.extraMiddagPortions[entry.day] ?? 0
      : 0;
  return eaten + extra;
}

/// Whether nothing is bought for [entry] (BUT-2730): nobody is home for the
/// meal and no lunchbox or leftover evening takes from the dish.
bool cooksNothing(WeeklyMenuPlan plan, WeeklyMenuPlanEntry entry) =>
    plan.nobodyHome(entry.day, entry.meal) && _takenFrom(plan, entry) == 0;

int _takenFrom(WeeklyMenuPlan plan, WeeklyMenuPlanEntry entry) =>
    entry.slot != MealSlot.middag
    ? 0
    : plan.lunchboxes.values
          .where((box) => box.followsMiddag && box.fromDay == entry.day)
          .fold(0, (sum, box) => sum + box.portions);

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
