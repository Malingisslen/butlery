/// Hushållet del 6b: a dish a wish brought into the household week's
/// suggestion is saved with the wish's proposer and account hearts.
///
/// Placement runs through the real [WeeklyMenuPlanService]; only the
/// repository and the recipe list are faked.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

const _wishes = DishWishPlacementResult(
  householdId: 'hh1',
  placed: [
    HouseholdDishWish(
      id: 'u_wished',
      recipeId: 'wished',
      recipeOwnerId: 'u',
      recipeTitle: 'Önskad',
      proposedBy: 'bob',
      votedInBy: ['bob', 'carol'],
      forProfileIds: ['kid1'],
    ),
  ],
);

void main() {
  // Monday of week 15, 2026: not the current week, so placement starts on
  // Monday whatever day the suite runs.
  final mon = DateTime(2026, 4, 6);
  final wished = RecipeFactory.build(
    id: 'wished',
    title: 'Önskad',
    mealType: 'Middag',
    createdBy: 'u',
  );
  final drawn = RecipeFactory.build(
    id: 'drawn',
    title: 'Dragen',
    mealType: 'Middag',
    createdBy: 'u',
  );

  late _MockRepo repo;
  late WeeklyMenuPlanService service;
  WeeklyMenuPlan? stored;
  late WeeklyMenuPlanViewModel vm;

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(_FakeWeeklyMenuPlan());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    stored = null;
    repo = _MockRepo();
    final userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026, 1, 1),
        lastActiveAt: DateTime(2026, 1, 1),
      ),
    );
    when(() => repo.save(any())).thenAnswer((_) async {});
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer((_) async => stored);
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(repository: repo, userService: userService);
  });

  tearDown(() => service.onDispose());

  Future<WeeklyMenuPlan> applied(DishWishPlacementResult? wishes) async {
    final recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.getRecipeById(any())).thenAnswer(
      (i) => {
        'wished': wished,
        'drawn': drawn,
      }[i.positionalArguments.single],
    );
    vm = WeeklyMenuPlanViewModel(
      service: service,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
    );
    addTearDown(vm.dispose);
    await vm.loadWeek(mon);
    final placed = await vm.applyGeneratedMenu(
      {
        'middag': <Recipe>[wished, drawn],
      },
      now: mon,
      dishWishes: wishes,
    );
    expect(placed, 2, reason: 'premise: both dishes are placed');
    return verify(() => repo.save(captureAny())).captured.last
        as WeeklyMenuPlan;
  }

  WeeklyMenuPlanEntry entryOf(WeeklyMenuPlan week, String recipeId) =>
      week.entries.singleWhere((e) => e.recipeId == recipeId);

  test('the wished dish is saved with the wish\'s proposer and account '
      'hearts; the drawn dish with none', () async {
    stored = WeeklyMenuPlan.emptyHousehold(householdId: 'hh1', date: mon);
    final saved = await applied(_wishes);
    expect(saved.householdId, 'hh1', reason: 'premise');
    expect(entryOf(saved, 'wished').proposedBy, 'bob');
    expect(entryOf(saved, 'wished').votedInBy, ['bob', 'carol']);
    expect(entryOf(saved, 'drawn').proposedBy, isNull);
    expect(entryOf(saved, 'drawn').votedInBy, isEmpty);
  });

  test('wishes read for another household stamp nothing', () async {
    stored = WeeklyMenuPlan.emptyHousehold(householdId: 'hh2', date: mon);
    final saved = await applied(_wishes);
    expect(entryOf(saved, 'wished').proposedBy, isNull);
    expect(entryOf(saved, 'wished').votedInBy, isEmpty);
  });

  test('a person\'s own week is never stamped', () async {
    final saved = await applied(_wishes);
    expect(saved.householdId, isNull, reason: 'premise');
    expect(entryOf(saved, 'wished').proposedBy, isNull);
  });

  test('without wishes the household week is placed as before', () async {
    stored = WeeklyMenuPlan.emptyHousehold(householdId: 'hh1', date: mon);
    final saved = await applied(null);
    expect(entryOf(saved, 'wished').proposedBy, isNull);
  });

  group('what the receipt says (BUT-2541)', () {
    const own = DishWishPlacementResult(
      placedMarks: [(recipeId: 'wished', title: 'Önskad')],
      waitingTitles: ['Linssoppa'],
      unsuitedTitles: ['Pizza'],
      uncheckedTitles: ['Paj'],
    );

    test(
      'an own marked dish counts on the own week, with what waits',
      () async {
        await applied(own);
        expect(vm.dishWishesPlaced, 1);
        expect(vm.dishWishesWaiting, ['Linssoppa']);
        expect(vm.dishWishesUnsuited, ['Pizza']);
        expect(vm.dishWishesUnchecked, ['Paj']);
      },
    );

    test('the next suggestion without wishes says nothing', () async {
      await applied(own);
      await vm.applyGeneratedMenu({
        'middag': <Recipe>[drawn],
      }, now: mon);
      expect(vm.dishWishesPlaced, 0);
      expect(vm.dishWishesWaiting, isEmpty);
      expect(vm.dishWishesUnsuited, isEmpty);
      expect(vm.dishWishesUnchecked, isEmpty);
    });
  });
}
