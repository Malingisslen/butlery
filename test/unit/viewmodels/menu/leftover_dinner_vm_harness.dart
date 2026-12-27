/// The week view model over the real [WeeklyMenuPlanService], with leftover
/// evenings on (BUT-2540). Only the repository, the recipes and the profile
/// are faked. "Now" is Monday morning of the week on screen.
library;

import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/own_recipes_only.dart';

final leftoverMon = DateTime(2026, 4, 6);
final leftoverNow = DateTime(2026, 4, 6, 8);

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

class _MockRecipes extends Mock
    with OwnRecipesOnly
    implements UnifiedRecipeService {}

class _MockShopping extends Mock implements MenuShoppingListGenerator {}

class _FakePlan extends Fake implements WeeklyMenuPlan {}

/// Always draws the first, so a test decides the filler by the library order.
class _FirstRandom extends Fake implements Random {
  @override
  int nextInt(int max) => 0;
}

Recipe dish(
  String id,
  String title, {
  TriState gluten = TriState.free,
  int portions = 4,
  List<String> ingredients = const [],
  Set<String> tags = const {},
}) => Recipe(
  core: RecipeCore(
    id: id,
    title: title,
    description: '',
    ingredients: ingredients,
    instructions: const ['x'],
    mealType: 'Middag',
    portions: portions,
    tagResult: TagResult(
      tags: tags,
      allergenStatus: {'gluten': gluten},
      dietaryStatus: const {},
      coverage: 1,
      generatedAt: DateTime(2026),
      generatorVersion: kTagGeneratorVersion,
    ),
  ),
  type: RecipeType.personal,
);

final stew = dish('stew', 'Linsgryta');
final soup = dish('soup', 'Linssoppa');
final bake = dish('bake', 'Lasagne');
final fish = dish('fish', 'Stekt fisk');
final spare = dish('spare', 'Pizza');
final glutenSpare = dish('wheat', 'Pizza', gluten: TriState.contains);

const avoidsGluten = UserAllergenPreferences(
  trackedAllergens: {'gluten'},
  trackedDietary: {},
);

const avoidsNothing = UserAllergenPreferences.none;

class LeftoverVmHarness {
  final _repo = _MockRepo();
  final saves = <WeeklyMenuPlan>[];
  int wishReads = 0;
  int dislikeReads = 0;

  /// Makes the week's wish unreadable, or slow, for the next edit.
  bool wishFails = false;
  Future<void>? wishHeld;
  final _weeks = <DateTime, WeeklyMenuPlan>{};
  late WeeklyMenuPlanService _service;
  late WeeklyMenuPlanViewModel vm;

  static Future<void> setUpAll() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    // The view model reads the overflow tray without awaiting it; with no
    // store the read throws after a test has ended and fails it.
    SharedPreferences.setMockInitialValues({});
    registerFallbackValue(_FakePlan());
    registerFallbackValue(DateTime(2026));
  }

  static Future<void> tearDownAll() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  }

  /// Builds the view model and loads [stored]; [scope] null is a scope that
  /// never arrives.
  Future<void> open({
    WeeklyMenuPlan? stored,
    List<Recipe>? library,
    bool on = true,
    bool wanted = true,
    Future<MealAllergenScope> Function(WeeklyMenuPlan week)? scopeFor,
    MealAllergenScope? scope,
    bool scopeArrives = true,
    WeekWish wish = WeekWish.none,
    Map<String, Set<String>> disliked = const {},
  }) async {
    _weeks
      ..clear()
      ..addAll({leftoverMon: ?stored});
    wishFails = false;
    wishHeld = null;
    saves.clear();
    wishReads = 0;
    dislikeReads = 0;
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
    when(() => _repo.save(any())).thenAnswer((i) async {
      saves.add(i.positionalArguments.single as WeeklyMenuPlan);
      _weeks[saves.last.weekStartDate] = saves.last;
    });
    when(
      () => _repo.fetchForWeek(
        userId: any(named: 'userId'),
        weekStart: any(named: 'weekStart'),
      ),
    ).thenAnswer(
      (i) async => _weeks[i.namedArguments[#weekStart]],
    );
    (TestServiceLocator.get<AuthRepository>() as FakeAuthRepository)
        .setAuthState(userId: 'u');
    _service = WeeklyMenuPlanService(
      repository: _repo,
      userService: userService,
    );
    final all = library ?? [stew, soup, bake, fish, spare];
    final recipes = _MockRecipes();
    when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
    when(() => recipes.recipes).thenReturn(all);
    when(() => recipes.getRecipeById(any())).thenAnswer(
      (i) => [
        ...all,
        stew,
        soup,
        bake,
        fish,
      ].where((r) => r.id == i.positionalArguments.single).firstOrNull,
    );
    final shopping = _MockShopping();
    when(() => shopping.weekHasList(any())).thenReturn(false);
    vm = WeeklyMenuPlanViewModel(
      service: _service,
      recipeService: recipes,
      shoppingListGenerator: shopping,
      readDislikes: () async {
        dislikeReads++;
        return disliked;
      },
      allergenScope:
          scopeFor ??
          (_) => scopeArrives
              ? Future.value(
                  scope ?? MealAllergenScope(household: avoidsNothing),
                )
              : Completer<MealAllergenScope>().future,
      leftoverDinnersOn: () => on,
      wantsLeftoverDinners: () async => wanted,
      householdSize: (_) => 2,
      weekWish: (_) async {
        wishReads++;
        await wishHeld;
        if (wishFails) throw StateError('unreadable');
        return wish;
      },
      random: _FirstRandom(),
    );
    await at(() => vm.loadWeek(leftoverMon));
    await pumpEventQueue();
  }

  Future<void> close() async {
    vm.dispose();
    await _service.onDispose();
  }

  /// Runs [action] with the clock on Monday morning of the week.
  Future<T> at<T>(Future<T> Function() action, {DateTime? now}) =>
      withClock(Clock.fixed(now ?? leftoverNow), action);

  /// Applies a suggestion of [dishes] as this week's middagar.
  Future<int?> suggest(
    List<Recipe> dishes, {
    ParsedMenuRequest? request,
    DishWishPlacementResult? wishes,
    bool replace = false,
    DateTime? now,
  }) => at(
    () => vm.applyGeneratedMenu(
      {'middag': dishes},
      now: now ?? leftoverNow,
      parsedRequest: request,
      dishWishes: wishes,
      replaceExisting: replace,
    ),
    now: now,
  );

  WeeklyMenuPlanEntry entryOn(DayOfWeek day) =>
      vm.plan!.entryAt(day, MealSlot.middag)!;

  Lunchbox? eveningOn(DayOfWeek day) => vm.plan!.leftoverEvenings[day];

  String? recipeOn(DayOfWeek day) =>
      vm.plan!.entryAt(day, MealSlot.middag)?.recipeId;

  /// The week's dishes and boxes, for comparing two points in time.
  Map<String, Object?> picture() => {
    'dishes': [
      for (final e in vm.plan!.entries)
        '${e.day.name}/${e.slot.name}/${e.recipeId}',
    ]..sort(),
    'boxes': Lunchbox.serializeAll(vm.plan!.lunchboxes),
  };

  Future<bool> swap(DayOfWeek day, Recipe to) => at(
    () => vm.replaceEntryRecipe(
      entryId: entryOn(day).id,
      recipeId: to.id,
      recipeTitle: to.title,
    ),
  );
}

/// A stored week: a middag on Monday, Tuesday, and Monday's leftovers on
/// Wednesday.
WeeklyMenuPlan weekWithEvening({
  int portions = 2,
  LeftoverDinner? dinner = LeftoverDinner.suggested,
}) => WeeklyMenuPlan(
  id: 'u_2026-W15',
  userId: 'u',
  weekStartDate: leftoverMon,
  entries: [
    const WeeklyMenuPlanEntry(
      id: 'e-mon',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'stew',
      recipeTitle: 'Linsgryta',
    ),
    const WeeklyMenuPlanEntry(
      id: 'e-tue',
      day: DayOfWeek.tue,
      slot: MealSlot.middag,
      recipeId: 'soup',
      recipeTitle: 'Linssoppa',
    ),
  ],
  lunchboxes: {
    (day: DayOfWeek.wed, slot: MealSlot.middag): Lunchbox(
      source: LunchboxSource.leftovers,
      fromDay: DayOfWeek.mon,
      portions: portions,
      dinner: dinner,
    ),
  },
  createdAt: leftoverMon,
  updatedAt: leftoverMon,
);
