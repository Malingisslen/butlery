/// BUT-2540: how many portions a dish is cooked in when leftovers come from
/// it, the same number the shopping list buys.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/shopping/cooked_portions.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';
import 'package:butlery/services/shopping/menu_week_placements.dart';

import '../menu/leftover_dinner_fixtures.dart';

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _wed = DayOfWeek.wed;

void main() {
  final recipes = {
    'stew': leftoverRecipe('stew', 'Linsgryta'),
    'soup': leftoverRecipe('soup', 'Linssoppa'),
  };

  WeeklyMenuPlan week({
    int portions = 2,
    LeftoverDinner dinner = LeftoverDinner.suggested,
    Map<DayOfWeek, int> counts = const {},
    Map<BoxSlot, Lunchbox> more = const {},
  }) => leftoverWeek(
    middagar: {_mon: 'stew', _tue: 'soup'},
    boxes: {
      middagAt(_wed): eveningFrom(_mon, portions: portions, dinner: dinner),
      ...more,
    },
    counts: counts,
  );

  int? batch(
    WeeklyMenuPlan plan, {
    DayOfWeek day = _mon,
    int? household = 2,
    Recipe? recipe,
  }) {
    final entry = plan.entryAt(day, MealSlot.middag)!;
    return leftoverBatchPortions(
      plan,
      entry,
      recipe ?? recipes[entry.recipeId]!,
      householdSize: household,
    );
  }

  test('a recipe that is enough for both evenings is cooked as written', () {
    expect(batch(week()), 4);
  });

  test('an asked evening is cooked as a bigger batch', () {
    final plan = week(portions: 4, dinner: LeftoverDinner.asked);

    expect(batch(plan, household: 4), 8);
  });

  test('the eaters of the day and those of the evening are added', () {
    expect(batch(week(portions: 3, counts: {_mon: 5})), 8);
  });

  test('a lunchbox from the same middag is in the pot too', () {
    final plan = week(
      counts: {_mon: 2},
      more: {
        BoxSlots.lunch(_tue): const Lunchbox(
          source: LunchboxSource.leftovers,
          fromDay: _mon,
          portions: 1,
        ),
      },
    );

    expect(batch(plan), 5);
  });

  test('a dish no leftovers come from has no batch', () {
    expect(batch(week(), day: _tue), isNull);
    expect(batch(leftoverWeek(middagar: {_mon: 'stew'})), isNull);
  });

  test('a recipe without portions is cooked as written', () {
    final unsized = leftoverRecipe('stew', 'Linsgryta', portions: null);

    expect(batch(week(), recipe: unsized), isNull);
  });

  WeeklyMenuPlan emptied(WeeklyMenuPlan plan, DayOfWeek day) => plan.copyWith(
    presenceBySlot: {
      day: {MealSlot.middag: const []},
    },
  );

  test('nothing is bought for a meal nobody is home for', () {
    final plan = emptied(leftoverWeek(middagar: {_mon: 'stew'}), _mon);
    final entry = plan.entryAt(_mon, MealSlot.middag)!;

    expect(cooksNothing(plan, entry), isTrue);
    final bought = MenuWeekPlacements.of(
      plan,
      recipes,
      LunchboxShoppingPortions.empty,
    );
    expect(bought.placements, isEmpty);
    expect(bought.slots, isEmpty);
    expect(bought.scaledMeals, 1);
  });

  test('a set count is bought for even with everyone unticked', () {
    final plan = emptied(
      leftoverWeek(middagar: {_mon: 'stew'}, counts: {_mon: 3}),
      _mon,
    );
    final entry = plan.entryAt(_mon, MealSlot.middag)!;

    expect(cooksNothing(plan, entry), isFalse);
    expect(
      cookedPortionsFor(
        plan,
        entry,
        recipes['stew']!,
        LunchboxShoppingPortions.empty,
      ),
      3,
    );
  });

  test('a dish leftovers are taken from is bought for those portions only', () {
    final plan = emptied(week(portions: 3), _mon);
    final entry = plan.entryAt(_mon, MealSlot.middag)!;

    expect(cooksNothing(plan, entry), isFalse);
    expect(batch(plan), 3);
  });

  test('the shopping list buys the same number', () {
    for (final (plan, household) in [
      (week(), 2),
      (week(portions: 4, dinner: LeftoverDinner.asked), 4),
      (week(portions: 3, counts: {_mon: 5}), 2),
    ]) {
      final bought = MenuWeekPlacements.of(
        plan,
        recipes,
        LunchboxShoppingPortions.of(
          plan,
          (id) => recipes[id],
          householdSize: household,
        ),
      );
      final stew = bought.placements.firstWhere((p) => p.recipe.id == 'stew');

      expect(stew.factor * 4, batch(plan, household: household));
    }
  });
}
