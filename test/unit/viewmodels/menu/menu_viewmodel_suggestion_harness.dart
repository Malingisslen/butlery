/// The real MenuViewModel over a stubbed MenuService, for the suites about
/// what a suggestion on screen is made of.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/analytics/trackers/trackers.dart';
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

const suggestionWeek = MenuWeekScope(
  dinnerDays: {1, 2, 3, 4, 5},
  fromWeekday: 1,
);

List<String> menuIds(Map<String, List<Recipe>> menu) => [
  for (final dishes in menu.values)
    for (final r in dishes) r.id,
];

/// Answers with [next]; [hold] keeps a run open so it can be cancelled.
class SuggestionMenuService extends Mock implements MenuService {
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
  }) async => parsed;

  /// Null reads no wish, so no dish is tried with a swap.
  ParsedMenuRequest? parsed;
}

class _Tracker extends Fake implements MenuEventsTracker {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #logFirstMealPlanIfMilestone
      ? Future<bool>.value(false)
      : Future<void>.value();
}

/// [held] keeps a run waiting after its menu is on screen.
class SuggestionAnalytics extends Fake implements AnalyticsService {
  Completer<void>? held;

  @override
  MenuEventsTracker get menu => _Tracker();

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #logMenuGenerated && held != null) {
      return held!.future;
    }
    if (invocation.isMethod) return Future<void>.value();
    return super.noSuchMethod(invocation);
  }
}

/// One person who tracks milk, with [soup] and [extra] in the library.
class SuggestionRig {
  SuggestionRig(this.extra) {
    SharedPreferences.setMockInitialValues({});
    setLibrary([soup, extra]);
    stubTracked({'mjölk'});
    when(() => users.attributionDisplayName).thenReturn('T');
    TestServiceLocator.registerMock<UserService>(users);
    TestServiceLocator.registerMock<UnifiedRecipeService>(recipes);
    TestServiceLocator.registerMock<MenuService>(menuService);
    TestServiceLocator.registerMock<AnalyticsService>(analytics);
    vm = newViewModel();
  }

  final Recipe extra;

  // Untagged: unknown, which the household's default lets through.
  final soup = RecipeBuilder()
      .withId('soup')
      .withTitle('soup')
      .withMealType('Middag')
      .build();

  final menuService = SuggestionMenuService();
  final recipes = MockFactory.createUnifiedRecipeService();
  final users = MockUserService();
  final analytics = SuggestionAnalytics();
  late final MenuViewModel vm;

  MenuViewModel newViewModel({
    String? draftOwner,
    Future<UserAllergenPreferences> Function()? householdAllergens,
  }) => MenuViewModel(
    householdAllergens: householdAllergens,
    recipeService: recipes,
    menuService: menuService,
    analyticsService: analytics,
    draftOwnerId: draftOwner == null ? null : () => draftOwner,
  );

  void setLibrary(List<Recipe> all) => recipes.setRecipeState(
    recipes: all,
    currentUserId: 'u1',
    currentUserDisplayName: 'T',
    isInitialized: true,
    isLoading: false,
    error: null,
  );

  void stubTracked(Set<String> allergens) => stubOwnPreferences(
    users,
    UserAllergenPreferences(
      trackedAllergens: allergens,
      trackedDietary: const {},
    ),
    useHouseholdAllergens: false,
  );

  Future<void> generate(
    List<Recipe> dinners, {
    WeekAdmission? admission = const WeekAdmission(),
    MenuViewModel? on,
    String prompt = '2 middagar',
  }) async {
    menuService.next = {'Middag': dinners};
    expect(
      await (on ?? vm).generateMenu(
        prompt,
        scope: suggestionWeek,
        admission: () async => admission,
      ),
      MenuGenerationEnd.completed,
    );
  }
}
