import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/page_reference_cleaner.dart';

Recipe _recipe({
  List<String> ingredients = const [],
  List<RecipeIngredient>? structured,
  List<String> steps = const [],
}) => Recipe(
  core: RecipeCore(
    id: 'r',
    title: 'Test',
    description: '',
    mealType: 'Middag',
    ingredients: ingredients,
    structuredIngredients: structured,
    instructions: steps,
  ),
  type: RecipeType.personal,
);

void main() {
  group('ingredient rows', () {
    test('drops a trailing page reference and reports it', () {
      final result = PageReferenceCleaner.clean(
        _recipe(
          ingredients: [
            '1 sats vaniljkräm, sidan 90',
            '1 sats mandelmassa, sid 86 eller',
            '400 g mandelmassa, färdigköpt eller hemgjord, se sidan 86',
            '1 sats vaniljkräm (sidan 90)',
            '2 dl mjölk',
          ],
        ),
      );

      expect(result.recipe.core.ingredients, [
        '1 sats vaniljkräm',
        '1 sats mandelmassa eller',
        '400 g mandelmassa, färdigköpt eller hemgjord',
        '1 sats vaniljkräm',
        '2 dl mjölk',
      ]);
      expect(result.references, hasLength(4));
      expect(
        result.references.every((r) => r.kind == PageReferenceKind.ingredient),
        isTrue,
      );
      expect(result.references.first.index, 0);
      expect(result.references.first.context, '1 sats vaniljkräm');
    });

    test('cleans the structured row with its text row', () {
      final result = PageReferenceCleaner.clean(
        _recipe(
          ingredients: ['1 sats vaniljkräm, sidan 90', '2 dl mjölk'],
          structured: const [
            RecipeIngredient(
              amount: 1,
              unit: 'sats',
              name: 'vaniljkräm, sidan 90',
              raw: '1 sats vaniljkräm, sidan 90',
            ),
            RecipeIngredient(
              amount: 2,
              unit: 'dl',
              name: 'mjölk',
              raw: '2 dl mjölk',
            ),
          ],
        ),
      );

      final row = result.recipe.core.structuredIngredients!.first;
      expect(row.name, 'vaniljkräm');
      expect(row.raw, '1 sats vaniljkräm');
      expect(row.amount, 1);
      expect(result.recipe.core.structuredIngredients, hasLength(2));
    });

    test('a row that is only a reference is dropped from both lists', () {
      final result = PageReferenceCleaner.clean(
        _recipe(
          ingredients: ['Receptet på såsen finns på sidan 77', '2 dl mjölk'],
          structured: const [
            RecipeIngredient(
              name: 'Receptet på såsen finns på sidan 77',
              raw: 'Receptet på såsen finns på sidan 77',
            ),
            RecipeIngredient(
              amount: 2,
              unit: 'dl',
              name: 'mjölk',
              raw: '2 dl mjölk',
            ),
          ],
        ),
      );

      expect(result.recipe.core.ingredients, ['2 dl mjölk']);
      final kept = result.recipe.core.structuredIngredients!.single;
      expect(kept.name, 'mjölk');
      expect(kept.amount, 2);
      expect(result.references.single.index, isNull);
    });
  });

  group('steps', () {
    test('removes inline references and keeps the sentence', () {
      final result = PageReferenceCleaner.clean(
        _recipe(
          steps: [
            'Tina hollandaisen. Pochera äggen (recept på sidan 87) och lägg ett ägg på varje.',
            'Servera med ratatouille på sidan 10. Servera dessutom gärna kokt ris.',
            'Rosta nötterna, sidan 87, rostade nötter ger finare smak.',
            'Röra (se s. 10).',
          ],
        ),
      );

      expect(result.recipe.core.instructions, [
        'Tina hollandaisen. Pochera äggen och lägg ett ägg på varje.',
        'Servera med ratatouille. Servera dessutom gärna kokt ris.',
        'Rosta nötterna, rostade nötter ger finare smak.',
        'Röra.',
      ]);
      // Each reference points at its step in the cleaned list.
      expect(result.references.map((r) => (r.index, r.context)), [
        (0, 'Pochera äggen'),
        (1, 'Servera med ratatouille'),
        (2, 'Rosta nötterna'),
        (3, 'Röra'),
      ]);
      expect(
        result.references.map((r) => r.context),
        containsAll([
          'Pochera äggen',
          'Servera med ratatouille',
          'Rosta nötterna',
        ]),
      );
    });

    test('drops sentences that only point elsewhere in the book', () {
      final result = PageReferenceCleaner.clean(
        _recipe(
          steps: [
            'Stek fisken. Receptet på såsen finns på sidan 77.',
            'Läs mer om hållbart kött på sid 123 (Finns det hållbart kött?).',
            'En trevlig variant finns på sidan 16 – Linssallad à la Garance.',
            'Bild sidan 39',
          ],
        ),
      );

      expect(result.recipe.core.instructions, ['Stek fisken.']);
      // The book's commentary is removed but names no recipe.
      expect(
        result.references.map((r) => r.context),
        isNot(contains(contains('hållbart'))),
      );
      expect(
        result.references.map((r) => r.context),
        contains(contains('såsen')),
      );
    });

    test('keeps step headings aligned when a step is dropped', () {
      final recipe = Recipe(
        core: RecipeCore(
          id: 'r',
          title: 'T',
          description: '',
          mealType: 'Middag',
          ingredients: const [],
          instructions: const ['Gör degen.', 'Bild sidan 39', 'Grädda.'],
          instructionSections: const ['Deg', '', 'Ugn'],
        ),
        type: RecipeType.personal,
      );

      final result = PageReferenceCleaner.clean(recipe);

      expect(result.recipe.core.instructions, ['Gör degen.', 'Grädda.']);
      expect(result.recipe.core.instructionSections, ['Deg', 'Ugn']);
    });
  });

  group('review follow-ups', () {
    test('an abbreviated page does not split the sentence', () {
      final result = PageReferenceCleaner.clean(
        _recipe(
          steps: const [
            'Gör degen. Se sid. 86.',
            'Grädda.\nBild sidan 39. Låt svalna.',
          ],
        ),
      );

      expect(result.recipe.core.instructions, [
        'Gör degen.',
        'Grädda.\nLåt svalna.',
      ]);
    });

    test('a row of only commentary is dropped without a reference', () {
      final result = PageReferenceCleaner.clean(
        _recipe(ingredients: const ['Läs mer på sid 120', '2 dl mjölk']),
      );

      expect(result.recipe.core.ingredients, ['2 dl mjölk']);
      expect(result.references, isEmpty);
    });

    test('a recipe with untouched structured rows comes back as it was', () {
      final recipe = _recipe(
        ingredients: const ['2 dl mjölk'],
        structured: const [
          RecipeIngredient(
            amount: 2,
            unit: 'dl',
            name: 'mjölk',
            raw: '2 dl mjölk',
          ),
        ],
        steps: const ['Värm mjölken.'],
      );

      expect(
        identical(PageReferenceCleaner.clean(recipe).recipe, recipe),
        isTrue,
      );
    });

    test('a dropped step hands its heading to the next step', () {
      final recipe = Recipe(
        core: RecipeCore(
          id: 'r',
          title: 'T',
          description: '',
          mealType: 'Middag',
          ingredients: const [],
          instructions: const ['Bild sidan 39', 'Gör degen.', 'Grädda.'],
          instructionSections: const ['Deg', '', 'Ugn'],
        ),
        type: RecipeType.personal,
      );

      final result = PageReferenceCleaner.clean(recipe);

      expect(result.recipe.core.instructionSections, ['Deg', 'Ugn']);
    });
  });

  group('leaves cooking text alone', () {
    test('a side of the pan is not a page', () {
      final recipe = _recipe(
        ingredients: const ['2 dl mjölk'],
        steps: const [
          'Stek på ena sidan 3 minuter.',
          'Vänd och stek andra sidan 2 min.',
          'Lägg åt sidan.',
          'Ställ in i ugnen på 200 grader.',
          'Vänd köttet på sidan 2 gånger.',
        ],
      );

      final result = PageReferenceCleaner.clean(recipe);

      expect(identical(result.recipe, recipe), isTrue);
      expect(result.references, isEmpty);
    });
  });
}
