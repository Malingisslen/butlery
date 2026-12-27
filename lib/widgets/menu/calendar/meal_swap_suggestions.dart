/// The dishes offered instead of a planned one, under "Byt mot" and for an
/// evening that stops being leftovers.
library;

import 'package:clock/clock.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/meal_types.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/cook_quick_pool.dart';
import 'package:butlery/services/menu/day_suggestion_picker.dart';
import 'package:butlery/services/menu/dish_shortfall.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/dish_sheet.dart';
import 'package:butlery/widgets/menu/calendar/week_wish_of.dart';
import 'package:butlery/widgets/menu/day_suggestion_sheet.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';

/// One middag for [day] from the same pool and rules as a dish's swaps; null
/// when the pool has none.
Future<Recipe?> suggestDinner(
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  HouseholdWeekViewModel? household,
) async => (await swapSuggestionsFor(
  vm,
  day,
  MealSlot.middag,
  null,
  household,
)).dishes.firstOrNull;

/// Three dishes from the allergen-safe pool, picked by the same rules as the
/// empty-cell suggestions, all within the week's wish; quick ones when a child
/// cooks the dish.
Future<SwapOffer> swapSuggestionsFor(
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  MealSlot slot,
  WeeklyMenuPlanEntry? entry,
  HouseholdWeekViewModel? household,
) async {
  // A party's starter is stored as övrigt but eaten at the middag.
  final meal = entry?.meal ?? slot;
  final dessert = entry?.course == PartyCourse.dessert;
  final counted = dessert ? menuMealKey(MealTypes.dessert) : slot.name;
  final wish = await weekWishOf(vm.plan);
  final (:pool, :hidden) = await DaySuggestionSheet.readPoolWithHidden();
  const wanted = 3;
  final dishes = DaySuggestionPicker.pick(
    pool: cookQuickPool(
      pool: [
        for (final r in pool)
          if (wish.fits(r, meal) &&
              PartyNeedsVerdict.allows(vm.plan, r, day, meal) &&
              (!dessert || isDessert(r)))
            r,
      ],
      cookId: household?.active == true ? entry?.cookId : null,
      roster: household?.roster ?? const [],
    ),
    plan: vm.plan,
    day: day,
    slot: slot,
    now: clock.now(),
    count: wanted,
    preference: await dayPreferenceOf(
      vm.plan,
      wish,
      pool: pool,
      replacing: entry?.id,
    ),
  );
  return SwapOffer(
    dishes,
    shortfall: dishes.length >= wanted
        ? null
        : DishShortfall.count(
            hidden: hidden,
            pool: pool,
            meal: counted,
            fitsWish: (r) => wish.fits(r, meal),
            inWeekIds: {...?vm.plan?.entries.map((e) => e.recipeId)},
            // The dish being swapped is no answer to why there are few others.
            offered: {for (final r in dishes) r.id, ?entry?.recipeId},
          ),
  );
}
