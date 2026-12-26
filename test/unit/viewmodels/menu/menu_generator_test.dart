// test/unit/viewmodels/menu/menu_generator_test.dart

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/core/di/di_container.dart';

import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../infrastructure/mocks/service_mocks.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/own_preferences_stub.dart';

class _MockWeeklyMenuPlanService extends Mock implements WeeklyMenuPlanService {
  @override
  Stream<void> get savedOrWritten => const Stream<void>.empty();
}

class _MockPantryService extends Mock implements PantryService {}

// Pure Mock: the shared MockMenuService has concrete bodies, which block
// when() stubs for the rule-aware members.
class _RuleMenuService extends Mock implements MenuService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MenuGenerator menuGenerator;
  late MockMenuService mockMenuService;
  late MockUnifiedRecipeService mockRecipeService;
  late MockUserService mockUserService;

  setUpAll(() async {
    registerFallbackValue(DateTime(2026));
    await TestServiceLocator.initialize();
  });

  setUp(() async {
    mockMenuService = MockMenuService();
    mockRecipeService = MockUnifiedRecipeService();
    mockUserService = MockUserService();

    // Default: no tracked allergens = no filtering
    stubOwnPreferences(
      mockUserService,
      const UserAllergenPreferences(
        trackedAllergens: {},
        trackedDietary: {},
      ),
    );

    menuGenerator = MenuGenerator(
      menuService: mockMenuService,
      recipeService: mockRecipeService,
      userService: mockUserService,
    );

    // Default setup: service initialized with some recipes
    mockRecipeService.setRecipeState(
      isInitialized: true,
      recipes: [
        RecipeFactory.build(id: 'recipe_1', title: 'Pasta'),
        RecipeFactory.build(id: 'recipe_2', title: 'Soup'),
        RecipeFactory.build(id: 'recipe_3', title: 'Salad'),
      ],
    );
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
  });

  List<Recipe> createTestRecipes({int count = 3}) {
    return List.generate(
      count,
      (index) => RecipeFactory.build(
        id: 'recipe_$index',
        title: 'Recipe ${index + 1}',
        mealType: index % 2 == 0 ? 'dinner' : 'lunch',
      ),
    );
  }

  Map<String, List<Recipe>> createTestMenu() {
    return {
      'Monday': [RecipeFactory.build(title: 'Monday Recipe')],
      'Tuesday': [RecipeFactory.build(title: 'Tuesday Recipe')],
      'Wednesday': [RecipeFactory.build(title: 'Wednesday Recipe')],
    };
  }

  group('MenuGenerator - Recipe Availability', () {
    test('should return available recipes when service initialized', () {
      expect(menuGenerator.availableRecipes.length, equals(3));
      expect(menuGenerator.hasAvailableRecipes, isTrue);
    });

    test('should return empty list when service not initialized', () {
      mockRecipeService.setRecipeState(isInitialized: false);

      expect(menuGenerator.availableRecipes, isEmpty);
      expect(menuGenerator.hasAvailableRecipes, isFalse);
    });

    test('should ensure recipe service initialization', () async {
      mockRecipeService.setRecipeState(isInitialized: false);

      // Stub the initialize method to set isInitialized to true
      when(() => mockRecipeService.initialize()).thenAnswer((_) async {
        mockRecipeService.setRecipeState(isInitialized: true);
      });

      await menuGenerator.ensureRecipeServiceInitialized();

      verify(() => mockRecipeService.initialize()).called(1);
    });

    test('should skip initialization if already initialized', () async {
      mockRecipeService.setRecipeState(isInitialized: true);

      await menuGenerator.ensureRecipeServiceInitialized();

      verifyNever(() => mockRecipeService.initialize());
    });

    test('should handle recipe service with many recipes', () {
      final manyRecipes = createTestRecipes(count: 100);
      mockRecipeService.setRecipeState(
        recipes: manyRecipes,
        isInitialized: true,
      );

      expect(menuGenerator.availableRecipes.length, equals(100));
      expect(menuGenerator.hasAvailableRecipes, isTrue);
    });
  });

  group('MenuGenerator - Menu Generation', () {
    test('should generate menu from prompt successfully', () async {
      const prompt = 'vegetarian weekly menu';
      final generatedMenu = createTestMenu();

      mockMenuService.setGenerateMenuResult(generatedMenu);

      final result = await menuGenerator.generateMenuFromPrompt(prompt);

      expect(result, equals(generatedMenu));
      expect(mockMenuService.lastGeneratePrompt, equals(prompt));
      expect(
        mockMenuService.lastGenerateRecipes,
        equals(mockRecipeService.recipes),
      );
    });

    test('BUT-2498: a pantry-first generation reaches the scoring context, '
        'a normal one does not', () async {
      mockMenuService.setGenerateMenuResult(createTestMenu());

      await menuGenerator.generateMenuFromPrompt('5 middagar');
      expect(mockMenuService.lastScoringContext?.pantryFocus, isFalse);

      await menuGenerator.generateMenuFromPrompt(
        '5 middagar',
        pantryFocus: true,
      );
      expect(mockMenuService.lastScoringContext?.pantryFocus, isTrue);
    });

    test('should throw error when no recipes available', () async {
      mockRecipeService.setRecipeState(
        recipes: [],
        isInitialized: true,
      );

      expect(
        () => menuGenerator.generateMenuFromPrompt('test prompt'),
        throwsA(
          predicate(
            (e) =>
                e is Exception &&
                e.toString().contains('Inga recept tillgängliga'),
          ),
        ),
      );
    });

    // P6-U01: nothing matched is its own outcome ("0 recept placerade ->
    // inga matchningar"), not "Ett fel uppstod".
    test('returns the empty menu when nothing matched, with the pool size '
        'for the no-match state', () async {
      mockMenuService.setGenerateMenuResult(<String, List<Recipe>>{});

      final result = await menuGenerator.generateMenuFromPrompt('test prompt');

      expect(result, isEmpty);
      expect(menuGenerator.lastPoolSize, mockRecipeService.recipes.length);
    });

    test(
      'should handle recipe service initialization during generation',
      () async {
        mockRecipeService.setRecipeState(isInitialized: false);
        mockMenuService.setGenerateMenuResult(createTestMenu());

        // Stub the initialize method
        when(() => mockRecipeService.initialize()).thenAnswer((_) async {
          mockRecipeService.setRecipeState(isInitialized: true);
        });

        final result = await menuGenerator.generateMenuFromPrompt(
          'test prompt',
        );

        verify(() => mockRecipeService.initialize()).called(1);
        expect(result, isNotEmpty);
      },
    );

    test('should handle complex prompts', () async {
      const complexPrompt =
          'vegetarisk veckomeny för familj med 4 personer, budget-vänlig med italienska rätter';
      mockMenuService.setGenerateMenuResult(createTestMenu());

      final result = await menuGenerator.generateMenuFromPrompt(complexPrompt);

      expect(result, isNotEmpty);
      expect(mockMenuService.lastGeneratePrompt, equals(complexPrompt));
    });
  });

  group('MenuGenerator - Menu Section Regeneration', () {
    test('should regenerate menu section successfully', () async {
      const section = 'Monday';
      final currentMenu = createTestMenu();
      final newRecipes = [RecipeFactory.build(title: 'New Monday Recipe')];

      mockMenuService.setGenerateMenuResult({section: newRecipes});

      final result = await menuGenerator.regenerateMenuSection(
        section,
        currentMenu,
      );

      expect(result, equals(newRecipes));
      expect(mockMenuService.lastGeneratePrompt, contains(section));
    });

    test('should return null when regeneration fails', () async {
      const section = 'Monday';
      final currentMenu = createTestMenu();

      mockMenuService.setGenerateMenuResult(<String, List<Recipe>>{});

      final result = await menuGenerator.regenerateMenuSection(
        section,
        currentMenu,
      );

      expect(result, isNull);
    });

    test('should handle section regeneration with recipe count', () async {
      final currentMenu = {
        'Monday': [
          RecipeFactory.build(),
          RecipeFactory.build(),
          RecipeFactory.build(),
        ],
      };

      mockMenuService.setGenerateMenuResult({
        'Monday': [RecipeFactory.build()],
      });

      await menuGenerator.regenerateMenuSection('Monday', currentMenu);

      expect(mockMenuService.lastGeneratePrompt, equals('3 Monday'));
    });

    test('should handle empty sections in current menu', () async {
      final menuWithEmptySection = <String, List<Recipe>>{
        'Monday': [],
        'Tuesday': [RecipeFactory.build()],
      };

      mockMenuService.setGenerateMenuResult({
        'Monday': [RecipeFactory.build()],
      });

      await menuGenerator.regenerateMenuSection('Monday', menuWithEmptySection);

      expect(mockMenuService.lastGeneratePrompt, equals('0 Monday'));
    });
  });

  group('MenuGenerator - Menu Analysis', () {
    test('should analyze menu quality correctly', () {
      final menu = {
        'Monday': [
          RecipeFactory.build(mealType: 'dinner'),
          RecipeFactory.build(mealType: 'lunch'),
        ],
        'Tuesday': [
          RecipeFactory.build(mealType: 'breakfast'),
        ],
      };

      final analysis = menuGenerator.analyzeMenuQuality(menu);

      expect(analysis['totalRecipes'], equals(3));
      expect(analysis['sections'], equals(2));
      expect(analysis['averageRecipesPerSection'], equals(1.5));
      expect(analysis['hasVariety'], isTrue);
      expect(analysis['mealTypes'], hasLength(3));
    });

    test('should handle empty menu analysis', () {
      final analysis = menuGenerator.analyzeMenuQuality(
        <String, List<Recipe>>{},
      );

      expect(analysis['totalRecipes'], equals(0));
      expect(analysis['sections'], equals(0));
      expect(analysis['averageRecipesPerSection'], equals(0.0));
      expect(analysis['hasVariety'], isFalse);
      expect(analysis['mealTypes'], isEmpty);
    });

    test('should detect single meal type menu', () {
      final menu = {
        'Monday': [
          RecipeFactory.build(mealType: 'dinner'),
          RecipeFactory.build(mealType: 'dinner'),
        ],
      };

      final analysis = menuGenerator.analyzeMenuQuality(menu);

      expect(analysis['hasVariety'], isFalse);
      expect(analysis['mealTypes'], hasLength(1));
      expect(analysis['mealTypes'], contains('dinner'));
    });

    test('should handle large menu analysis', () {
      final largeMenu = <String, List<Recipe>>{};

      for (int i = 0; i < 10; i++) {
        largeMenu['Section_$i'] = List.generate(
          5,
          (j) => RecipeFactory.build(
            mealType: ['breakfast', 'lunch', 'dinner'][j % 3],
          ),
        );
      }

      final analysis = menuGenerator.analyzeMenuQuality(largeMenu);

      expect(analysis['totalRecipes'], equals(50));
      expect(analysis['sections'], equals(10));
      expect(analysis['averageRecipesPerSection'], equals(5.0));
      expect(analysis['hasVariety'], isTrue);
    });
  });

  group('MenuGenerator - Generation Suggestions', () {
    test('should return predefined suggestions', () {
      final suggestions = menuGenerator.getGenerationSuggestions();

      expect(suggestions, isNotEmpty);
      expect(suggestions, hasLength(9));
      expect(suggestions, contains('Vegetarisk veckomeny för 2 personer'));
      expect(suggestions, contains('Snabba middagar för hela veckan'));
      expect(suggestions, contains('Familjevänlig veckomeny'));
      expect(suggestions, contains('Veckomeny från favoriter'));
      expect(suggestions, contains('Meny med senaste recept'));
    });

    test('should validate optimal prompts correctly', () {
      expect(
        menuGenerator.isPromptOptimal('Vegetarisk veckomeny för familj'),
        isTrue,
      );
      expect(menuGenerator.isPromptOptimal('Snabb middag'), isTrue);
      expect(
        menuGenerator.isPromptOptimal('Hälsosam kött och fisk meny'),
        isTrue,
      );

      expect(menuGenerator.isPromptOptimal('test'), isFalse);
      expect(menuGenerator.isPromptOptimal(''), isFalse);
      expect(menuGenerator.isPromptOptimal('x' * 250), isFalse);
    });

    test('should validate prompt length requirements', () {
      expect(menuGenerator.isPromptOptimal('short'), isFalse);
      expect(
        menuGenerator.isPromptOptimal('this is a veckomeny'),
        isTrue,
      ); // needs keyword
      expect(
        menuGenerator.isPromptOptimal(
          'veckomeny for everyone this is long enough now',
        ),
        isTrue,
      );
      expect(menuGenerator.isPromptOptimal('x' * 201), isFalse);
    });

    test('should detect good keywords in prompts', () {
      expect(menuGenerator.isPromptOptimal('nothing special here'), isFalse);
      expect(
        menuGenerator.isPromptOptimal('create a great veckomeny for my family'),
        isTrue,
      );
      expect(
        menuGenerator.isPromptOptimal('budget friendly meal planning'),
        isTrue,
      );
    });

    test('should handle case-insensitive keyword detection', () {
      expect(menuGenerator.isPromptOptimal('VEGETARISK VECKOMENY'), isTrue);
      expect(menuGenerator.isPromptOptimal('Familjevänlig MIDDAG'), isTrue);
      expect(menuGenerator.isPromptOptimal('hÄlSoSaM lunch planning'), isTrue);
    });
  });

  group('MenuGenerator - Integration Tests', () {
    test('should handle complete generation flow', () async {
      const prompt = 'vegetarian family menu';
      final expectedMenu = createTestMenu();

      mockRecipeService.setRecipeState(isInitialized: false);
      mockMenuService.setGenerateMenuResult(expectedMenu);

      // Stub the initialize method
      when(() => mockRecipeService.initialize()).thenAnswer((_) async {
        mockRecipeService.setRecipeState(isInitialized: true);
      });

      final result = await menuGenerator.generateMenuFromPrompt(prompt);

      verify(() => mockRecipeService.initialize()).called(1);
      expect(result, equals(expectedMenu));

      final analysis = menuGenerator.analyzeMenuQuality(result);
      expect(analysis['totalRecipes'], equals(3));
    });

    test('should generate a menu for an optimal prompt', () async {
      const prompt = 'healthy weekly veckomeny'; // add keyword
      mockMenuService.setGenerateMenuResult(createTestMenu());

      final result = await menuGenerator.generateMenuFromPrompt(prompt);

      expect(result, isNotEmpty);
      expect(menuGenerator.isPromptOptimal(prompt), isTrue);
    });

    test('should handle generation with subsequent regeneration', () async {
      final initialMenu = createTestMenu();
      mockMenuService.setGenerateMenuResult(initialMenu);

      final menu = await menuGenerator.generateMenuFromPrompt('test prompt');

      final newRecipes = [RecipeFactory.build(title: 'New Recipe')];
      mockMenuService.setGenerateMenuResult({'Monday': newRecipes});

      final regeneratedSection = await menuGenerator.regenerateMenuSection(
        'Monday',
        menu,
      );

      expect(regeneratedSection, equals(newRecipes));
    });

    test('should maintain state across multiple operations', () async {
      mockMenuService.setGenerateMenuResult(createTestMenu());

      // Multiple operations should work
      await menuGenerator.generateMenuFromPrompt('prompt 1');
      await menuGenerator.generateMenuFromPrompt('prompt 2');

      expect(menuGenerator.hasAvailableRecipes, isTrue);
      expect(menuGenerator.availableRecipes.length, equals(3));
    });
  });

  group('MenuGenerator - Edge Cases', () {
    test('should handle service errors gracefully', () async {
      mockMenuService.setShouldThrowError(true);

      expect(
        () => menuGenerator.generateMenuFromPrompt('test prompt'),
        throwsException,
      );
    });

    test('should handle null recipe service responses', () async {
      mockRecipeService.setRecipeState(recipes: []);

      expect(menuGenerator.availableRecipes, isEmpty);
      expect(menuGenerator.hasAvailableRecipes, isFalse);
    });

    test('should handle very large recipe collections', () {
      final manyRecipes = createTestRecipes(count: 1000);
      mockRecipeService.setRecipeState(
        recipes: manyRecipes,
        isInitialized: true,
      );

      expect(menuGenerator.availableRecipes.length, equals(1000));
      expect(menuGenerator.hasAvailableRecipes, isTrue);
    });

    test('should handle prompt edge cases', () {
      expect(menuGenerator.isPromptOptimal('          '), isFalse);
      expect(menuGenerator.isPromptOptimal('a' * 9), isFalse);
      expect(
        menuGenerator.isPromptOptimal('veckomeny weekly menu'),
        isTrue,
      ); // needs to be longer
    });
  });

  group('MenuGenerator - Dietary Filtering with includeUnknownInMenu', () {
    TagResult makeTagResult({
      Map<String, TriState>? dietary,
      Map<String, TriState>? allergen,
    }) {
      return TagResult(
        tags: {},
        allergenStatus: allergen ?? {},
        dietaryStatus: dietary ?? {},
        coverage: 1.0,
        generatedAt: DateTime.now(),
        // Fresh version: these tests pin UNKNOWN-vs-FREE handling for
        // TRUSTED tags. Stale (unversioned) FREE downgrades to UNKNOWN by
        // design since BUT-1464 — that path has its own tests in
        // menu_household_allergen_test.dart.
        generatorVersion: kTagGeneratorVersion,
      );
    }

    Recipe recipeWith(String id, TagResult tagResult) {
      final base = RecipeFactory.build(id: id, title: id);
      return Recipe(
        core: base.core.copyWith(tagResult: tagResult),
        type: base.type,
      );
    }

    test(
      'should exclude UNKNOWN dietary when includeUnknownInMenu is false',
      () {
        menuGenerator.filterByDietary = true;

        stubOwnPreferences(
          mockUserService,
          const UserAllergenPreferences(
            trackedAllergens: {},
            trackedDietary: {'vegetarisk'},
            includeUnknownInMenu: false,
          ),
        );

        final freeRecipe = recipeWith(
          'free',
          makeTagResult(dietary: {'vegetarisk': TriState.free}),
        );
        final unknownRecipe = recipeWith(
          'unknown',
          makeTagResult(dietary: {'vegetarisk': TriState.unknown}),
        );
        final containsRecipe = recipeWith(
          'contains',
          makeTagResult(dietary: {'vegetarisk': TriState.contains}),
        );

        mockRecipeService.setRecipeState(
          recipes: [freeRecipe, unknownRecipe, containsRecipe],
          isInitialized: true,
        );

        final available = menuGenerator.availableRecipes;
        expect(available.length, equals(1));
        expect(available.first.id, equals('free'));
      },
    );

    test('should keep UNKNOWN dietary when includeUnknownInMenu is true', () {
      menuGenerator.filterByDietary = true;

      stubOwnPreferences(
        mockUserService,
        const UserAllergenPreferences(
          trackedAllergens: {},
          trackedDietary: {'vegetarisk'},
          includeUnknownInMenu: true,
        ),
      );

      final freeRecipe = recipeWith(
        'free',
        makeTagResult(dietary: {'vegetarisk': TriState.free}),
      );
      final unknownRecipe = recipeWith(
        'unknown',
        makeTagResult(dietary: {'vegetarisk': TriState.unknown}),
      );

      mockRecipeService.setRecipeState(
        recipes: [freeRecipe, unknownRecipe],
        isInitialized: true,
      );

      final available = menuGenerator.availableRecipes;
      expect(available.length, equals(2));
    });

    test(
      'should EXCLUDE recipes with no tag data when strict (BUT-1394)',
      () {
        // BUT-1394: a null tagResult is functionally UNKNOWN. With the
        // "include unknown in menu" opt-out OFF, an untagged recipe must be
        // excluded from a single-user menu — the sync filter previously
        // returned true unconditionally, contradicting the async household path
        // and slipping untagged recipes past the user's only-proven-safe choice.
        menuGenerator.filterByDietary = true;

        stubOwnPreferences(
          mockUserService,
          const UserAllergenPreferences(
            trackedAllergens: {},
            trackedDietary: {'vegetarisk'},
            includeUnknownInMenu: false,
          ),
        );

        final noTagRecipe = RecipeFactory.build(
          id: 'no_tags',
          title: 'No Tags',
        );

        mockRecipeService.setRecipeState(
          recipes: [noTagRecipe],
          isInitialized: true,
        );

        expect(menuGenerator.availableRecipes, isEmpty);
      },
    );

    test(
      'should INCLUDE recipes with no tag data when includeUnknownInMenu is true (BUT-1394)',
      () {
        menuGenerator.filterByDietary = true;

        stubOwnPreferences(
          mockUserService,
          const UserAllergenPreferences(
            trackedAllergens: {},
            trackedDietary: {'vegetarisk'},
            includeUnknownInMenu: true,
          ),
        );

        final noTagRecipe = RecipeFactory.build(
          id: 'no_tags',
          title: 'No Tags',
        );

        mockRecipeService.setRecipeState(
          recipes: [noTagRecipe],
          isInitialized: true,
        );

        expect(menuGenerator.availableRecipes.length, equals(1));
      },
    );
  });

  group('MenuGenerator - Multiple Tracked Allergens in Combination', () {
    TagResult makeTagResult({
      Map<String, TriState>? dietary,
      Map<String, TriState>? allergen,
    }) {
      return TagResult(
        tags: {},
        allergenStatus: allergen ?? {},
        dietaryStatus: dietary ?? {},
        coverage: 1.0,
        generatedAt: DateTime.now(),
        // Fresh version — see the identical note in the dietary group above.
        generatorVersion: kTagGeneratorVersion,
      );
    }

    Recipe recipeWith(String id, TagResult tagResult) {
      final base = RecipeFactory.build(id: id, title: id);
      return Recipe(
        core: base.core.copyWith(tagResult: tagResult),
        type: base.type,
      );
    }

    test(
      'should exclude recipe when one of multiple tracked allergens is CONTAINS',
      () {
        menuGenerator.filterByAllergens = true;

        // User tracks both gluten and mjölk
        stubOwnPreferences(
          mockUserService,
          const UserAllergenPreferences(
            trackedAllergens: {'gluten', 'mjölk'},
            trackedDietary: {},
          ),
        );

        // Recipe is gluten-free but contains mjölk
        final recipe = recipeWith(
          'gluten_free_but_milk_contains',
          makeTagResult(
            allergen: {
              'gluten': TriState.free,
              'mjölk': TriState.contains,
            },
          ),
        );

        mockRecipeService.setRecipeState(
          recipes: [recipe],
          isInitialized: true,
        );

        final available = menuGenerator.availableRecipes;
        expect(
          available,
          isEmpty,
          reason: 'mjölk is CONTAINS so recipe should be excluded',
        );
      },
    );

    test('should include recipe when all tracked allergens are FREE', () {
      menuGenerator.filterByAllergens = true;

      // User tracks both gluten and mjölk
      stubOwnPreferences(
        mockUserService,
        const UserAllergenPreferences(
          trackedAllergens: {'gluten', 'mjölk'},
          trackedDietary: {},
        ),
      );

      // Recipe is free from both allergens
      final recipe = recipeWith(
        'both_free',
        makeTagResult(
          allergen: {
            'gluten': TriState.free,
            'mjölk': TriState.free,
          },
        ),
      );

      mockRecipeService.setRecipeState(
        recipes: [recipe],
        isInitialized: true,
      );

      final available = menuGenerator.availableRecipes;
      expect(available.length, equals(1));
      expect(available.first.id, equals('both_free'));
    });

    test(
      'should exclude recipe when one tracked allergen is UNKNOWN and strict mode is on',
      () {
        menuGenerator.filterByAllergens = true;

        // User tracks both, strict mode excludes UNKNOWN
        stubOwnPreferences(
          mockUserService,
          const UserAllergenPreferences(
            trackedAllergens: {'gluten', 'mjölk'},
            trackedDietary: {},
            includeUnknownInMenu: false,
          ),
        );

        // gluten is UNKNOWN, mjölk is FREE
        final recipe = recipeWith(
          'gluten_unknown_milk_free',
          makeTagResult(
            allergen: {
              'gluten': TriState.unknown,
              'mjölk': TriState.free,
            },
          ),
        );

        mockRecipeService.setRecipeState(
          recipes: [recipe],
          isInitialized: true,
        );

        final available = menuGenerator.availableRecipes;
        expect(
          available,
          isEmpty,
          reason:
              'gluten is UNKNOWN and includeUnknownInMenu is false so recipe should be excluded',
        );
      },
    );

    test(
      'should include recipe when one tracked allergen is UNKNOWN and tolerant mode is on',
      () {
        menuGenerator.filterByAllergens = true;

        // User tracks both, tolerant mode keeps UNKNOWN
        stubOwnPreferences(
          mockUserService,
          const UserAllergenPreferences(
            trackedAllergens: {'gluten', 'mjölk'},
            trackedDietary: {},
            includeUnknownInMenu: true,
          ),
        );

        // gluten is UNKNOWN, mjölk is FREE
        final recipe = recipeWith(
          'gluten_unknown_milk_free',
          makeTagResult(
            allergen: {
              'gluten': TriState.unknown,
              'mjölk': TriState.free,
            },
          ),
        );

        mockRecipeService.setRecipeState(
          recipes: [recipe],
          isInitialized: true,
        );

        final available = menuGenerator.availableRecipes;
        expect(available.length, equals(1));
        expect(available.first.id, equals('gluten_unknown_milk_free'));
      },
    );

    test(
      'should filter correctly across a mixed set of recipes with multiple tracked allergens',
      () {
        menuGenerator.filterByAllergens = true;

        stubOwnPreferences(
          mockUserService,
          const UserAllergenPreferences(
            trackedAllergens: {'gluten', 'mjölk'},
            trackedDietary: {},
            includeUnknownInMenu: false,
          ),
        );

        final allFree = recipeWith(
          'all_free',
          makeTagResult(
            allergen: {
              'gluten': TriState.free,
              'mjölk': TriState.free,
            },
          ),
        );
        final oneContains = recipeWith(
          'one_contains',
          makeTagResult(
            allergen: {
              'gluten': TriState.free,
              'mjölk': TriState.contains,
            },
          ),
        );
        final oneUnknown = recipeWith(
          'one_unknown',
          makeTagResult(
            allergen: {
              'gluten': TriState.unknown,
              'mjölk': TriState.free,
            },
          ),
        );
        final bothContains = recipeWith(
          'both_contains',
          makeTagResult(
            allergen: {
              'gluten': TriState.contains,
              'mjölk': TriState.contains,
            },
          ),
        );

        mockRecipeService.setRecipeState(
          recipes: [allFree, oneContains, oneUnknown, bothContains],
          isInitialized: true,
        );

        final available = menuGenerator.availableRecipes;
        // Strict mode: only all-FREE passes
        expect(available.length, equals(1));
        expect(available.first.id, equals('all_free'));
      },
    );

    test(
      'should pass UNKNOWN recipes in tolerant mode but still reject CONTAINS',
      () {
        menuGenerator.filterByAllergens = true;

        stubOwnPreferences(
          mockUserService,
          const UserAllergenPreferences(
            trackedAllergens: {'gluten', 'mjölk'},
            trackedDietary: {},
            includeUnknownInMenu: true,
          ),
        );

        final allFree = recipeWith(
          'all_free',
          makeTagResult(
            allergen: {
              'gluten': TriState.free,
              'mjölk': TriState.free,
            },
          ),
        );
        final oneContains = recipeWith(
          'one_contains',
          makeTagResult(
            allergen: {
              'gluten': TriState.free,
              'mjölk': TriState.contains,
            },
          ),
        );
        final oneUnknown = recipeWith(
          'one_unknown',
          makeTagResult(
            allergen: {
              'gluten': TriState.unknown,
              'mjölk': TriState.free,
            },
          ),
        );

        mockRecipeService.setRecipeState(
          recipes: [allFree, oneContains, oneUnknown],
          isInitialized: true,
        );

        final available = menuGenerator.availableRecipes;
        final availableIds = available.map((r) => r.id).toSet();
        // Tolerant mode: FREE and UNKNOWN pass, CONTAINS still rejected
        expect(availableIds, equals({'all_free', 'one_unknown'}));
      },
    );
  });

  group('MenuGenerator - SwapResult and Smart Swap', () {
    TagResult makeTagResult({
      Set<String>? tags,
      Map<String, TriState>? dietary,
      Map<String, TriState>? allergen,
    }) {
      return TagResult(
        tags: tags ?? {},
        allergenStatus: allergen ?? {},
        dietaryStatus: dietary ?? {},
        coverage: 1.0,
        generatedAt: DateTime.now(),
      );
    }

    Recipe recipeWith(
      String id, {
      String mealType = 'Middag',
      Set<String>? tags,
      DateTime? lastCookedAt,
      bool isFavorite = false,
    }) {
      final base = RecipeFactory.build(
        id: id,
        title: id,
        mealType: mealType,
        lastCookedAt: lastCookedAt,
      );
      return Recipe(
        core: base.core.copyWith(
          tagResult: makeTagResult(tags: tags),
          isFavorite: isFavorite,
        ),
        type: base.type,
      );
    }

    test('should return SwapResult with alternatives count', () async {
      final current = recipeWith('current', mealType: 'Middag');
      final alt1 = recipeWith('alt1', mealType: 'Middag');
      final alt2 = recipeWith('alt2', mealType: 'Middag');
      final alt3 = recipeWith('alt3', mealType: 'Middag');

      mockRecipeService.setRecipeState(
        recipes: [current, alt1, alt2, alt3],
        isInitialized: true,
      );

      final result = await menuGenerator.swapSingleRecipe(
        current,
        'Middag',
        {
          'Middag': [current],
        },
      );

      expect(result.recipe, isNotNull);
      expect(result.recipe!.id, isNot('current'));
      // 3 alternatives total, picked 1, so 2 remaining
      expect(result.alternativesRemaining, equals(2));
      expect(result.exhaustedMessage, isNull);
    });

    test('should return exhausted message when no alternatives', () async {
      final current = recipeWith('current', mealType: 'Middag');

      mockRecipeService.setRecipeState(
        recipes: [current],
        isInitialized: true,
      );

      final result = await menuGenerator.swapSingleRecipe(
        current,
        'Middag',
        {
          'Middag': [current],
        },
      );

      expect(result.recipe, isNull);
      expect(result.alternativesRemaining, equals(0));
      expect(result.exhaustedMessage, isNotNull);
      expect(result.exhaustedMessage, contains('alternativ'));
    });

    test('should prefer same cuisine when useSmartSwap is true', () async {
      menuGenerator.useSmartSwap = true;

      final current = recipeWith(
        'current',
        mealType: 'Middag',
        tags: {'italiensk'},
      );
      final sameCuisine = recipeWith(
        'same_cuisine',
        mealType: 'Middag',
        tags: {'italiensk'},
      );
      final diffCuisine = recipeWith(
        'diff_cuisine',
        mealType: 'Middag',
        tags: {'thailändsk'},
      );

      mockRecipeService.setRecipeState(
        recipes: [current, sameCuisine, diffCuisine],
        isInitialized: true,
      );

      // Run multiple times to confirm consistency
      var sameCuisineCount = 0;
      for (var i = 0; i < 20; i++) {
        final result = await menuGenerator.swapSingleRecipe(
          current,
          'Middag',
          {
            'Middag': [current],
          },
        );
        if (result.recipe?.id == 'same_cuisine') sameCuisineCount++;
      }

      // With +3 score for same cuisine, it should be picked most of the time
      expect(sameCuisineCount, greaterThan(15));
    });

    test('should pick randomly when useSmartSwap is false', () async {
      menuGenerator.useSmartSwap = false;

      final current = recipeWith(
        'current',
        mealType: 'Middag',
        tags: {'italiensk'},
      );
      final alt1 = recipeWith('alt1', mealType: 'Middag', tags: {'italiensk'});
      final alt2 = recipeWith('alt2', mealType: 'Middag', tags: {'thailändsk'});

      mockRecipeService.setRecipeState(
        recipes: [current, alt1, alt2],
        isInitialized: true,
      );

      // Run multiple times - should get both alternatives
      final picked = <String>{};
      for (var i = 0; i < 30; i++) {
        final result = await menuGenerator.swapSingleRecipe(
          current,
          'Middag',
          {
            'Middag': [current],
          },
        );
        if (result.recipe != null) picked.add(result.recipe!.id);
      }

      expect(picked, contains('alt1'));
      expect(picked, contains('alt2'));

      // Reset
      menuGenerator.useSmartSwap = true;
    });

    test('should not swap to recipes already in menu', () async {
      final current = recipeWith('current', mealType: 'Middag');
      final inMenu = recipeWith('in_menu', mealType: 'Middag');
      final available = recipeWith('available', mealType: 'Middag');

      mockRecipeService.setRecipeState(
        recipes: [current, inMenu, available],
        isInitialized: true,
      );

      final result = await menuGenerator.swapSingleRecipe(
        current,
        'Middag',
        {
          'Middag': [current, inMenu],
        },
      );

      expect(result.recipe, isNotNull);
      expect(result.recipe!.id, equals('available'));
      expect(result.alternativesRemaining, equals(0));
    });
  });

  group('MenuGenerator - Prompt Keyword Filtering', () {
    test('should detect favoriter keyword in prompts', () {
      expect(
        menuGenerator.isPromptOptimal('veckomeny med favoriter'),
        isTrue,
      );
    });

    test('should detect senaste keyword in prompts', () {
      expect(
        menuGenerator.isPromptOptimal('meny med senaste recept'),
        isTrue,
      );
    });

    test('suggestions should include favorites and recent', () {
      final suggestions = menuGenerator.getGenerationSuggestions();
      expect(suggestions, contains('Veckomeny från favoriter'));
      expect(suggestions, contains('Meny med senaste recept'));
    });
  });

  // BUT-1330: cross-week recent-used plumbing (`_recentlyUsedRecipeIds`).
  // Tested via the observable effect on the MenuService call — the recent set
  // is private, so we assert what gets threaded into generateMenuFromPrompt and
  // that graceful-degradation paths never block generation.
  group('MenuGenerator - Recent-used recipe plumbing (BUT-1318/1329)', () {
    // Tuesday inside ISO week 15, 2026 (week starts Mon 2026-04-06).
    final fixedNow = DateTime(2026, 4, 7, 9);
    final thisWeekStart = IsoWeekUtils.weekStartOf(fixedNow);
    final lastWeekStart = thisWeekStart.subtract(const Duration(days: 7));

    late _MockWeeklyMenuPlanService mockPlanService;

    WeeklyMenuPlan planWithRecipeIds(DateTime weekStart, List<String> ids) {
      final empty = WeeklyMenuPlan.empty(userId: 'u', date: weekStart);
      return empty.copyWith(
        entries: [
          for (final id in ids)
            WeeklyMenuPlanEntry.create(
              day: DayOfWeek.mon,
              slot: MealSlot.ovrigt,
              recipeId: id,
              recipeTitle: id,
            ),
        ],
      );
    }

    WeeklyMenuPlanRead ok(WeeklyMenuPlan plan) =>
        WeeklyMenuPlanRead(plan: plan, readFailed: false);

    MenuGenerator generatorWithPlanService(WeeklyMenuPlanService? planService) {
      return MenuGenerator(
        menuService: mockMenuService,
        recipeService: mockRecipeService,
        userService: mockUserService,
        weeklyMenuPlanService: planService,
      );
    }

    setUp(() {
      mockPlanService = _MockWeeklyMenuPlanService();
      mockMenuService.setGenerateMenuResult(createTestMenu());
    });

    test(
      'no plan service wired -> empty recent set, generation still proceeds',
      () async {
        final generator = generatorWithPlanService(null);

        final result = await generator.generateMenuFromPrompt('veckomeny');

        expect(result, isNotEmpty);
        expect(mockMenuService.lastRecentlyUsedRecipeIds, isEmpty);
      },
    );

    test(
      'plan-service read throws -> error swallowed, empty set, generation proceeds',
      () async {
        when(
          () => mockPlanService.readWeek(any()),
        ).thenThrow(StateError('boom — recent-plan read failed'));
        final generator = generatorWithPlanService(mockPlanService);

        final result = await generator.generateMenuFromPrompt('veckomeny');

        expect(
          result,
          isNotEmpty,
          reason: 'a recent-plan read failure must never block generation',
        );
        expect(mockMenuService.lastRecentlyUsedRecipeIds, isEmpty);
      },
    );

    test(
      'reads this-week + last-week plans under a fixed clock and unions their recipe ids',
      () async {
        when(
          () => mockPlanService.readWeek(thisWeekStart),
        ).thenAnswer((_) async => ok(planWithRecipeIds(thisWeekStart, ['r1'])));
        when(() => mockPlanService.readWeek(lastWeekStart)).thenAnswer(
          (_) async => ok(planWithRecipeIds(lastWeekStart, ['r2', 'r3'])),
        );
        final generator = generatorWithPlanService(mockPlanService);

        await withClock(Clock.fixed(fixedNow), () async {
          await generator.generateMenuFromPrompt('veckomeny');
        });

        // 1-2 week window only: this week + last week, no other weeks.
        verify(() => mockPlanService.readWeek(thisWeekStart)).called(1);
        verify(() => mockPlanService.readWeek(lastWeekStart)).called(1);
        verifyNoMoreInteractions(mockPlanService);
        expect(
          mockMenuService.lastRecentlyUsedRecipeIds,
          equals({'r1', 'r2', 'r3'}),
        );
      },
    );

    test('empty history -> empty set, generation still proceeds', () async {
      when(() => mockPlanService.readWeek(any())).thenAnswer((
        invocation,
      ) async {
        final week = invocation.positionalArguments.first as DateTime;
        return ok(WeeklyMenuPlan.empty(userId: 'u', date: week));
      });
      final generator = generatorWithPlanService(mockPlanService);

      await withClock(Clock.fixed(fixedNow), () async {
        final result = await generator.generateMenuFromPrompt('veckomeny');
        expect(result, isNotEmpty);
      });

      expect(mockMenuService.lastRecentlyUsedRecipeIds, isEmpty);
    });

    test(
      'BUT-1329: regenerateMenuSection threads the same recent set as full generation',
      () async {
        when(
          () => mockPlanService.readWeek(thisWeekStart),
        ).thenAnswer((_) async => ok(planWithRecipeIds(thisWeekStart, ['r1'])));
        when(
          () => mockPlanService.readWeek(lastWeekStart),
        ).thenAnswer((_) async => ok(planWithRecipeIds(lastWeekStart, ['r2'])));
        final generator = generatorWithPlanService(mockPlanService);
        mockMenuService.setGenerateMenuResult({
          'Monday': [RecipeFactory.build(title: 'New')],
        });

        await withClock(Clock.fixed(fixedNow), () async {
          await generator.regenerateMenuSection('Monday', createTestMenu());
        });

        expect(
          mockMenuService.lastRecentlyUsedRecipeIds,
          equals({'r1', 'r2'}),
          reason: 'a single-slot re-roll must get cross-week freshness too',
        );
      },
    );

    test(
      'BUT-1329: regenerateMenuSection with no plan service passes empty set',
      () async {
        final generator = generatorWithPlanService(null);
        mockMenuService.setGenerateMenuResult({
          'Monday': [RecipeFactory.build(title: 'New')],
        });

        await generator.regenerateMenuSection('Monday', createTestMenu());

        expect(mockMenuService.lastRecentlyUsedRecipeIds, isEmpty);
      },
    );

    test(
      'a clean read of both weeks leaves lastRecencyReadFailed false',
      () async {
        when(() => mockPlanService.readWeek(any())).thenAnswer((i) async {
          final week = i.positionalArguments.first as DateTime;
          return ok(WeeklyMenuPlan.empty(userId: 'u', date: week));
        });
        final generator = generatorWithPlanService(mockPlanService);

        await generator.generateMenuFromPrompt('veckomeny');

        expect(generator.lastRecencyReadFailed, isFalse);
      },
    );

    test(
      'a week whose read did not answer is reported, ids from the other week still count',
      () async {
        when(() => mockPlanService.readWeek(thisWeekStart)).thenAnswer(
          (_) async => ok(planWithRecipeIds(thisWeekStart, ['r1'])),
        );
        when(() => mockPlanService.readWeek(lastWeekStart)).thenAnswer(
          (_) async => WeeklyMenuPlanRead(
            plan: WeeklyMenuPlan.empty(userId: 'u', date: lastWeekStart),
            readFailed: true,
          ),
        );
        final generator = generatorWithPlanService(mockPlanService);

        await withClock(Clock.fixed(fixedNow), () async {
          await generator.generateMenuFromPrompt('veckomeny');
        });

        expect(generator.lastRecencyReadFailed, isTrue);
        expect(mockMenuService.lastRecentlyUsedRecipeIds, equals({'r1'}));
      },
    );

    test('a throwing read is reported as failed too', () async {
      when(
        () => mockPlanService.readWeek(any()),
      ).thenThrow(StateError('boom'));
      final generator = generatorWithPlanService(mockPlanService);

      await generator.generateMenuFromPrompt('veckomeny');

      expect(generator.lastRecencyReadFailed, isTrue);
    });

    test(
      'a new generation with a clean read clears an earlier failure',
      () async {
        var fail = true;
        when(() => mockPlanService.readWeek(any())).thenAnswer((i) async {
          final week = i.positionalArguments.first as DateTime;
          return WeeklyMenuPlanRead(
            plan: WeeklyMenuPlan.empty(userId: 'u', date: week),
            readFailed: fail,
          );
        });
        final generator = generatorWithPlanService(mockPlanService);

        await generator.generateMenuFromPrompt('veckomeny');
        expect(generator.lastRecencyReadFailed, isTrue);
        fail = false;
        await generator.generateMenuFromPrompt('veckomeny');
        expect(generator.lastRecencyReadFailed, isFalse);
      },
    );

    test('no plan service wired is not a failure', () async {
      final generator = generatorWithPlanService(null);

      await generator.generateMenuFromPrompt('veckomeny');

      expect(generator.lastRecencyReadFailed, isFalse);
    });
  });

  // A single-section re-roll rebuilds its scoring context from scratch so it
  // scores against the LIVE pantry (founder decision 2026-07-12, reverting the
  // BUT-1455 within-session cache): every re-roll re-reads the pantry. The
  // pantry read is the observable hot-path I/O, so we assert its call count.
  group('MenuGenerator - Re-roll reads the live pantry', () {
    late _MockPantryService mockPantry;

    setUp(() {
      registerFallbackValue(<Recipe>[]);
      mockPantry = _MockPantryService();
      when(
        () => mockPantry.getMatchingRecipes(any(), any()),
      ).thenAnswer((_) async => const []);
      // The pantry read only fires when a user id is present.
      when(() => mockUserService.currentUserId).thenReturn('u1');
      // The generator resolves PantryService through the PRODUCTION
      // ServiceLocator (a DIContainer over the shared GetIt.instance), so both
      // register the mock into that GetIt and point the production locator at
      // it. Reset afterwards so other groups see an uninitialized locator.
      TestServiceLocator.registerSingleton<PantryService>(mockPantry);
      prod.ServiceLocator.initialize(DIContainer());
      addTearDown(() {
        prod.ServiceLocator.reset();
        TestServiceLocator.unregister<PantryService>();
      });

      mockMenuService.setGenerateMenuResult({
        'Monday': [RecipeFactory.build(title: 'New Monday')],
      });
    });

    test(
      're-roll after a full generation re-reads the pantry (live, not cached)',
      () async {
        final menu = await menuGenerator.generateMenuFromPrompt('veckomeny');
        // The full generation builds the context once.
        verify(() => mockPantry.getMatchingRecipes(any(), any())).called(1);

        await menuGenerator.regenerateMenuSection('Monday', menu);

        // The re-roll rebuilt the context against the live pantry — a fresh
        // read fired even though the pool is unchanged.
        verify(() => mockPantry.getMatchingRecipes(any(), any())).called(1);
      },
    );

    test(
      're-roll re-reads the pantry after the recipe pool changed',
      () async {
        final menu = await menuGenerator.generateMenuFromPrompt('veckomeny');
        verify(() => mockPantry.getMatchingRecipes(any(), any())).called(1);

        // A new recipe enters the library; the re-roll rebuilds against the
        // live pantry regardless (fresh pantry read).
        mockRecipeService.setRecipeState(
          isInitialized: true,
          recipes: [
            RecipeFactory.build(id: 'recipe_1', title: 'Pasta'),
            RecipeFactory.build(id: 'recipe_2', title: 'Soup'),
            RecipeFactory.build(id: 'recipe_3', title: 'Salad'),
            RecipeFactory.build(id: 'recipe_4', title: 'Tacos'),
          ],
        );

        await menuGenerator.regenerateMenuSection('Monday', menu);

        verify(() => mockPantry.getMatchingRecipes(any(), any())).called(1);
      },
    );

    test(
      're-roll without a prior generation builds a fresh context',
      () async {
        // No generation ran this session → the re-roll builds its own context
        // against the live pantry.
        await menuGenerator.regenerateMenuSection('Monday', createTestMenu());

        verify(() => mockPantry.getMatchingRecipes(any(), any())).called(1);
      },
    );
  });

  group('MenuGenerator - saved weekly rules (BUT-2490)', () {
    late _RuleMenuService menuService;
    late MenuGenerator generator;

    final fish = RecurringDayRule(
      day: DayOfWeek.mon,
      meal: MealSlot.middag,
      text: 'Fisk',
    );
    final soup = RecurringDayRule(
      day: DayOfWeek.tue,
      meal: MealSlot.middag,
      text: 'Soppa',
    );
    final regenerated = <String, List<Recipe>>{
      'Middag': [RecipeFactory.build(id: 'new', title: 'New')],
    };

    void userHasRules(List<RecurringDayRule> rules) {
      when(() => mockUserService.currentUserProfile).thenReturn(
        UserProfile(
          uid: 'u1',
          displayName: 'Test',
          email: 'test@example.com',
          joinedAt: DateTime(2026),
          lastActiveAt: DateTime(2026),
          settingsMerged: true,
          recurringDayRules: rules,
        ),
      );
    }

    setUp(() {
      registerFallbackValue(<Recipe>[]);
      registerFallbackValue(const <String>{});
      registerFallbackValue(MenuScoringContext.empty);
      menuService = _RuleMenuService();
      generator = MenuGenerator(
        menuService: menuService,
        recipeService: mockRecipeService,
        userService: mockUserService,
      );
      when(() => menuService.lastUnmatchedRuleIds).thenReturn(const []);
      when(
        () => menuService.generateMenuFromPrompt(
          any(),
          any(),
          recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
          scoringContext: any(named: 'scoringContext'),
          onlyMeal: any(named: 'onlyMeal'),
        ),
      ).thenAnswer((_) async => regenerated);
      when(
        () => menuService.generateMenuFromPromptWithoutRules(
          any(),
          any(),
          recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
          scoringContext: any(named: 'scoringContext'),
          onlyMeal: any(named: 'onlyMeal'),
        ),
      ).thenAnswer((_) async => regenerated);
    });

    Future<Map<String, List<Recipe>>> withCall(String prompt) =>
        menuService.generateMenuFromPrompt(
          prompt,
          any(),
          recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
          scoringContext: any(named: 'scoringContext'),
          onlyMeal: any(named: 'onlyMeal'),
        );
    Future<Map<String, List<Recipe>>> withoutCall(String prompt) =>
        menuService.generateMenuFromPromptWithoutRules(
          prompt,
          any(),
          recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
          scoringContext: any(named: 'scoringContext'),
          onlyMeal: any(named: 'onlyMeal'),
        );

    void verifyOnly({required bool withRules, required String prompt}) {
      verify(
        () => withRules ? withCall(prompt) : withoutCall(prompt),
      ).called(1);
      verifyNever(
        () => withRules ? withoutCall(prompt) : withCall(prompt),
      );
    }

    test('the rules the service found no recipe for are reported, a paused '
        'one is left out', () async {
      userHasRules([fish, soup.copyWith(paused: true)]);
      when(
        () => menuService.lastUnmatchedRuleIds,
      ).thenReturn([fish.id, soup.id]);

      await generator.generateMenuFromPrompt('3 middagar');

      expect(generator.lastUnmatchedRules, [fish]);
    });

    test(
      'a failed generation does not repeat the last one\'s misses',
      () async {
        userHasRules([fish]);
        when(() => menuService.lastUnmatchedRuleIds).thenReturn([fish.id]);
        await generator.generateMenuFromPrompt('3 middagar');
        expect(generator.lastUnmatchedRules, [fish]);

        when(
          () => menuService.generateMenuFromPrompt(
            any(),
            any(),
            recentlyUsedRecipeIds: any(named: 'recentlyUsedRecipeIds'),
            scoringContext: any(named: 'scoringContext'),
            onlyMeal: any(named: 'onlyMeal'),
          ),
        ).thenThrow(StateError('boom'));

        await expectLater(
          generator.generateMenuFromPrompt('3 middagar'),
          throwsStateError,
        );
        expect(generator.lastUnmatchedRules, isEmpty);
      },
    );

    test('re-running the user\'s own prompt keeps the rules', () async {
      userHasRules([fish]);

      await generator.regenerateMenuSection(
        'Middag',
        createTestMenu(),
        originalPrompt: '3 middagar',
      );

      verifyOnly(withRules: true, prompt: '3 middagar');
    });

    test('a live menu (applyRecurringRules false) leaves the rules out, '
        'whatever the prompt', () async {
      userHasRules([fish]);

      await generator.regenerateMenuSection(
        'Middag',
        createTestMenu(),
        originalPrompt: '3 middagar',
        applyRecurringRules: false,
      );

      verifyOnly(withRules: false, prompt: '3 middagar');
    });

    test('the count-only fallback prompt leaves an active rule out, so its '
        'dish is not counted twice', () async {
      userHasRules([fish]);

      await generator.regenerateMenuSection('Middag', createTestMenu());

      verifyOnly(withRules: false, prompt: '1 Middag');
    });

    test('with no active rule the fallback prompt takes the ordinary '
        'call', () async {
      userHasRules([fish.copyWith(paused: true)]);

      await generator.regenerateMenuSection('Middag', createTestMenu());

      verifyOnly(withRules: true, prompt: '1 Middag');
    });
  });
}
