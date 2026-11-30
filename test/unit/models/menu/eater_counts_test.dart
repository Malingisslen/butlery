import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';

WeeklyMenuPlan _plan({
  Map<DayOfWeek, Map<MealSlot, List<String>>> presence = const {},
  Map<DayOfWeek, Map<MealSlot, List<String>>> away = const {},
  Map<DayOfWeek, Map<MealSlot, int>> counts = const {},
}) => WeeklyMenuPlan(
  id: 'u1_2026-W49',
  userId: 'u1',
  weekStartDate: DateTime(2026, 11, 30),
  entries: const [],
  createdAt: DateTime(2026, 11, 30),
  updatedAt: DateTime(2026, 11, 30),
  presenceBySlot: presence,
  awayBySlot: away,
  eaterCounts: counts,
);

const _sat = DayOfWeek.sat;
const _middag = MealSlot.middag;

void main() {
  group('eaterCounts on the week document', () {
    test('round-trips through Firestore and is omitted when empty', () {
      final plan = _plan(
        counts: {
          _sat: {_middag: 8, MealSlot.ovrigt: 12},
          DayOfWeek.sun: {MealSlot.lunch: 1, _middag: 20},
        },
      );
      final data = plan.toFirestore();
      expect(data['eaterCounts'], {
        'sat': {'middag': 8, 'ovrigt': 12},
        'sun': {'lunch': 1, 'middag': 20},
      });
      expect(
        WeeklyMenuPlan.fromMap(plan.id, data).eaterCounts,
        plan.eaterCounts,
      );
      expect(_plan().toFirestore().containsKey('eaterCounts'), isFalse);
    });

    test('a malformed stored value is dropped, never clamped or moved', () {
      final parsed = WeeklyMenuPlan.fromMap('x', {
        'userId': 'u1',
        'eaterCounts': {
          'sat': {'middag': 0, 'lunch': 21, 'ovrigt': 2.5},
          'fri': {'middag': '8', 'brunch': 4},
          'someday': {'middag': 4},
          'mon': {'middag': double.infinity, 'lunch': double.nan},
          'sun': {'lunch': 6},
        },
      });
      expect(parsed.eaterCounts, {
        DayOfWeek.sun: {MealSlot.lunch: 6},
      });
    });

    test('nextRevision and copyWith keep the counts', () {
      final plan = _plan(
        counts: {
          _sat: {_middag: 8},
        },
      );
      expect(plan.nextRevision().eaterCounts, plan.eaterCounts);
      expect(plan.copyWith(entries: const []).eaterCounts, plan.eaterCounts);
    });
  });

  group('servingsFor', () {
    test('a stored count wins over the ticked members and the recipe', () {
      final plan = _plan(
        presence: {
          _sat: {
            _middag: ['a', 'b'],
          },
        },
        counts: {
          _sat: {_middag: 8},
        },
      );
      expect(plan.servingsFor(_sat, _middag, fallback: 4), 8);
    });

    test('without a count it is the ticked members, else the recipe', () {
      final ticked = _plan(
        presence: {
          _sat: {
            _middag: ['a', 'b'],
          },
        },
      );
      expect(ticked.servingsFor(_sat, _middag, fallback: 4), 2);
      expect(_plan().servingsFor(_sat, _middag, fallback: 4), 4);
    });
  });

  group('allergen check (safety)', () {
    test('a count without names never narrows the allergen check', () {
      for (final count in [1, 2, 8, 20]) {
        final plan = _plan(
          counts: {
            _sat: {_middag: count},
          },
        );
        expect(
          plan.allergenAwayIdsFor(_sat, _middag),
          isEmpty,
          reason: 'count $count with no one ticked must check everyone',
        );
      }
    });

    test('a count below the ticked members narrows no further than today', () {
      final presence = {
        _sat: {
          _middag: ['a', 'b', 'c'],
        },
      };
      final away = {
        _sat: {
          _middag: ['d'],
        },
      };
      final today = _plan(presence: presence, away: away);
      final withCount = _plan(
        presence: presence,
        away: away,
        counts: {
          _sat: {_middag: 2},
        },
      );
      expect(today.allergenAwayIdsFor(_sat, _middag), {'d'});
      expect(
        withCount.allergenAwayIdsFor(_sat, _middag),
        today.allergenAwayIdsFor(_sat, _middag),
      );
    });

    test('guests (more eating than ticked) widen to the whole household', () {
      final plan = _plan(
        presence: {
          _sat: {
            _middag: ['a', 'b', 'c'],
          },
        },
        away: {
          _sat: {
            _middag: ['d'],
          },
        },
        counts: {
          _sat: {_middag: 4},
        },
      );
      expect(plan.allergenAwayIdsFor(_sat, _middag), isEmpty);
    });

    test('a count equal to the ticked members keeps today\'s narrowing', () {
      final plan = _plan(
        presence: {
          _sat: {
            _middag: ['a', 'b', 'c'],
          },
        },
        away: {
          _sat: {
            _middag: ['d'],
          },
        },
        counts: {
          _sat: {_middag: 3},
        },
      );
      expect(plan.allergenAwayIdsFor(_sat, _middag), {'d'});
    });
  });

  group('WeeklyMenuPlanService.withEaters', () {
    test('stores who and how many together, and null clears the count', () {
      final set = WeeklyMenuPlanService.withEaters(
        plan: _plan(),
        day: _sat,
        slots: const [_middag],
        memberIds: const ['a', 'b'],
        awayMemberIds: const ['c'],
        count: 6,
      );
      expect(set.presentMemberIdsFor(_sat, _middag), ['a', 'b']);
      expect(set.allergenAwayIdsFor(_sat, _middag), isEmpty);
      expect(set.eaterCountFor(_sat, _middag), 6);

      final cleared = WeeklyMenuPlanService.withEaters(
        plan: set,
        day: _sat,
        slots: const [_middag],
        memberIds: const ['a', 'b'],
        awayMemberIds: const ['c'],
        count: null,
      );
      expect(cleared.eaterCountFor(_sat, _middag), isNull);
      expect(cleared.eaterCounts, isEmpty);
      expect(cleared.allergenAwayIdsFor(_sat, _middag), {'c'});
    });

    test('a whole-day write sets lunch and middag', () {
      final set = WeeklyMenuPlanService.withEaters(
        plan: _plan(),
        day: _sat,
        slots: kPresenceSlots,
        memberIds: null,
        count: 7,
      );
      expect(set.eaterCountFor(_sat, MealSlot.lunch), 7);
      expect(set.eaterCountFor(_sat, _middag), 7);
      expect(set.eaterCountFor(_sat, MealSlot.ovrigt), isNull);
    });

    test('an out-of-range count is not stored', () {
      final set = WeeklyMenuPlanService.withEaters(
        plan: _plan(),
        day: _sat,
        slots: const [_middag],
        memberIds: null,
        count: 99,
      );
      expect(set.eaterCounts, isEmpty);
    });
  });

  group('WeeklyMenuPlanService.withWishCounts', () {
    test('maps the ISO weekday onto the week and leaves who as it is', () {
      final plan = _plan(
        presence: {
          DayOfWeek.mon: {
            _middag: ['a'],
          },
        },
      );
      final next = WeeklyMenuPlanService.withWishCounts(plan, const [
        EaterCountPin(weekdayIndex: 1, mealType: 'middag', count: 3),
        EaterCountPin(weekdayIndex: 7, mealType: 'lunch', count: 6),
        EaterCountPin(weekdayIndex: 6, mealType: 'middag', count: 8),
      ]);
      expect(next.eaterCountFor(DayOfWeek.mon, _middag), 3);
      expect(next.eaterCountFor(DayOfWeek.sun, MealSlot.lunch), 6);
      expect(next.eaterCountFor(_sat, _middag), 8);
      expect(next.presentMemberIdsFor(DayOfWeek.mon, _middag), ['a']);
    });

    test('a pin outside the week or the range is skipped', () {
      final next = WeeklyMenuPlanService.withWishCounts(_plan(), const [
        EaterCountPin(weekdayIndex: 0, mealType: 'middag', count: 3),
        EaterCountPin(weekdayIndex: 8, mealType: 'middag', count: 3),
        EaterCountPin(weekdayIndex: 6, mealType: 'middag', count: 0),
      ]);
      expect(next.eaterCounts, isEmpty);
    });
  });
}
