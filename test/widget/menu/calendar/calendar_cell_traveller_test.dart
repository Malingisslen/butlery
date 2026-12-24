// Hushållet del 5b: the line under a household dish for the person whose own
// trip covers that meal. The count leaves them out and says so; nobody
// else's line changes, and no trip is read to draw it (the own trip is the
// device copy).

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/week_trip_overlay_manager.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

class _FakeEntry extends Fake implements WeeklyMenuPlanEntry {}

class _Trips implements HouseholdTripRepository {
  int reads = 0;
  List<HouseholdTrip> stored = const [];

  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async {
    reads++;
    return stored;
  }

  @override
  Future<void> saveOwnTrip(String h, DateTime from, DateTime to) async {}

  @override
  Future<void> deleteOwnTrip(String h) async {}
}

HouseholdRosterMember _member(String id) =>
    HouseholdRosterMember.fromUser(userId: id, displayName: id);

final _roster = [_member('malin'), _member('erik'), _member('kid')];

// Next week, so the own trip has not ended whatever day the test runs.
final _monday = IsoWeekUtils.weekStartOf(
  clock.now(),
).add(const Duration(days: 7));

WeeklyMenuPlanEntry _dinner(DayOfWeek day, String title) =>
    WeeklyMenuPlanEntry.create(
      day: day,
      slot: MealSlot.middag,
      recipeId: 'r-$title',
      recipeTitle: title,
    );

WeeklyMenuPlan _plan({
  Map<DayOfWeek, Map<MealSlot, List<String>>> presence = const {},
  Map<DayOfWeek, Map<MealSlot, int>> counts = const {},
  Map<BoxSlot, Lunchbox> lunchboxes = const {},
}) => WeeklyMenuPlan(
  id: 'h1_week',
  userId: 'h1',
  weekStartDate: _monday,
  entries: [
    _dinner(DayOfWeek.mon, 'Soppa'),
    _dinner(DayOfWeek.tue, 'Gryta'),
  ],
  presenceBySlot: presence,
  eaterCounts: counts,
  lunchboxes: lunchboxes,
  householdId: 'h1',
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
);

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeEntry());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.lunch);
  });

  late _Trips repo;
  late List<WeekTripOverlayManager> managers;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = _Trips();
    managers = [];
  });

  tearDown(() {
    for (final m in managers) {
      m.dispose();
    }
  });

  /// The week as [me] sees it; Malin's own trip covers Tuesday and
  /// Wednesday on her device.
  Future<void> pump(
    WidgetTester tester, {
    required String me,
    WeeklyMenuPlan? plan,
    bool tripsRead = false,
  }) async {
    final service = HouseholdTripService(
      repository: repo,
      currentUserId: () => me,
    );
    if (me == 'malin') {
      await service.saveOwnTrip(
        'h1',
        _monday.add(const Duration(days: 1)),
        _monday.add(const Duration(days: 2)),
      );
    }
    await service.ensureLoaded();
    final manager = WeekTripOverlayManager(
      trips: service,
      loadRoster: () async => [for (final m in _roster) m.memberId],
      onChanged: () {},
    );
    managers.add(manager);
    if (tripsRead) await manager.refresh(plan ?? _plan());

    final vm = _MockVm();
    when(() => vm.tripOverlay).thenReturn(manager);
    when(() => vm.selectionMode).thenReturn(false);
    when(() => vm.isRecentlyPlaced(any())).thenReturn(false);
    when(() => vm.isLunchboxRecentlyPlaced(any())).thenReturn(false);
    when(() => vm.isSelected(any())).thenReturn(false);
    when(() => vm.isAllergenUnsafe(any())).thenReturn(false);
    when(() => vm.isAllergenUnchecked(any())).thenReturn(false);
    when(() => vm.isFixedDayBroken(any())).thenReturn(false);
    when(() => vm.placementOrderOf(any())).thenReturn(null);
    when(() => vm.boxVerdict(any(), any())).thenReturn(null);
    when(() => vm.entryTitle(any())).thenAnswer(
      (i) => (i.positionalArguments.first as WeeklyMenuPlanEntry).recipeTitle,
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: CalendarWeekTable(
              vm: vm,
              plan: plan ?? _plan(),
              todayIndex: -1,
              roster: _roster,
              onTapEmptySlot: (_, _) {},
              onTapRecipe: (_, {presentServings}) {},
              onTapOvrigt: (_) {},
              onTapLunchbox: (_, _) {},
              onTapPresence: (_, _) {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the traveller\'s own trip day says how many eat without them '
      'and that they are away', (tester) async {
    await pump(tester, me: 'malin');

    expect(find.text('2 äter, du är bortrest'), findsOneWidget);
    // Monday is outside the trip: everyone, as before.
    expect(find.text('3 äter'), findsOneWidget);
    expect(repo.reads, 0, reason: 'drawing the week reads no trips');
  });

  testWidgets('a traveller already unticked is not taken off twice', (
    tester,
  ) async {
    await pump(
      tester,
      me: 'malin',
      plan: _plan(
        presence: {
          DayOfWeek.tue: {
            MealSlot.middag: ['erik', 'kid'],
          },
        },
      ),
    );

    expect(find.text('2 äter, du är bortrest'), findsOneWidget);
  });

  testWidgets('once the trips are read, the others see the meal without the '
      'traveller', (tester) async {
    repo.stored = [
      HouseholdTrip(
        uid: 'malin',
        from: _monday.add(const Duration(days: 1)),
        to: _monday.add(const Duration(days: 2)),
      ),
    ];
    await pump(tester, me: 'erik', tripsRead: true);

    expect(find.text('2 äter'), findsOneWidget);
    expect(find.text('3 äter'), findsOneWidget);
    expect(find.textContaining('bortrest'), findsNothing);
  });

  for (final (me, line) in [
    ('erik', '4 äter'),
    ('malin', '4 äter, du är bortrest'),
  ]) {
    testWidgets('a count set in "Vilka äter?" stands on the trip day, seen by '
        '$me', (tester) async {
      repo.stored = [
        HouseholdTrip(
          uid: 'malin',
          from: _monday.add(const Duration(days: 1)),
          to: _monday.add(const Duration(days: 2)),
        ),
      ];
      await pump(
        tester,
        me: me,
        tripsRead: true,
        plan: _plan(
          counts: {
            DayOfWeek.tue: {MealSlot.middag: 4},
          },
        ),
      );

      expect(find.text(line), findsOneWidget);
    });
  }

  testWidgets('two travellers come off once each, one already unticked not '
      'again', (tester) async {
    repo.stored = [
      for (final uid in ['malin', 'erik'])
        HouseholdTrip(
          uid: uid,
          from: _monday.add(const Duration(days: 1)),
          to: _monday.add(const Duration(days: 1)),
        ),
    ];
    await pump(
      tester,
      me: 'malin',
      tripsRead: true,
      plan: _plan(
        presence: {
          DayOfWeek.tue: {
            MealSlot.middag: ['malin', 'kid'],
          },
        },
      ),
    );

    expect(find.text('1 äter, du är bortrest'), findsOneWidget);
  });

  testWidgets('another member\'s line is unchanged before any trip is read', (
    tester,
  ) async {
    await pump(tester, me: 'erik');

    expect(find.text('3 äter'), findsNWidgets(2));
    expect(find.textContaining('bortrest'), findsNothing);
  });

  testWidgets('a middag that makes lunchboxes says both, for the traveller '
      'only', (tester) async {
    final boxes = {
      BoxSlots.lunch(DayOfWeek.wed): const Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.tue,
        portions: 2,
      ),
    };
    await pump(
      tester,
      me: 'malin',
      plan: _plan(lunchboxes: boxes),
    );
    expect(find.text('2 äter + 2 lådor, du är bortrest'), findsOneWidget);
    expect(find.text('3 + 2 lådor'), findsNothing);

    await pump(
      tester,
      me: 'erik',
      plan: _plan(lunchboxes: boxes),
    );
    expect(find.text('3 + 2 lådor'), findsOneWidget);
    expect(find.textContaining('bortrest'), findsNothing);
  });
}
