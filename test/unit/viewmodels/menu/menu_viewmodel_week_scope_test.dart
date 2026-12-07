/// BUT-2530 on the real MenuViewModel: the week scope a generation ran with
/// reaches the generator, and the placement reads the prompt again with that
/// same scope, so the count it was cut to and the days it may fill agree.
/// The scope belongs to the suggestion on screen: a cancelled run gives the
/// earlier one's back, and a loaded menu has none.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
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

/// Records the scope of every call. A parse answers as the real service
/// would cut the wish: one middag per open day of the scope, else seven.
class _ScopedMenuService extends Mock implements MenuService {
  Map<String, List<Recipe>> next = const {};
  Completer<void>? hold;
  final List<MenuWeekScope?> generatedWith = [];
  final List<MenuWeekScope?> parsedWith = [];
  bool pickFirstOfPool = false;

  @override
  Future<Map<String, List<Recipe>>> generateMenuFromPrompt(
    String input,
    List<Recipe> allRecipes, {
    Set<String> recentlyUsedRecipeIds = const {},
    MenuScoringContext scoringContext = MenuScoringContext.empty,
    MenuWeekScope? scope,
  }) async {
    generatedWith.add(scope);
    final answer = pickFirstOfPool
        ? {
            'Middag': [allRecipes.first],
          }
        : next;
    final gate = hold;
    if (gate != null) await gate.future;
    return answer;
  }

  @override
  Future<ParsedMenuRequest?> parsePrompt(
    String input, {
    MenuWeekScope? scope,
  }) async {
    parsedWith.add(scope);
    return ParsedMenuRequest(
      slotRequests: [
        SlotRequest(
          mealType: 'middag',
          subRequests: [
            RecipeConstraint(count: scope?.dinnerDays.length ?? 7),
          ],
        ),
      ],
      globalAllergenAvoid: const {},
      globalDietaryRequire: const {},
      dayPins: const [],
      dinnerDays: scope?.dinnerDays,
      trace: const ExtractionTrace(),
      rawPrompt: input,
    );
  }
}

class _Analytics extends Fake implements AnalyticsService {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod) return Future<void>.value();
    return super.noSuchMethod(invocation);
  }
}

Recipe _dinner(String id) =>
    RecipeBuilder().withId(id).withTitle(id).withMealType('Middag').build();

const _fill = MenuWeekScope(
  dinnerDays: {4, 6, 7},
  fromWeekday: 4,
  excludeRecipeIds: {'cooked'},
);
const _later = MenuWeekScope(dinnerDays: {1, 2, 3, 4, 5}, fromWeekday: 1);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _ScopedMenuService menuService;
  late MockUnifiedRecipeService recipes;
  late MockUserService users;
  late MenuViewModel vm;

  final soup = _dinner('soup');
  final stew = _dinner('stew');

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
    menuService = _ScopedMenuService();
    recipes = MockFactory.createUnifiedRecipeService()
      ..setRecipeState(
        recipes: [soup, stew],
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
    final analytics = _Analytics();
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

  Future<void> generate(MenuWeekScope? scope, List<Recipe> dinners) async {
    menuService.next = {'Middag': dinners};
    expect(
      await vm.generateMenu('3 middagar', scope: scope),
      MenuGenerationEnd.completed,
    );
  }

  test('the generator and the placement both read the wish with the '
      'scope', () async {
    await generate(_fill, [soup, stew]);

    expect(menuService.generatedWith, [_fill]);
    final parsed = await vm.parsedRequestForLastPrompt();
    expect(menuService.parsedWith.last, same(_fill));
    expect(parsed!.dinnerDays, {4, 6, 7});
  });

  test('a short recipe list against the scoped count is a partial '
      'outcome', () async {
    await generate(_fill, [soup, stew]);

    final partial = vm.partialOutcome;
    expect(partial, isNotNull);
    expect(partial!.found, 2);
    expect(partial.requested, 3);
  });

  test('a generation without a scope reads the wish without one', () async {
    await generate(_fill, [soup]);
    await generate(null, [soup]);

    await vm.parsedRequestForLastPrompt();
    expect(menuService.generatedWith.last, isNull);
    expect(menuService.parsedWith.last, isNull);
  });

  test('a cancelled run gives back the scope of the suggestion that stays '
      'on screen', () async {
    await generate(_fill, [soup]);
    menuService
      ..next = {
        'Middag': [stew],
      }
      ..hold = Completer<void>();
    final run = vm.generateMenu('5 middagar', scope: _later);
    await Future<void>.delayed(const Duration(milliseconds: 400));

    vm.cancelGeneration();
    expect(await run, MenuGenerationEnd.cancelled);

    await vm.parsedRequestForLastPrompt();
    expect(menuService.parsedWith.last, same(_fill));
    menuService.hold!.complete();
  });

  group('re-roll and swap keep the own dishes of the week out', () {
    final cooked = _dinner('cooked');

    void stockRecipes(List<Recipe> all) => recipes.setRecipeState(
      recipes: all,
      currentUserId: 'u1',
      currentUserDisplayName: 'T',
      isInitialized: true,
      isLoading: false,
      error: null,
    );

    Future<String?> reroll() async {
      menuService.pickFirstOfPool = true;
      await vm.regenerateSection('Middag');
      return vm.menu['Middag']?.single.id;
    }

    test(
      'a scoped re-roll never draws a dish the week already holds',
      () async {
        stockRecipes([cooked, soup, stew]);
        await generate(_fill, [soup]);

        expect(await reroll(), isNot('cooked'));
      },
    );

    test('a re-roll without a scope still draws from the whole pool', () async {
      stockRecipes([cooked, soup, stew]);
      await generate(null, [soup]);

      expect(await reroll(), 'cooked');
    });

    test('a scoped swap never returns a dish the week already holds', () async {
      stockRecipes([soup, cooked, stew]);
      await generate(_fill, [soup]);

      for (var i = 0; i < 8; i++) {
        final result = await vm.swapRecipe(vm.menu['Middag']!.single, 'Middag');
        expect(result.recipe?.id, 'stew');
        await generate(_fill, [soup]);
      }
    });

    test('a scoped swap with only the held dish left is exhausted', () async {
      stockRecipes([soup, cooked]);
      await generate(_fill, [soup]);

      final result = await vm.swapRecipe(soup, 'Middag');

      expect(result.recipe, isNull);
      expect(result.exhaustedMessage, isNotNull);
      expect(vm.menu['Middag']!.single.id, 'soup');
    });

    test('a swap without a scope may return that dish', () async {
      stockRecipes([soup, cooked]);
      await generate(null, [soup]);

      final result = await vm.swapRecipe(soup, 'Middag');

      expect(result.recipe?.id, 'cooked');
    });
  });

  test('a loaded shared menu has no scope', () async {
    await generate(_fill, [soup]);

    vm.loadFromSharedMenu(
      SharedMenu.create(
        sharedByUserId: 'f',
        sharedByDisplayName: 'F',
        sharedToUserIds: const ['u1'],
        menuTitle: 'Fredag',
        menuSnapshot: {
          'Middag': [stew],
        },
        shareMessage: '',
      ),
    );

    await vm.parsedRequestForLastPrompt();
    expect(menuService.parsedWith.last, isNull);
  });
}
