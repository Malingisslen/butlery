/// BUT-2546: every dish of a party is bought, cooked and thawed for those who
/// eat the middag. Eight guests, three dishes, recipes written for four.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/services/menu/week_review/week_review_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/notifications/thaw_reminder_planner.dart';
import 'package:butlery/services/shopping/cooked_portions.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_week_placements.dart';

import '../../../test_support/party_fixtures.dart';

Recipe _recipe(String id, List<String> rows) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: rows,
    instructions: const ['x'],
    mealType: 'Middag',
    portions: 4,
  ),
  type: RecipeType.personal,
);

final _recipes = {
  'soup': _recipe('soup', ['200 g morot', '1 msk smör']),
  'roast': _recipe('roast', ['600 g potatis', '1 msk smör']),
  'cake': _recipe('cake', ['300 g jordgubbar']),
};

MenuWeekPlacements _placed(WeeklyMenuPlan plan) =>
    MenuWeekPlacements.of(plan, _recipes, LunchboxShoppingPortions.empty);

Map<String, String> _bought(WeeklyMenuPlan plan) {
  final week = _placed(plan);
  return {
    for (final item in MenuShoppingAggregator.aggregateForMerge(
      week.placements,
      slots: week.slots,
      choices: week.choices,
    ).items)
      item.name.toLowerCase(): '${item.amount} ${item.unit}',
  };
}

void main() {
  test('the shopping list buys each of the three dishes for eight', () {
    expect(_bought(saturdayParty()), {
      'morot': '400.0 g',
      'potatis': '1.2 kg',
      'smör': '4.0 msk',
      'jordgubbar': '600.0 g',
    });
  });

  test(
    '"Hur gick veckan" draws each dish of the party from the pantry once',
    () {
      final dinners = weekReviewDinners(saturdayParty(), const []);

      final takes = weekReviewTakes(
        [
          for (final d in dinners)
            (
              recipe: _recipes[d.entry.recipeId]!,
              variants: const [],
              portions: null,
            ),
        ],
        [
          PantryItem(
            id: 'butter',
            ingredientName: 'smör',
            quantity: 10,
            unit: 'msk',
            location: PantryLocation.fridge,
            addedAt: DateTime.utc(2026),
          ),
        ],
      );

      // One spoon from the soup and one from the roast, as the recipes are
      // written.
      expect(takes.single.amount, 2);
    },
  );

  test('each dish is scaled by two and listed under the middag', () {
    final week = _placed(saturdayParty());

    expect(week.placements.map((p) => p.factor), [2, 2, 2]);
    expect(week.slots.map((s) => s.meal).toSet(), {ShoppingOriginMeal.middag});
    expect(week.scaledMeals, 3);
  });

  test('a course follows who is ticked at the middag when no count is '
      'stored', () {
    final plan = saturdayParty().copyWith(
      eaterCounts: const {},
      presenceBySlot: {
        DayOfWeek.sat: {
          MealSlot.middag: ['a', 'b'],
        },
      },
    );

    expect(_placed(plan).placements.map((p) => p.factor), [0.5, 0.5, 0.5]);
  });

  test('a course is cooked for the middag\'s count, an ordinary övrigt dish '
      'as written', () {
    final plan = saturdayParty();
    int? cooked(WeeklyMenuPlanEntry e, WeeklyMenuPlan p) => cookedPortionsFor(
      p,
      e,
      _recipes[e.recipeId]!,
      LunchboxShoppingPortions.empty,
    );
    final soup = plan.entries.firstWhere((e) => e.id == 'e-starter');

    expect(cooked(soup, plan), 8);
    expect(cooked(soup.withCourse(null), plan), isNull);
  });

  test('a party moved to another day buys the same', () {
    final party = saturdayParty();
    final whole = party
        .copyWith(
          entries: [
            for (final e in party.entries)
              e.course == null ? e.copyWith(day: DayOfWeek.fri) : e,
          ],
        )
        .withPartiesTraded(DayOfWeek.sat, DayOfWeek.fri);
    expect(whole.isPartyOn(DayOfWeek.fri), isTrue);

    expect(_bought(whole), _bought(saturdayParty()));
  });

  test('every dish of the party gets its thaw reminder', () async {
    final plan = saturdayParty().copyWith(
      entries: [
        ...saturdayParty().entries,
        partyDish(
          'snack',
          DayOfWeek.sat,
          slot: MealSlot.ovrigt,
          recipeId: 'snack',
        ),
      ],
    );

    final thaw = await ThawReminderPlanner(
      freezerItems: () async => const ['köttfärs'],
      readWeek: (monday) async => WeeklyMenuPlanRead(
        plan: monday == partyMonday ? plan : partyWeek(monday: monday),
        readFailed: false,
      ),
      ingredientNames: (_) => const ['köttfärs'],
    ).candidates(now: DateTime(2099, 1, 5, 12));

    expect(thaw!.candidates.map((c) => c.dishTitle), ['roast', 'soup', 'cake']);
  });
}
