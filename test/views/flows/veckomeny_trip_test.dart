/// Hushållet del 5b, "Jag är bortrest", through the real week menu view
/// (veckomeny_flow_harness.dart) on a fixed Monday: the tabs over the week,
/// the ⋮ row that opens the trip sheet, the trip read at Få förslag, and the
/// days "Min resa" draws in Kalender and Lista.
///
/// The trip service is real over the device store; its repository is the
/// fake below, which counts the reads.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/repositories/interfaces/own_week_reader.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_body.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/widgets/menu/trip_sheet.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';
import 'package:butlery/widgets/menu/week_trip_tabs.dart';

import '../../infrastructure/di/test_service_locator.dart';
import 'veckomeny_flow_harness.dart';

const _hid = 'hh1';

/// The household's trips on the server. [generationsAtRead] records, for
/// each read, how many generations had run, so a test can tell a read made
/// for the suggestion from one made after it.
class _FlowTrips implements HouseholdTripRepository {
  _FlowTrips(this.generations);

  final int Function() generations;
  final List<HouseholdTrip> stored = [];
  final List<int> generationsAtRead = [];

  int get reads => generationsAtRead.length;

  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async {
    generationsAtRead.add(generations());
    return List.of(stored);
  }

  @override
  Future<void> saveOwnTrip(String h, DateTime from, DateTime to) async {
    stored
      ..removeWhere((t) => t.uid == flowUserId)
      ..add(HouseholdTrip(uid: flowUserId, from: from, to: to));
  }

  @override
  Future<void> deleteOwnTrip(String h) async =>
      stored.removeWhere((t) => t.uid == flowUserId);
}

/// [weeks] in front, plus the person's own weeks apart from them, as the
/// household router reads them: "Min resa" then shows a real own week (no
/// household id) rather than the household week [weeks] holds.
class _WithOwnWeeks implements WeeklyMenuPlanRepository, OwnWeekReader {
  _WithOwnWeeks(this.weeks);

  final MemoryPlanRepository weeks;
  final Map<String, WeeklyMenuPlan> own = {};

  @override
  Future<WeeklyMenuPlan?> fetchOwnWeek({
    required String userId,
    required DateTime weekStart,
  }) async => own[IsoWeekUtils.weekIdFor(userId, weekStart)];

  @override
  Future<WeeklyMenuPlan?> fetchForWeek({
    required String userId,
    required DateTime weekStart,
  }) => weeks.fetchForWeek(userId: userId, weekStart: weekStart);

  @override
  Future<void> save(WeeklyMenuPlan plan) => weeks.save(plan);

  @override
  Future<void> saveWithMealBoxTakes(
    WeeklyMenuPlan plan,
    List<MealBoxTake> takes,
  ) => weeks.saveWithMealBoxTakes(plan, takes);

  @override
  Future<int> deleteAllByUser(String userId) => weeks.deleteAllByUser(userId);

  @override
  Future<List<Map<String, dynamic>>> exportAllByUser(
    String userId, {
    int maxDocuments = 260,
  }) => weeks.exportAllByUser(userId, maxDocuments: maxDocuments);

  @override
  Future<int> removeRecipeFromAllPlans({
    required String userId,
    required String recipeId,
  }) => weeks.removeRecipeFromAllPlans(userId: userId, recipeId: recipeId);
}

class _TwoWeekWish extends HeldMenuService {
  @override
  bool? get readsWeeks => true;

  @override
  Future<ParsedMenuRequest?> parsePrompt(
    String input, {
    MenuWeekScope? scope,
  }) async => ParsedMenuRequest(
    slotRequests: const [],
    dayPins: const [],
    globalAllergenAvoid: const {},
    globalDietaryRequire: const {},
    rawPrompt: input,
    trace: const ExtractionTrace(),
    weeks: 2,
  );
}

void main() {
  late VeckomenyFlowHarness h;
  late _FlowTrips repo;
  late HouseholdTripService trips;
  late _WithOwnWeeks weeks;

  setUp(() async {
    h = VeckomenyFlowHarness();
    repo = _FlowTrips(() => h.menu.generations);
    trips = HouseholdTripService(
      repository: repo,
      currentUserId: () => flowUserId,
    );
    await h.setUp(
      householdTrips: trips,
      weekRepository: (own) => weeks = _WithOwnWeeks(own),
    );
  });

  tearDown(() => h.tearDown());

  /// Mon and Tue have a dish; with [household] the week is household hh1's.
  void seedWeek({bool household = true}) {
    h.seedWeek(2);
    if (!household) return;
    final id = h.repository.plans.keys.single;
    final plan = h.repository.plans[id]!;
    h.repository.plans[id] = WeeklyMenuPlan(
      id: plan.id,
      userId: plan.userId,
      weekStartDate: plan.weekStartDate,
      entries: plan.entries,
      createdAt: plan.createdAt,
      updatedAt: plan.updatedAt,
      householdId: _hid,
    );
  }

  /// The person's own week: a dish Mon, Tue and Wed, so "Min resa" has a
  /// calendar and a list to draw rather than the empty week's hint.
  void seedOwnWeek() {
    final weekStart = IsoWeekUtils.weekStartOf(flowMonday);
    final id = IsoWeekUtils.weekIdFor(flowUserId, weekStart);
    weeks.own[id] = WeeklyMenuPlan(
      id: id,
      userId: flowUserId,
      weekStartDate: weekStart,
      entries: [
        for (final day in [DayOfWeek.mon, DayOfWeek.tue, DayOfWeek.wed])
          WeeklyMenuPlanEntry(
            id: 'own-${day.name}',
            day: day,
            slot: MealSlot.middag,
            recipeId: 'own-recipe-${day.name}',
            recipeTitle: 'Egen ${day.name}',
          ),
      ],
      createdAt: flowMonday,
      updatedAt: flowMonday,
    );
  }

  /// The signed-in person away Tue 22 – Wed 23 Sept, in flowMonday's week.
  Future<void> tripTueWed() =>
      trips.saveOwnTrip(_hid, DateTime(2026, 9, 22), DateTime(2026, 9, 23));

  WeeklyMenuPlanViewModel planVm(WidgetTester tester) =>
      Provider.of<WeeklyMenuPlanViewModel>(
        tester.element(find.byType(VeckomenyBody)),
        listen: false,
      );

  Future<void> open(WidgetTester tester) async {
    await h.pump(tester);
    await tester.pumpAndSettle();
  }

  Future<void> openRootMenu(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('veckomeny-root-more')));
    await tester.pumpAndSettle();
  }

  Future<void> openMinResa(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byKey(WeekTripTabs.tabsKey),
        matching: find.text('Min resa'),
      ),
    );
    await tester.pumpAndSettle();
    // Premise: "Min resa" is on screen with the trip's two days.
    final vm = planVm(tester);
    expect(vm.weekView, WeekPlanView.trip);
    expect(vm.shownDays, {DayOfWeek.tue, DayOfWeek.wed});
    expect(vm.plan?.householdId, isNull, reason: 'the own week is on screen');
  }

  group('the tabs', () {
    testWidgetsOnMonday('show on the household week the own trip touches', (
      tester,
    ) async {
      seedWeek();
      await tripTueWed();
      await open(tester);

      expect(find.byKey(WeekTripTabs.tabsKey), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(WeekTripTabs.tabsKey),
          matching: find.text('Min resa'),
        ),
        findsOneWidget,
      );
    });
  });

  group('"Jag är bortrest" in the root menu', () {
    testWidgetsOnMonday('opens the trip sheet on a household week', (
      tester,
    ) async {
      seedWeek();
      await open(tester);
      await openRootMenu(tester);
      expect(find.byType(TripSheet), findsNothing);

      await tester.tap(find.text('Jag är bortrest'));
      await tester.pumpAndSettle();

      expect(find.byType(TripSheet), findsOneWidget);
      expect(
        tester.widget<TripSheet>(find.byType(TripSheet)).householdId,
        _hid,
      );
    });

    testWidgetsOnMonday('on "Min resa" opens the sheet for the household the '
        'trip is in, not the own week on screen', (tester) async {
      seedWeek();
      seedOwnWeek();
      await tripTueWed();
      await open(tester);
      await openMinResa(tester);
      // Premise: the week on screen is the own week, with no household.
      expect(planVm(tester).plan?.householdId, isNull);

      await openRootMenu(tester);
      await tester.tap(find.text('Jag är bortrest'));
      await tester.pumpAndSettle();

      expect(find.byType(TripSheet), findsOneWidget);
      expect(
        tester.widget<TripSheet>(find.byType(TripSheet)).householdId,
        _hid,
      );
    });

    testWidgetsOnMonday('is not offered on a personal week', (tester) async {
      seedWeek(household: false);
      await open(tester);
      await openRootMenu(tester);

      // Premise: the menu did open.
      expect(find.text('Fasta dagar'), findsOneWidget);
      expect(find.text('Jag är bortrest'), findsNothing);
    });
  });

  group('Få förslag', () {
    testWidgetsOnMonday('reads the trips afresh before the suggestion is '
        'made', (tester) async {
      seedWeek();
      h.menu.next = {
        'Middag': [flowDinner(1), flowDinner(2), flowDinner(3)],
      };
      await open(tester);
      final readsBefore = repo.reads;

      await tester.tap(h.generateButton);
      await tester.pumpAndSettle();

      // Premise: the action ran a generation.
      expect(h.menu.generations, 1);
      expect(repo.reads, greaterThan(readsBefore));
      expect(
        repo.generationsAtRead.skip(readsBefore),
        contains(0),
        reason: 'a read made for the suggestion lands before it is generated',
      );
    });
  });

  testWidgetsOnMonday('a wish for two weeks fills the trip alone and says so '
      '(BUT-2548)', (tester) async {
    final menu = _TwoWeekWish()
      ..next = {
        'Middag': [flowDinner(1), flowDinner(2)],
      };
    TestServiceLocator.registerMock<MenuService>(menu);
    seedWeek();
    seedOwnWeek();
    final own = weeks.own.values.single;
    weeks.own[own.id] = own.copyWith(entries: const []);
    await tripTueWed();
    await open(tester);
    await openMinResa(tester);
    await h.generate(tester, 'två veckor');
    await tester.pumpAndSettle();

    expect(menu.generations, 1);
    expect(menu.lastScope!.pass, isNotNull);
    expect(planVm(tester).weekView, WeekPlanView.trip);
    final notice = find.text('En resa fylls en vecka åt gången.');
    for (var i = 0; i < 20 && notice.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(notice, findsOneWidget);
  });

  testWidgetsOnMonday('on "Min resa" a two-week wish keeps the one-week '
      'button (BUT-2548)', (tester) async {
    TestServiceLocator.registerMock<MenuService>(_TwoWeekWish());
    seedWeek();
    seedOwnWeek();
    final own = weeks.own.values.single;
    weeks.own[own.id] = own.copyWith(
      entries: [own.entries.singleWhere((e) => e.day == DayOfWeek.tue)],
    );
    await tripTueWed();
    await open(tester);
    await openMinResa(tester);
    await tester.enterText(find.byType(TextField).first, 'två veckor');
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: h.generateButton,
        matching: find.text('Fyll i resten av veckan'),
      ),
      findsOneWidget,
    );
  });

  group('"Min resa" draws only the trip\'s days', () {
    testWidgetsOnMonday('in Kalender', (tester) async {
      seedWeek();
      seedOwnWeek();
      await tripTueWed();
      await open(tester);
      await openMinResa(tester);

      final table = find.byType(CalendarWeekTable);
      expect(table, findsOneWidget);
      Finder label(String text) =>
          find.descendant(of: table, matching: find.text(text));
      expect(label('TIS'), findsOneWidget);
      expect(label('ONS'), findsOneWidget);
      for (final other in ['MÅN', 'TOR', 'FRE', 'LÖR', 'SÖN']) {
        expect(label(other), findsNothing, reason: other);
      }
    });

    testWidgetsOnMonday('in Lista', (tester) async {
      seedWeek();
      seedOwnWeek();
      await tripTueWed();
      await open(tester);
      await openMinResa(tester);
      await tester.tap(find.text('Lista'));
      await tester.pumpAndSettle();

      final list = find.byType(WeekMealList);
      expect(list, findsOneWidget);
      Finder row(DayOfWeek day) => find.descendant(
        of: list,
        matching: find.byKey(ValueKey('week-list-${day.name}')),
      );
      expect(row(DayOfWeek.tue), findsOneWidget);
      expect(row(DayOfWeek.wed), findsOneWidget);
      for (final other in [
        DayOfWeek.mon,
        DayOfWeek.thu,
        DayOfWeek.fri,
        DayOfWeek.sat,
        DayOfWeek.sun,
      ]) {
        expect(row(other), findsNothing, reason: other.name);
      }
    });
  });
}
