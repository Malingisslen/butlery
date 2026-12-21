// The trip overlay (hushållet del 5b): a traveller counts as away for lunch
// and middag on the days of the shown week their trip covers, in a copy of
// the week that is never saved.

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/trip_overlay.dart';

void main() {
  // Monday 2026-12-21.
  final monday = DateTime(2026, 12, 21);
  const roster = ['alice', 'bob', 'kid'];

  WeeklyMenuPlan household({
    Map<DayOfWeek, Map<MealSlot, List<String>>> presence = const {},
    Map<DayOfWeek, Map<MealSlot, List<String>>> away = const {},
  }) => WeeklyMenuPlan(
    id: 'h1_2026-W52',
    userId: 'h1',
    weekStartDate: monday,
    entries: const [],
    createdAt: DateTime(2026, 12, 1),
    updatedAt: DateTime(2026, 12, 2),
    presenceBySlot: presence,
    awayBySlot: away,
    householdId: 'h1',
  );

  HouseholdTrip trip(String uid, DateTime from, DateTime to) =>
      HouseholdTrip(uid: uid, from: from, to: to);

  // Tuesday to Thursday.
  final aliceAway = trip(
    'alice',
    DateTime(2026, 12, 22),
    DateTime(2026, 12, 24),
  );

  test('with no stored presence, the roster minus the traveller is home', () {
    final out = applyTrips(household(), trips: [aliceAway], rosterIds: roster);

    for (final day in [DayOfWeek.tue, DayOfWeek.wed, DayOfWeek.thu]) {
      for (final slot in kPresenceSlots) {
        expect(out.presentMemberIdsFor(day, slot), ['bob', 'kid']);
        expect(out.awayBySlot[day]?[slot], ['alice']);
        // What the per-meal allergen scope reads.
        expect(out.allergenAwayIdsFor(day, slot), {'alice'});
      }
    }
  });

  test('a stored presence keeps its choice and loses the traveller', () {
    final out = applyTrips(
      household(
        presence: {
          DayOfWeek.wed: {
            MealSlot.middag: ['alice', 'bob'],
          },
        },
        away: {
          DayOfWeek.wed: {
            MealSlot.middag: ['kid'],
          },
        },
      ),
      trips: [aliceAway],
      rosterIds: roster,
    );

    expect(out.presentMemberIdsFor(DayOfWeek.wed, MealSlot.middag), ['bob']);
    expect(out.awayBySlot[DayOfWeek.wed]?[MealSlot.middag], ['kid', 'alice']);
    expect(out.allergenAwayIdsFor(DayOfWeek.wed, MealSlot.middag), {
      'kid',
      'alice',
    });
    // The unstored lunch the same day follows the roster.
    expect(out.presentMemberIdsFor(DayOfWeek.wed, MealSlot.lunch), [
      'bob',
      'kid',
    ]);
  });

  test('a traveller marked away already is not listed twice', () {
    final out = applyTrips(
      household(
        presence: {
          DayOfWeek.tue: {
            MealSlot.lunch: ['bob'],
          },
        },
        away: {
          DayOfWeek.tue: {
            MealSlot.lunch: ['alice', 'kid'],
          },
        },
      ),
      trips: [aliceAway],
      rosterIds: roster,
    );
    expect(out.awayBySlot[DayOfWeek.tue]?[MealSlot.lunch], ['alice', 'kid']);
  });

  test('a traveller who is not on the roster is ignored', () {
    final plan = household();
    final out = applyTrips(
      plan,
      trips: [trip('mallory', DateTime(2026, 12, 22), DateTime(2026, 12, 24))],
      rosterIds: roster,
    );
    expect(out.presenceBySlot, isEmpty);
    expect(out.awayBySlot, isEmpty);
  });

  test('övrigt is left alone: it follows everyone', () {
    final out = applyTrips(household(), trips: [aliceAway], rosterIds: roster);
    for (final day in DayOfWeek.values) {
      expect(out.presentMemberIdsFor(day, MealSlot.ovrigt), isNull);
      expect(out.awayBySlot[day]?[MealSlot.ovrigt], isNull);
    }
  });

  test('days of the week outside the trip are left alone', () {
    final out = applyTrips(household(), trips: [aliceAway], rosterIds: roster);
    for (final day in [
      DayOfWeek.mon,
      DayOfWeek.fri,
      DayOfWeek.sat,
      DayOfWeek.sun,
    ]) {
      expect(out.presenceBySlot[day], isNull);
      expect(out.awayBySlot[day], isNull);
    }
  });

  test('a trip over the week change touches only this week\'s days', () {
    final out = applyTrips(
      household(),
      trips: [trip('bob', DateTime(2026, 12, 26), DateTime(2027, 1, 2))],
      rosterIds: roster,
    );
    expect(out.presenceBySlot.keys.toSet(), {DayOfWeek.sat, DayOfWeek.sun});
  });

  test('two travellers on one day are both away', () {
    final out = applyTrips(
      household(),
      trips: [
        aliceAway,
        trip('bob', DateTime(2026, 12, 23), DateTime(2026, 12, 23)),
      ],
      rosterIds: roster,
    );
    expect(out.presentMemberIdsFor(DayOfWeek.wed, MealSlot.middag), ['kid']);
    expect(out.awayBySlot[DayOfWeek.wed]?[MealSlot.middag], ['alice', 'bob']);
  });

  test('the original plan is not changed, and the copy keeps its identity', () {
    final presence = {
      DayOfWeek.wed: {
        MealSlot.middag: ['alice', 'bob'],
      },
    };
    final plan = household(presence: presence);

    final out = applyTrips(plan, trips: [aliceAway], rosterIds: roster);

    expect(identical(out, plan), isFalse);
    expect(plan.presentMemberIdsFor(DayOfWeek.wed, MealSlot.middag), [
      'alice',
      'bob',
    ]);
    expect(plan.awayBySlot, isEmpty);
    expect(plan.presenceBySlot.keys, [DayOfWeek.wed]);
    expect(out.id, plan.id);
    expect(out.householdId, 'h1');
    expect(out.updatedAt, plan.updatedAt);
  });

  test('a personal week (no householdId) is returned unchanged', () {
    final own = WeeklyMenuPlan(
      id: 'alice_2026-W52',
      userId: 'alice',
      weekStartDate: monday,
      entries: const [],
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 2),
    );
    expect(
      identical(applyTrips(own, trips: [aliceAway], rosterIds: roster), own),
      isTrue,
    );
  });

  test('an empty roster leaves the plan unchanged', () {
    final plan = household();
    expect(
      identical(
        applyTrips(plan, trips: [aliceAway], rosterIds: const []),
        plan,
      ),
      isTrue,
    );
  });

  group('tripKey', () {
    final bobAway = trip('bob', DateTime(2026, 12, 26), DateTime(2027, 1, 2));

    test('is the same whatever order the trips come in', () {
      expect(
        tripKey([aliceAway, bobAway], monday),
        tripKey([bobAway, aliceAway], monday),
      );
    });

    test('changes when a trip in the week changes or goes', () {
      final none = tripKey(const [], monday);
      final one = tripKey([aliceAway], monday);
      final longer = tripKey([
        trip('alice', DateTime(2026, 12, 22), DateTime(2026, 12, 25)),
      ], monday);
      expect({none, one, longer}, hasLength(3));
    });

    test('ignores a trip that does not touch the week', () {
      final later = trip('alice', DateTime(2027, 1, 5), DateTime(2027, 1, 6));
      expect(tripKey([later], monday), tripKey(const [], monday));
    });
  });
}
