/// BUT-2628: the week's wish reaches the swap and the wished dishes through the
/// production wiring, not only through an injected one.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/household_dish_wish_repository.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/week_wish_store.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/helpers/own_preferences_stub.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/week_wish_fixtures.dart';

const _uid = 'test_user';

class _MenuService extends Mock implements MenuService {}

class _WishRepo extends Mock implements HouseholdDishWishRepository {}

class _Household extends Mock implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;
}

class _Plans extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _Pantry extends Mock implements PantryService {}

class _Permissions extends Mock implements PermissionService {}

class _Analytics extends Fake implements AnalyticsService {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod) return Future<void>.value();
    return super.noSuchMethod(invocation);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MenuService menuService;
  late MockUnifiedRecipeService recipes;
  late MockUserService users;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(MenuScoringContext.empty);
    registerFallbackValue(<Recipe>[]);
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    prod.ServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    menuService = _MenuService();
    when(
      () => menuService.loadLexicon(),
    ).thenAnswer((_) => const CodeLexiconProvider().load());
    when(
      () => menuService.parsePrompt(any(), scope: any(named: 'scope')),
    ).thenAnswer((_) async => null);
    users = MockUserService();
    stubOwnPreferences(
      users,
      UserAllergenPreferences.none,
      uid: _uid,
      useHouseholdAllergens: false,
    );
    when(() => users.attributionDisplayName).thenReturn('T');
    recipes = MockFactory.createUnifiedRecipeService();
    TestServiceLocator.registerMock<UserService>(users);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    TestServiceLocator.registerMock<MenuService>(menuService);
    TestServiceLocator.registerMock<AnalyticsService>(_Analytics());
  });

  void library(List<Recipe> all) => recipes.setRecipeState(
    recipes: all,
    currentUserId: _uid,
    currentUserDisplayName: 'T',
    isInitialized: true,
    isLoading: false,
    error: null,
  );

  test('MenuViewModel\'s swap follows the prompt the menu was made from: '
      '"utan nötter" never swaps in the cashew wok', () async {
    final first = safeVeg('first');
    library([first, cashewWok()]);
    when(
      () => menuService.generateMenuFromPrompt(
        any(),
        any(),
        recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
        scoringContext: any(named: 'scoringContext'),
        scope: any(named: 'scope'),
      ),
    ).thenAnswer(
      (_) async => {
        'Middag': [first],
      },
    );
    final vm = MenuViewModel();
    addTearDown(vm.dispose);

    // Premise: with no wish about nuts, the cashew wok is the swap.
    await vm.generateMenu('1 middag');
    expect((await vm.swapRecipe(first, 'Middag')).recipe?.id, 'cashew');

    await vm.generateMenu('1 middag utan nötter');
    final swapped = await vm.swapRecipe(first, 'Middag');

    expect(swapped.recipe, isNull);
    expect(vm.menu['Middag']!.map((r) => r.id), ['first']);
  });

  test('DishWishPlacement.fromLocator leaves a wished dish with nuts out of '
      'a suggestion asked "utan nötter"', () async {
    // The wish service's auth pre-flight.
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: _uid);
    final repo = _WishRepo();
    final household = _Household();
    when(() => household.hasHousehold).thenReturn(true);
    library([cashewWok(), safeVeg()]);
    HouseholdDishWish wish(String id) => HouseholdDishWish(
      id: HouseholdDishWish.idFor(_uid, id),
      recipeId: id,
      recipeOwnerId: _uid,
      recipeTitle: id,
      proposedBy: _uid,
      votedInBy: const [_uid],
      createdAt: clock.now(),
    );
    when(
      () => repo.list('h1'),
    ).thenAnswer((_) async => [wish('cashew'), wish('safe')]);
    when(
      () => repo.dishesInSavedWeeksFrom(any(), any()),
    ).thenAnswer((_) async => const []);
    stubOwnPreferences(users, UserAllergenPreferences.none, uid: _uid);
    when(() => household.aggregateAllergenPreferences()).thenAnswer(
      (_) async => const HouseholdAllergenAggregate.complete(
        UserAllergenPreferences.none,
      ),
    );
    TestServiceLocator.registerMock<HouseholdService>(household);
    TestServiceLocator.registerMock<HouseholdWeekScope>(
      HouseholdWeekScope(enabled: () => true, resolve: (_) async => 'h1'),
    );
    TestServiceLocator.registerMock<HouseholdDishWishService>(
      HouseholdDishWishService(repository: repo),
    );

    Future<Iterable<String>> placedFor(String prompt) async {
      final placed =
          await DishWishPlacement.fromLocator(
            users: users,
            menuService: menuService,
            recipeService: recipes,
            prompt: prompt,
            scope: const MenuWeekScope(
              dinnerDays: {1, 2, 3},
              fromWeekday: 1,
            ),
            ownWeek: true,
          ).place({
            'Middag': [safeVeg('g1'), safeVeg('g2'), safeVeg('g3')],
          });
      return placed.result.placed.map((w) => w.recipeId);
    }

    // Premise: the wiring reaches the placement and both dishes pass.
    expect(await placedFor('3 middagar'), ['cashew', 'safe']);
    expect(await placedFor('3 middagar utan nötter'), ['safe']);
  });

  test('HemViewModel.fromServices offers no swap to the cashew wok in a week '
      'wished "utan nötter"', () async {
    final now = clock.now();
    final plan = WeeklyMenuPlan.empty(userId: _uid, date: now).copyWith(
      entries: [
        WeeklyMenuPlanEntry.create(
          day: DayOfWeek.fromDateTime(now),
          slot: MealSlot.middag,
          recipeId: 'cur',
          recipeTitle: 'Nu',
        ),
      ],
    );
    library([wishRecipe('cur'), cashewWok()]);
    final plans = _Plans();
    when(() => plans.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
    );
    final pantry = _Pantry();
    when(() => pantry.getAll(any())).thenAnswer((_) async => const []);
    final permissions = _Permissions();
    when(() => permissions.currentUserId).thenReturn(_uid);
    TestServiceLocator.registerMock<WeeklyMenuPlanService>(plans);
    TestServiceLocator.registerMock<PantryService>(pantry);
    TestServiceLocator.registerMock<PermissionService>(permissions);
    TestServiceLocator.registerMock<WeekWishes>(
      WeekWishes(
        currentUserId: () => _uid,
        loadLexicon: () => const CodeLexiconProvider().load(),
      ),
    );

    Future<bool> offersSwap(List<String> wishes) async {
      await const WeekWishStore().write(
        _uid,
        plan.weekStartDate,
        wishes,
        now: now,
      );
      final vm = HemViewModel.fromServices();
      addTearDown(vm.dispose);
      await vm.load();
      return vm.canSwapDish;
    }

    // Premise: without a wish the wok is what the dish can be swapped to.
    expect(await offersSwap(const []), isTrue);
    expect(await offersSwap(const ['utan nötter']), isFalse);
  });
}
