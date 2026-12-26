/// BUT-2488: what a dish in the week holds is read as it is cooked there, so
/// a dish with oat cream shares no cream with another.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/widgets/menu/calendar/week_wish_of.dart';

import 'dish_swap_fixtures.dart';

void main() {
  late SwapRig rig;

  setUp(() async => rig = await SwapRig.create());
  tearDown(() => rig.dispose());

  test('a week dish with a swap is read with it, and without it as '
      'written', () async {
    final dish = await rig.dish('gratang', ['3 dl grädde', '1 kg potatis']);
    final swap = await rig.adaptations.automaticFor(
      dish,
      avoided: const UserAllergenPreferences(
        trackedAllergens: {'mjölk'},
        trackedDietary: {},
      ),
    );
    final entry = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: dish.id,
      recipeTitle: dish.title,
    );
    WeeklyMenuPlan week(WeeklyMenuPlanEntry e) => WeeklyMenuPlan.empty(
      userId: 'u',
      date: DateTime(2026, 4, 6),
    ).copyWith(entries: [e]);
    final swapped = week(entry.copyWith(variants: swap!.variants));

    final cooked = weekDishesOf(swapped, pool: [dish]).single;
    final written = weekDishesOf(week(entry), pool: [dish]).single;

    expect(cooked.core.ingredients.first, contains('havregrädde'));
    expect(written.core.ingredients.first, '3 dl grädde');
    expect(
      WeekFillRest.scopeFor(
        WeekAction.fillRest,
        swapped,
        now: DateTime(2026, 4, 6),
        dinnerDays: DayOfWeek.values.toSet(),
      ).variantsById,
      {dish.id: swap.variants},
    );
  });
}
