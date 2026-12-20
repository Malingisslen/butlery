/// Hushållet del 7: who cooks a dish is part of the dish in the household
/// week merge. A cook set on one phone must not be lost to a save from another
/// that did not touch it, and when both phones set one the later save, mine,
/// wins as it does for any other change to the same dish.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/household_week_merge.dart';

import 'household_week_merge_fixtures.dart';

WeeklyMenuPlanEntry _cooked(String? cookId) => mergeDish(
  'd-mon',
  DayOfWeek.mon,
  MealSlot.middag,
  'pasta',
).withCook(cookId);

WeeklyMenuPlan _week(WeeklyMenuPlanEntry dish, {String rev = 'rev-x'}) =>
    mergeWeek([dish], rev: rev, baseRev: 'rev-base');

WeekMergeResult _merge(WeeklyMenuPlan base, mine, theirs) =>
    HouseholdWeekMerge.merge(base: base, mine: mine, theirs: theirs);

void main() {
  final base = mergeWeek([_cooked(null)]);

  test('only they set a cook: theirs stands', () {
    final r = _merge(base, _week(_cooked(null)), _week(_cooked('erik')));

    expect(r.plan.entries.single.cookId, 'erik');
    expect(r.outcome, HouseholdMergeOutcome.merged);
  });

  test('only I set a cook: it survives their save of nothing', () {
    final r = _merge(base, _week(_cooked('kid1')), _week(_cooked(null)));

    expect(r.plan.entries.single.cookId, 'kid1');
    expect(r.outcome, HouseholdMergeOutcome.merged);
  });

  test('both set a cook: mine wins and theirs is listed as replaced', () {
    final r = _merge(base, _week(_cooked('kid1')), _week(_cooked('erik')));

    expect(r.plan.entries.single.cookId, 'kid1');
    expect(r.outcome, HouseholdMergeOutcome.sameDish);
    expect(r.overridden.single.cookId, 'erik');
  });

  test('I clear the cook they set before my save: cleared, mine wins', () {
    final withCook = mergeWeek([_cooked('erik')]);
    final r = _merge(withCook, _week(_cooked(null)), _week(_cooked('erik')));

    expect(r.plan.entries.single.cookId, isNull);
  });

  test('a cook alone makes two weeks differ', () {
    expect(
      HouseholdWeekMerge.sameContent(
        _week(_cooked('erik')),
        _week(_cooked('kid1')),
      ),
      isFalse,
    );
    expect(
      HouseholdWeekMerge.sameContent(
        _week(_cooked('erik')),
        _week(_cooked('erik')),
      ),
      isTrue,
    );
  });
}
