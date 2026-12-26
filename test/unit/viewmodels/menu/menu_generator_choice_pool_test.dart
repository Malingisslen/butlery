/// BUT-2483 D2: only the suggested week's generation takes a dish the
/// household filter refuses because a choice line carries the allergen.
/// Every other reader of the pool (the tray restore, a swap) stays strict,
/// also right after such a generation.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/viewmodels/menu/menu_generator.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/service_mocks.dart';
import '../../services/menu/entry_choice_fixtures.dart';

Recipe _milkFree(String id) {
  final base = RecipeFactory.build(id: id, title: id, mealType: 'middag');
  return Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: const {'mjölk': TriState.free},
        dietaryStatus: const {},
        coverage: 1.0,
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
}

const _week = MenuWeekScope(dinnerDays: {1, 2, 3, 4, 5}, fromWeekday: 1);

class _MenuService extends MockMenuService {
  MenuWeekScope? scope;

  @override
  Future<Map<String, List<Recipe>>> generateMenuFromPrompt(
    String input,
    List<Recipe> allRecipes, {
    Set<String> recentlyUsedRecipeIds = const {},
    MenuScoringContext scoringContext = MenuScoringContext.empty,
    MenuWeekScope? scope,
    String? onlyMeal,
  }) {
    this.scope = scope;
    return super.generateMenuFromPrompt(
      input,
      allRecipes,
      recentlyUsedRecipeIds: recentlyUsedRecipeIds,
      scoringContext: scoringContext,
      scope: scope,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() => TestServiceLocator.initialize());
  tearDownAll(() => TestServiceLocator.reset());

  final kaka = butterOrMargarine();
  final soppa = _milkFree('soppa');

  late MockUserService users;
  late MockUnifiedRecipeService recipes;
  late _MenuService menuService;

  setUp(() {
    users = MockUserService();
    stubOwnPreferences(
      users,
      const UserAllergenPreferences(
        trackedAllergens: {'mjölk'},
        trackedDietary: {},
      ),
      useHouseholdAllergens: false,
    );
    recipes = MockUnifiedRecipeService()
      ..setRecipeState(isInitialized: true, recipes: [soppa, kaka]);
    menuService = _MenuService();
  });

  MenuGenerator generator() => MenuGenerator(
    menuService: menuService,
    recipeService: recipes,
    userService: users,
    filterByAllergens: true,
    filterByDietary: true,
  );

  List<String> ids(List<Recipe> pool) => [for (final r in pool) r.id];

  test('the pool restoring the tray leaves the dish out', () async {
    final pool = await MenuGenerator.readHouseholdSafePool(
      menuService: menuService,
      recipeService: recipes,
      userService: users,
    );
    expect(ids(pool), ['soppa']);
  });

  test('the pool takes the dish only when asked to', () async {
    final g = generator();
    expect(ids(await g.getAvailableRecipesAsync()), ['soppa']);
    expect(
      ids(await g.getAvailableRecipesAsync(admission: const WeekAdmission())),
      [
        'soppa',
        'kaka',
      ],
    );
  });

  group('on a household week', () {
    Future<List<String>> pool({
      required Set<String> shared,
      Set<String> everyone = const {'mjölk'},
    }) async {
      stubOwnPreferences(
        users,
        UserAllergenPreferences(
          trackedAllergens: everyone,
          trackedDietary: const {},
        ),
        useHouseholdAllergens: false,
      );
      final g = generator();
      return ids(
        await g.getAvailableRecipesAsync(
          admission: WeekAdmission(
            householdId: 'hh1',
            shared: UserAllergenPreferences(
              trackedAllergens: shared,
              trackedDietary: const {},
            ),
          ),
        ),
      );
    }

    test('a choice lets a dish in for a shared allergy', () async {
      expect(await pool(shared: {'mjölk'}), ['soppa', 'kaka']);
    });

    test('never for one that is not shared (H-82)', () async {
      expect(await pool(shared: {}), ['soppa']);
      expect(await pool(shared: {'ägg'}), ['soppa']);
    });
  });

  test('a suggested week draws from a pool with the dish and names it as '
      'taken by choice', () async {
    final g = generator();
    menuService.setGenerateMenuResult({
      'middag': [kaka],
    });
    await g.generateMenuFromPrompt(
      '2 middagar',
      scope: _week,
      admission: const WeekAdmission(),
    );
    expect(ids(menuService.lastGenerateRecipes!), ['soppa', 'kaka']);
    expect(g.lastChoiceAdmitted!.recipeIds, {'kaka'});
  });

  test(
    'a generation without a week scope draws from the strict pool',
    () async {
      final g = generator();
      menuService.setGenerateMenuResult({
        'middag': [soppa],
      });
      await g.generateMenuFromPrompt(
        '2 middagar',
        admission: const WeekAdmission(),
      );
      expect(ids(menuService.lastGenerateRecipes!), ['soppa']);
      expect(g.lastChoiceAdmitted, isNull);
    },
  );

  test('a week that cannot save a choice draws from the strict pool', () async {
    final g = generator();
    menuService.setGenerateMenuResult({
      'middag': [soppa],
    });
    await g.generateMenuFromPrompt('2 middagar', scope: _week);
    expect(ids(menuService.lastGenerateRecipes!), ['soppa']);
    expect(menuService.scope, same(_week));
    expect(g.lastChoiceAdmitted, isNull);
  });

  test('a swap right after that generation never offers the dish', () async {
    final g = generator();
    menuService.setGenerateMenuResult({
      'middag': [soppa],
    });
    await g.generateMenuFromPrompt(
      '1 middag',
      scope: _week,
      admission: const WeekAdmission(),
    );
    expect(g.lastChoiceAdmitted!.recipeIds, {'kaka'}, reason: 'premise');

    final swap = await g.swapSingleRecipe(soppa, 'middag', {
      'middag': [soppa],
    });
    expect(swap.recipe, isNull);
  });
}
