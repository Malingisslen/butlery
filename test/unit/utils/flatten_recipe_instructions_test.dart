/// `recipeInstructions` as one lone object at any level is read like a list
/// (helhetstest omgång 1: Dietdoctor serves one `HowToSection`, each
/// `HowToStep` carrying its text in one nested `HowToDirection`). The same
/// shapes go through every reader of the structured data.
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/services/extraction/site_parsers/arla_recipe_parser.dart';
import 'package:butlery/services/extraction/site_parsers/ica_recipe_parser.dart';
import 'package:butlery/services/extraction/site_parsers/koket_recipe_parser.dart';
import 'package:butlery/services/extraction/site_parsers/recept_recipe_parser.dart';
import 'package:butlery/services/extraction/site_parsers/recipe_quality_scorer.dart';
import 'package:butlery/services/extraction/site_parsers/recipe_site_parser.dart';
import 'package:butlery/services/import/extractors/schema_org_recipe_extractor.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/parsing/tiers/parsing_context.dart';
import 'package:butlery/services/parsing/tiers/schema_org_tier.dart';
import 'package:butlery/utils/recipe_scraper.dart';

const _steps = ['Smält smöret.', 'Tillsätt buljongen.', 'Mixa soppan slät.'];

/// The Dietdoctor shape: a lone section, lone directions inside each step.
final Map<String, dynamic> _loneSection = {
  '@type': 'HowToSection',
  'name': 'Instructions',
  'itemListElement': [
    for (final t in _steps)
      {
        '@type': 'HowToStep',
        'itemListElement': {'@type': 'HowToDirection', 'text': t},
      },
  ],
};

final _shapes = <String, Object>{
  'a lone HowToSection': _loneSection,
  'a lone HowToStep with a lone HowToDirection': {
    '@type': 'HowToStep',
    'itemListElement': {'@type': 'HowToDirection', 'text': _steps.first},
  },
  'a HowToTip with text': [
    {'@type': 'HowToStep', 'text': _steps.first},
    {'@type': 'HowToTip', 'text': _steps.last},
  ],
  'a list of HowToStep, as before': [
    for (final t in _steps) {'@type': 'HowToStep', 'text': t},
  ],
};

final _expected = <String, List<String>>{
  'a lone HowToSection': _steps,
  'a lone HowToStep with a lone HowToDirection': [_steps.first],
  'a HowToTip with text': [_steps.first, _steps.last],
  'a list of HowToStep, as before': _steps,
};

String _page(Object instructions) =>
    '<html><head><script type="application/ld+json">'
    '${jsonEncode({
      '@context': 'https://schema.org',
      '@type': 'Recipe',
      'name': 'Krämig sellerisoppa',
      'recipeIngredient': ['50 g smör', '1 gul lök', '1 l buljong'],
      'recipeInstructions': instructions,
    })}'
    '</script></head><body></body></html>';

void main() {
  for (final shape in _shapes.entries) {
    group(shape.key, () {
      final expected = _expected[shape.key]!;

      test('recipeInstructionTexts reads every step', () {
        expect(recipeInstructionTexts(shape.value), expected);
      });

      test('SchemaOrgRecipeExtractor reads every step', () {
        expect(
          SchemaOrgRecipeExtractor.extractInstructions({
            'recipeInstructions': shape.value,
          }),
          expected,
        );
      });

      test('the quality scorer counts every step', () {
        final score = RecipeQualityScorer.score({
          'name': 'x',
          'recipeIngredient': ['1 ägg'],
          'recipeInstructions': shape.value,
        });
        expect(score.instructionCount, expected.length);
      });

      test('the site parsers read every step', () {
        final parsers = <RecipeSiteParser>[
          ArlaRecipeParser(),
          IcaRecipeParser(),
          KoketRecipeParser(),
          ReceptRecipeParser(),
        ];
        for (final parser in parsers) {
          final data = extractRecipeFromHtml(_page(shape.value))!;
          final cleaned = parser.cleanRecipeFormatting(data);
          expect(
            cleaned['recipeInstructions'],
            expected,
            reason: parser.domain,
          );
        }
      });

      test('Tier 1 reads every step', () async {
        final tier = SchemaOrgTier(
          ingredientStrategy: IngredientParsingStrategy(),
          getFeatureFlags: () => null,
        );
        final result = await tier.parse(
          ParsingContext.fromUrl(
            url: 'https://example.com/recept',
            htmlContent: _page(shape.value),
            userId: 'u',
            parserVersion: '2.0.0',
          ),
        );
        expect(result.recipe!.instructions.value, expected);
      });
    });
  }

  test('a section name is a heading, never a step', () {
    expect(
      recipeInstructionTexts(_loneSection),
      isNot(contains('Instructions')),
    );
  });

  group('a whole method in one text (BUT-2697)', () {
    List<String> steps(String text) => recipeInstructionTexts([text]);

    test('is split at its own numbers, with or without a space before', () {
      expect(
        steps(
          '(Ta fram smöret i tid.)1. Rör smör och socker.2. Tillsätt 2 dl '
          'mjöl. Rör om.\n3. Grädda i 175 grader.',
        ),
        [
          '(Ta fram smöret i tid.)',
          'Rör smör och socker.',
          'Tillsätt 2 dl mjöl. Rör om.',
          'Grädda i 175 grader.',
        ],
      );
    });

    test('is split when a colon opens it', () {
      expect(steps('Gör så här: 1. Rör. 2. Vispa. 3. Grädda.'), [
        'Gör så här:',
        'Rör.',
        'Vispa.',
        'Grädda.',
      ]);
    });

    test('stays whole when the numbers are not three in a row', () {
      for (final text in [
        'Rör ihop allt. Grädda sedan.',
        '1. Rör ihop. 2. Grädda.',
        'Se steg 1. Rör. Vispa 3 dl grädde. Häll i 2 dl.',
        '1. Rör. 3. Grädda. 4. Servera.',
        '1. Häll i formen nr: 2. Grädda. 3. Servera.',
      ]) {
        expect(steps(text), [text], reason: text);
      }
    });

    test('is not looked for when the page has its own steps', () {
      const own = ['1. Rör. 2. Vispa. 3. Vänd.', 'Grädda.'];
      expect(recipeInstructionTexts(own), own);
    });
  });
}
