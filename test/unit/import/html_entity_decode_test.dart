/// HTML entities in JSON-LD steps and ingredient lines are decoded on the
/// way in (helhetstest omgång 1: sallysbakingaddiction's "video &amp; post").
/// JSON-LD sits in a script block, so the HTML parser leaves them alone.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/import/extractors/schema_org_recipe_extractor.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/parsing/tiers/parsing_context.dart';
import 'package:butlery/services/parsing/tiers/schema_org_tier.dart';
import 'package:butlery/utils/recipe_scraper.dart';

const _encoded = [
  'Se videon &amp; inlägget.',
  'Det&#8217;s klart.',
  'Koka 2&nbsp;min.',
];
const _decoded = ['Se videon & inlägget.', 'Det’s klart.', 'Koka 2 min.'];

String _page(Map<String, dynamic> recipe) =>
    '<html><head><script type="application/ld+json">'
    '${jsonEncode({'@context': 'https://schema.org', '@type': 'Recipe', ...recipe})}'
    '</script></head><body></body></html>';

void main() {
  test('decodeHtmlEntities decodes &amp;, &#8217; and &nbsp;', () {
    expect(_encoded.map(decodeHtmlEntities), _decoded);
  });

  test('steps read from a page come out decoded', () {
    final data = extractRecipeFromHtml(
      _page({
        'name': 'x',
        'recipeInstructions': [
          for (final t in _encoded) {'@type': 'HowToStep', 'text': t},
        ],
      }),
    )!;

    expect(recipeInstructionTexts(data['recipeInstructions']), _decoded);
    expect(SchemaOrgRecipeExtractor.extractInstructions(data), _decoded);
  });

  test('Tier 1 decodes a recipeInstructions given as one string', () async {
    final tier = SchemaOrgTier(
      ingredientStrategy: IngredientParsingStrategy(),
      getFeatureFlags: () => null,
    );
    final result = await tier.parse(
      ParsingContext.fromUrl(
        url: 'https://example.com/recept',
        htmlContent: _page({
          'name': 'x',
          'recipeInstructions': 'Se videon &amp; inlägget.\nDet&#8217;s klart.',
        }),
        userId: 'u',
        parserVersion: '2.0.0',
      ),
    );

    expect(result.recipe!.instructions.value, [
      'Se videon & inlägget.',
      'Det’s klart.',
    ]);
  });

  test('ingredient lines read by the extractor come out decoded', () {
    final data = extractRecipeFromHtml(
      _page({
        'name': 'x',
        'recipeIngredient': ['1 dl salt &amp; peppar', '2&nbsp;dl mjölk'],
      }),
    )!;

    expect(SchemaOrgRecipeExtractor.extractIngredients(data), [
      '1 dl salt & peppar',
      '2 dl mjölk',
    ]);
  });

  test('Tier 1 reads decoded steps and ingredient lines', () async {
    final tier = SchemaOrgTier(
      ingredientStrategy: IngredientParsingStrategy(),
      getFeatureFlags: () => null,
    );
    final result = await tier.parse(
      ParsingContext.fromUrl(
        url: 'https://example.com/recept',
        htmlContent: _page({
          'name': 'x',
          'recipeIngredient': ['1 dl salt &amp; peppar'],
          'recipeInstructions': [
            for (final t in _encoded) {'@type': 'HowToStep', 'text': t},
          ],
        }),
        userId: 'u',
        parserVersion: '2.0.0',
      ),
    );

    final recipe = result.recipe!;
    expect(recipe.instructions.value, _decoded);
    expect(
      recipe.ingredients.value!.single.originalLine,
      '1 dl salt & peppar',
    );
  });
}
