/// BUT-2540: a merged household week keeps only evenings one member saved as
/// they now stand.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/household_week_merge.dart';

import 'household_week_merge_fixtures.dart';

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _wed = (day: DayOfWeek.wed, slot: MealSlot.middag);

const _evening = Lunchbox(
  source: LunchboxSource.leftovers,
  fromDay: _mon,
  portions: 2,
  dinner: LeftoverDinner.suggested,
);

WeeklyMenuPlan _week(
  String monday,
  String tuesday, {
  required String rev,
  bool evening = true,
}) => mergeWeek(
  [
    mergeDish('d-mon', _mon, MealSlot.middag, monday),
    mergeDish('d-tue', _tue, MealSlot.middag, tuesday),
  ],
  rev: rev,
  baseRev: rev == 'base' ? null : 'base',
  boxes: evening ? {_wed: _evening} : const {},
);

WeeklyMenuPlan _swapped(WeeklyMenuPlan week, DayOfWeek day, int swaps) =>
    week.copyWith(
      entries: [
        for (final e in week.entries)
          e.day == day
              ? e.copyWith(
                  variants: [
                    for (var i = 0; i < swaps; i++)
                      EntryVariant(
                        kind: EntryVariantKind.swap,
                        ingredientIndex: i,
                        lineHash: 'h$i',
                        chosen: 'havregrädde',
                      ),
                  ],
                )
              : e,
      ],
    );

void main() {
  test('the other member changing the source dish drops my new evening', () {
    final result = HouseholdWeekMerge.merge(
      base: _week('stew', 'soup', rev: 'base', evening: false),
      mine: _week('stew', 'soup', rev: 'mine'),
      theirs: _week('fish', 'soup', rev: 'theirs', evening: false),
    );

    expect(result.plan.entryAt(_mon, MealSlot.middag)!.recipeId, 'fish');
    expect(result.plan.lunchboxes, isEmpty);
  });

  test('the other member changing another dish keeps it', () {
    final result = HouseholdWeekMerge.merge(
      base: _week('stew', 'soup', rev: 'base', evening: false),
      mine: _week('stew', 'soup', rev: 'mine'),
      theirs: _week('stew', 'fish', rev: 'theirs', evening: false),
    );

    expect(result.plan.entryAt(_tue, MealSlot.middag)!.recipeId, 'fish');
    expect(result.plan.leftoverEvenings.keys, [DayOfWeek.wed]);
  });

  test('my swap that found no room does not cost their evening', () {
    final result = HouseholdWeekMerge.merge(
      base: _week('stew', 'soup', rev: 'base', evening: false),
      mine: _swapped(
        _week('stew', 'soup', rev: 'mine', evening: false),
        _mon,
        1,
      ),
      theirs: _swapped(
        _week('stew', 'soup', rev: 'theirs'),
        _tue,
        kMaxHouseholdWeekVariants,
      ),
    );

    expect(result.outcome, HouseholdMergeOutcome.lost);
    expect(result.plan.entryAt(_mon, MealSlot.middag)!.variants, isEmpty);
    expect(result.plan.leftoverEvenings.keys, [DayOfWeek.wed]);
  });

  test('the week full of swaps, and their swap on the source dish, drops my '
      'new evening', () {
    final result = HouseholdWeekMerge.merge(
      base: _week('stew', 'soup', rev: 'base', evening: false),
      mine: _swapped(_week('stew', 'soup', rev: 'mine'), _tue, 1),
      theirs: _swapped(
        _week('stew', 'soup', rev: 'theirs', evening: false),
        _mon,
        kMaxHouseholdWeekVariants,
      ),
    );

    expect(result.outcome, HouseholdMergeOutcome.lost);
    expect(result.plan.entryAt(_tue, MealSlot.middag)!.variants, isEmpty);
    expect(result.plan.lunchboxes, isEmpty);
  });

  test('the other member swapping a row of the source dish drops my new '
      'evening', () {
    final result = HouseholdWeekMerge.merge(
      base: _week('stew', 'soup', rev: 'base', evening: false),
      mine: _week('stew', 'soup', rev: 'mine'),
      theirs: _swapped(
        _week('stew', 'soup', rev: 'theirs', evening: false),
        _mon,
        1,
      ),
    );

    expect(
      result.plan.entryAt(_mon, MealSlot.middag)!.variants,
      hasLength(1),
    );
    expect(result.plan.lunchboxes, isEmpty);
  });
}
