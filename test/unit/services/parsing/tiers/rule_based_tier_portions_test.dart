/// Malin 2026-10-31: pasted text that states no servings stores none, so the
/// user fills them in rather than inheriting a guessed 4.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/parsed_ingredient.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/parsing/tiers/parsing_context.dart';
import 'package:butlery/services/parsing/tiers/rule_based_tier.dart';

class _EchoStrategy extends IngredientParsingStrategy {
  @override
  Future<FieldResult<List<ParsedIngredient>>> parseLines(
    List<String> lines, {
    bool ocrCorrection = false,
  }) async {
    if (lines.isEmpty) return FieldResult.failed('No ingredients found');
    return FieldResult.success([
      for (final l in lines)
        ParsedIngredient(
          name: l,
          originalLine: l,
          confidence: ParseConfidence.high,
        ),
    ]);
  }
}

Future<FieldResult<int>> portionsOf(String text) async =>
    (await recipeOf(text)).portions;

Future<ParsedRecipe> recipeOf(String text) async {
  final tier = RuleBasedTier(
    ingredientStrategy: _EchoStrategy(),
    getFeatureFlags: () => null,
  );
  final result = await tier.parse(
    ParsingContext.fromText(
      text: text,
      source: ImportSource.text,
      userId: 'u',
      parserVersion: '2.0.0',
    ),
  );
  expect(result.recipe, isNotNull, reason: 'the recipe should parse');
  return result.recipe!;
}

void main() {
  const body = '''
Ingredienser:
5 dl vetemjöl
25 g jäst
75 g smör

Gör så här:
Baka allt.
Servera.
''';

  test('text without servings stores no portions', () async {
    final portions = await portionsOf('Kanelbullar\n\n$body');

    expect(portions.value, isNull);
    expect(portions.confidence, ParseConfidence.failed);
  });

  test('text that says what the recipe makes keeps that', () async {
    final recipe = await recipeOf('Kanelbullar\nGer 20 bullar\n\n$body');

    expect(recipe.portions.value, isNull);
    expect(recipe.yieldText, '20 bullar');
  });

  test('text that states servings keeps them', () async {
    final portions = await portionsOf('Kanelbullar\n6 portioner\n\n$body');

    expect(portions.value, 6);
  });

  test('servings on a short line of their own are read', () async {
    final portions = await portionsOf('Kanelbullar\nPortioner: 8\n\n$body');

    expect(portions.value, 8);
  });

  test('a row that counts a portion of food is not the servings', () async {
    final portions = await portionsOf(
      'Risskål\n\nIngredienser\n1 portion ris\n2 dl linser\n1 gul lök\n\n'
      'Gör så här\nKoka riset mjukt.\nBlanda med linser och hackad lök.\n',
    );

    expect(portions.value, isNull);
  });

  test('a portions line below the steps is not read', () async {
    final portions = await portionsOf('Kanelbullar\n\n$body\nPortioner: 2\n');

    expect(portions.value, isNull);
  });

  test('a number of persons inside a story is not servings', () async {
    const story =
        'I somras när vi var 2 personer i stugan bakade vi de här nästan '
        'varje kväll.';
    final portions = await portionsOf('Kanelbullar\n\n$story\n\n$body');

    expect(portions.value, isNull);
  });
}
