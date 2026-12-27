/// BUT-2523 on the real MenuViewModel and MenuGenerator: a dish the generator
/// drew can be explained from that run's signals, a dish it did not draw
/// cannot, and clearing the menu forgets both the signals and the unmet-wish
/// count. Only the menu computation and the recipe library are faked.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/thrift_wish.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/menu/menu_pick_reasons.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/shared_fresh_foods.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:butlery/services/ingredient_match_service.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _FakeMenuService extends Fake implements MenuService {
  Map<String, List<Recipe>> next = const {};
  @override
  int? lastSoftFallbackCount = 0;
  @override
  Set<String>? lastRuleDishIds = const {};
  int softFallbacks = 0;
  @override
  NoveltyWish? lastNovelty = NoveltyWish.none;
  NoveltyWish wish = NoveltyWish.none;
  @override
  ThriftWish? lastThrift = ThriftWish.none;
  ThriftWish thrift = ThriftWish.none;
  void Function()? onParse;

  @override
  Future<Map<String, List<Recipe>>> generateMenuFromPrompt(
    String input,
    List<Recipe> allRecipes, {
    Set<String> recentlyUsedRecipeIds = const {},
    MenuScoringContext scoringContext = MenuScoringContext.empty,
    MenuWeekScope? scope,
    String? onlyMeal,
  }) async {
    lastSoftFallbackCount = softFallbacks;
    lastNovelty = wish;
    lastThrift = thrift;
    return next;
  }

  @override
  Future<ParsedMenuRequest?> parsePrompt(
    String input, {
    MenuWeekScope? scope,
  }) async {
    onParse?.call();
    return null;
  }
}

class _FakeFoods extends Fake implements IngredientMatchService {
  @override
  Future<Map<String, Map<String, String>>> freshFoodsOf(
    Iterable<Recipe> recipes,
  ) async => {
    for (final r in recipes)
      if (r.id != 'plain') r.id: {'spinach': 'spenat'},
  };

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('not in this test');
}

class _FakeAnalytics extends Fake implements AnalyticsService {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod) return Future<void>.value();
    return super.noSuchMethod(invocation);
  }
}

Recipe _dinner(String id, {double? familyAverage}) {
  final r = RecipeBuilder()
      .withId(id)
      .withTitle(id)
      .withMealType('Middag')
      .build();
  if (familyAverage != null) {
    r.core.familyAverage = familyAverage;
    r.core.familyRatingCount = 3;
  }
  return r;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeMenuService menuService;
  late MockUserService users;
  late MockUnifiedRecipeService recipes;
  late MenuViewModel vm;

  final favourite = _dinner('fav', familyAverage: 4.8);
  final plain = _dinner('plain');
  final other = _dinner('other');

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    menuService = _FakeMenuService();
    recipes = MockFactory.createUnifiedRecipeService()
      ..setRecipeState(
        recipes: [favourite, plain, other],
        currentUserId: 'u1',
        currentUserDisplayName: 'T',
        isInitialized: true,
        isLoading: false,
        error: null,
      );
    users = MockUserService();
    stubOwnPreferences(
      users,
      const UserAllergenPreferences(trackedAllergens: {}, trackedDietary: {}),
    );
    when(() => users.attributionDisplayName).thenReturn('T');
    final analytics = _FakeAnalytics();
    TestServiceLocator.registerMock<UserService>(users);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    TestServiceLocator.registerMock<MenuService>(menuService);
    TestServiceLocator.registerMock<AnalyticsService>(analytics);
    vm = MenuViewModel(
      recipeService: recipes,
      menuService: menuService,
      analyticsService: analytics,
    );
  });

  tearDown(() => vm.dispose());

  Future<void> generate() async {
    menuService.next = {
      'Middag': [favourite, plain],
    };
    await vm.generateMenu('två middagar');
  }

  test('only dishes the generator drew can be explained, with their own '
      'reasons', () async {
    expect(vm.canExplainPick(favourite), isFalse);

    await generate();

    expect(vm.canExplainPick(favourite), isTrue);
    expect(vm.canExplainPick(plain), isTrue);
    expect(vm.canExplainPick(other), isFalse);
    expect(
      vm.pickReasonsFor(favourite),
      contains(MenuPickReason.familyFavourite),
    );
    expect(
      vm.pickReasonsFor(plain),
      isNot(contains(MenuPickReason.familyFavourite)),
    );
  });

  test('the safe-card count follows the dishes on screen and goes with the '
      'menu', () async {
    await generate();
    expect(vm.wishTally, isNull, reason: 'the wish did not ask');

    menuService.wish = const NoveltyWish(safeOnly: true);
    await generate();
    expect(vm.wishTally, const WishTally(met: 0, of: 2));

    favourite.core.cookCount = 1;
    addTearDown(() => favourite.core.cookCount = null);
    expect(vm.wishTally, const WishTally(met: 1, of: 2));
    // BUT-2540: a dish leftovers took the place of is not in the week.
    expect(
      vm.wishTalliesWithout({favourite.id}).safe,
      const WishTally(met: 0, of: 1),
    );

    vm.clearMenu();
    expect(vm.wishTally, isNull);
  });

  test('a cancelled run gives the earlier suggestion its own count and '
      'reasons back', () async {
    await generate();
    expect(vm.wishTally, isNull);

    menuService.wish = const NoveltyWish(safeOnly: true);
    menuService.next = {
      'Middag': [other],
    };
    // The dishes are drawn; the wish is read once more before they show.
    var reads = 0;
    menuService.onParse = () {
      if (++reads == 2) vm.cancelGeneration();
    };
    await vm.generateMenu('säkra kort');

    expect(reads, 2);
    expect(vm.menu['Middag'], [favourite, plain]);
    expect(vm.wishTally, isNull);
    expect(vm.canExplainPick(favourite), isTrue);
    expect(vm.canExplainPick(other), isFalse);
  });

  test(
    'the cheap-dish count follows the wish and goes with the menu',
    () async {
      menuService.thrift = const ThriftWish(wholeWeek: true);
      await generate();
      expect(vm.cheapTally, const WishTally(met: 0, of: 2));
      expect(vm.wishTallies, (safe: null, cheap: vm.cheapTally));
      vm.clearMenu();
      expect(vm.cheapTally, isNull);
    },
  );

  test('a shared fresh food names the dish it is shared with, until that dish '
      'is gone', () async {
    Recipe dish(String id, String row) => RecipeBuilder()
        .withId(id)
        .withTitle(id)
        .withMealType('Middag')
        .withIngredients([row])
        .build();
    final soup = dish('soup', '200 g färsk spenat');
    final stew = dish('stew', '1 påse färsk spenat');
    TestServiceLocator.registerMock<IngredientMatchService>(_FakeFoods());
    recipes.setRecipeState(
      recipes: [soup, stew, plain],
      currentUserId: 'u1',
      currentUserDisplayName: 'T',
      isInitialized: true,
      isLoading: false,
      error: null,
    );
    menuService.next = {
      'Middag': [soup, stew],
    };
    await vm.generateMenu('två middagar');
    expect(
      vm.sharedFoodOf(soup),
      const SharedFood(food: 'spenat', dishTitle: 'stew'),
    );

    vm.clearMenu();
    expect(vm.sharedFoodOf(soup), isNull);
  });

  test('clearing the menu forgets what the run knew', () async {
    await generate();
    expect(vm.canExplainPick(favourite), isTrue);

    vm.clearMenu();

    expect(vm.canExplainPick(favourite), isFalse);
    expect(vm.pickReasonsFor(favourite), isEmpty);
  });

  test(
    'the unmet soft wish count follows the run and clears with the menu',
    () async {
      menuService.softFallbacks = 2;
      await generate();
      expect(vm.unmetSoftWishCount, 2);

      menuService.softFallbacks = 0;
      await generate();
      expect(vm.unmetSoftWishCount, 0);

      menuService.softFallbacks = 1;
      await generate();
      expect(vm.unmetSoftWishCount, 1);

      vm.loadFromSharedMenu(
        SharedMenu.create(
          sharedByUserId: 'u1',
          sharedByDisplayName: 'Test',
          sharedToUserIds: const ['u2'],
          menuTitle: 'Delad',
          menuSnapshot: {
            'Middag': [plain],
          },
          shareMessage: '',
        ),
      );
      expect(vm.hasMenu, isTrue);
      expect(vm.unmetSoftWishCount, 0);
    },
  );
}
