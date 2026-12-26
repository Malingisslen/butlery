/// BUT-2540: an evening of leftovers as a screen shows it always has a
/// verdict, and one that could not be judged never reads as safe.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/viewmodels/menu/leftover_evening_view.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';

import 'leftover_dinner_vm_harness.dart';

const _mon = DayOfWeek.mon;
const _wed = DayOfWeek.wed;

void main() {
  final wheat = dish('stew', 'Linsgryta', gluten: TriState.contains);

  LeftoverEveningView? view(
    MealAllergenScope? scope, {
    WeeklyMenuPlan? plan,
    Recipe? recipe,
  }) => LeftoverEveningView.judgedBy(
    scope,
    plan ?? weekWithEvening(),
    _wed,
    recipeFor: (id) => id == recipe?.id ? recipe : null,
  );

  final avoiding = MealAllergenScope(household: avoidsGluten);

  test('says which day, dish, portions and why', () {
    final seen = view(
      avoiding,
      plan: weekWithEvening(portions: 3, dinner: LeftoverDinner.asked),
      recipe: stew,
    )!;

    expect(seen.day, _wed);
    expect(seen.fromDay, _mon);
    expect(seen.portions, 3);
    expect(seen.reason, LeftoverDinner.asked);
    expect(seen.title, 'Linsgryta');
    expect(seen.recipe, same(stew));
    expect(seen.verdict, LunchboxVerdict.safe);
  });

  test('a dish those eating avoid is unsafe', () {
    expect(view(avoiding, recipe: wheat)!.verdict, LunchboxVerdict.unsafe);
  });

  test('is judged for those eating the evening, not the first time', () {
    final guestOnWednesday = MealAllergenScope(
      household: avoidsNothing,
      byMeal: {
        (_mon, MealSlot.middag): avoidsNothing,
        (_wed, MealSlot.middag): avoidsGluten,
      },
    );
    final awayOnWednesday = MealAllergenScope(
      household: avoidsGluten,
      byMeal: {
        (_mon, MealSlot.middag): avoidsGluten,
        (_wed, MealSlot.middag): avoidsNothing,
      },
    );

    expect(
      view(guestOnWednesday, recipe: wheat)!.verdict,
      LunchboxVerdict.unsafe,
    );
    expect(
      view(awayOnWednesday, recipe: wheat)!.verdict,
      LunchboxVerdict.safe,
    );
  });

  test('without allergens, recipe or middag it is unjudged', () {
    expect(view(null, recipe: stew)!.verdict, LunchboxVerdict.unjudged);
    expect(view(avoiding)!.verdict, LunchboxVerdict.unjudged);

    final orphan = weekWithEvening().copyWith(entries: const []);
    final seen = view(avoiding, plan: orphan, recipe: stew)!;
    expect(seen.verdict, LunchboxVerdict.unjudged);
    expect(seen.title, isNull);
  });

  test('is none on a day that is no evening of leftovers', () {
    expect(
      LeftoverEveningView.judgedBy(
        avoiding,
        weekWithEvening(),
        _mon,
        recipeFor: (_) => stew,
      ),
      isNull,
    );
    expect(view(avoiding, plan: weekWithEvening(dinner: null)), isNull);
  });
}
