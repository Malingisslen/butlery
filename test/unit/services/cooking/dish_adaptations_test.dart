/// The ready-made swaps for a dish (BUT-2488), over the real table, registry,
/// tagger and piece weights. What must never happen is a swap that puts
/// something in the dish the people eating it avoid, or a dish called free
/// that is not.
library;

import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/cooking/substitution_safety_filter.dart';
import 'package:butlery/services/nutrition/nutrition_key.dart';
import 'package:butlery/services/nutrition/nutrition_table.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/swapped_dish_service.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../infrastructure/helpers/registry_snapshot.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

void main() {
  late IngredientRepository registry;
  late NutritionTable weights;
  late TaggingService tagging;
  late SwappedDishService reader;
  late DishAdaptations service;

  setUpAll(() async {
    registry = await registrySnapshot();
    weights = NutritionTable.fromJsonStrings(
      foodsJson: File('assets/data/livsmedel_naring.json').readAsStringSync(),
      matchingJson: File(
        'assets/data/naring_matchning.json',
      ).readAsStringSync(),
    );
  });

  setUp(() async {
    final lookup = IngredientLookupService(
      ingredientRepository: registry,
      userIngredientRepository: NoUserIngredients(),
    );
    tagging = TaggingService(
      lookupService: lookup,
      permissionService: FakePermissionService(),
    );
    reader = SwappedDishService(
      lookup: () => lookup,
      tagging: () => tagging,
      currentUserId: () => 'u1',
    );
    await reader.initialize();
    service = DishAdaptations(
      filter: SubstitutionSafetyFilter(lookupService: lookup),
      gramsPerPiece: (food) async =>
          weights.curated(NutritionKey.lookupKey(food))?.gramsPerUnit['st'],
    );
  });

  tearDown(() => reader.dispose());

  Future<Recipe> tagged(List<String> rows, {TagOverrides? overrides}) async {
    final recipe = Recipe.personal(
      title: 'Rätt',
      description: '',
      ingredients: rows,
      instructions: const ['Koka.'],
      mealType: 'middag',
      portions: 4,
      timeMinutes: 10,
    );
    return recipe.copyWith(
      tagResult: await tagging.readTags(recipe),
      tagOverrides: overrides,
    );
  }

  Future<DishAdaptationOffer> offered(
    List<String> rows, {
    Set<String> allergens = const {},
    Set<String> diets = const {},
    List<EntryVariant> variants = const [],
    TagOverrides? overrides,
  }) async => service.offersFor(
    await tagged(rows, overrides: overrides),
    variants: variants,
    avoided: UserAllergenPreferences(
      trackedAllergens: allergens,
      trackedDietary: diets,
    ),
  );

  List<Set<String>> keysOf(List<DishAdaptation> list) => [
    for (final a in list) a.keys,
  ];

  test('swaps every row that holds milk, and then the dish is free', () async {
    final offer = await offered([
      '2 dl grädde',
      '1 gul lök',
      '25 g smör',
    ]);
    final milk = offer.first.single;
    expect(milk.keys, {'mjölk'});
    expect(milk.firstChoice, {
      0: '2 dl havregrädde',
      2: '25 g växtbaserat smör',
    });
    expect(milk.verdict, AdaptedVerdict.free);
    expect(milk.usable, isTrue);
  });

  test('an option never holds what someone eating avoids', () async {
    final offer = await offered(
      [
        '2 dl grädde',
        '1 gul lök',
      ],
      allergens: {'mjölk', 'gluten'},
    );
    final milk = offer.first.single;
    expect(milk.keys, {'mjölk'});
    expect(
      milk.rows.single.options.map((o) => o.name),
      allOf(isNotEmpty, isNot(contains('havregrädde'))),
    );
  });

  test('two needs give one card for both first, one each under Fler', () async {
    final offer = await offered(
      [
        '2 dl grädde',
        '400 g pasta',
      ],
      allergens: {'mjölk', 'gluten'},
    );
    expect(keysOf(offer.first), [
      {'mjölk', 'gluten'},
    ]);
    expect(offer.first.single.verdict, AdaptedVerdict.free);
    expect(keysOf(offer.more), [
      {'mjölk'},
      {'gluten'},
    ]);
  });

  test('a need nobody has is under Fler when somebody has another', () async {
    final offer = await offered(
      [
        '2 dl grädde',
        '400 g pasta',
      ],
      allergens: {'mjölk'},
    );
    expect(keysOf(offer.first), [
      {'mjölk'},
    ]);
    expect(keysOf(offer.more), [
      {'gluten'},
    ]);
  });

  test('a dish that fits already offers nothing', () async {
    final offer = await offered(['2 dl ris', '1 gul lök']);
    expect(offer.first, isEmpty);
    expect(offer.more, isEmpty);
  });

  test('a row the app cannot read leaves the dish unchecked', () async {
    final offer = await offered(['2 dl grädde', '1 påse zhougblandning']);
    expect(offer.first.single.verdict, AdaptedVerdict.unchecked);
    expect(offer.first.single.usable, isTrue);
  });

  test('a food with no good swap is named and nothing can be used', () async {
    final offer = await offered(['2 dl grädde', '3 dl vetemjöl']);
    final gluten = offer.first.firstWhere((a) => a.keys.contains('gluten'));
    expect(gluten.blocked, ['vetemjöl']);
    expect(gluten.usable, isFalse);
  });

  test('a row of two foods is never swapped', () async {
    final offer = await offered(['2 dl grädde och 25 g smör']);
    expect(offer.first.single.usable, isFalse);
  });

  test('a choice row takes the alternative it offers itself', () async {
    final offer = await offered(['25 g smör eller olja']);
    final row = offer.first.single.rows.single;
    expect(row.food, 'smör');
    expect(row.options.first.row, '25 g olja');
    expect(offer.first.single.verdict, AdaptedVerdict.free);
  });

  test('a choice made on the row already counts', () async {
    const line = '25 g smör eller olja';
    final offer = await offered(
      [line, '1 gul lök'],
      variants: [
        EntryVariant(
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf(line),
          chosen: 'olja',
        ),
      ],
    );
    expect(offer.first, isEmpty);
  });

  test('a swap made already is counted, and only the rest offered', () async {
    const line = '2 dl grädde';
    final offer = await offered(
      [line, '400 g pasta'],
      variants: [
        EntryVariant(
          kind: EntryVariantKind.swap,
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf(line),
          chosen: '2 dl havregrädde',
        ),
      ],
      allergens: {'mjölk', 'gluten'},
    );
    final gluten = offer.first.single;
    expect(gluten.keys, {'gluten'});
    expect(gluten.rows.map((r) => r.index), [0, 1]);
    expect(
      gluten.rows.first.options.map((o) => o.name),
      isNot(contains('grädde')),
    );
  });

  test('a counted food is weighed before something else stands in', () async {
    final offer = await offered(['4 kycklingfiléer', '1 gul lök']);
    final row = offer.first.single.rows.single;
    expect(offer.first.single.keys, {'vegetarisk'});
    expect(row.options.first.row, matches(RegExp(r'^\d{3} g ')));
  });

  test("a person's own innehåller is not something a swap answers", () async {
    final offer = await offered(
      ['2 dl ris', '1 gul lök'],
      overrides: TagOverrides(
        allergenOverrides: const {'mjölk': TriState.contains},
        lastEditedAt: DateTime(2026, 12),
        lastEditedBy: 'u1',
      ),
    );
    expect(offer.first, isEmpty);
  });

  test('Välj själv lists every row that is one food or a choice', () async {
    final rows = await service.rowsToSwap(
      await tagged(['4 kycklingfiléer', 'salt och peppar', '25 g smör']),
      variants: const [],
      avoided: UserAllergenPreferences.none,
    );
    expect(rows.map((r) => r.index), [0, 2]);
    expect(
      DishAdaptations.rowWith(rows.last.row, 'räkor', times: 2),
      '50 g räkor',
    );
  });

  test('a recipe of its own is named by what the swaps took away', () async {
    const line = '2 dl grädde';
    Future<Set<String>> became(String chosen) async => service.becameFreeOf(
      await tagged([line, '400 g pasta']),
      variants: [
        EntryVariant(
          kind: EntryVariantKind.swap,
          ingredientIndex: 0,
          lineHash: LineChoices.hashOf(line),
          chosen: chosen,
        ),
      ],
      avoided: UserAllergenPreferences.none,
    );
    expect(await became('2 dl sojagrädde'), {'mjölk'});
    expect(await became('2 dl crème fraiche'), isEmpty);
    expect(await became('2 dl zhoug'), isEmpty);
  });

  test(
    "the name says nothing of what only the week's pick made free",
    () async {
      const cream = '2 dl grädde';
      const either = '25 g smör eller margarin';
      final free = await service.becameFreeOf(
        await tagged([cream, either]),
        variants: [
          EntryVariant(
            kind: EntryVariantKind.swap,
            ingredientIndex: 0,
            lineHash: LineChoices.hashOf(cream),
            chosen: '2 dl havregrädde',
          ),
          EntryVariant(
            ingredientIndex: 1,
            lineHash: LineChoices.hashOf(either),
            chosen: 'margarin',
          ),
        ],
        avoided: UserAllergenPreferences.none,
      );
      // The copy still says "smör eller margarin".
      expect(free, isNot(contains('mjölk')));
    },
  );

  test('an option too long for the week to store is not offered', () async {
    final note = List.filled(8, 'rumsvarm').join(' ');
    final offer = await offered(['2 dl grädde, $note', '1 gul lök']);
    expect(offer.first, isNotEmpty);
    for (final card in [...offer.first, ...offer.more]) {
      expect(card.usable, isFalse);
    }
  });

  test('an option never breaks the diet of someone eating', () async {
    Future<Set<String>> options(Set<String> diets) async {
      final offer = await offered(
        ['500 g kycklingfilé', '1 gul lök'],
        diets: diets,
      );
      return {
        for (final card in [...offer.first, ...offer.more])
          for (final row in card.rows) ...row.options.map((o) => o.name),
      };
    }

    bool quorn(String name) => name.contains('quorn');
    expect((await options({'vegetarisk'})).where(quorn), isNotEmpty);
    final vegan = await options({'vegansk'});
    expect(vegan, isNotEmpty);
    expect(vegan.where(quorn), isEmpty);
  });

  test('says which allergens a food holds', () async {
    final shrimp = (await registry.searchIngredients('räkor')).first;
    expect(DishAdaptations.allergensIn(shrimp), ['kräftdjur']);
    final cream = (await registry.searchIngredients('vispgrädde')).first;
    expect(DishAdaptations.allergensIn(cream), ['mjölk']);
  });

  group('the swap the app makes by itself', () {
    Future<SuggestedSwap?> automatic(
      List<String> rows, {
      Set<String> allergens = const {},
      Set<String> diets = const {},
      List<PantryItem> pantry = const [],
      bool includeUnknown = false,
    }) async => service.automaticFor(
      await tagged(rows),
      avoided: UserAllergenPreferences(
        trackedAllergens: allergens,
        trackedDietary: diets,
        includeUnknownInMenu: includeUnknown,
      ),
      pantry: pantry,
    );

    List<String> chosen(SuggestedSwap? swap) => [
      for (final v in swap!.variants) v.chosen,
    ];

    test(
      'swaps cream for a milk avoider, and the saved row is read back',
      () async {
        const rows = ['2 dl grädde', '1 gul lök'];
        final swap = await automatic(rows, allergens: {'mjölk'});

        expect(chosen(swap), ['2 dl havregrädde']);
        expect(swap!.variants.single.auto, isTrue);
        expect(swap.freeOf, {'mjölk'});
        final read = SwappedRows.read(await tagged(rows), swap.variants);
        expect(read.readable, isTrue);
        expect(read.rows, {0: '2 dl havregrädde'});
      },
    );

    test(
      'never puts oat cream in for someone who also avoids gluten',
      () async {
        final swap = await automatic(
          ['2 dl grädde', '1 gul lök'],
          allergens: {'mjölk', 'gluten'},
        );

        expect(chosen(swap).single, isNot(contains('havre')));
        expect(swap!.freeOf, {'mjölk', 'gluten'});
      },
    );

    test('never puts quorn in for someone who avoids egg', () async {
      const rows = ['500 g kycklingfilé', '1 gul lök'];
      final control = await automatic(rows, diets: {'vegetarisk'});
      expect(chosen(control).single, contains('quorn'), reason: 'premise');

      final swap = await automatic(
        rows,
        diets: {'vegetarisk'},
        allergens: {'ägg'},
      );
      expect(swap, isNotNull);
      expect(chosen(swap).single, isNot(contains('quorn')));
    });

    test('a minced meat dish can be made vegetarian', () async {
      final swap = await automatic(
        ['500 g köttfärs', '1 gul lök'],
        diets: {'vegetarisk'},
      );

      expect(swap, isNotNull);
      expect(chosen(swap).single, isNot(contains('köttfärs')));
      expect(swap!.freeOf, contains('vegetarisk'));
    });

    for (final includeUnknown in [false, true]) {
      test('a row the app cannot read gives no swap, unknown let through: '
          '$includeUnknown', () async {
        for (final needs in [
          (allergens: {'mjölk'}, diets: <String>{}, food: '2 dl grädde'),
          (
            allergens: <String>{},
            diets: {'vegetarisk'},
            food: '500 g kycklingfilé',
          ),
        ]) {
          Future<SuggestedSwap?> of(List<String> rows) => automatic(
            rows,
            allergens: needs.allergens,
            diets: needs.diets,
            includeUnknown: includeUnknown,
          );
          expect(await of([needs.food]), isNotNull, reason: 'control');
          expect(await of([needs.food, '1 påse zhougblandning']), isNull);
        }
      });
    }

    test('three rows are swapped and never a fourth', () async {
      const three = ['2 dl grädde', '25 g smör', '2 dl mjölk'];
      final swap = await automatic(three, allergens: {'mjölk'});
      expect(swap!.variants, hasLength(3));

      expect(
        await automatic(
          [...three, '2 dl naturell yoghurt'],
          allergens: {'mjölk'},
        ),
        isNull,
      );
    });

    test('a food at home goes first', () async {
      const rows = ['2 dl grädde'];
      final without = await automatic(rows, allergens: {'mjölk'});
      final atHome = await automatic(
        rows,
        allergens: {'mjölk'},
        pantry: [
          PantryItem(
            id: 'p1',
            ingredientName: 'sojagrädde',
            quantity: 5,
            unit: 'dl',
            location: PantryLocation.values.first,
            // Cream is fresh food: bought long ago it is not counted.
            addedAt: clock.now(),
          ),
        ],
      );

      expect(chosen(without).single, contains('havregrädde'));
      expect(chosen(atHome).single, contains('sojagrädde'));
    });

    test('a dish that fits already is not swapped', () async {
      expect(
        await automatic(['2 dl ris', '1 gul lök'], allergens: {'mjölk'}),
        isNull,
      );
    });
  });
}
