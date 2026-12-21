// Hushållet del 5b, H-104: the recipe opened from "Vilka äter?" on a
// traveller's day opens with the portions of those home without them, from
// the trips read when the sheet opened; a stored count stands.

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/family_rating.dart' show HouseholdMemberType;
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/viewmodels/menu/meal_eater_allergen_reader.dart';
import 'package:butlery/viewmodels/menu/meal_eater_allergens.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu/week_trip_overlay_manager.dart';
import 'package:butlery/widgets/menu/calendar/eaters_sheet.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

class _Reader extends Fake implements MealEaterAllergenReader {
  @override
  Future<List<EaterAllergenSource>> sourcesFor(
    List<HouseholdRosterMember> roster,
  ) async => const [];
}

class _Trips implements HouseholdTripRepository {
  _Trips(this.stored);

  final List<HouseholdTrip> stored;

  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async => [
    ...stored,
  ];

  @override
  Future<void> saveOwnTrip(String h, DateTime from, DateTime to) async {}

  @override
  Future<void> deleteOwnTrip(String h) async {}
}

HouseholdRosterMember _member(String id, String name) => HouseholdRosterMember(
  memberId: id,
  type: HouseholdMemberType.user,
  displayName: name,
  isMinor: false,
);

final _roster = [
  _member('malin', 'Malin'),
  _member('erik', 'Erik'),
  _member('kid', 'Olle'),
];

// Monday 2026-12-21; Erik is away Tuesday.
final _monday = DateTime(2026, 12, 21);
final _erikAway = HouseholdTrip(
  uid: 'erik',
  from: DateTime(2026, 12, 22),
  to: DateTime(2026, 12, 22),
);

WeeklyMenuPlan _week({Map<DayOfWeek, Map<MealSlot, int>> counts = const {}}) =>
    WeeklyMenuPlan(
      id: 'h1_2026-W52',
      userId: 'h1',
      weekStartDate: _monday,
      entries: const [
        WeeklyMenuPlanEntry(
          id: 'e-tue',
          day: DayOfWeek.tue,
          slot: MealSlot.middag,
          recipeId: 'r1',
          recipeTitle: 'Lasagne',
        ),
      ],
      householdId: 'h1',
      eaterCounts: counts,
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 1),
    );

/// Opens "Vilka äter?" on Tuesday's middag, taps "Öppna receptet" and
/// returns the portions the recipe was opened with.
Future<int?> _servingsOpened(
  WidgetTester tester, {
  required WeeklyMenuPlan plan,
  List<HouseholdTrip> trips = const [],
}) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});

  final manager = WeekTripOverlayManager(
    trips: HouseholdTripService(
      repository: _Trips(trips),
      currentUserId: () => 'malin',
    ),
    loadRoster: () async => [for (final m in _roster) m.memberId],
    onChanged: () {},
  );
  addTearDown(manager.dispose);
  final vm = _MockVm();
  when(() => vm.plan).thenReturn(plan);
  when(() => vm.currentWeekStart).thenReturn(_monday);
  when(() => vm.entryTitle(any())).thenReturn('Lasagne');
  when(
    () => vm.presentMemberIdsFor(any(), any()),
  ).thenAnswer(
    (i) => plan.presentMemberIdsFor(
      i.positionalArguments[0] as DayOfWeek,
      i.positionalArguments[1] as MealSlot,
    ),
  );
  when(
    () => vm.eaterCountFor(any(), any()),
  ).thenAnswer(
    (i) => plan.eaterCountFor(
      i.positionalArguments[0] as DayOfWeek,
      i.positionalArguments[1] as MealSlot,
    ),
  );
  when(() => vm.resolveForNavigation(any())).thenReturn(null);
  when(vm.refreshTrips).thenAnswer((_) => manager.refresh(plan));
  when(() => vm.tripOverlay).thenReturn(manager);

  int? opened;
  var called = false;
  await tester.pumpWidget(
    createLocalizedTestApp(
      child: Builder(
        builder: (context) => Center(
          child: ElevatedButton(
            onPressed: () => openEatersForMeal(
              context,
              vm: vm,
              roster: _roster,
              day: DayOfWeek.tue,
              slot: MealSlot.middag,
              perMealAllergens: true,
              openRecipe: (_, servings) async {
                called = true;
                opened = servings;
              },
              reader: _Reader(),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Öppna receptet'));
  await tester.pumpAndSettle();
  expect(called, isTrue, reason: 'the recipe must have been opened');
  return opened;
}

void main() {
  setUpAll(() {
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.lunch);
    registerFallbackValue(
      const WeeklyMenuPlanEntry(
        id: 'f',
        day: DayOfWeek.mon,
        slot: MealSlot.lunch,
        recipeId: 'f',
        recipeTitle: 'f',
      ),
    );
  });

  Future<void> atMonday(Future<void> Function() body) =>
      withClock(Clock.fixed(DateTime(2026, 12, 21, 9)), body);

  testWidgets('on the traveller\'s day the recipe opens for those home', (
    tester,
  ) async {
    await atMonday(() async {
      expect(
        await _servingsOpened(tester, plan: _week(), trips: [_erikAway]),
        2,
      );
    });
  });

  testWidgets('without a trip the recipe opens with its own portions', (
    tester,
  ) async {
    await atMonday(() async {
      expect(await _servingsOpened(tester, plan: _week()), isNull);
    });
  });

  testWidgets('a stored count stands on the traveller\'s day', (tester) async {
    await atMonday(() async {
      final plan = _week(
        counts: {
          DayOfWeek.tue: {MealSlot.middag: 5},
        },
      );
      expect(
        await _servingsOpened(tester, plan: plan, trips: [_erikAway]),
        5,
      );
    });
  });
}
