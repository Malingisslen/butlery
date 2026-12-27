/// The household week merge when the server has taken somebody out of the week
/// my edit was built on (BUT-2729): they do not come back, the numbers follow
/// the names, and my edit stays.
library;

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/services/menu/household_week_removed_people.dart';

import 'household_week_merge_fixtures.dart';

const _mon = DayOfWeek.mon;
const _tue = DayOfWeek.tue;
const _middag = MealSlot.middag;
const _gone = {'child'};

Map<DayOfWeek, Map<MealSlot, T>> _at<T>(T monday, [T? tuesday]) => {
  _mon: {_middag: monday},
  if (tuesday != null) _tue: {_middag: tuesday},
};

Lunchbox _box(List<String> takers, {int? portions, String recipe = 'r9'}) =>
    Lunchbox(
      source: LunchboxSource.prepDay,
      recipeId: recipe,
      recipeTitle: recipe,
      portions: portions ?? takers.length,
      takerIds: takers,
    );

void main() {
  test('my unsent edit of the same meal stands, without the one removed', () {
    final base = mergeWeek(
      const [],
      presence: _at(['anna', 'bo', 'child'], ['anna', 'child']),
      counts: _at(5, 2),
    );
    final theirs = HouseholdWeekRemovedPeople.without(base, _gone);
    // I unticked Bo on Monday; the sheet lowered the count with him.
    final mine = mergeWeek(
      const [],
      presence: _at(['anna', 'child'], ['anna', 'child']),
      counts: _at(4, 2),
    );

    final r = HouseholdWeekMerge.merge(
      base: base,
      mine: mine,
      theirs: theirs,
      gone: _gone,
    );

    expect(r.plan.presenceBySlot, _at(['anna'], ['anna']));
    expect(r.plan.eaterCounts, _at(3, 1));
    expect(r.outcome, HouseholdMergeOutcome.merged);
  });

  test('without the removal known, today\'s rule holds: my meal wins', () {
    final base = mergeWeek(const [], presence: _at(['anna', 'bo', 'child']));
    final r = HouseholdWeekMerge.merge(
      base: base,
      mine: mergeWeek(const [], presence: _at(['anna', 'child'])),
      theirs: mergeWeek(const [], presence: _at(['anna', 'bo'])),
    );
    expect(r.plan.presenceBySlot, _at(['anna', 'child']));
  });

  test('a box I changed keeps my change and loses the taker', () {
    final at = BoxSlots.lunch(_mon);
    final only = BoxSlots.lunch(_tue);
    final base = mergeWeek(
      const [],
      boxes: {
        at: _box(['anna', 'child']),
        only: _box(['child']),
      },
    );
    final r = HouseholdWeekMerge.merge(
      base: base,
      mine: mergeWeek(
        const [],
        boxes: {
          at: _box(['anna', 'bo', 'child'], recipe: 'mine'),
          only: _box(['child']),
        },
      ),
      theirs: HouseholdWeekRemovedPeople.without(base, _gone),
      gone: _gone,
    );
    expect(r.plan.lunchboxes.keys, [at]);
    final box = r.plan.lunchboxes[at]!;
    expect(box.takerIds, ['anna', 'bo']);
    expect(box.portions, 2);
    expect(box.recipeId, 'mine');
  });

  test(
    'a meal their edit changed after the removal is not mine to replace',
    () {
      final base = mergeWeek(const [], presence: _at(['anna', 'bo', 'child']));
      final r = HouseholdWeekMerge.merge(
        base: base,
        mine: base,
        theirs: mergeWeek(const [], presence: _at(['bo'])),
        gone: _gone,
      );
      expect(r.plan.presenceBySlot, _at(['bo']));
      expect(r.outcome, HouseholdMergeOutcome.merged);
    },
  );

  group('over random weeks', () {
    for (var seed = 1; seed <= 200; seed++) {
      test('seed $seed', () {
        final rnd = Random(seed);
        final base = _randomPeople(rnd, mergeWeek(const []));
        final mine = _randomPeople(rnd, base, edits: 3);
        final theirs = HouseholdWeekRemovedPeople.without(
          _randomPeople(rnd, base, edits: 2),
          _gone,
        );

        WeeklyMenuPlan merged(WeeklyMenuPlan m, WeeklyMenuPlan t) =>
            HouseholdWeekMerge.merge(
              base: base,
              mine: m,
              theirs: t,
              gone: _gone,
            ).plan;

        final plan = merged(mine, theirs);
        expect(
          HouseholdWeekRemovedPeople.without(plan, _gone),
          same(plan),
          reason: 'the removed one is named nowhere',
        );
        // Nothing beyond the removal: the merge is the one of three weeks
        // that never held the person.
        expect(
          HouseholdWeekMerge.sameContent(
            plan,
            HouseholdWeekMerge.merge(
              base: HouseholdWeekRemovedPeople.without(base, _gone),
              mine: HouseholdWeekRemovedPeople.without(mine, _gone),
              theirs: theirs,
            ).plan,
          ),
          isTrue,
        );
        expect(
          HouseholdWeekMerge.sameContent(merged(base, theirs), theirs),
          isTrue,
          reason: 'mine untouched gives theirs',
        );
      });
    }
  });
}

/// [week] with [edits] random meals given other eaters, counts and takers.
WeeklyMenuPlan _randomPeople(Random rnd, WeeklyMenuPlan week, {int edits = 8}) {
  List<String> some() => [
    for (final id in ['anna', 'bo', 'child'])
      if (rnd.nextBool()) id,
  ];
  var presence = week.presenceBySlot;
  var counts = week.eaterCounts;
  var boxes = week.lunchboxes;
  for (var i = 0; i < edits; i++) {
    final day = DayOfWeek.values[rnd.nextInt(7)];
    final slot = rnd.nextBool() ? MealSlot.lunch : _middag;
    final ids = some();
    if (rnd.nextInt(3) == 0) {
      final takers = some();
      boxes = {
        ...boxes,
        (day: day, slot: slot): _box(takers, portions: 1 + rnd.nextInt(4)),
      };
      continue;
    }
    presence = {
      ...presence,
      day: {...?presence[day], slot: ids},
    };
    counts = withSlotCount(
      counts,
      day,
      slot,
      rnd.nextBool() ? ids.length + 1 + rnd.nextInt(2) : null,
    );
  }
  return week.copyWith(
    presenceBySlot: presence,
    eaterCounts: counts,
    lunchboxes: boxes,
  );
}
