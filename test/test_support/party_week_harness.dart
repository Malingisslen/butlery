/// A real week view model over one stored week, for the party tests
/// (BUT-2546). The unit locator has to be set up first.
library;

import 'dart:async';

import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/fresh_week_reader.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../infrastructure/di/test_service_locator.dart';
import '../infrastructure/mocks/production_mocks.dart';
import 'own_recipes_only.dart';
import 'party_fixtures.dart';
import 'week_wish_fixtures.dart';

class _MockRepo extends Mock
    implements WeeklyMenuPlanRepository, FreshWeekReader {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {
  _MockRecipes(this._keptCopies);

  final Map<String, Recipe> _keptCopies;

  @override
  Recipe? libraryRecipeById(String id) =>
      super.libraryRecipeById(id) ?? _keptCopies[id];
}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakeWeeklyMenuPlan extends Fake implements WeeklyMenuPlan {}

final partyRecipes = <String, Recipe>{
  for (final r in [
    nutDish,
    unknownDish,
    safeDish,
    wishRecipe('soup', title: 'Soppa'),
    wishRecipe('cake', title: 'Kaka', mealType: 'Dessert'),
    wishRecipe('roast', title: 'Stek'),
  ])
    r.id: r,
};

/// Tracks nothing and lets unknown dishes through, so only the guests' needs
/// decide.
const partyHousehold = UserAllergenPreferences(
  trackedAllergens: {},
  trackedDietary: {},
  includeUnknownInMenu: true,
);

class PartyWeek {
  /// [safePool] is what "Jag placerar själv" may put in the tray.
  PartyWeek(WeeklyMenuPlan first, {Future<List<Recipe>> Function()? safePool})
    : stored = first {
    final userService = _MockUserService();
    when(() => userService.currentUserProfile).thenReturn(
      UserProfile(
        uid: 'u',
        displayName: 'Test',
        email: 't@example.com',
        joinedAt: DateTime(2026),
        lastActiveAt: DateTime(2026),
      ),
    );
    registerFallbackValue(_FakeWeeklyMenuPlan());
    final repo = _MockRepo();
    when(() => repo.save(any())).thenAnswer((inv) async {
      saves++;
      stored = inv.positionalArguments.first as WeeklyMenuPlan;
      await serverAnswer?.future;
    });
    when(
      () => repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer(
      (inv) async => earlier[inv.namedArguments[#weekStart]] ?? stored,
    );
    when(
      () => repo.fetchFreshWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
        copyOnly: any(named: 'copyOnly'),
      ),
    ).thenAnswer((inv) async {
      final monday = inv.namedArguments[#weekStart] as DateTime;
      serverReads.add(monday);
      return (
        week: monday == stored.weekStartDate
            ? stored
            : earlier[monday] ??
                  // As WeekPlanRouter answers for a week nobody has planned.
                  switch (stored.householdId) {
                    final id? => WeeklyMenuPlan.emptyHousehold(
                      householdId: id,
                      date: monday,
                    ),
                    null => null,
                  },
        fromServer: online,
      );
    });
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    service = WeeklyMenuPlanService(repository: repo, userService: userService);
    final recipes = _MockRecipes(keptCopies);
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.recipes).thenReturn([...partyRecipes.values]);
    when(() => recipes.getRecipeById(any())).thenAnswer(
      (inv) {
        final id = inv.positionalArguments.single;
        return partyRecipes[id] ??
            keptCopies.values.where((copy) => copy.id == id).firstOrNull;
      },
    );
    when(
      () => recipes.fetchFriendRecipe(
        ownerId: any(named: 'ownerId'),
        recipeId: any(named: 'recipeId'),
      ),
    ).thenAnswer((inv) async => membersRecipes[inv.namedArguments[#recipeId]]);
    _newViewModel = () => WeeklyMenuPlanViewModel(
      service: service,
      revisions: service.revisions,
      recipeService: recipes,
      shoppingListGenerator: _MockShopping(),
      readDislikes: () async => const {},
      allergenScope: (_) async {
        await scopeAnswer?.future;
        return MealAllergenScope(household: household);
      },
      allergenScopeOn: () => perMeal,
      safePool: safePool,
    );
    vm = _newViewModel();
  }

  late final WeeklyMenuPlanViewModel Function() _newViewModel;

  /// Another screen's view model on the same service, as the DI factory gives
  /// each screen its own. The caller disposes it.
  WeeklyMenuPlanViewModel anotherScreen() => _newViewModel();

  /// Whether allergies per meal are on (BUT-2362).
  bool perMeal = false;

  /// What the household avoids, and a hold on the read of it.
  UserAllergenPreferences household = partyHousehold;
  Completer<void>? scopeAnswer;

  WeeklyMenuPlan stored;
  int saves = 0;

  /// The weeks the server holds beside [stored], by their Monday, and each
  /// week it was asked for.
  final Map<DateTime, WeeklyMenuPlan> earlier = {};
  final List<DateTime> serverReads = [];
  bool online = true;

  /// Recipes of other members that may be read, by id.
  final Map<String, Recipe> membersRecipes = {};

  /// The person's own copies of recipes they were invited to, by the id of the
  /// recipe each was made from. A copy has an id of its own.
  final Map<String, Recipe> keptCopies = {};

  /// Set to hold the server's answer to a save: never completed is a phone
  /// that is offline.
  Completer<void>? serverAnswer;
  late final WeeklyMenuPlanService service;
  late final WeeklyMenuPlanViewModel vm;

  Future<void> load() => vm.loadWeek(partyMonday);

  Future<void> dispose() async {
    vm.dispose();
    await service.onDispose();
  }
}
