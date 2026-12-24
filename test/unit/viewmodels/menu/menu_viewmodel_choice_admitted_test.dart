/// BUT-2483 D2 on the real MenuViewModel: the dishes a suggestion took only
/// because a choice frees them belong to the suggestion on screen. They are
/// known after the generation, a cancelled run gives back the earlier
/// suggestion's, a cleared menu has none, and hand placement is offered the
/// menu without them.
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
import '../../services/menu/entry_choice_fixtures.dart';

/// Answers with [next]; [hold] keeps a run open so it can be cancelled.
class _MenuService extends Mock implements MenuService {
  Map<String, List<Recipe>> next = const {};
  Completer<void>? hold;

  @override
  ChoiceAdmitted? lastChoiceAdmitted;

  @override
  Future<Map<String, List<Recipe>>> generateMenuFromPrompt(
    String input,
    List<Recipe> allRecipes, {
    Set<String> recentlyUsedRecipeIds = const {},
    MenuScoringContext scoringContext = MenuScoringContext.empty,
    MenuWeekScope? scope,
    String? onlyMeal,
  }) async {
    final answer = next;
    final gate = hold;
    if (gate != null) await gate.future;
    return answer;
  }

  @override
  Future<ParsedMenuRequest?> parsePrompt(
    String input, {
    MenuWeekScope? scope,
  }) async => null;
}

/// [held] keeps a run waiting after its menu is on screen.
class _Analytics extends Fake implements AnalyticsService {
  Completer<void>? held;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #logMenuGenerated && held != null) {
      return held!.future;
    }
    if (invocation.isMethod) return Future<void>.value();
    return super.noSuchMethod(invocation);
  }
}

const _week = MenuWeekScope(dinnerDays: {1, 2, 3, 4, 5}, fromWeekday: 1);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MenuService menuService;
  late MockUnifiedRecipeService recipes;
  late _Analytics analytics;
  late MenuViewModel vm;

  // Untagged: unknown, which the household's default lets through.
  final soup = RecipeBuilder()
      .withId('soup')
      .withTitle('soup')
      .withMealType('Middag')
      .build();
  final kaka = butterOrMargarine();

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
    menuService = _MenuService();
    recipes = MockFactory.createUnifiedRecipeService()
      ..setRecipeState(
        recipes: [soup, kaka],
        currentUserId: 'u1',
        currentUserDisplayName: 'T',
        isInitialized: true,
        isLoading: false,
        error: null,
      );
    final users = MockUserService();
    stubOwnPreferences(
      users,
      const UserAllergenPreferences(
        trackedAllergens: {'mjölk'},
        trackedDietary: {},
      ),
      useHouseholdAllergens: false,
    );
    when(() => users.attributionDisplayName).thenReturn('T');
    analytics = _Analytics();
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

  Future<void> generate(
    List<Recipe> dinners, {
    bool admitByChoice = true,
  }) async {
    menuService.next = {'Middag': dinners};
    expect(
      await vm.generateMenu(
        '2 middagar',
        scope: _week,
        admitByChoice: admitByChoice,
      ),
      MenuGenerationEnd.completed,
    );
  }

  test('a generated menu names the dish taken by choice, and hand placement '
      'is offered the menu without it', () async {
    await generate([soup, kaka]);

    expect(vm.choiceAdmitted!.recipeIds, {'kaka'});
    expect(vm.menuWithoutChoiceAdmitted['Middag']!.map((r) => r.id), [
      'soup',
    ]);
    expect(vm.menu['Middag']!.map((r) => r.id), ['soup', 'kaka']);
  });

  test('a cancelled run gives back the dishes of the suggestion that stays '
      'on screen', () async {
    await generate([soup, kaka]);
    // The next run has no such dish, and is cancelled once its own menu is
    // already on screen.
    recipes.setRecipeState(
      recipes: [soup],
      currentUserId: 'u1',
      currentUserDisplayName: 'T',
      isInitialized: true,
      isLoading: false,
      error: null,
    );
    menuService.next = {
      'Middag': [soup],
    };
    analytics.held = Completer<void>();
    final run = vm.generateMenu('1 middag', scope: _week, admitByChoice: true);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(
      vm.choiceAdmitted!.recipeIds,
      isEmpty,
      reason: 'premise: the new run got as far as its own menu',
    );

    vm.cancelGeneration();
    analytics.held!.complete();
    await run;

    expect(vm.menu['Middag']!.map((r) => r.id), ['soup', 'kaka']);
    expect(vm.choiceAdmitted!.recipeIds, {'kaka'});
  });

  test('a week that cannot save a choice gets a menu with none', () async {
    await generate([soup], admitByChoice: false);
    expect(vm.choiceAdmitted, isNull);
  });

  test('a cleared menu has none', () async {
    await generate([soup, kaka]);
    vm.clearMenu();
    expect(vm.choiceAdmitted, isNull);
  });
}
