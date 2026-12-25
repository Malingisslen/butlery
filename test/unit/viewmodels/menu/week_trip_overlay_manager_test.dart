// The week's trip overlay (hushållet del 5b): what the who-eats readers see.
// A failed read or a missing roster leaves the week as stored (everyone
// home); the person's own trip counts from the device copy before any read.

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/family/own_trip_store.dart';
import 'package:butlery/viewmodels/menu/week_trip_overlay_manager.dart';

class _Trips implements HouseholdTripRepository {
  Object? error;
  List<HouseholdTrip> stored = [];
  int reads = 0;

  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async {
    reads++;
    if (error case final e?) throw e;
    return [...stored];
  }

  @override
  Future<void> saveOwnTrip(String h, DateTime from, DateTime to) async {}

  @override
  Future<void> deleteOwnTrip(String h) async {}
}

void main() {
  // Monday 2026-12-21; trips Tuesday to Wednesday.
  final monday = DateTime(2026, 12, 21);
  const roster = ['alice', 'bob', 'teen'];
  late _Trips repo;
  late HouseholdTripService service;
  late int changes;
  late WeekTripOverlayManager manager;

  WeeklyMenuPlan week({String? householdId = 'h1'}) => WeeklyMenuPlan(
    id: 'w',
    userId: householdId ?? 'alice',
    weekStartDate: monday,
    entries: const [],
    createdAt: DateTime(2026, 12, 1),
    updatedAt: DateTime(2026, 12, 1),
    householdId: householdId,
  );

  HouseholdTrip trip(String uid) => HouseholdTrip(
    uid: uid,
    from: DateTime(2026, 12, 22),
    to: DateTime(2026, 12, 23),
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = _Trips();
    service = HouseholdTripService(
      repository: repo,
      currentUserId: () => 'alice',
    );
    changes = 0;
    manager = WeekTripOverlayManager(
      trips: service,
      loadRoster: () async => roster,
      onChanged: () => changes++,
    );
  });

  tearDown(() => manager.dispose());

  test('a read trip lays its traveller away on its days', () async {
    repo.stored = [trip('bob')];
    await manager.refresh(week());

    final out = manager.overlaid(week())!;
    expect(out.allergenAwayIdsFor(DayOfWeek.tue, MealSlot.middag), {'bob'});
    expect(out.allergenAwayIdsFor(DayOfWeek.thu, MealSlot.middag), isEmpty);
    expect(manager.travellersOn(week(), DayOfWeek.wed, MealSlot.lunch), {
      'bob',
    });
    expect(
      manager.travellersOn(week(), DayOfWeek.wed, MealSlot.ovrigt),
      isEmpty,
    );
  });

  test('a teen\'s trip counts as an adult\'s unticking (kort 10)', () async {
    repo.stored = [trip('teen')];
    await manager.refresh(week());
    expect(
      manager
          .overlaid(week())!
          .allergenAwayIdsFor(
            DayOfWeek.tue,
            MealSlot.lunch,
          ),
      {'teen'},
    );
  });

  test('a failed read leaves the week unchanged: everyone home', () async {
    repo.stored = [trip('bob')];
    await manager.refresh(week());
    repo.error = StateError('offline');

    await manager.refresh(week());

    final plan = week();
    expect(identical(manager.overlaid(plan), plan), isTrue);
  });

  test('without a roster the week is unchanged', () async {
    manager.dispose();
    manager = WeekTripOverlayManager(
      trips: service,
      loadRoster: () async => null,
      onChanged: () {},
    );
    repo.stored = [trip('bob')];
    await manager.refresh(week());

    final plan = week();
    expect(identical(manager.overlaid(plan), plan), isTrue);
    expect(manager.travellersOn(plan, DayOfWeek.tue, MealSlot.lunch), isEmpty);
    expect(manager.tripKeyFor(plan), '');
  });

  test('the own trip counts from the device copy before any read', () async {
    await const OwnTripStore().write(
      'alice',
      householdId: 'h1',
      trip: trip('alice'),
    );
    // The device copy counts until the trip is over, so the day is pinned.
    await withClock(Clock.fixed(monday), () async {
      await service.ensureLoaded();
      manager.setRoster(roster);

      final out = manager.overlaid(week())!;

      expect(repo.reads, 0);
      expect(out.allergenAwayIdsFor(DayOfWeek.wed, MealSlot.middag), {
        'alice',
      });
    });
  });

  test('a personal week is never overlaid and reads nothing', () async {
    repo.stored = [trip('bob')];
    manager.setRoster(roster);
    await manager.refresh(week(householdId: null));

    final own = week(householdId: null);
    expect(repo.reads, 0);
    expect(identical(manager.overlaid(own), own), isTrue);
  });

  test('the trips are read again at every refresh', () async {
    repo.stored = [trip('bob')];
    await manager.refresh(week());
    repo.stored = [];
    await manager.refresh(week());

    expect(repo.reads, 2);
    final plan = week();
    expect(identical(manager.overlaid(plan), plan), isTrue);
  });

  test('a refresh and a new roster tell the view model', () async {
    await manager.refresh(week());
    expect(changes, greaterThan(0));
    final before = changes;
    manager.setRoster(['alice']);
    expect(changes, before + 1);
    manager.setRoster(['alice']);
    expect(changes, before + 1);
  });

  test('the trip key changes when a trip is added or removed', () async {
    manager.setRoster(roster);
    final none = manager.tripKeyFor(week());
    repo.stored = [trip('bob')];
    await manager.refresh(week());
    final one = manager.tripKeyFor(week());
    repo.stored = [];
    await manager.refresh(week());

    expect(one, isNot(none));
    expect(manager.tripKeyFor(week()), none);
  });

  test('the stored week is never touched', () async {
    repo.stored = [trip('bob')];
    await manager.refresh(week());
    final plan = week();
    manager.overlaid(plan);
    expect(plan.presenceBySlot, isEmpty);
    expect(plan.awayBySlot, isEmpty);
  });
}
