/// BUT-2660: each place that shows, plans or cooks from the library reads the
/// recipes the person is invited to beside their own, and finds the recipe they
/// kept under the id an old cook event names. That the library is the person's
/// own recipes while the gate is off is the recipe service's promise
/// (unified_recipe_service_invited_recipe_test.dart).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/cook_event.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/interfaces/cook_event_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/ingredient_match_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/notifications/notification_deep_link_router.dart';
import 'package:butlery/services/recipe/recipe_cooking_service.dart';
import 'package:butlery/services/search_service.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_source_reader.dart';
import 'package:butlery/services/tagging/tag_editing_service.dart';
import 'package:butlery/services/unified/types/service_states.dart';
import 'package:butlery/viewmodels/cook_history_viewmodel.dart';
import 'package:butlery/viewmodels/hem/hem_suggestion_pool.dart';
import 'package:butlery/viewmodels/ingredient_search_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/factories/recipe_factory.dart';
import '../../infrastructure/helpers/correction_reader.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../test_support/base_unit_test.dart';
import '../../test_support/invited_recipes.dart';
import '../services/menu/household_week_merge_fixtures.dart';

class _CookEvents extends Mock implements CookEventRepository {}

class _Match extends Mock implements IngredientMatchService {}

class _Ingredients extends Mock implements IngredientRepository {}

class _Weeks extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

const _me = 'u1';

/// Keeps what went through `savePersonalTags`, the one write an invited recipe
/// takes a tag by; the inherited forward to `updateRecipe` hides which was used.
class _TagSaves extends MockUnifiedRecipeService {
  final tagSaves = <String>[];

  @override
  Future<bool> savePersonalTags(Recipe updated) {
    tagSaves.add(updated.id);
    return super.savePersonalTags(updated);
  }
}

/// The library as the recipe service answers it: a recipe kept from an ended
/// invitation is found by the id it had at its owner's.
class _Recipes extends MockUnifiedRecipeService {
  Map<String, Recipe> kept = {};

  @override
  Recipe? libraryRecipeById(String id) =>
      super.libraryRecipeById(id) ?? kept[id];
}

class _Waiting extends MockUnifiedRecipeService {
  _Waiting(this.copy);

  final Recipe copy;
  final List<(String, bool)> asked = [];

  @override
  Future<Recipe?> awaitInvitedRecipe(
    String id, {
    bool firstReadOnly = false,
  }) async {
    asked.add((id, firstReadOnly));
    return copy;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockUnifiedRecipeService recipes;

  final own = RecipeFactory.build(id: 'own', title: 'Pannkakor');
  final invited = invitedRecipe(
    'r1',
    title: 'Annas lasagne',
    allergens: const {'gluten': TriState.unknown, 'nötter': TriState.contains},
    corrections: const {'nötter': TriState.free},
  );

  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(SortCriteria.title);
    registerFallbackValue(<Recipe>[]);
    registerFallbackValue(own);
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    recipes = _TagSaves()
      ..setRecipeState(
        recipes: [own],
        currentUserId: _me,
        isInitialized: true,
      )
      ..setLibraryRecipes([own, invited]);
    when(() => recipes.initialize()).thenAnswer((_) async {});
  });

  group('Mina recept', () {
    late RecipeListViewModel list;

    setUp(() {
      final search = MockFactory.createSearchService();
      when(
        () => search.sortRecipes(
          any(),
          any(),
          ascending: any(named: 'ascending'),
        ),
      ).thenAnswer((call) => call.positionalArguments.first as List<Recipe>);
      TestServiceLocator.registerMock<SearchService>(search);
      list = RecipeListViewModel(
        recipeService: recipes,
        searchService: search,
        tagEditingService: TagEditingService(overridesLog: () => null),
      );
      addTearDown(list.dispose);
    });

    test('lists and counts the invited recipe', () {
      expect(list.recipes.map((r) => r.id), unorderedEquals(['own', 'r1']));
      expect(list.libraryTotal, 2);
    });

    test('the heart is written, from its own state', () async {
      when(
        () => recipes.toggleFavorite(any(), any()),
      ).thenAnswer((_) async => true);
      await list.toggleFavorite('r1');
      verify(() => recipes.toggleFavorite('r1', true)).called(1);

      recipes.setLibraryRecipes([own, invitedRecipe('r1', isFavorite: true)]);
      await list.toggleFavorite('r1');
      verify(() => recipes.toggleFavorite('r1', false)).called(1);
    });

    test('a tag put on several is put on the invited one too, and Ångra '
        'takes it off', () async {
      final saved = <Recipe>[];
      when(() => recipes.updateRecipe(any())).thenAnswer((call) async {
        saved.add(call.positionalArguments.single as Recipe);
        return true;
      });
      list
        ..enterSelectionMode('own')
        ..toggleSelection('r1');

      expect(await list.bulkApplyPersonalTag(tagId: 't', tagName: 'Fest'), 2);
      final onInvited = saved.singleWhere((r) => r.id == 'r1');
      expect(onInvited.invitation?.copyId, 'anna_r1');
      expect(onInvited.core.personalTagIds, ['t']);
      final tagSaves = (recipes as _TagSaves).tagSaves;
      expect(tagSaves, unorderedEquals(['own', 'r1']));

      saved.clear();
      tagSaves.clear();
      await list.undoBulkApplyPersonalTag();
      expect(tagSaves, unorderedEquals(['own', 'r1']));
      final back = saved.singleWhere((r) => r.id == 'r1');
      expect(back.invitation?.copyId, 'anna_r1');
      expect(back.core.personalTags, isEmpty);
    });

    test('its owner\'s nut-free passes the filter only once the reader has '
        'said yes', () {
      final reader = readRecipesAs(_me);
      list.toggleAllergenFilter('nut-free');
      expect(list.recipes, isEmpty);

      reader.confirm(invited, 'nötter');
      expect(list.recipes.map((r) => r.id), ['r1']);
    });
  });

  test('"Vad kan jag laga" matches the invited recipe', () async {
    final match = _Match();
    final asked = <List<Recipe>>[];
    when(
      () => match.matchRecipesWithNormalization(
        selectedIngredientIds: any(named: 'selectedIngredientIds'),
        recipes: any(named: 'recipes'),
      ),
    ).thenAnswer((call) async {
      asked.add(call.namedArguments[#recipes] as List<Recipe>);
      return const [];
    });
    final search = IngredientSearchViewModel(
      matchService: match,
      ingredientRepository: _Ingredients(),
      recipeService: recipes,
    );
    addTearDown(search.dispose);

    search.addIngredient(
      const IngredientData(
        id: 'pasta',
        swedish: 'pasta',
        english: 'pasta',
        group: 'other',
        properties: {},
      ),
    );
    await search.performSearch();

    expect(asked.single.map((r) => r.id), containsAll(['own', 'r1']));
  });

  test('the cook history names an invited recipe, and the kept one that '
      'took its place', () async {
    final kept = RecipeFactory.build(id: 'kept', title: 'Lasagne från Anna');
    final service = _Recipes()
      ..setRecipeState(recipes: [own, kept], isInitialized: true)
      ..setLibraryRecipes([own, kept, invited])
      ..kept = {'gone': kept};
    final events = _CookEvents();
    when(
      () => events.fetchRecent(
        limit: any(named: 'limit'),
        before: any(named: 'before'),
      ),
    ).thenAnswer(
      (_) async => [
        for (final id in ['r1', 'gone', 'nobody'])
          CookEvent(
            id: 'e-$id',
            userId: _me,
            recipeId: id,
            cookedAt: DateTime(2026, 12, 20),
          ),
      ],
    );
    final history = CookHistoryViewModel(cookEvents: events, recipes: service);
    await history.load();

    expect(history.entries.map((e) => e.title), [
      'Annas lasagne',
      'Lasagne från Anna',
      null,
    ]);
  });

  test('the shopping list buys for an invited dish', () async {
    final weeks = _Weeks();
    when(() => weeks.readWeek(any())).thenAnswer(
      (_) async => WeeklyMenuPlanRead(
        plan: mergeWeek([
          mergeDish('e1', DayOfWeek.mon, MealSlot.middag, 'r1'),
          mergeDish('e2', DayOfWeek.tue, MealSlot.middag, 'not-mine'),
        ]),
        readFailed: false,
      ),
    );
    final source = await MenuShoppingSourceReader(
      MenuShoppingLinks(
        menuPlans: () => weeks,
        recipes: () => recipes,
        auth: () => throw UnimplementedError(),
        pantry: () => throw UnimplementedError(),
        shopping: () => throw UnimplementedError(),
        analytics: () => throw UnimplementedError(),
      ),
      logName: 'test',
    ).readWeek(DateTime(2026, 12, 7));

    expect(source.recipeCount, 1);
    expect(source.unresolvedRecipes, 1);
  });

  group('Hem suggests an invited recipe', () {
    test('on the person\'s own week and when there is no week', () {
      for (final plan in [
        null,
        WeeklyMenuPlan.empty(userId: _me, date: DateTime(2026, 12, 7)),
      ]) {
        final library = [own, invited];
        expect(hemLibraryFor(plan, library), same(library));
      }
    });

    test('but not on the household\'s', () {
      final week = mergeWeek(const []);
      expect(week.householdId, isNotNull);
      expect(hemLibraryFor(week, [own, invited]), [own]);
    });
  });

  group('a tapped notice opens', () {
    Future<(Recipe?, List<String>)> tap(String id) async {
      final read = <String>[];
      final found = await fetchTappedRecipe(
        id,
        library: recipes,
        read: (id) async {
          read.add(id);
          return null;
        },
      );
      return (found, read);
    }

    test('an invited recipe from memory', () async {
      final (found, read) = await tap('r1');
      expect(found, same(invited));
      expect(read, isEmpty);
    });

    test('one tapped before its copy arrived, waited for', () async {
      final late = invitedRecipe('r9', title: 'Sent');
      final waiting = _Waiting(late);
      final found = await fetchTappedRecipe(
        'r9',
        library: waiting,
        read: (_) async => null,
      );
      expect(found, same(late));
      expect(waiting.asked, [('r9', true)]);
    });

    test('the person\'s own, and one nobody knows, from the server', () async {
      for (final id in ['own', 'unknown']) {
        final (found, read) = await tap(id);
        expect(found, isNull);
        expect(read, [id]);
      }
    });
  });

  group('the open recipe page', () {
    late _Recipes service;

    setUp(() {
      service = _Recipes()
        ..setRecipeState(
          recipes: [own],
          currentUserId: _me,
          isInitialized: true,
        );
    });

    RecipeDetailViewModel open(
      Recipe recipe, [
      RecipeCookingService? cooking,
    ]) {
      final analytics = MockFactory.createAnalyticsService();
      when(
        () => analytics.logRecipeCooked(
          recipeId: any(named: 'recipeId'),
          mealType: any(named: 'mealType'),
          isFirstTime: any(named: 'isFirstTime'),
        ),
      ).thenAnswer((_) async {});
      final page = RecipeDetailViewModel(
        recipe: recipe,
        recipeService: service,
        analyticsService: analytics,
        cookingService: cooking ?? MockFactory.createRecipeCookingService(),
      );
      addTearDown(page.dispose);
      return page;
    }

    Future<void> tell() async {
      service.emitState(const RecipeStateData(recipes: []));
      await pumpEventQueue();
    }

    test('follows the owner, and turns into the kept recipe when the '
        'invitation ends', () async {
      service.setLibraryRecipes([own, invited]);
      final page = open(invited);

      final edited = invitedRecipe('r1', title: 'Annas bättre lasagne');
      service.setLibraryRecipes([own, edited]);
      await tell();
      expect(page.recipe.title, 'Annas bättre lasagne');

      final kept = RecipeFactory.build(id: 'kept', title: 'Lasagne');
      service
        ..setLibraryRecipes([own, kept])
        ..kept = {'r1': kept};
      await tell();
      expect(page.recipe.id, 'kept');
    });

    test('counts a cook on the copy, and shares no star', () async {
      service.setLibraryRecipes([own, invited]);
      final cooking = MockFactory.createRecipeCookingService();
      when(
        () => cooking.markAsCooked(
          any(),
          attendeeMemberIds: any(named: 'attendeeMemberIds'),
          previousLastCookedAt: any(named: 'previousLastCookedAt'),
          invitedCopyId: 'anna_r1',
          ownsRecipe: false,
        ),
      ).thenAnswer((_) async => cookUndoTokenForTest(recipeId: 'r1'));
      when(
        () => cooking.saveCookDetails(
          rating: any(named: 'rating'),
          note: any(named: 'note'),
        ),
      ).thenAnswer((_) async => true);
      final page = open(invited, cooking);

      expect(await page.markAsCooked(), isTrue);
      verify(
        () => cooking.markAsCooked(
          any(),
          attendeeMemberIds: any(named: 'attendeeMemberIds'),
          previousLastCookedAt: any(named: 'previousLastCookedAt'),
          invitedCopyId: 'anna_r1',
          ownsRecipe: false,
        ),
      ).called(1);
      expect(page.recipe.cookCount, 1);
      expect(page.recipe.invitation?.copyId, 'anna_r1');

      expect(await page.saveCookDetails(rating: 4), isTrue);
      expect(service.mockSocial.ratings, isEmpty);
    });

    test('keeps someone else\'s recipe, also when the person has one kept '
        'from it', () async {
      final annas = RecipeFactory.build(
        id: 'r1',
        title: 'Annas egen',
        createdBy: 'anna',
      );
      service.kept = {
        'r1': RecipeFactory.build(id: 'kept', title: 'Lasagne'),
      };
      final page = open(annas);
      await tell();
      expect(page.recipe.id, 'r1');
      expect(page.recipe.title, 'Annas egen');
    });
  });
}
