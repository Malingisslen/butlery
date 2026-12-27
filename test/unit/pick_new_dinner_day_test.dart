// "Inte i kväll" moves tonight's dinner to a free later dinner; with none, it
// trades places with a later dish that is not fixed; with none of those it
// answers null rather than guess.
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/menu/pick_new_dinner_day.dart';

import '../test_support/party_fixtures.dart';

WeeklyMenuPlanEntry _dinner(DayOfWeek day, {String title = 'Rätt'}) =>
    WeeklyMenuPlanEntry.create(
      day: day,
      slot: MealSlot.middag,
      recipeId: 'r-${day.name}',
      recipeTitle: title,
    );

WeeklyMenuPlan _plan(List<WeeklyMenuPlanEntry> entries) => WeeklyMenuPlan.empty(
  userId: 'u1',
  date: DateTime(2026, 7, 9),
).copyWith(entries: entries);

void main() {
  test('takes the first free dinner later in the week', () {
    final plan = _plan([_dinner(DayOfWeek.thu), _dinner(DayOfWeek.fri)]);
    final pick = pickNewDinnerDay(
      plan: plan,
      today: DayOfWeek.thu,
      fixedDays: const {},
      recipeFor: (_) => null,
    );
    expect(pick?.day, DayOfWeek.sat);
    expect(pick?.swapWithEntryId, isNull);
  });

  test('never takes a fixed day, empty or not', () {
    final plan = _plan([_dinner(DayOfWeek.thu)]);
    final pick = pickNewDinnerDay(
      plan: plan,
      today: DayOfWeek.thu,
      fixedDays: const {DayOfWeek.fri},
      recipeFor: (_) => null,
    );
    expect(pick?.day, DayOfWeek.sat);
  });

  test(
    'trades with the first later dish that is not fixed when none is free',
    () {
      final fri = _dinner(DayOfWeek.fri);
      final sat = _dinner(DayOfWeek.sat);
      final sun = _dinner(DayOfWeek.sun);
      final plan = _plan([_dinner(DayOfWeek.thu), fri, sat, sun]);
      final pick = pickNewDinnerDay(
        plan: plan,
        today: DayOfWeek.thu,
        fixedDays: const {DayOfWeek.fri},
        recipeFor: (_) => null,
      );
      expect(pick?.day, DayOfWeek.sat);
      expect(pick?.swapWithEntryId, sat.id);
    },
  );

  test('a swap only takes a dish that fits an evening already begun', () {
    final fri = _dinner(DayOfWeek.fri);
    final sat = _dinner(DayOfWeek.sat);
    final plan = _plan([_dinner(DayOfWeek.thu), fri, sat]);
    final pick = pickNewDinnerDay(
      plan: plan,
      today: DayOfWeek.thu,
      fixedDays: const {DayOfWeek.sun},
      recipeFor: (_) => null,
      fitsTonight: (dish) => dish.id == sat.id,
    );
    expect(pick?.day, DayOfWeek.sat);
    expect(pick?.swapWithEntryId, sat.id);
    expect(
      pickNewDinnerDay(
        plan: plan,
        today: DayOfWeek.thu,
        fixedDays: const {DayOfWeek.sun},
        recipeFor: (_) => null,
        fitsTonight: (_) => false,
      ),
      isNull,
    );
  });

  test('later days a person may pick by hand leave out fixed ones', () {
    expect(
      laterFreeOfRules(
        today: DayOfWeek.thu,
        fixedDays: const {DayOfWeek.sat},
      ),
      [DayOfWeek.fri, DayOfWeek.sun],
    );
  });

  test('answers null on a Sunday and when every later day is fixed', () {
    final plan = _plan([_dinner(DayOfWeek.sun)]);
    expect(
      pickNewDinnerDay(
        plan: plan,
        today: DayOfWeek.sun,
        fixedDays: const {},
        recipeFor: (_) => null,
      ),
      isNull,
    );
    expect(
      pickNewDinnerDay(
        plan: _plan([_dinner(DayOfWeek.sat)]),
        today: DayOfWeek.sat,
        fixedDays: const {DayOfWeek.sun},
        recipeFor: (_) => null,
      ),
      isNull,
    );
  });

  test('a party box is judged by tonight\'s dish with its swaps, not as the '
      'recipe is written', () {
    DayOfWeek? picked(List<EntryVariant> variants) => pickNewDinnerDay(
      plan:
          partyWeek(
            entries: [
              partyDish(
                'e',
                DayOfWeek.thu,
                recipeId: 'safe',
              ).copyWith(variants: variants),
            ],
            parties: {DayOfWeek.sat: nutFree},
          ).copyWith(
            lunchboxes: {
              BoxSlots.lunch(DayOfWeek.sat): const Lunchbox(
                source: LunchboxSource.leftovers,
                fromDay: DayOfWeek.fri,
              ),
            },
          ),
      today: DayOfWeek.thu,
      fixedDays: const {},
      recipeFor: (_) => safeDish,
    )?.day;

    expect(picked(const []), DayOfWeek.fri);
    expect(
      picked([
        EntryVariant(
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf('1 paprika'),
          chosen: '1 dl jordnötter',
          kind: EntryVariantKind.swap,
        ),
      ]),
      DayOfWeek.sun,
    );
  });
}
