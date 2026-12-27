// lib/services/menu/pick_new_dinner_day.dart
//
// "Inte i kväll": which day tonight's dinner moves to. Pure, so the choice is
// the same on every phone and costs no read.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';

/// Where tonight's dinner goes: [day], trading places with the dish of
/// [swapWithEntryId] when that day already has a dinner.
class NewDinnerDay {
  const NewDinnerDay({required this.day, this.swapWithEntryId});

  final DayOfWeek day;
  final String? swapWithEntryId;
}

/// The days after [today] that are not fixed: the ones the app may take and
/// the ones the person may pick by hand.
List<DayOfWeek> laterFreeOfRules({
  required DayOfWeek today,
  required Set<DayOfWeek> fixedDays,
}) => [
  for (final d in DayOfWeek.values)
    if (d.index > today.index && !fixedDays.contains(d)) d,
];

/// The first free dinner later in the week; with none, the first later day
/// whose dish is not fixed and [fitsTonight] (it lands on an evening that has
/// already begun, so it must be quick). Null when the week has no such day (a
/// Sunday, every later day fixed, or only slow dishes), so the caller offers
/// the person a choice rather than guess.
///
/// A fixed day is never taken over, empty or not: its rule decides what is
/// cooked there. Nor is a party's day (BUT-2546), nor an empty evening that a
/// box for guests with needs is made from, unless tonight's dish, looked up in
/// [recipeFor], is known to be free of what they avoid.
NewDinnerDay? pickNewDinnerDay({
  required WeeklyMenuPlan plan,
  required DayOfWeek today,
  required Set<DayOfWeek> fixedDays,
  required Recipe? Function(String recipeId) recipeFor,
  bool Function(WeeklyMenuPlanEntry dish) fitsTonight = _anyDish,
}) {
  final later = laterFreeOfRules(
    today: today,
    fixedDays: fixedDays,
  ).where((d) => !plan.isPartyOn(d)).toList();
  WeeklyMenuPlanEntry? dinnerOn(DayOfWeek d) {
    for (final e in plan.entries) {
      if (e.day == d && e.slot == MealSlot.middag) return e;
    }
    return null;
  }

  bool suitsBoxesFrom(DayOfWeek d) {
    final needs = PartyNeedsVerdict.needsToPlace(plan, d, MealSlot.middag);
    if (needs.isEmpty) return true;
    final dish = dinnerOn(today);
    final recipe = dish == null ? null : recipeFor(dish.recipeId);
    return recipe != null &&
        PartyNeedsVerdict.worst(
              PartyNeedsVerdict.judge(
                recipe,
                needs: needs,
                variants: dish!.variants,
              ),
            ) ==
            PartyNeedState.free;
  }

  for (final d in later) {
    if (dinnerOn(d) == null &&
        !plan.hasBoxAt(d, MealSlot.middag) &&
        suitsBoxesFrom(d)) {
      return NewDinnerDay(day: d);
    }
  }
  for (final d in later) {
    final occupant = dinnerOn(d);
    if (occupant != null && fitsTonight(occupant)) {
      return NewDinnerDay(day: d, swapWithEntryId: occupant.id);
    }
  }
  return null;
}

bool _anyDish(WeeklyMenuPlanEntry dish) => true;
