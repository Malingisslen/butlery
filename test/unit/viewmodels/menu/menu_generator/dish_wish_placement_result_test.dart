// Tests for what a placement result does to the week afterwards: which
// entries it stamps and how many wishes it counts as placed.
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement.dart';

const _hid = 'h1';
const _me = 'alice';
final _now = DateTime(2026, 12, 29, 12);

HouseholdDishWish _wish(String recipeId) => HouseholdDishWish(
  id: HouseholdDishWish.idFor(_me, recipeId),
  recipeId: recipeId,
  recipeOwnerId: _me,
  recipeTitle: recipeId,
  proposedBy: 'bob',
  votedInBy: const ['bob'],
  createdAt: _now,
);

void main() {
  group('stampPlaced', () {
    WeeklyMenuPlanEntry entry(String id, String recipeId) =>
        WeeklyMenuPlanEntry(
          id: id,
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: recipeId,
          recipeTitle: recipeId,
          recipeOwnerId: _me,
        );
    WeeklyMenuPlan week(String? householdId, List<WeeklyMenuPlanEntry> e) =>
        WeeklyMenuPlan(
          id: '${householdId ?? _me}_2027-W01',
          userId: householdId ?? _me,
          householdId: householdId,
          weekStartDate: DateTime(2027, 1, 4),
          entries: e,
          createdAt: _now,
          updatedAt: _now,
        );
    const result = DishWishPlacementResult(
      householdId: _hid,
      placed: [
        HouseholdDishWish(
          id: 'alice_w1',
          recipeId: 'w1',
          recipeOwnerId: _me,
          recipeTitle: 'w1',
          proposedBy: 'bob',
          votedInBy: ['bob'],
        ),
      ],
    );

    test('stamps only the entries the suggestion added', () {
      final stamped = result.stampPlaced(
        week(_hid, [entry('old', 'w1'), entry('new', 'w1')]),
        {'old'},
      );
      expect(stamped.entries[0].proposedBy, isNull);
      expect(stamped.entries[1].proposedBy, 'bob');
      expect(stamped.entries[1].votedInBy, ['bob']);
    });

    test('leaves the week of another household, or a person\'s own, '
        'alone', () {
      for (final hid in ['h2', null]) {
        final plan = week(hid, [entry('new', 'w1')]);
        expect(
          identical(result.stampPlaced(plan, const {}), plan),
          isTrue,
          reason: '$hid',
        );
      }
    });

    test('counts a placed wish only while its dish is among the added '
        'entries', () {
      final two = DishWishPlacementResult(
        householdId: _hid,
        placed: [_wish('w1'), _wish('w2')],
      );
      expect(two.count, 2);
      // w2 was swapped out before placement; w1 sits on an earlier entry
      // and on an added one.
      expect(
        two.countPlaced(
          week(_hid, [entry('old', 'w1'), entry('new', 'w1')]),
          {'old'},
        ),
        1,
      );
      expect(
        two.countPlaced(week(_hid, [entry('old', 'w1')]), {'old'}),
        0,
      );
      expect(
        two.countPlaced(
          week(_hid, [entry('a', 'w1'), entry('b', 'w2')]),
          const {},
        ),
        2,
      );
      for (final hid in ['h2', null]) {
        expect(
          two.countPlaced(week(hid, [entry('new', 'w1')]), const {}),
          0,
          reason: '$hid',
        );
      }
    });
  });
}
