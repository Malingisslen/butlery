/// BUT-2540: a merged household week keeps only evenings one member saved as
/// they now stand.
library;

import 'package:flutter_test/flutter_test.dart';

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
}
