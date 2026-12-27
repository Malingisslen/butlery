// Hushållet del 5b, "Min resa": the week menu's two tabs. The view model is
// real, the trip service is real over a recording repository and the
// device store, and the household week's listener is the real live service
// over a recording watcher. The week service is mocked for its I/O.

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../test_support/base_unit_test.dart';
import '../../repositories/fake_week_plan_watcher.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

class _Trips implements HouseholdTripRepository {
  int reads = 0;

  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async {
    reads++;
    return const [];
  }

  @override
  Future<void> saveOwnTrip(String h, DateTime from, DateTime to) async {}

  @override
  Future<void> deleteOwnTrip(String h) async {}
}

const _hid = 'h1';
const _me = 'erik';
// Monday 2026-12-21; Erik's trip is Tuesday to Thursday of that week.
final _monday = DateTime(2026, 12, 21);
final _nextMonday = DateTime(2026, 12, 28);
final _now = DateTime(2026, 12, 21, 9);
const _tripDays = {DayOfWeek.tue, DayOfWeek.wed, DayOfWeek.thu};

WeeklyMenuPlanEntry _dish(String id, DayOfWeek day) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: MealSlot.middag,
  recipeId: 'r-$id',
  recipeTitle: id,
);

WeeklyMenuPlan _household(DateTime weekStart) => WeeklyMenuPlan.emptyHousehold(
  householdId: _hid,
  date: weekStart,
).copyWith(entries: [_dish('shared-fri', DayOfWeek.fri)]);

/// Erik's own week: a dish on Monday, outside the trip, and one on Wednesday.
WeeklyMenuPlan _own(DateTime weekStart) =>
    WeeklyMenuPlan.empty(
      userId: _me,
      date: weekStart,
    ).copyWith(
      entries: [
        _dish('own-mon', DayOfWeek.mon),
        _dish('own-wed', DayOfWeek.wed),
      ],
    );

void main() {
  late _MockService service;
  late _MockShopping shopping;
  late HouseholdTripService trips;
  late _Trips tripReads;
  late FakeWeekPlanWatcher watcher;
  late HouseholdWeekLiveService live;
  late List<WeeklyMenuPlan> saved;
  late WeeklyMenuPlanViewModel vm;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(_FakePlan());
    registerFallbackValue(DateTime(2026));
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    shopping = _MockShopping();
    final recipes = _MockRecipes();
    saved = [];
    when(() => service.weekWrites).thenAnswer((_) => const Stream.empty());
    when(() => service.lateConflicts).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn(_me);
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(() => recipes.recipes).thenReturn(const []);
    when(() => service.readWeek(any())).thenAnswer(
      (inv) async => WeeklyMenuPlanRead(
        plan: _household(inv.positionalArguments.first as DateTime),
        readFailed: false,
      ),
    );
    when(() => service.readOwnWeek(any())).thenAnswer(
      (inv) async => WeeklyMenuPlanRead(
        plan: _own(inv.positionalArguments.first as DateTime),
        readFailed: false,
      ),
    );
    when(() => service.clearWeek(any())).thenAnswer(
      (inv) => (inv.positionalArguments.first as WeeklyMenuPlan).copyWith(
        entries: const [],
      ),
    );
    when(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    ).thenAnswer((inv) async {
      saved.add(inv.positionalArguments.first as WeeklyMenuPlan);
    });
    tripReads = _Trips();
    trips = HouseholdTripService(
      repository: tripReads,
      currentUserId: () => _me,
    );
    watcher = FakeWeekPlanWatcher();
    live = HouseholdWeekLiveService(
      watcher: watcher,
      currentUserId: () => _me,
      observeLifecycle: false,
      logEvent: (_, _) {},
    );
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: shopping,
      readDislikes: () async => const {},
      householdTrips: trips,
      householdLive: live,
    );
  });

  tearDown(() => vm.dispose());

  void run(String name, Future<void> Function() body) =>
      test(name, () => withClock(Clock.fixed(_now), body));

  Future<void> tripTueToThu() =>
      trips.saveOwnTrip(_hid, DateTime(2026, 12, 22), DateTime(2026, 12, 24));

  Future<void> openOnTrip() async {
    await tripTueToThu();
    await vm.loadWeek(_monday);
    await vm.showWeekView(WeekPlanView.trip);
    // Premise: "Min resa" is on screen, or nothing below means anything.
    expect(vm.weekView, WeekPlanView.trip);
    expect(vm.plan!.householdId, isNull);
  }

  group('the tabs', () {
    run('show on the household week the own trip touches', () async {
      await tripTueToThu();
      await vm.loadWeek(_monday);

      expect(vm.tripDays, _tripDays);
      expect(vm.weekView, WeekPlanView.household);
    });

    run('the other filled week is offered on the household week only, never '
        'on "Min resa" (BUT-2548)', () async {
      when(() => shopping.weekSentWith(_monday)).thenReturn(_nextMonday);
      await tripTueToThu();
      await vm.loadWeek(_monday);
      expect(vm.pairedWeek, _nextMonday);

      await vm.showWeekView(WeekPlanView.trip);

      expect(vm.weekView, WeekPlanView.trip);
      expect(vm.plan!.entries, isNotEmpty);
      expect(vm.pairedWeek, isNull);
    });

    run('do not show without a trip', () async {
      await vm.loadWeek(_monday);

      expect(vm.tripDays, isEmpty);
      await vm.showWeekView(WeekPlanView.trip);
      expect(vm.weekView, WeekPlanView.household);
      verifyNever(() => service.readOwnWeek(any()));
    });

    run('do not show on a week the trip does not touch', () async {
      await tripTueToThu();
      await vm.loadWeek(_nextMonday);

      expect(vm.tripDays, isEmpty);
    });

    run('do not show on a personal week', () async {
      await tripTueToThu();
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: _own(_monday), readFailed: false),
      );
      await vm.loadWeek(_monday);

      expect(vm.tripDays, isEmpty);
    });
  });

  group('switching', () {
    run('to Min resa reads the own week and rests the household '
        'listener', () async {
      await openOnTrip();

      verify(() => service.readOwnWeek(_monday)).called(1);
      expect(vm.plan!.userId, _me);
      expect(vm.shownDays, _tripDays);
      expect(watcher.calls, contains('pause'));
      // The tabs stay, so the household week is one tap away.
      expect(vm.tripDays, _tripDays);
    });

    // The own week names no household, so "Jag är bortrest" opened from
    // "Min resa" must still find the household the trip belongs to.
    run('the trip sheet\'s household stays on Min resa and back', () async {
      await vm.loadWeek(_monday);
      expect(vm.tripHouseholdId, _hid);

      await openOnTrip();
      expect(vm.tripHouseholdId, _hid);

      await vm.showWeekView(WeekPlanView.household);
      expect(vm.tripHouseholdId, _hid);
    });

    run('back reads the household week again and wakes the '
        'listener', () async {
      await openOnTrip();
      clearInteractions(service);
      watcher.calls.clear();

      await vm.showWeekView(WeekPlanView.household);

      verify(() => service.readWeek(_monday)).called(1);
      expect(vm.plan!.householdId, _hid);
      expect(vm.shownDays, isNull);
      expect(watcher.calls, contains('resume'));
    });

    run('a resting listener is not opened when the app comes back', () async {
      await openOnTrip();
      watcher.calls.clear();

      live.didChangeAppLifecycleState(AppLifecycleState.resumed);

      expect(watcher.calls, isNot(contains('resume')));
    });

    run('a loadWeek of the shown week on Min resa reads nothing', () async {
      await openOnTrip();
      clearInteractions(service);

      await vm.loadWeek(_monday);

      verifyNever(() => service.readWeek(any()));
      verifyNever(() => service.readOwnWeek(any()));
    });
  });

  group('back to the household week by itself', () {
    run('when the trip is removed; the own week is left as it is', () async {
      await openOnTrip();
      clearInteractions(service);

      await trips.deleteOwnTrip(_hid);
      await pumpEventQueue();

      expect(vm.weekView, WeekPlanView.household);
      expect(vm.tripDays, isEmpty);
      expect(vm.plan!.householdId, _hid);
      verify(() => service.readWeek(_monday)).called(1);
      expect(saved, isEmpty, reason: 'the own week is not written');
    });

    run('when the next week shown is one the trip does not touch', () async {
      await openOnTrip();

      await vm.nextWeek();

      expect(vm.weekView, WeekPlanView.household);
      expect(vm.plan!.householdId, _hid);
      expect(watcher.calls, contains('resume'));
    });
  });

  group('Min resa shows and changes only the trip days', () {
    run('hasEntries counts the trip days only', () async {
      when(() => service.readOwnWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(
          plan: WeeklyMenuPlan.empty(
            userId: _me,
            date: _monday,
          ).copyWith(entries: [_dish('own-mon', DayOfWeek.mon)]),
          readFailed: false,
        ),
      );
      await openOnTrip();

      expect(vm.hasEntries, isFalse);
    });

    run('clearing the week keeps the dish on a day not shown', () async {
      await openOnTrip();

      expect(await vm.clearWeek(), isTrue);

      expect(saved.single.householdId, isNull);
      expect(saved.single.entries.map((e) => e.id), ['own-mon']);
    });

    run('a suggestion fills the trip days and keeps the hidden '
        'dish', () async {
      await openOnTrip();
      Set<DayOfWeek>? fillDays;
      WeeklyMenuPlan? existing;
      when(
        () => service.distributeFromGeneratedMenu(
          generated: any(named: 'generated'),
          weekStart: any(named: 'weekStart'),
          existing: any(named: 'existing'),
          now: any(named: 'now'),
          dayPins: any(named: 'dayPins'),
          dislikes: any(named: 'dislikes'),
          allowedAt: any(named: 'allowedAt'),
          dinnerDays: any(named: 'dinnerDays'),
          fillDays: any(named: 'fillDays'),
        ),
      ).thenAnswer((inv) {
        fillDays = inv.namedArguments[#fillDays] as Set<DayOfWeek>?;
        existing = inv.namedArguments[#existing] as WeeklyMenuPlan?;
        return WeeklyMenuDistributionResult(
          plan: existing!,
          overflow: const <Recipe>[],
          overflowMealTypes: const {},
        );
      });

      await vm.applyGeneratedMenu(
        const {},
        now: _now,
        replaceExisting: true,
      );

      expect(fillDays, _tripDays);
      // Replacing clears the trip days from today on, never Monday's dish.
      expect(existing!.entries.map((e) => e.id), ['own-mon']);
      expect(saved.single.householdId, isNull);
    });

    void ownWeekWithParties() {
      when(() => service.readOwnWeek(any())).thenAnswer(
        (inv) async => WeeklyMenuPlanRead(
          plan: _own(inv.positionalArguments.first as DateTime).copyWith(
            parties: {
              DayOfWeek.mon: {'nötter'},
              DayOfWeek.wed: {'laktos'},
            },
          ),
          readFailed: false,
        ),
      );
    }

    run('clearing the week keeps the party on a day not shown', () async {
      ownWeekWithParties();
      // The real clear takes the parties with the dishes.
      when(() => service.clearWeek(any())).thenAnswer(
        (inv) => (inv.positionalArguments.first as WeeklyMenuPlan).copyWith(
          entries: const [],
          parties: const {},
        ),
      );
      await openOnTrip();

      expect(await vm.clearWeek(), isTrue);

      expect(saved.single.parties, {
        DayOfWeek.mon: {'nötter'},
      });
    });

    run('a replacing suggestion keeps the party on a day not shown', () async {
      ownWeekWithParties();
      await openOnTrip();
      when(
        () => service.distributeFromGeneratedMenu(
          generated: any(named: 'generated'),
          weekStart: any(named: 'weekStart'),
          existing: any(named: 'existing'),
          now: any(named: 'now'),
          dayPins: any(named: 'dayPins'),
          dislikes: any(named: 'dislikes'),
          allowedAt: any(named: 'allowedAt'),
          dinnerDays: any(named: 'dinnerDays'),
          fillDays: any(named: 'fillDays'),
        ),
      ).thenAnswer(
        (inv) => WeeklyMenuDistributionResult(
          plan: inv.namedArguments[#existing] as WeeklyMenuPlan,
          overflow: const <Recipe>[],
          overflowMealTypes: const {},
        ),
      );

      await vm.applyGeneratedMenu(
        const {},
        now: _now,
        replaceExisting: true,
      );

      // Monday is today, so only its being hidden keeps that party.
      expect(saved.single.parties, {
        DayOfWeek.mon: {'nötter'},
      });
    });

    run('copy to next week and multi-select are off', () async {
      await openOnTrip();

      expect(vm.wholeWeekToolsOn, isFalse);
      expect(await vm.copyWeekToNext(), isNull);
      verifyNever(
        () => service.copyWeek(
          fromWeekStart: any(named: 'fromWeekStart'),
          toWeekStart: any(named: 'toWeekStart'),
        ),
      );
    });
  });

  group('the cart on Min resa', () {
    run('reads the own week and asks for the own list', () async {
      await openOnTrip();
      when(
        () => shopping.sourceForWeek(
          any(),
          ownWeek: any(named: 'ownWeek'),
          overlay: any(named: 'overlay'),
        ),
      ).thenAnswer(
        (inv) async => MenuShoppingSource(
          week: inv.positionalArguments.first as DateTime,
          placements: const [],
          recipeCount: 0,
          ownWeek: inv.namedArguments[#ownWeek] as bool,
        ),
      );
      when(
        () => shopping.weekHasList(any(), ownWeek: any(named: 'ownWeek')),
      ).thenReturn(false);
      when(
        () => shopping.listTargets(any(), ownWeek: any(named: 'ownWeek')),
      ).thenReturn(
        const MenuShoppingListTargets(weekList: null, newWeekListName: 'v'),
      );

      final readsBefore = tripReads.reads;
      final source = await vm.shoppingSource();
      vm.weekIsOnShoppingList;
      vm.shoppingListTargets(source!);

      expect(source.ownWeek, isTrue);
      verify(
        () => shopping.sourceForWeek(_monday, ownWeek: true, overlay: null),
      ).called(1);
      expect(tripReads.reads, readsBefore, reason: 'no trip read for it');
      verify(() => shopping.weekHasList(_monday, ownWeek: true)).called(1);
      verify(() => shopping.listTargets(_monday, ownWeek: true)).called(1);
    });

    run('on the household week the household week is read', () async {
      await vm.loadWeek(_monday);
      when(
        () => shopping.sourceForWeek(
          any(),
          ownWeek: any(named: 'ownWeek'),
          overlay: any(named: 'overlay'),
        ),
      ).thenAnswer(
        (_) async => MenuShoppingSource(
          week: _monday,
          placements: const [],
          recipeCount: 0,
        ),
      );

      await vm.shoppingSource();

      verify(
        () => shopping.sourceForWeek(
          _monday,
          ownWeek: false,
          overlay: any(named: 'overlay', that: isNotNull),
        ),
      ).called(1);
    });
  });
}
