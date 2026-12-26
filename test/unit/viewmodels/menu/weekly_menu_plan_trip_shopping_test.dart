// Hushållet del 5b, H-104: the cart on the household week reads the trips
// once at the send and hands the shopping list an overlay that lays the
// traveller away on their days. A failed read lays nothing, and the week the
// view model keeps stays the stored one. The trip service is real over a
// recording repository; the week service and the generator are mocked.

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../test_support/base_unit_test.dart';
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
  List<HouseholdTrip> stored = [];
  bool fails = false;
  int reads = 0;

  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async {
    reads++;
    if (fails) throw StateError('offline');
    return [...stored];
  }

  @override
  Future<void> saveOwnTrip(String h, DateTime from, DateTime to) async {}

  @override
  Future<void> deleteOwnTrip(String h) async {}
}

// Monday 2026-12-21; Erik is away Tuesday and Wednesday.
final _monday = DateTime(2026, 12, 21);
final _now = DateTime(2026, 12, 21, 9);
const _roster = ['malin', 'erik', 'kid'];
final _erikAway = HouseholdTrip(
  uid: 'erik',
  from: DateTime(2026, 12, 22),
  to: DateTime(2026, 12, 23),
);

WeeklyMenuPlan _week() => WeeklyMenuPlan(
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
  createdAt: DateTime(2026, 12, 1),
  updatedAt: DateTime(2026, 12, 1),
);

void main() {
  late _MockService service;
  late _MockShopping shopping;
  late _Trips repo;
  late WeeklyMenuPlanViewModel vm;
  MenuWeekOverlay? overlay;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(_FakePlan());
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = _MockService();
    shopping = _MockShopping();
    repo = _Trips()..stored = [_erikAway];
    overlay = null;
    final recipes = _MockRecipes();
    when(() => service.weekWrites).thenAnswer((_) => const Stream.empty());
    when(() => service.lateConflicts).thenAnswer((_) => const Stream.empty());
    when(() => service.overflowTrayOwnerId).thenReturn('h1');
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenReturn(null);
    when(() => recipes.recipes).thenReturn(const []);
    when(() => service.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: _week(), readFailed: false),
    );
    when(
      () => shopping.sourceForWeek(
        any(),
        ownWeek: any(named: 'ownWeek'),
        overlay: any(named: 'overlay'),
      ),
    ).thenAnswer((inv) async {
      overlay = inv.namedArguments[#overlay] as MenuWeekOverlay?;
      return MenuShoppingSource(
        week: _monday,
        placements: const [],
        recipeCount: 0,
      );
    });
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: shopping,
      readDislikes: () async => const {},
      householdTrips: HouseholdTripService(
        repository: repo,
        currentUserId: () => 'malin',
      ),
      tripRoster: () async => _roster,
    );
  });

  tearDown(() => vm.dispose());

  void run(String name, Future<void> Function() body) =>
      test(name, () => withClock(Clock.fixed(_now), body));

  run('the cart reads the trips once and lays the traveller away on the '
      'household week', () async {
    await vm.loadWeek(_monday);
    expect(repo.reads, 0, reason: 'opening the week reads no trips (A1)');

    await vm.shoppingSource();

    expect(repo.reads, 1);
    verify(
      () => shopping.sourceForWeek(
        _monday,
        ownWeek: false,
        overlay: any(named: 'overlay'),
      ),
    ).called(1);
    final laid = overlay!(_week());
    for (final slot in kPresenceSlots) {
      expect(laid.presentMemberIdsFor(DayOfWeek.tue, slot), ['malin', 'kid']);
      expect(laid.presentMemberIdsFor(DayOfWeek.wed, slot), ['malin', 'kid']);
    }
    expect(laid.presentMemberIdsFor(DayOfWeek.thu, MealSlot.middag), isNull);
    expect(laid.servingsFor(DayOfWeek.tue, MealSlot.middag, fallback: 4), 2);
  });

  run('a failed trip read lays nothing over the week', () async {
    repo.fails = true;
    await vm.loadWeek(_monday);

    await vm.shoppingSource();

    expect(repo.reads, 1);
    final stored = _week();
    final laid = overlay!(stored);
    expect(laid.presenceBySlot, isEmpty);
    expect(laid.awayBySlot, isEmpty);
    expect(laid.servingsFor(DayOfWeek.tue, MealSlot.middag, fallback: 4), 4);
  });

  run('the week the view model keeps stays the stored one', () async {
    await vm.loadWeek(_monday);

    await vm.shoppingSource();
    overlay!(vm.plan!);

    expect(vm.plan!.presenceBySlot, isEmpty);
    expect(vm.plan!.awayBySlot, isEmpty);
    verifyNever(
      () => service.saveRevision(any(), previous: any(named: 'previous')),
    );
  });
}
