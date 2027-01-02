/// BUT-2561 del 3b on the real MenuViewModel: the pool a person picks a dish
/// from includes the household's shared recipes that pass the whole household,
/// and not the ones that do not.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/services/analytics/trackers/menu_events_tracker.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/unified/operations/social_menu_operations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/firestore_singleton.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/invited_recipes.dart';

const _prefs = UserAllergenPreferences(
  trackedAllergens: {'gluten'},
  trackedDietary: {},
);

Recipe _dish(String id, TriState gluten) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'Middag');
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: {'gluten': gluten},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

class _FakePool extends Fake implements HouseholdRecipePoolService {
  _FakePool(this.recipes);
  final List<Recipe> recipes;

  @override
  Future<List<Recipe>> sharedRecipesFor(String userId) async => recipes;

  @override
  bool handedOut(Recipe recipe) => recipes.any((r) => r.id == recipe.id);
}

class _FakeHousehold extends Fake implements HouseholdService {
  @override
  Future<bool?> checkHousehold() async => hasHousehold;

  @override
  bool get hasHousehold => true;

  @override
  Future<HouseholdAllergenAggregate> aggregateAllergenPreferences() async =>
      HouseholdAllergenAggregate.complete(_prefs);
}

class _MockMenuService extends Mock implements MenuService {}

class _Analytics extends Fake implements AnalyticsService {
  final MockMenuEventsTracker _menuTracker = MockMenuEventsTracker();

  @override
  MenuEventsTracker get menu => _menuTracker;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod) return Future<void>.value();
    return super.noSuchMethod(invocation);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MenuViewModel vm;
  late _MockMenuService menuService;
  late MockUnifiedRecipeService recipes;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
    registerFallbackValue(MenuScoringContext.empty);
    registerFallbackValue(const <String>{});
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    recipes = MockFactory.createUnifiedRecipeService()
      ..setRecipeState(
        recipes: [_dish('own-1', TriState.free)],
        currentUserId: 'u1',
        currentUserDisplayName: 'T',
        isInitialized: true,
        isLoading: false,
        error: null,
      );
    final users = MockUserService();
    stubOwnPreferences(users, _prefs);
    when(() => users.attributionDisplayName).thenReturn('T');
    final analytics = _Analytics();
    menuService = _MockMenuService();
    TestServiceLocator.registerMock<UserService>(users);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    TestServiceLocator.registerMock<MenuService>(menuService);
    TestServiceLocator.registerMock<AnalyticsService>(analytics);
    TestServiceLocator.registerSingleton<HouseholdService>(_FakeHousehold());
    TestServiceLocator.registerSingleton<HouseholdRecipePoolService>(
      _FakePool([
        _dish('anna-1', TriState.free),
        _dish('anna-bad', TriState.contains),
      ]),
    );
    vm = MenuViewModel(
      recipeService: recipes,
      menuService: menuService,
      analyticsService: analytics,
    );
  });

  tearDown(() async {
    vm.dispose();
    await TestServiceLocator.reset();
    await TestServiceLocator.initialize();
  });

  test('the pick-from pool holds the admitted shared dish and not the unsafe '
      'one', () async {
    final pool = await vm.getAvailableRecipesAsync();

    expect(pool.map((r) => r.id), ['own-1', 'anna-1']);
  });

  test('the pool holds a recipe the person is invited to only when the week '
      'is their own (BUT-2660)', () async {
    recipes.setLibraryRecipes([
      _dish('own-1', TriState.free),
      invitedRecipe(
        'annas-lasagne',
        allergens: const {'gluten': TriState.free},
      ),
    ]);
    for (final (household, holdsIt) in [(null, true), ('hh1', false)]) {
      TestServiceLocator.registerSingleton<HouseholdWeekScope>(
        HouseholdWeekScope(
          enabled: () => true,
          resolve: (_) async => household,
        ),
      );
      final pool = await vm.getAvailableRecipesAsync();
      expect(pool.any((r) => r.id == 'annas-lasagne'), holdsIt);
    }
  });

  test(
    'saving and sharing a menu leaves out the household pool\'s dish and '
    'a recipe the person is only invited to, and keeps a dish that is not in '
    'the person\'s library (a friend\'s)',
    () async {
      final own = _dish('own-1', TriState.free);
      final shared = _dish('anna-1', TriState.free);
      final friends = _dish('friend-1', TriState.free);
      when(
        () => menuService.generateMenuFromPrompt(
          any(),
          any(),
          recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
          scoringContext: any(named: 'scoringContext'),
        ),
      ).thenAnswer(
        (_) async => {
          'Middag': [own, shared, friends, invitedRecipe('annas-lasagne')],
          'Lunch': [invitedRecipe('annas-paj')],
        },
      );
      final ops =
          prod.ServiceLocator.get<SocialMenuOperations>()
              as MockSocialMenuOperations;
      when(
        () => ops.shareMenuWithFriends(
          menu: any(named: 'menu'),
          friendUserIds: any(named: 'friendUserIds'),
          message: any(named: 'message'),
          customTitle: any(named: 'customTitle'),
          originalMenuId: any(named: 'originalMenuId'),
        ),
      ).thenAnswer((_) async => true);
      await vm.generateMenu('Valid prompt');
      expect(
        vm.menu['Middag']!.map((r) => r.id),
        containsAll(['own-1', 'anna-1', 'friend-1', 'annas-lasagne']),
        reason: 'premise: the on-screen menu holds the shared dish',
      );

      final saved = await vm.saveMenuWithNameAndComment(
        'Namn',
        '',
        shareWithFriends: true,
        selectedFriendIds: ['f1'],
      );

      expect(saved, isTrue);
      final sent =
          verify(
                () => ops.shareMenuWithFriends(
                  menu: captureAny(named: 'menu'),
                  friendUserIds: ['f1'],
                  message: any(named: 'message'),
                  customTitle: any(named: 'customTitle'),
                  originalMenuId: any(named: 'originalMenuId'),
                ),
              ).captured.single
              as Map<String, List<Recipe>>;
      expect(sent.keys, ['Middag'], reason: 'no heading with no dish');
      expect(sent['Middag']!.map((r) => r.id), ['own-1', 'friend-1']);

      final docs = await FirestoreSingleton.instance.collection('menus').get();
      final stored = SharedMenu.fromFirestore(
        docs.docs.single.data(),
        docs.docs.single.id,
      );
      expect(stored.menuSnapshot.keys, ['Middag']);
      expect(stored.menuSnapshot['Middag']!.map((r) => r.id), [
        'own-1',
        'friend-1',
      ]);
    },
  );

  test('a menu of only recipes the person is invited to is not saved '
      'empty', () async {
    when(
      () => menuService.generateMenuFromPrompt(
        any(),
        any(),
        recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
        scoringContext: any(named: 'scoringContext'),
      ),
    ).thenAnswer(
      (_) async => {
        'Middag': [invitedRecipe('annas-lasagne')],
      },
    );
    await vm.generateMenu('Valid prompt');
    expect(vm.menu['Middag'], hasLength(1), reason: 'premise');

    expect(await vm.saveMenuWithNameAndComment('Namn', ''), isFalse);
    final docs = await FirestoreSingleton.instance.collection('menus').get();
    expect(docs.docs, isEmpty);
  });
}
