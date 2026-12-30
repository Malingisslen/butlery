/// BUT-2795: Full English recipe support across nutrition, units, portions,
/// allergen choices (ht1-29), dislikes/denied foods, method/dish tags, and
/// canonical ingredientId shopping-list grouping.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/constants/preparation_words.dart';
import 'package:butlery/models/menu/dislike_vocabulary.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/nutrition/nutrition_amount.dart';
import 'package:butlery/services/nutrition/nutrition_calculator.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/services/parsing/yield_portions.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/services/tagging/ingredient_line_weigher.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_method.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/utils/text/unit_definitions.dart';
import 'package:flutter_test/flutter_test.dart';

Recipe _recipe(
  String id,
  List<String> lines, {
  String title = 'English Test Recipe',
  List<String> instructions = const ['Cook and serve.'],
  List<RecipeIngredient>? structured,
  int? portions = 4,
}) => Recipe(
  core: RecipeCore(
    id: id,
    title: title,
    description: '',
    ingredients: lines,
    structuredIngredients: structured,
    instructions: instructions,
    mealType: 'Middag',
    portions: portions,
  ),
  type: RecipeType.personal,
);

/// Minimal real-snapshot repository over `scripts/crf/data/firebase_ingredients.json`
/// so choice-line allergen tests exercise the real ingredient registry.
class _SnapshotIngredientRepo implements IngredientRepository {
  _SnapshotIngredientRepo(List<IngredientData> rows) {
    for (final row in rows) {
      _byId[row.id] = row;
      void addKey(String raw) {
        final key = IngredientLookupService.cleanForLookup(raw);
        if (key.isEmpty) return;
        _byKey.putIfAbsent(key, () => []).add(row);
      }

      addKey(row.swedish);
      if (row.english.isNotEmpty) addKey(row.english);
      for (final a in row.aliasesSv) {
        for (final part in a.split(',')) {
          addKey(part);
        }
      }
      for (final a in row.aliasesEn) {
        for (final part in a.split(',')) {
          addKey(part);
        }
      }
    }
  }

  final Map<String, IngredientData> _byId = {};
  final Map<String, List<IngredientData>> _byKey = {};

  @override
  Future<IngredientData?> getById(String id) async => _byId[id];

  @override
  Future<IngredientData?> getByIdFromServer(String id) async => _byId[id];

  @override
  Future<IngredientData?> findByName(
    String name, {
    String language = 'sv',
  }) async => _byKey[name]?.first;

  @override
  Future<List<IngredientData>> findByAlias(String alias) async =>
      _byKey[alias] ?? const [];

  @override
  Future<Set<String>> idsForKey(String key) async => {
    for (final row in _byKey[key] ?? const <IngredientData>[]) row.id,
  };

  @override
  Future<Set<String>> idsNear(String key) async => const {};

  @override
  Future<List<IngredientData>> searchIngredients(
    String query, {
    int limit = 20,
  }) async => const [];

  @override
  Future<List<IngredientData>> getByGroup(String groupPath) async => const [];

  @override
  Future<List<IngredientData>> getByProperty(String property) async => const [];

  @override
  Future<List<IngredientData>> getAll() async => _byId.values.toList();

  @override
  Stream<List<IngredientData>> watchAll() =>
      Stream.value(_byId.values.toList());

  @override
  Future<bool> exists(String id) async => _byId.containsKey(id);

  @override
  Future<int> count() async => _byId.length;
}

class _EmptyUserIngredientRepo implements UserIngredientRepository {
  @override
  Future<IngredientData?> getById(String userId, String ingredientId) async =>
      null;

  @override
  Future<IngredientData?> findByName(String userId, String name) async => null;

  @override
  Future<List<IngredientData>> getAll(String userId) async => const [];

  @override
  Future<IngredientData> create(
    String userId,
    IngredientData ingredient,
  ) async => ingredient;

  @override
  Future<void> update(String userId, IngredientData ingredient) async {}

  @override
  Future<void> delete(String userId, String ingredientId) async {}

  @override
  Stream<List<IngredientData>> watchAll(String userId) => const Stream.empty();
}

void main() {
  late NutritionTable table;
  late List<IngredientData> snapshotRows;

  setUpAll(() {
    table = NutritionTable.fromJsonStrings(
      foodsJson: File('assets/data/livsmedel_naring.json').readAsStringSync(),
      matchingJson: File(
        'assets/data/naring_matchning.json',
      ).readAsStringSync(),
    );
    final raw =
        jsonDecode(
              File(
                'scripts/crf/data/firebase_ingredients.json',
              ).readAsStringSync(),
            )
            as List<dynamic>;
    snapshotRows = [
      for (final item in raw.cast<Map<String, dynamic>>())
        IngredientData(
          id: item['id'] as String,
          swedish: item['swedish'] as String,
          english: (item['english'] as String?) ?? '',
          group: (item['group'] as String?) ?? 'other',
          properties: ((item['properties'] as List?) ?? const [])
              .cast<String>()
              .toSet(),
          aliasesSv: ((item['aliasesSv'] as List?) ?? const []).cast<String>(),
          aliasesEn: ((item['aliasesEn'] as List?) ?? const []).cast<String>(),
          searchTerms: ((item['searchTerms'] as List?) ?? const [])
              .cast<String>(),
        ),
    ];
  });

  group('English nutrition coverage & US units', () {
    test('every core English staple matches in naring_matchning.json', () {
      const staples = [
        '1 cup milk',
        '1 stick butter',
        '2 cups flour',
        '1 cup all-purpose flour',
        '2 tbsp sugar',
        '1 tsp salt',
        '2 tbsp olive oil',
        '2 cloves garlic',
        '1 onion',
        '1 yellow onion',
        '1 lb chicken breast',
        '8 oz salmon',
        '2 eggs',
        '1 cup heavy cream',
        '2 tbsp soy sauce',
        '1 cup rice',
        '200 g pasta',
        '2 tomatoes',
        '100 g cheese',
        '50 g parmesan',
        '4 slices tofu',
        '1 can black beans',
      ];
      final summary = NutritionCalculator(table: table).calculate(
        ingredients: [for (final s in staples) RecipeIngredient.rawOnly(s)],
        portions: 4,
      );
      for (var i = 0; i < staples.length; i++) {
        final line = summary.lines[i];
        expect(
          line.status,
          NutritionLineStatus.counted,
          reason: '${staples[i]} -> ${line.status} (${line.food?.name})',
        );
        expect(line.grams, greaterThan(0), reason: staples[i]);
      }
      expect(summary.total.kcal, greaterThan(2500));
    });

    test('English unit weights match expected grams', () {
      final calc = NutritionCalculator(table: table);
      double? gramsOf(String line) => calc
          .calculate(ingredients: [RecipeIngredient.rawOnly(line)], portions: 4)
          .lines
          .single
          .grams;

      expect(gramsOf('1 cup milk'), closeTo(244.11, 0.5));
      expect(gramsOf('2 cloves garlic'), closeTo(10, 1e-6));
      expect(gramsOf('2 cloves of garlic'), closeTo(10, 1e-6));
      expect(gramsOf('4 slices tofu'), closeTo(100, 1e-6));
      expect(gramsOf('1 stick butter'), closeTo(113, 0.5));
      expect(gramsOf('2 tbsp olive oil'), closeTo(27, 0.1));
      expect(gramsOf('1 tsp sugar'), closeTo(4.25, 0.1));
      expect(gramsOf('1 can black beans'), closeTo(250, 1e-6));

      final pinch = calc
          .calculate(
            ingredients: [RecipeIngredient.rawOnly('1 pinch salt')],
            portions: 4,
          )
          .lines
          .single;
      expect(pinch.status, NutritionLineStatus.notIncluded);
      expect(pinch.minor, isTrue);
    });

    test(
      'UnitDefinitions.baseFactor supports tbsp, tsp, pint, quart, gallon',
      () {
        expect(UnitDefinitions.baseFactor('tbsp'), (15.0, 'ml'));
        expect(UnitDefinitions.baseFactor('tablespoon'), (15.0, 'ml'));
        expect(UnitDefinitions.baseFactor('tablespoons'), (15.0, 'ml'));
        expect(UnitDefinitions.baseFactor('tsp'), (5.0, 'ml'));
        expect(UnitDefinitions.baseFactor('teaspoon'), (5.0, 'ml'));
        expect(UnitDefinitions.baseFactor('teaspoons'), (5.0, 'ml'));
        expect(UnitDefinitions.baseFactor('pint'), (473.0, 'ml'));
        expect(UnitDefinitions.baseFactor('quart'), (946.0, 'ml'));
        expect(UnitDefinitions.baseFactor('gallon'), (3790.0, 'ml'));
      },
    );

    test('NutritionAmount weighs stick via fallback when table lacks unit', () {
      const butterNoStick = IngredientMatch(foodId: 29, gramsPerDl: 95);
      expect(
        NutritionAmount.grams(amount: 1, unit: 'stick', match: butterNoStick),
        closeTo(112.575, 0.5),
      );
      const celery = IngredientMatch(foodId: 321, gramsPerUnit: {'stjälk': 40});
      expect(
        NutritionAmount.grams(amount: 2, unit: 'sticks', match: celery),
        80,
      );
    });

    test('IngredientLineWeigher weighs English recipe lines for tagging', () {
      final lines = [
        '1 cup milk',
        '2 cloves garlic',
        '4 slices tofu',
        '1 stick butter',
        '2 tbsp olive oil',
        '1 lb chicken breast',
      ];
      final repo = _SnapshotIngredientRepo(snapshotRows);
      final lookupSvc = IngredientLookupService(
        ingredientRepository: repo,
        userIngredientRepository: _EmptyUserIngredientRepo(),
      );
      return lookupSvc.lookupFromRaw(lines).then((lookup) {
        final weighed = IngredientLineWeigher.weigh(
          lookup: lookup,
          recipe: _recipe('en', lines),
          lookedUp: lines,
          table: table,
        );
        final grams = [for (final l in weighed.lines) l.grams];
        expect(grams[0], closeTo(244.11, 0.5));
        expect(grams[1], closeTo(10, 1e-6));
        expect(grams[2], closeTo(100, 1e-6));
        expect(grams[3], closeTo(113, 0.5));
        expect(grams[4], closeTo(27, 0.1));
        expect(grams[5], closeTo(454, 0.5));
      });
    });

    test('portionsInText reads English serving phrases without false hits', () {
      expect(portionsInText('4 servings'), 4);
      expect(portionsInText('4-6 servings'), 4);
      expect(portionsInText('Serves 4'), 4);
      expect(portionsInText('Serves 4 to 6'), 4);
      expect(portionsInText('Serves: 6'), 6);
      expect(portionsInText('Yield: 4 servings'), 4);
      expect(portionsInText('Yields: 6-8 servings'), 6);
      expect(portionsInText('Yield: 24 cookies'), isNull);
      expect(makesInText('Yield: 24 cookies'), '24 cookies');
    });
  });

  group('English allergen choices (ht1-29)', () {
    Future<HouseholdVerdict> verdictFor(
      List<String> lines, {
      required Set<String> allergens,
    }) async {
      final repo = _SnapshotIngredientRepo(snapshotRows);
      final lookupSvc = IngredientLookupService(
        ingredientRepository: repo,
        userIngredientRepository: _EmptyUserIngredientRepo(),
      );
      final lookup = await lookupSvc.lookupFromRaw(lines);
      final recipe = _recipe('ht1-29', lines);
      final tagResult = TagGenerator().generate(
        ingredients: lookup,
        recipe: recipe,
      );
      return AllergenVerdict.forHousehold(
        recipe.copyWith(tagResult: tagResult),
        allergens: allergens,
        diets: const {},
      );
    }

    test(
      'ht1-29: "2 tbsp soy sauce or tamari" is freeWithChoice for gluten',
      () async {
        final v = await verdictFor(
          [
            '2 tbsp soy sauce or tamari',
            '1 cup rice',
            '2 cloves garlic',
          ],
          allergens: const {'gluten'},
        );
        expect(v.allergens['gluten']?.verdict, ChoiceVerdict.freeWithChoice);
        expect(v.allergens['gluten']?.picks[0]?.name, 'tamari');
      },
    );

    test(
      'ht1-29: "2 tbsp soy sauce or gluten-free tamari" is freeWithChoice for gluten',
      () async {
        final v = await verdictFor(
          [
            '2 tbsp soy sauce or gluten-free tamari',
            '1 cup rice',
            '2 cloves garlic',
          ],
          allergens: const {'gluten'},
        );
        expect(v.allergens['gluten']?.verdict, ChoiceVerdict.freeWithChoice);
      },
    );

    test('safety: "200 g gluten-free pasta" is never free of gluten', () async {
      final v = await verdictFor(
        [
          '200 g gluten-free pasta',
          '2 tbsp olive oil',
        ],
        allergens: const {'gluten'},
      );
      expect(v.allergens['gluten']?.verdict, ChoiceVerdict.unknown);
    });
  });

  group('English dislikes, denied foods & preparation words', () {
    test(
      'DislikeVocabulary catches English ingredient lines without false hits',
      () {
        bool hits(String key, String line) =>
            DislikeVocabulary.recipeContainsAny(_recipe('d', [line]), {key});

        expect(hits('lök', '1 yellow onion, diced'), isTrue);
        expect(hits('lök', '2 shallots, minced'), isTrue);
        expect(hits('lök', '3 scallions, sliced'), isTrue);
        expect(hits('lök', '1 leek'), isTrue);
        expect(hits('lök', '2 cloves garlic'), isFalse);

        expect(hits('vitlök', '2 garlic cloves, minced'), isTrue);
        expect(hits('vitlök', '1 yellow onion'), isFalse);

        expect(hits('koriander', '1 bunch fresh cilantro'), isTrue);
        expect(hits('koriander', '1 tsp ground coriander'), isTrue);

        expect(hits('svamp', '250 g mushrooms, sliced'), isTrue);
        expect(hits('svamp', '100 g chanterelles'), isTrue);

        expect(hits('oliver', '10 kalamata olives'), isTrue);
        expect(hits('oliver', '2 tbsp olive oil'), isFalse);

        expect(hits('paprika', '1 red bell pepper, diced'), isTrue);
        expect(hits('paprika', '1 tsp smoked paprika'), isFalse);
        expect(hits('paprika', '1 tsp black pepper'), isFalse);

        expect(hits('aubergine', '1 medium eggplant'), isTrue);
        expect(hits('rödbetor', '3 roasted beets'), isTrue);
        expect(hits('blåmögelost', '100 g blue cheese'), isTrue);
        expect(hits('russin', '1/2 cup raisins'), isTrue);
      },
    );

    test(
      'DeniedFood filters English recipes for Swedish dislikes & allergens',
      () {
        final enOnion = _recipe('o', ['1 yellow onion', '2 cloves garlic']);
        final enCilantro = _recipe('c', ['1 bunch fresh cilantro', '1 lime']);
        final enMushrooms = _recipe('m', ['200 g sliced mushrooms']);
        final enChicken = _recipe('ch', ['1 lb chicken breast']);

        expect(DeniedFood.isIn(enOnion, 'lok'), isTrue);
        expect(DeniedFood.isIn(enOnion, 'vitlok'), isTrue);
        expect(DeniedFood.isIn(enCilantro, 'koriander'), isTrue);
        expect(DeniedFood.isIn(enMushrooms, 'svamp'), isTrue);
        expect(DeniedFood.isIn(enChicken, 'kyckling'), isTrue);
        expect(DeniedFood.isIn(enCilantro, 'lok'), isFalse);

        expect(DeniedFood.allergenOf('soy', const {}), 'soja');
        expect(DeniedFood.allergenOf('celery', const {}), 'selleri');
        expect(DeniedFood.allergenOf('mustard', const {}), 'senap');
        expect(DeniedFood.allergenOf('sesame', const {}), 'sesam');
        expect(DeniedFood.allergenNamed('sesame', const {}), 'sesam');
        expect(DeniedFood.allergenOf('tahini', const {}), 'sesam');
        expect(DeniedFood.allergenNamed('tahini', const {}), isNull);
        expect(DeniedFood.allergenOf('almond', const {}), 'trädnötter');
        expect(DeniedFood.allergenOf('barley', const {}), 'gluten');
        expect(DeniedFood.allergenOf('oyster', const {}), 'blötdjur');
        expect(DeniedFood.allergenOf('lobster', const {}), 'kräftdjur');
      },
    );

    test('PreparationWords recognizes English prep and size descriptors', () {
      for (final word in ['chopped', 'diced', 'minced', 'sliced', 'large']) {
        expect(PreparationWords.shouldRemove(word), isTrue, reason: word);
      }
      expect(PreparationWords.shouldRemove('or'), isTrue);
      // Product words stay preserved.
      expect(PreparationWords.shouldRemove('ground'), isFalse);
      expect(PreparationWords.shouldRemove('gluten-free'), isFalse);
    });
  });

  group('English cooking method & dish type tags', () {
    test('oven/bake/roast/°F give ugnsbakad, baking powder/soda do not', () {
      expect(
        Phase1MethodCalculator.calculateCookingMethodTags([
          'Preheat oven to 400°F and bake for 25 minutes.',
        ]),
        contains('ugnsbakad'),
      );
      expect(
        Phase1MethodCalculator.calculateCookingMethodTags([
          'Roast vegetables at 375 degrees F until tender.',
        ]),
        contains('ugnsbakad'),
      );
      expect(
        Phase1MethodCalculator.calculateCookingMethodTags([
          'Whisk flour, baking powder, baking soda, and milk in a bowl.',
        ]),
        isNot(contains('ugnsbakad')),
      );
      expect(
        Phase1MethodCalculator.calculateCookingMethodTags([
          'Heat in the microwave oven for 2 minutes.',
        ]),
        isNot(contains('ugnsbakad')),
      );
    });

    test('English fry, simmer, boil, deep-fry, stir-fry, steam, poach', () {
      expect(
        Phase1MethodCalculator.calculateCookingMethodTags([
          'Sauté onions in olive oil, then simmer for 20 minutes.',
        ]),
        containsAll(['stekt', 'kokt']),
      );
      expect(
        Phase1MethodCalculator.calculateCookingMethodTags([
          'Stek löken i olja tills den mjuknar.',
        ]),
        contains('stekt'),
      );
      expect(
        Phase1MethodCalculator.calculateCookingMethodTags([
          'Bryn köttet runt om i smör.',
        ]),
        contains('stekt'),
      );
      expect(
        Phase1MethodCalculator.calculateCookingMethodTags([
          'Deep-fry potatoes until crisp.',
        ]),
        allOf(contains('friterad'), isNot(contains('stekt'))),
      );
      expect(
        Phase1MethodCalculator.calculateCookingMethodTags([
          'Stir-fry the tofu and vegetables over high heat.',
        ]),
        allOf(contains('wokad'), isNot(contains('stekt'))),
      );
      expect(
        Phase1MethodCalculator.calculateCookingMethodTags([
          'Steam broccoli for 5 minutes and poach the eggs.',
        ]),
        containsAll(['ångkokt', 'pocherad']),
      );
    });

    test('English dish types map to Swedish tags without pancake→kaka', () {
      expect(
        Phase1MethodCalculator.calculateDishTypeTags('Creamy Tomato Soup'),
        contains('soppa'),
      );
      expect(
        Phase1MethodCalculator.calculateDishTypeTags(
          'New England Clam Chowder',
        ),
        contains('soppa'),
      );
      expect(
        Phase1MethodCalculator.calculateDishTypeTags('Chicken Bone Broth'),
        contains('soppa'),
      );
      expect(
        Phase1MethodCalculator.calculateDishTypeTags(
          'Fluffy Buttermilk Pancakes',
        ),
        allOf(contains('pannkaka'), isNot(contains('kaka'))),
      );
      expect(
        Phase1MethodCalculator.calculateDishTypeTags('Amerikansk pannkaka'),
        allOf(contains('pannkaka'), isNot(contains('kaka'))),
      );
      expect(
        Phase1MethodCalculator.calculateDishTypeTags('Pancake Cake'),
        allOf(contains('pannkaka'), isNot(contains('kaka'))),
      );
      expect(
        Phase1MethodCalculator.calculateDishTypeTags('Beef Stew with Bread'),
        containsAll(['gryta', 'bröd']),
      );
      expect(
        Phase1MethodCalculator.calculateDishTypeTags(
          'Chicken with Breadcrumbs',
        ),
        isNot(contains('bröd')),
      );
    });
  });

  group('Shopping list cross-language & ingredientId grouping', () {
    List<AggregatedShoppingItem> aggregate(
      List<List<RecipeIngredient>> menus,
    ) => MenuShoppingAggregator.aggregateForMerge([
      for (var i = 0; i < menus.length; i++)
        (
          recipe: _recipe(
            'r$i',
            [for (final e in menus[i]) e.raw],
            structured: menus[i],
          ),
          factor: 1.0,
        ),
    ]).items;

    test('"2 dl mjölk" + "1 cup milk" merge into one converted row', () {
      final items = aggregate([
        [RecipeIngredient.rawOnly('2 dl mjölk')],
        [RecipeIngredient.rawOnly('1 cup milk')],
      ]);
      expect(items, hasLength(1));
      expect(items.single.unit, 'dl');
      expect(items.single.amount, closeTo(4.37, 1e-6));
      expect(items.single.extraAmounts, isEmpty);
    });

    test(
      '"2 vitlöksklyftor" + "2 cloves garlic" merge into 4 klyfta vitlök',
      () {
        final items = aggregate([
          [RecipeIngredient.rawOnly('2 vitlöksklyftor')],
          [RecipeIngredient.rawOnly('2 cloves garlic')],
        ]);
        expect(items, hasLength(1));
        expect(items.single.name, 'vitlök');
        expect(items.single.unit, 'klyfta');
        expect(items.single.amount, 4);
      },
    );

    test(
      'Swedish + English rows sharing canonical ingredientId merge & convert',
      () {
        // Neither "vitkål"/"white cabbage" nor "kärnmjölk"/"buttermilk" are in
        // englishIngredientNames — grouping relies on canonical ingredientId.
        final items = aggregate([
          [
            const RecipeIngredient(
              amount: 200,
              unit: 'g',
              name: 'vitkål',
              raw: '200 g vitkål',
              ingredientId: 'cabbage-white',
            ),
            const RecipeIngredient(
              amount: 2,
              unit: 'dl',
              name: 'kärnmjölk',
              raw: '2 dl kärnmjölk',
              ingredientId: 'buttermilk',
            ),
          ],
          [
            const RecipeIngredient(
              amount: 1,
              unit: 'lb',
              name: 'white cabbage',
              raw: '1 lb white cabbage',
              ingredientId: 'cabbage-white',
            ),
            const RecipeIngredient(
              amount: 1,
              unit: 'cup',
              name: 'buttermilk',
              raw: '1 cup buttermilk',
              ingredientId: 'buttermilk',
            ),
          ],
        ]);
        expect(items, hasLength(2));
        final byId = {for (final i in items) i.ingredientId: i};
        expect(byId['cabbage-white']!.amount, closeTo(654, 1e-6));
        expect(byId['cabbage-white']!.unit, 'g');
        expect(byId['cabbage-white']!.category, ShoppingCategory.veg);
        expect(byId['buttermilk']!.amount, closeTo(4.37, 1e-6));
        expect(byId['buttermilk']!.unit, 'dl');
      },
    );

    test(
      'safety: same ingredientId with different free-from or shelf state stays apart',
      () {
        final items = aggregate([
          [
            const RecipeIngredient(
              amount: 2,
              unit: 'dl',
              name: 'mjölk',
              raw: '2 dl mjölk',
              ingredientId: 'milk',
            ),
            const RecipeIngredient(
              amount: 1,
              unit: 'kruka',
              name: 'färsk basilika',
              raw: '1 kruka färsk basilika',
              ingredientId: 'basil',
            ),
            const RecipeIngredient(
              amount: 1,
              unit: 'st',
              name: 'gul lök',
              raw: '1 gul lök',
              ingredientId: 'onion',
            ),
            const RecipeIngredient(
              amount: 200,
              unit: 'g',
              name: 'lax',
              raw: '200 g lax',
              ingredientId: 'salmon',
            ),
          ],
          [
            const RecipeIngredient(
              amount: 1,
              unit: 'cup',
              name: 'lactose-free milk',
              raw: '1 cup lactose-free milk',
              ingredientId: 'milk',
            ),
            const RecipeIngredient(
              amount: 1,
              unit: 'tsp',
              name: 'dried basil',
              raw: '1 tsp dried basil',
              ingredientId: 'basil',
            ),
            const RecipeIngredient(
              amount: 1,
              unit: 'st',
              name: 'red onion',
              raw: '1 red onion',
              ingredientId: 'onion',
            ),
            const RecipeIngredient(
              amount: 100,
              unit: 'g',
              name: 'smoked salmon',
              raw: '100 g smoked salmon',
              ingredientId: 'salmon',
            ),
          ],
        ]);
        expect(items, hasLength(8));
      },
    );
  });
}
