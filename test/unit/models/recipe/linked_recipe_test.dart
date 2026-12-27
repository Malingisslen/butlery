/// BUT-681: the app's reading of what an open recipe link answers.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/linked_recipe.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';

import '../../../infrastructure/factories/linked_recipe_answer.dart';

void main() {
  LinkedRecipe read([Map<String, Object?> changes = const {}]) =>
      LinkedRecipe.fromAnswer(linkedRecipeAnswer(changes));

  test('every field of the answer lands in the recipe', () {
    final linked = read();
    final recipe = linked.recipe;

    expect(linked.isOwn, isFalse);
    expect(recipe.title, 'Dillkött');
    expect(recipe.timeMinutes, 45);
    expect(recipe.portions, 4);
    expect(recipe.yieldText, isNull);
    expect(recipe.sourceUrl, 'https://recept.example/dillkott');
    expect(recipe.ingredients, [
      '1 kg kalvkött',
      '3 dl grädde',
      '1 kvist dill',
    ]);
    expect(recipe.structuredIngredients.map((i) => i.section), [
      null,
      'Sås',
      'Sås',
    ]);
    expect(recipe.instructions, ['Koka köttet.', 'Red av såsen.']);
    expect(recipe.core.alignedInstructionSections, ['', 'Sås']);
    expect(recipe.createdBy, 'recipe_link');
  });

  test('what the answer should not hold is not read', () {
    final recipe = read({
      'id': 'owners-recipe',
      'recipeId': 'owners-recipe',
      'ownerId': 'owner-uid',
      'createdBy': 'owner-uid',
      'rating': 5,
      'personalTagIds': ['tag'],
      'isFavorite': true,
      'imageUrls': ['https://butlery.se/r/$linkedRecipeCode/bild'],
      'tagResult': {
        'allergenStatus': {'gluten': 'free'},
        'coverage': 1.0,
      },
      'tagOverrides': {
        'allergenOverrides': {'gluten': 'free'},
      },
    }).recipe;

    expect(recipe.id, isNot('owners-recipe'));
    expect(recipe.createdBy, 'recipe_link');
    expect(recipe.tagResult, isNull);
    expect(recipe.tagOverrides, isNull);
    expect(recipe.rating, isNull);
    expect(recipe.isFavorite, isFalse);
    expect(recipe.personalTagIds, isNull);
    expect(jsonEncode(recipe.core.toJson()), isNot(contains('owner')));
  });

  test("the photo's address is beside the recipe and never in it", () {
    final linked = read();

    expect(linked.photoUrl, 'https://butlery.se/r/$linkedRecipeCode/bild');
    expect(linked.recipe.imageUrls, isEmpty);
    expect(linked.recipe.core.thumbnailUrl, isNull);
    expect(
      jsonEncode(linked.recipe.core.toJson()),
      isNot(contains(linkedRecipeCode)),
    );
    expect(linked.recipe.id, isNot(contains(linkedRecipeCode)));
    expect(read({'photoUrl': null}).photoUrl, isNull);
    expect(read({'photoUrl': 'javascript:alert(1)'}).photoUrl, isNull);
  });

  test('zero and absent minutes and portions are unknown', () {
    for (final value in [0, null]) {
      final recipe = read({
        'timeMinutes': value,
        'portions': value,
        'yieldText': '20 bullar',
      }).recipe;
      expect(recipe.timeMinutes, isNull);
      expect(recipe.portions, isNull);
      expect(recipe.yieldText, '20 bullar');
    }
  });

  test('a source without an address to open keeps the name of its site', () {
    String? source(Object? value) => read({'source': value}).recipe.sourceUrl;

    expect(source({'site': 'gammal.se', 'url': null}), 'gammal.se');
    expect(
      source({'site': 'gammal.se', 'url': 'javascript:alert(1)'}),
      'gammal.se',
    );
    expect(source(null), isNull);
  });

  group('never free from', () {
    void expectNothingFree(LinkedRecipe linked) {
      for (final key in AllergenConfig.allKeys) {
        expect(
          AllergenVerdict.forAllergen(linked.recipe, key).effective,
          TriState.unknown,
          reason: key,
        );
      }
      for (final key in DietaryConfig.allKeys) {
        expect(
          AllergenVerdict.forDietary(linked.recipe, key).effective,
          TriState.unknown,
          reason: key,
        );
      }
    }

    test('an ordinary linked recipe', () => expectNothingFree(read()));

    test('a recipe without ingredients', () {
      final linked = read({'ingredients': <Object?>[]});
      expect(linked.recipe.ingredients, isEmpty);
      expectNothingFree(linked);
      // What the tagger answers for such a recipe once it is saved.
      linked.recipe.core.tagResult = TagResult.empty();
      expectNothingFree(linked);
    });

    test('missing parts are kept as missing, one per name', () {
      final linked = read({
        'missingParts': ['Pot au feu', 'en del av rätten', 'en del av rätten'],
      });
      final parts = linked.recipe.core.embeddedParts!;
      expect(parts.map((p) => p.heading), ['Pot au feu', 'en del av rätten']);
      expect(parts.every((p) => p.isMissing), isTrue);
      expect(linked.recipe.core.hasMissingParts, isTrue);
      expectNothingFree(linked);
    });

    test('no missing parts is none', () {
      expect(read().recipe.core.embeddedParts, isNull);
    });

    test('rows that cannot be read stop the recipe instead of going lost', () {
      final broken = <Map<String, Object?>>[
        {'ingredients': null},
        {
          'ingredients': ['1 kg kalvkött'],
        },
        {
          'ingredients': [
            {
              'heading': '',
              'rows': ['1 kg kalvkött', 7],
            },
          ],
        },
        {
          'ingredients': [
            {'heading': ''},
          ],
        },
        {'missingParts': null},
        {
          'missingParts': [null],
        },
        {'steps': 'Koka.'},
        {'title': ' '},
      ];
      for (final changes in broken) {
        expect(
          () => read(changes),
          throwsFormatException,
          reason: '$changes',
        );
      }
    });
  });

  test('a code is 22 letters and digits', () {
    expect(isRecipeLinkCode(linkedRecipeCode), isTrue);
    for (final other in [
      null,
      '',
      'Ab3dEf9h',
      '${linkedRecipeCode}1',
      '$linkedRecipeCode\n',
      linkedRecipeCode.replaceRange(0, 1, '-'),
      linkedRecipeCode.replaceRange(0, 1, 'å'),
    ]) {
      expect(isRecipeLinkCode(other), isFalse, reason: '$other');
    }
  });
}
