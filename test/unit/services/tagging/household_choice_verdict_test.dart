/// BUT-2483: "fritt med val". A line that offers a choice ("smör eller
/// margarin") keeps the recipe's own status at CONTAINS, and a household that
/// avoids what one alternative carries may read the dish as free only WITH
/// the other alternative picked — never as plain free.
///
/// These run the real chain over the committed registry snapshot
/// (`scripts/crf/data/firebase_ingredients.json`, the one the tag scorecard
/// uses): the lines as written, the lookup, the tagger, the stored result,
/// and the verdict. The lines are hand-written ingredient rows, not recipes.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late IngredientLookupService lookup;
  final generator = TagGenerator(firebaseConfig: null);

  setUpAll(() async {
    final raw =
        jsonDecode(
              File(
                'scripts/crf/data/firebase_ingredients.json',
              ).readAsStringSync(),
            )
            as List;
    final firestore = FakeFirebaseFirestore();
    for (final record in raw.whereType<Map>()) {
      final map = record.cast<String, dynamic>();
      final id = map['id']?.toString();
      if (id == null || id.isEmpty) continue;
      await firestore
          .collection(FirestoreCollections.ingredients)
          .doc(id)
          .set(map);
    }
    final repo = FirebaseIngredientRepository(firestore: firestore);
    await repo.initialize();
    lookup = IngredientLookupService(
      ingredientRepository: repo,
      userIngredientRepository: _NoUserIngredients(),
    );
  });

  Future<Recipe> tagged(List<String> lines) async {
    final recipe = Recipe.personal(
      title: 'Prov',
      description: '',
      ingredients: lines,
      instructions: const [],
      mealType: 'middag',
    );
    final result = generator.generate(
      ingredients: await lookup.lookupFromRaw(lines),
      recipe: recipe,
    );
    return recipe.copyWith(tagResult: result);
  }

  Future<HouseholdVerdict> household(
    List<String> lines, {
    Set<String> allergens = const {},
    Set<String> diets = const {},
  }) async => AllergenVerdict.forHousehold(
    await tagged(lines),
    allergens: allergens,
    diets: diets,
  );

  // Every recipe below has the same plain rows around the line under test,
  // so the rest of the recipe is known and free of milk, gluten and nuts.
  const rest = ['500 g potatis', '1 gul lök', 'salt'];

  group('a form that offers a choice', () {
    // Each: the line, the key, the alternative a household avoiding the key
    // cooks with — and a line in the same form where no alternative is free.
    const forms = <String, (String, String, String, String)>{
      'eller': (
        '3 dl vetemjöl eller majsmjöl',
        'gluten',
        'majsmjöl',
        '3 dl vetemjöl eller rågmjöl',
      ),
      '/': (
        '3 dl vetemjöl/majsmjöl',
        'gluten',
        'majsmjöl',
        '3 dl vetemjöl/rågmjöl',
      ),
      'alt.': (
        '3 dl vetemjöl alt. majsmjöl',
        'gluten',
        'majsmjöl',
        '3 dl vetemjöl alt. rågmjöl',
      ),
      't.ex.': (
        '2 msk olja, t.ex. jordnötsolja',
        'jordnötter',
        'olja',
        '2 msk jordnötsolja, t.ex. jordnötter',
      ),
      '(eller X)': (
        '1 dl mjölk (eller havredryck)',
        'mjölk',
        'havredryck',
        '1 dl mjölk (eller grädde)',
      ),
      'och/eller': (
        '3 dl vetemjöl och/eller majsmjöl',
        'gluten',
        'majsmjöl',
        '3 dl vetemjöl och/eller rågmjöl',
      ),
    };
    forms.forEach((form, c) {
      final (line, key, picked, noFreeLine) = c;

      test('"$form": the dish stays CONTAINS on its own and is free with '
          '$picked for a household avoiding $key', () async {
        final recipe = await tagged([...rest, line]);
        expect(
          AllergenVerdict.forAllergen(recipe, key).effective,
          TriState.contains,
          reason: 'the stored status keeps the worst case',
        );
        final verdict = AllergenVerdict.forHousehold(
          recipe,
          allergens: {key},
          diets: const {},
        ).allergens[key]!;
        expect(verdict.verdict, ChoiceVerdict.freeWithChoice);
        expect(verdict.picks.values.single.name, picked);
      });

      test('"$form": no alternative free of $key reads CONTAINS', () async {
        final verdict = (await household(
          [
            ...rest,
            noFreeLine,
          ],
          allergens: {key},
        )).allergens[key]!;
        expect(verdict.verdict, ChoiceVerdict.contains);
        expect(verdict.picks, isEmpty);
      });
    });
  });

  group('a form that adds rather than offers', () {
    for (final line in ['50 g smör + 1 msk olja', '1 msk olja, ev. smör']) {
      test('"$line" gives no choice and stays CONTAINS', () async {
        final recipe = await tagged([...rest, line]);
        expect(recipe.tagResult!.lineChoices, isNull);
        expect(
          (AllergenVerdict.forHousehold(
            recipe,
            allergens: {'mjölk'},
            diets: const {},
          )).allergens['mjölk']!.verdict,
          ChoiceVerdict.contains,
        );
      });
    }

    for (final line in ['2 dl ris + 1 msk olja', '2 dl ris, ev. olja']) {
      test('"$line" with nothing to avoid stays plainly FREE', () async {
        final recipe = await tagged([...rest, line]);
        expect(recipe.tagResult!.lineChoices, isNull);
        expect(
          (AllergenVerdict.forHousehold(
            recipe,
            allergens: {'mjölk'},
            diets: const {},
          )).allergens['mjölk']!.verdict,
          ChoiceVerdict.free,
        );
      });
    }
  });

  group('a line that adds a food beside its choice is not a choice', () {
    // The added food reads as part of the alternative next to it, so picking
    // the other alternative would drop it.
    const cases = <String>[
      '3 dl vetemjöl eller majsmjöl och 50 g smör',
      '50 g smör och 3 dl vetemjöl eller majsmjöl',
      '50 g smör, 3 dl vetemjöl eller majsmjöl',
      '1 ½–2 dl vatten, mjölk eller grädde',
    ];
    for (final line in cases) {
      test('"$line" stays CONTAINS for a household avoiding milk', () async {
        final recipe = await tagged([...rest, line]);
        expect(recipe.tagResult!.lineChoices, isNull);
        expect(
          AllergenVerdict.forHousehold(
            recipe,
            allergens: {'mjölk'},
            diets: const {},
          ).allergens['mjölk']!.verdict,
          ChoiceVerdict.contains,
        );
      });
    }

    for (final line in [
      '3 dl vetemjöl eller majsmjöl, 50 g smör',
      '2 dl ris eller pasta, 1 dl grädde',
    ]) {
      test('"$line" gives no choice', () async {
        final recipe = await tagged([...rest, line]);
        expect(recipe.tagResult!.lineChoices, isNull);
      });
    }
  });

  group('a dish whose own verdict is UNKNOWN reads unknown, whatever its '
      'choices', () {
    // The rest is known free; the unknown alternative alone keeps the
    // recipe's own verdict at UNKNOWN, and nothing carries the key.
    const lines = [...rest, '2 dl zorbagryn eller olja'];

    test('an allergen', () async {
      final recipe = await tagged(lines);
      expect(recipe.tagResult!.lineChoices, isNotNull);
      expect(
        AllergenVerdict.forHousehold(
          recipe,
          allergens: {'mjölk'},
          diets: const {},
        ).allergens['mjölk']!.verdict,
        ChoiceVerdict.unknown,
      );
    });

    test('a diet', () async {
      final recipe = await tagged(lines);
      expect(
        AllergenVerdict.forHousehold(
          recipe,
          allergens: const {},
          diets: {'vegansk'},
        ).diets['vegansk']!.verdict,
        ChoiceVerdict.unknown,
      );
    });
  });

  test('an unknown alternative is never picked', () async {
    final verdict = (await household(
      [
        ...rest,
        '50 g smör eller zorbafett',
      ],
      allergens: {'mjölk'},
    )).allergens['mjölk']!;
    expect(verdict.verdict, ChoiceVerdict.contains);
  });

  group('an alternative is picked only when the registry row it matched is '
      'the food as written', () {
    // Each alternative here reads free only because the lookup matched a row
    // that is not the food written: "rensad" found reindeer ("ren"), "korv"
    // found hot-dog buns ("korvbröd").
    const cases = <String, String>{
      '1 kilo strömming (eller 600 g rensad)': 'fisk',
      '2 dl grädde eller korv': 'mjölk',
    };
    cases.forEach((line, key) {
      test('"$line" stays CONTAINS for a household avoiding $key', () async {
        final recipe = await tagged([...rest, line]);
        expect(recipe.tagResult!.lineChoices, isNotNull);
        expect(
          AllergenVerdict.forHousehold(
            recipe,
            allergens: {key},
            diets: const {},
          ).allergens[key]!.verdict,
          ChoiceVerdict.contains,
        );
      });
    });

    test('a plural or definite ending still names the row', () async {
      final verdict = (await household(
        [...rest, '50 g smör eller oljan'],
        allergens: {'mjölk'},
      )).allergens['mjölk']!;
      expect(verdict.verdict, ChoiceVerdict.freeWithChoice);
      expect(verdict.picks.values.single.name, 'oljan');
    });

    test('an alias the registry stores joined with others still names the '
        'row', () async {
      // The coconut row's aliases are one string, "kokosraspel,riven kokos,kokos".
      final verdict = (await household(
        [...rest, '50 g hasselnötter eller kokosraspel'],
        allergens: {'nötter'},
      )).allergens['nötter']!;
      expect(verdict.verdict, ChoiceVerdict.freeWithChoice);
      expect(verdict.picks.values.single.name, 'kokosraspel');
    });
  });

  test('a line whose every alternative is unknown keeps CONTAINS, though '
      'none is known to carry the allergen', () async {
    final recipe = await tagged([
      ...rest,
      '50 g smör eller olja',
      '2 dl zorbagryn eller zorbafett',
    ]);
    // Both lines are stored as choices, so the unknown one is not simply
    // part of an unknown rest of the recipe.
    expect(recipe.tagResult!.lineChoices!.lines, hasLength(2));
    expect(
      AllergenVerdict.forHousehold(
        recipe,
        allergens: {'mjölk'},
        diets: const {},
      ).allergens['mjölk']!.verdict,
      ChoiceVerdict.contains,
    );
  });

  test('a line with an alternative that is not known needs a pick too, '
      'though no alternative is known to carry the allergen', () async {
    // "korv" is looked up as hot-dog buns: free of milk by the registry, but
    // not the food as written, so the line may still carry milk.
    final verdict = (await household(
      [...rest, '50 g smör eller olja', '2 dl vatten eller korv'],
      allergens: {'mjölk'},
    )).allergens['mjölk']!;
    expect(verdict.verdict, ChoiceVerdict.freeWithChoice);
    expect(verdict.picks.values.map((a) => a.name), ['olja', 'vatten']);
  });

  test('a stored choice whose line is gone from the recipe is not used, so '
      'the dish keeps CONTAINS', () async {
    final recipe = await tagged([...rest, '50 g smör eller olja']);
    expect(recipe.tagResult!.lineChoices!.lines.single.index, rest.length);

    final verdict = AllergenVerdict.forHousehold(
      recipe.copyWith(ingredients: rest),
      allergens: {'mjölk'},
      diets: const {},
    ).allergens['mjölk']!;

    expect(verdict.verdict, ChoiceVerdict.contains);
    expect(verdict.picks, isEmpty);
  });

  test(
    'a bought dressing is never picked as free of milk (BUT-2572)',
    () async {
      final verdict = (await household(
        [...rest, '50 g smör eller olja', '2 dl dressing eller korv'],
        allergens: {'mjölk'},
      )).allergens['mjölk']!;
      expect(verdict.verdict, ChoiceVerdict.contains);
    },
  );

  test('a household with several needs gets one pick per line that fits '
      'them all', () async {
    final verdict = await household(
      [...rest, '50 g smör eller olja', '3 dl vetemjöl eller majsmjöl'],
      allergens: {'mjölk', 'gluten'},
    );
    expect(verdict.allergens['mjölk']!.verdict, ChoiceVerdict.freeWithChoice);
    expect(verdict.allergens['gluten']!.verdict, ChoiceVerdict.freeWithChoice);
    expect(verdict.allergens['mjölk']!.picks.values.single.name, 'olja');
    expect(verdict.allergens['gluten']!.picks.values.single.name, 'majsmjöl');
  });

  test(
    'an alternative free of one need but not the other is not picked',
    () async {
      // Oat cream is milk-free but carries gluten in the registry.
      final verdict = await household(
        [...rest, '2 dl grädde eller havregrädde'],
        allergens: {'mjölk', 'gluten'},
      );
      expect(verdict.allergens['mjölk']!.verdict, ChoiceVerdict.contains);
    },
  );

  test('a diet is read the same way', () async {
    final verdict = await household(
      [...rest, '50 g smör eller olja'],
      diets: {'vegansk'},
    );
    expect(verdict.diets['vegansk']!.verdict, ChoiceVerdict.freeWithChoice);
    // Butter is written first and carries no allergen this household avoids,
    // so only the diet keeps it from being the pick.
    expect(verdict.diets['vegansk']!.picks.values.single.name, 'olja');
  });

  test('another line carrying the allergen keeps CONTAINS', () async {
    final verdict = (await household(
      [
        ...rest,
        '50 g smör eller olja',
        '2 dl grädde',
      ],
      allergens: {'mjölk'},
    )).allergens['mjölk']!;
    expect(verdict.verdict, ChoiceVerdict.contains);
  });

  test('an unknown other line keeps the choice from counting', () async {
    final verdict = (await household(
      [
        ...rest,
        '50 g smör eller olja',
        '1 påse zorbakrydda',
      ],
      allergens: {'mjölk'},
    )).allergens['mjölk']!;
    expect(verdict.verdict, ChoiceVerdict.contains);
  });

  group('margarine (Malin 2026-12-08, "Ja, men med varning")', () {
    test('is picked for milk, and the pick says to read the package', () async {
      final verdict = (await household(
        [
          ...rest,
          '50 g smör eller margarin',
        ],
        allergens: {'mjölk'},
      )).allergens['mjölk']!;
      expect(verdict.verdict, ChoiceVerdict.freeWithChoice);
      expect(verdict.picks.values.single.name, 'margarin');
      expect(verdict.checkPackage, isTrue);
    });

    test('another food that is only usually free says so too', () async {
      final verdict = (await household(
        [
          ...rest,
          '400 g halloumi eller falukorv',
        ],
        allergens: {'mjölk'},
      )).allergens['mjölk']!;
      expect(verdict.verdict, ChoiceVerdict.freeWithChoice);
      expect(verdict.picks.values.single.name, 'falukorv');
      expect(verdict.checkPackage, isTrue);
    });

    test('a pick that is not margarine carries no package warning', () async {
      final verdict = (await household(
        [
          ...rest,
          '50 g smör eller olja',
        ],
        allergens: {'mjölk'},
      )).allergens['mjölk']!;
      expect(verdict.checkPackage, isFalse);
    });
  });

  test('dried fruit is never picked for sulfites, and fruit only with the '
      'package warning (BUT-2683, Malin 2026-12-24)', () async {
    final dried = (await household(
      [...rest, '1 dl russin eller torkad frukt'],
      allergens: {'sulfiter'},
    )).allergens['sulfiter']!;
    expect(dried.verdict, ChoiceVerdict.contains);

    final fruit = (await household(
      [...rest, '1 dl russin eller frukt'],
      allergens: {'sulfiter'},
    )).allergens['sulfiter']!;
    expect(fruit.verdict, ChoiceVerdict.freeWithChoice);
    expect(fruit.picks.values.single.name, 'frukt');
    expect(fruit.checkPackage, isTrue);
  });

  group('the choice is not trusted when', () {
    const lines = [...rest, '50 g smör eller olja'];

    test('the user corrected the allergen', () async {
      final recipe = (await tagged(lines)).copyWith(
        tagOverrides: const TagOverrides(
          allergenOverrides: {'mjölk': TriState.contains},
        ),
      );
      expect(
        AllergenVerdict.forHousehold(
          recipe,
          allergens: {'mjölk'},
          diets: const {},
        ).allergens['mjölk']!.verdict,
        ChoiceVerdict.contains,
      );
    });

    test('a baked-in part is missing', () async {
      final recipe = (await tagged(lines)).copyWith(
        embeddedParts: const [
          EmbeddedPart(
            heading: 'Sås',
            sourceTitle: 'Sås',
            status: EmbeddedPartStatus.missing,
          ),
        ],
      );
      expect(
        AllergenVerdict.forHousehold(
          recipe,
          allergens: {'mjölk'},
          diets: const {},
        ).allergens['mjölk']!.verdict,
        ChoiceVerdict.contains,
      );
    });

    test('the tags came from an older tagger', () async {
      final recipe = await tagged(lines);
      final stale = recipe.copyWith(
        tagResult: recipe.tagResult!.copyWith(generatorVersion: '2.4.2'),
      );
      expect(
        AllergenVerdict.forHousehold(
          stale,
          allergens: {'mjölk'},
          diets: const {},
        ).allergens['mjölk']!.verdict,
        ChoiceVerdict.contains,
      );
    });

    test('the line was edited after tagging', () async {
      final recipe = await tagged(lines);
      final edited = recipe.copyWith(
        ingredients: [...rest, '50 g smör eller grädde'],
      );
      expect(
        AllergenVerdict.forHousehold(
          edited,
          allergens: {'mjölk'},
          diets: const {},
        ).allergens['mjölk']!.verdict,
        ChoiceVerdict.contains,
      );
    });

    test('the result predates choice lines (no field)', () async {
      final recipe = await tagged(lines);
      final old = recipe.copyWith(
        tagResult: TagResult.fromFirestore(
          recipe.tagResult!.toFirestore()..remove('lineChoices'),
        ),
      );
      expect(old.tagResult!.lineChoices, isNull);
      expect(
        AllergenVerdict.forHousehold(
          old,
          allergens: {'mjölk'},
          diets: const {},
        ).allergens['mjölk']!.verdict,
        ChoiceVerdict.contains,
      );
    });
  });

  test('a recipe free on its own reads FREE, not free with choice', () async {
    final verdict = (await household(
      [
        ...rest,
        'rapsolja eller olja',
      ],
      allergens: {'gluten'},
    )).allergens['gluten']!;
    expect(verdict.verdict, ChoiceVerdict.free);
  });

  test('margarine beside butter is a choice for milk, with the package '
      'warning, and a row of margarine is free of what it usually is '
      'without', () async {
    Future<KeyChoiceVerdict> read(String row, String key) async =>
        (await household([...rest, row], allergens: {key})).allergens[key]!;

    final milk = await read('50 g smör eller margarin', 'mjölk');
    expect(milk.verdict, ChoiceVerdict.freeWithChoice);
    expect(milk.checkPackage, isTrue);

    final lactose = await read('50 g smör eller margarin', 'laktos');
    expect(lactose.verdict, ChoiceVerdict.freeWithChoice);
    final both = await household(
      [
        ...rest,
        '50 g smör eller margarin',
      ],
      allergens: {'mjölk', 'soja'},
    );
    expect(both.allergens['mjölk']!.verdict, ChoiceVerdict.freeWithChoice);

    for (final (row, key) in [
      ('1 msk sojasås eller margarin', 'soja'),
      ('1 msk sojasås eller margarin', 'gluten'),
    ]) {
      expect((await read(row, key)).verdict, ChoiceVerdict.freeWithChoice);
    }

    for (final key in ['mjölk', 'gluten', 'soja']) {
      expect(
        (await read('50 g margarin', key)).verdict,
        ChoiceVerdict.free,
        reason: key,
      );
    }
  });

  test(
    'margarine or cooking fat beside butter is a vegan choice with the '
    'package warning, and alone is vegan (Malin 2026-12-25, BUT-2688)',
    () async {
      Future<KeyChoiceVerdict> read(String row) async => (await household(
        [...rest, row],
        diets: {'vegansk'},
      )).diets['vegansk']!;

      for (final fat in ['margarin', 'matfett']) {
        final choice = await read('50 g smör eller $fat');
        expect(choice.verdict, ChoiceVerdict.freeWithChoice, reason: fat);
        expect(choice.checkPackage, isTrue, reason: fat);
        expect((await read('50 g $fat')).verdict, ChoiceVerdict.free);
      }
    },
  );
}

class _NoUserIngredients implements UserIngredientRepository {
  @override
  Future<IngredientData?> findByName(String userId, String name) async => null;
  @override
  Future<IngredientData?> getById(String userId, String ingredientId) async =>
      null;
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
  Stream<List<IngredientData>> watchAll(String userId) =>
      Stream.value(const []);
}
