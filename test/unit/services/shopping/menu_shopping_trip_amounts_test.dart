/// Hushållet del 5b, H-104: a household member's trip, laid over the
/// household week in memory, lowers the shopping amounts of the traveller's
/// lunch and middag the way unticking them in "Vilka äter?" does. Min resa
/// is left alone, the week read is never written back, and the follow of a
/// later save keeps the trips the send laid over the week.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';
import 'package:butlery/viewmodels/menu/trip_overlay.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import 'personal_merge_stub.dart';

class _MockMenuService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockPantryService extends Mock implements PantryService {}

const _userId = 'malin';
const _roster = ['malin', 'erik', 'kid', 'nils'];

// Wednesday 2026-06-10, ISO week 24; Erik is away Tuesday and Wednesday.
final _date = DateTime(2026, 6, 10);
final _monday = IsoWeekUtils.weekStartOf(_date);
const _weekKey = '2026-W24';
final _erikAway = HouseholdTrip(
  uid: 'erik',
  from: DateTime(2026, 6, 9),
  to: DateTime(2026, 6, 10),
);

WeeklyMenuPlan _lays(WeeklyMenuPlan plan) =>
    applyTrips(plan, trips: [_erikAway], rosterIds: _roster);

/// Four portions of 400 g pasta, so a factor reads straight off the grams.
final _pasta = Recipe(
  core: RecipeCore(
    id: 'r1',
    title: 'Pasta',
    description: '',
    ingredients: const ['400 g pasta'],
    structuredIngredients: const [
      RecipeIngredient(amount: 400, unit: 'g', name: 'pasta', raw: '400 g'),
    ],
    instructions: const ['x'],
    mealType: 'Middag',
    portions: 4,
  ),
  type: RecipeType.personal,
);

WeeklyMenuPlanEntry _middag(DayOfWeek day) => WeeklyMenuPlanEntry(
  id: 'e-${day.name}',
  day: day,
  slot: MealSlot.middag,
  recipeId: 'r1',
  recipeTitle: 'Pasta',
);

/// The household week as stored: nobody ticked, nobody away.
WeeklyMenuPlan _householdWeek(List<DayOfWeek> days) => WeeklyMenuPlan(
  id: 'h1_$_weekKey',
  userId: 'h1',
  weekStartDate: _monday,
  entries: [for (final d in days) _middag(d)],
  householdId: 'h1',
  createdAt: DateTime(2026, 6, 1),
  updatedAt: DateTime(2026, 6, 1),
);

WeeklyMenuPlanRead _read(WeeklyMenuPlan plan) =>
    WeeklyMenuPlanRead(plan: plan, readFailed: false);

void main() {
  late _MockMenuService menus;
  late MockUnifiedRecipeService recipes;
  late MockUnifiedShoppingService shopping;
  late MenuShoppingListGenerator generator;
  late List<UnifiedShoppingList> writes;
  int? householdSize;

  setUpAll(() {
    production.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(
      UnifiedShoppingList(name: 'x', ownerId: 'x', ownerDisplayName: 'x'),
    );
    registerPersonalMergeFallbacks();
  });

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    // executeServiceOperation's auth pre-flight: unauthenticated, every
    // source below would be a silent null.
    final auth = MockFactory.createAuthRepository(
      isAuthenticated: true,
      userId: _userId,
    );
    TestServiceLocator.registerMock<AuthRepository>(auth);
    menus = _MockMenuService();
    recipes = MockUnifiedRecipeService()
      ..setRecipeState(recipes: [_pasta], isInitialized: true);
    shopping = MockUnifiedShoppingService();
    final pantry = _MockPantryService();
    when(
      () => pantry.watchAll(any()),
    ).thenAnswer((_) => Stream.value(const <PantryItem>[]));
    writes = [];
    householdSize = null;
    stubPersonalMerge(shopping, writes);
    generator = MenuShoppingListGenerator(
      links: MenuShoppingLinks(
        menuPlans: () => menus,
        recipes: () => recipes,
        auth: () => auth,
        pantry: () => pantry,
        shopping: () => shopping,
        analytics: () => null,
        householdSize: (_) => householdSize,
      ),
    );
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  List<double> factors(MenuShoppingSource source) => [
    for (final p in source.placements) p.factor,
  ];

  test('a trip lowers the amounts of the traveller\'s days on the household '
      'week, and only those', () async {
    when(
      () => menus.readWeek(any()),
    ).thenAnswer(
      (_) async => _read(_householdWeek([DayOfWeek.mon, DayOfWeek.tue])),
    );

    final source = await generator.sourceForWeek(_date, overlay: _lays);

    expect(source, isNotNull, reason: 'the auth pre-flight must pass');
    // Monday: nobody ticked, the recipe's own four portions. Tuesday: the
    // three home without Erik, as an untick of Erik stores.
    expect(factors(source!), [1.0, 0.75]);
    expect(source.scaledMeals, 1);
  });

  test('without the overlay every day is bought for everyone', () async {
    when(
      () => menus.readWeek(any()),
    ).thenAnswer(
      (_) async => _read(_householdWeek([DayOfWeek.mon, DayOfWeek.tue])),
    );

    final source = await generator.sourceForWeek(_date);

    expect(factors(source!), [1.0, 1.0]);
  });

  test('a middag eaten twice is bought for the household and the leftovers '
      'together', () async {
    when(() => menus.readWeek(any())).thenAnswer(
      (_) async => _read(
        _householdWeek([DayOfWeek.mon]).withBox(
          (day: DayOfWeek.tue, slot: MealSlot.middag),
          const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.mon,
            portions: 2,
            dinner: LeftoverDinner.suggested,
          ),
        ),
      ),
    );

    // Four on Monday and two on Tuesday, of a recipe for four.
    householdSize = 4;
    expect(factors((await generator.sourceForWeek(_date))!), [1.5]);

    // Nobody has said how many eat: two each evening, which the recipe holds.
    householdSize = null;
    expect(factors((await generator.sourceForWeek(_date))!), [1.0]);
  });

  test('the overlaid week is never written back, and the week read stays as '
      'it was', () async {
    final stored = _householdWeek([DayOfWeek.tue]);
    when(() => menus.readWeek(any())).thenAnswer((_) async => _read(stored));

    await generator.sourceForWeek(_date, overlay: _lays);

    verify(() => menus.readWeek(_date)).called(1);
    verifyNoMoreInteractions(menus);
    expect(stored.presenceBySlot, isEmpty);
    expect(stored.awayBySlot, isEmpty);
  });

  test('Min resa: the person\'s own week gets no overlay', () async {
    when(() => menus.readOwnWeek(any())).thenAnswer(
      (_) async => _read(_householdWeek([DayOfWeek.mon, DayOfWeek.tue])),
    );
    var laid = 0;

    final source = await generator.sourceForWeek(
      _date,
      ownWeek: true,
      overlay: (plan) {
        laid++;
        return _lays(plan);
      },
    );

    expect(laid, 0);
    expect(factors(source!), [1.0, 1.0]);
  });

  group('the follow of a later save', () {
    // The week's list already holds a row the week plan wrote, so a save
    // of the week syncs it.
    void seedWeekList() {
      final row = WeekListReconciler.stamp([
        UnifiedShoppingItem(id: 'plan-row', name: 'gammal', amount: 1),
      ], ShoppingRowOrigin.plan).single;
      final list = UnifiedShoppingList(
        id: 'week-list',
        name: 'Inköpslista vecka 24',
        ownerId: _userId,
        ownerDisplayName: 'Malin',
        items: [row],
        generatedForWeek: _weekKey,
        menuItemIds: const ['plan-row'],
      );
      shopping.setShoppingState(lists: [list], personalLists: [list]);
    }

    double? pastaGrams() =>
        writes.last.items.where((i) => i.name == 'pasta').single.amount;

    setUp(() {
      when(
        () => menus.readWeek(any()),
      ).thenAnswer((_) async => _read(_householdWeek([DayOfWeek.tue])));
      seedWeekList();
    });

    test('keeps the trips the send laid over the week', () async {
      await generator.sourceForWeek(_date, overlay: _lays);

      final receipt = await generator.syncFollowedWeek(_monday);

      expect(receipt, isNotNull, reason: 'the follow must reach the write');
      expect(pastaGrams(), 300);
    });

    test('buys for everyone when the send laid nothing over it', () async {
      await generator.sourceForWeek(_date);

      await generator.syncFollowedWeek(_monday);

      expect(pastaGrams(), 400);
    });
  });
}
