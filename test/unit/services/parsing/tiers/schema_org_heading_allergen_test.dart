/// A page heading that names a food must never turn into "fritt från" it
/// (BUT-2621). Runs the real chain: SchemaOrgTier, ingredient lookup over the
/// committed register snapshot, tag generation, and the verdict the app shows.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_ingredient_repository.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/services/parsing/recipe_parser_service.dart';
import 'package:butlery/services/parsing/tiers/parsing_context.dart';
import 'package:butlery/services/parsing/tiers/schema_org_tier.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late IngredientLookupService lookup;
  final tier = SchemaOrgTier(getFeatureFlags: () => null);
  final generator = TagGenerator();

  setUpAll(() async {
    final raw =
        jsonDecode(
              File(
                'scripts/crf/data/firebase_ingredients.json',
              ).readAsStringSync(),
            )
            as List;
    final firestore = FakeFirebaseFirestore();
    for (final record in raw.cast<Map<String, dynamic>>()) {
      await firestore
          .collection(FirestoreCollections.ingredients)
          .doc(record['id'] as String)
          .set(record);
    }
    final repository = FirebaseIngredientRepository(firestore: firestore);
    await repository.initialize();
    lookup = IngredientLookupService(
      ingredientRepository: repository,
      userIngredientRepository: _NoUserIngredients(),
    );
  });

  /// The recipe saved from a page that draws [heading] above [group], after
  /// a first list with plain rows.
  Future<Recipe> imported(
    String heading,
    List<String> group, {
    SchemaOrgTier? through,
  }) async {
    const first = ['500 g potatis', 'salt'];
    String list(List<String> rows) =>
        '<ul>${rows.map((r) => '<li>$r</li>').join()}</ul>';
    final data = jsonEncode({
      '@type': 'Recipe',
      'name': 'Middag',
      'recipeIngredient': [...first, heading, ...group],
      'recipeInstructions': ['Blanda.'],
    });
    final result = await (through ?? tier).parse(
      ParsingContext.fromUrl(
        url: 'https://example.com/recept',
        htmlContent:
            '<html><head><script type="application/ld+json">$data</script>'
            '</head><body>${list(first)}<h3>$heading</h3>${list(group)}'
            '</body></html>',
        userId: 'test-user',
        parserVersion: '2.0.0',
      ),
    );
    final lines = [
      for (final i in result.recipe!.ingredients.value!) i.originalLine,
    ];
    final recipe = Recipe.personal(
      title: 'Middag',
      description: '',
      ingredients: lines,
      instructions: const ['Blanda.'],
      mealType: 'middag',
    );
    return recipe.copyWith(
      tagResult: generator.generate(
        ingredients: await lookup.lookupFromRaw(lines),
        recipe: recipe,
      ),
    );
  }

  TriState shown(Recipe recipe, String allergen) =>
      AllergenVerdict.forAllergen(recipe, allergen).effective;

  group('a heading stays a row when no row under it reads as its food', () {
    const cases = [
      ('Räkor', ['1 citron', 'dill'], 'skaldjur'),
      ('Räkor', ['500 g, skalade', '1 citron'], 'skaldjur'),
      // The rows mention the food without being it.
      ('Räkor', ['50 g margarin, till räkorna', '1 citron'], 'skaldjur'),
      ('Räkor', ['200 g räkor eller tofu', '1 citron'], 'skaldjur'),
      ('Jordnötssås', ['1 dl vatten', '1 citron'], 'jordnötter'),
      ('Ostsås', ['1 dl vatten', '1 citron'], 'mjölk'),
      ('Räksås', ['1 dl vatten', '1 citron'], 'skaldjur'),
      // The first part of the compound is in the rows; the register's sauce
      // carries milk that they do not.
      ('Pepparsås', ['1 tsk peppar', '1 dl vatten'], 'mjölk'),
      ('Vitlökssås', ['2 klyftor vitlök', '1 citron'], 'mjölk'),
    ];
    for (final (heading, group, allergen) in cases) {
      test('$heading above $group', () async {
        final recipe = await imported(heading, group);

        expect(recipe.ingredients, contains(heading));
        expect(shown(recipe, allergen), TriState.contains);
      });
    }

    // Only the row is pinned here, not a verdict.
    for (final (heading, group) in const [
      ('Räksås', ['200 g räkor', '1 citron']),
      ('Tomatsås', ['500 g tomater', '1 gul lök']),
    ]) {
      test('$heading above $group', () async {
        expect(
          (await imported(heading, group)).ingredients,
          contains(heading),
        );
      });
    }
  });

  group('a heading leaves when a row under it reads as its food', () {
    const cases = [
      ('Räkor', ['200 g skalade räkor', '1 citron'], 'skaldjur'),
      ('Räkor', ['1 citron', '12 räkor'], 'skaldjur'),
      ('Lax', ['600 g lax', '1 citron'], 'fisk'),
    ];
    for (final (heading, group, allergen) in cases) {
      test('$heading above $group', () async {
        final recipe = await imported(heading, group);

        expect(recipe.ingredients, isNot(contains(heading)));
        expect(shown(recipe, allergen), TriState.contains);
      });
    }
  });

  test('the parser hands its known ingredients to the heading rule', () async {
    SchemaOrgTier tierKnowing(Set<String> names) => RecipeParserService(
      getCurrentUserId: () => 'u',
      knownIngredients: () => names,
    ).tiers.whereType<SchemaOrgTier>().single;
    // A food after a comma is read only when the name is known.
    const heading = 'Zorbino';
    const group = ['1 dl vatten, zorbino', '1 citron'];

    final without = await imported(
      heading,
      group,
      through: tierKnowing(KnownIngredients.all),
    );
    final known = await imported(
      heading,
      group,
      through: tierKnowing({...KnownIngredients.all, 'zorbino'}),
    );

    expect(without.ingredients, contains(heading));
    expect(known.ingredients, isNot(contains(heading)));
  });

  test('the food has to be in the heading\'s own group', () async {
    final recipe = await imported('Räkor', [
      '1 citron',
      'Garnering',
      '100 g räkor',
    ]);

    expect(recipe.ingredients, contains('Räkor'));
  });
}

class _NoUserIngredients extends Fake implements UserIngredientRepository {
  @override
  Future<IngredientData?> findByName(String userId, String name) async => null;
}
