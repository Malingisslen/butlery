// An imported recipe that refers to a part gets a missing part on it, so no
// allergen check reads it as safe until the part is in (BUT-2518/2519 del 5).

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/missing_part_seeder.dart';
import 'package:butlery/services/import/photo_recipe_merge.dart';
import 'package:butlery/services/import/models/photo_ai_recipes.dart';
import 'package:butlery/services/tagging/missing_part_guard.dart';

Recipe _recipe({
  List<String> lines = const ['4 ägg'],
  List<RecipeIngredient>? rows,
  List<EmbeddedPart>? parts,
  List<String> steps = const ['Blanda.'],
}) => Recipe(
  core: RecipeCore(
    id: 'r',
    title: 'Prinsesstårta',
    description: '',
    mealType: 'Fika',
    ingredients: lines,
    structuredIngredients: rows,
    instructions: steps,
    embeddedParts: parts,
  ),
  type: RecipeType.personal,
);

EmbeddedPart _part(String heading, EmbeddedPartStatus status) =>
    EmbeddedPart(heading: heading, sourceTitle: heading, status: status);

TagResult _allFree() => TagResult(
  tags: const {},
  allergenStatus: const {'dairy': TriState.free, 'nuts': TriState.free},
  dietaryStatus: const {'vegetarisk': TriState.free},
  coverage: 1.0,
  generatedAt: DateTime(2026),
  generatorVersion: '9.9.9',
);

void main() {
  test('each name becomes a missing part with that heading', () {
    final seeded = MissingPartSeeder.seed(_recipe(), [
      'vaniljkräm',
      'Mandelmassa',
    ]);

    expect(seeded.core.embeddedParts!.map((p) => p.heading), [
      'Vaniljkräm',
      'Mandelmassa',
    ]);
    expect(seeded.core.embeddedParts!.every((p) => p.isMissing), isTrue);
  });

  test('a seeded part makes an all-free verdict "ej kontrollerat"', () {
    final seeded = MissingPartSeeder.fromImport(
      _recipe(lines: ['1 sats vaniljkräm, sidan 90', '4 ägg']),
    );

    final capped = MissingPartGuard.capResult(seeded, _allFree());
    expect(capped.allergenStatus.values, everyElement(TriState.unknown));
    expect(capped.dietaryStatus.values, everyElement(TriState.unknown));
    expect(seeded.core.ingredients, ['1 sats vaniljkräm', '4 ägg']);
  });

  test('seeding twice adds nothing the second time', () {
    final once = MissingPartSeeder.seed(_recipe(), ['Vaniljkräm']);
    final twice = MissingPartSeeder.seed(once, ['vaniljkräm']);
    expect(twice.core.embeddedParts, hasLength(1));
  });

  test('a ready part with the same heading is not added again', () {
    final seeded = MissingPartSeeder.seed(
      _recipe(parts: [_part('Vaniljkräm', EmbeddedPartStatus.ready)]),
      ['Vaniljkräm'],
    );
    expect(seeded.hasMissingParts, isFalse);
  });

  test('a plain heading with the same name does not stop the part', () {
    final seeded = MissingPartSeeder.seed(
      _recipe(
        lines: ['5 dl mjölk'],
        rows: [
          RecipeIngredient(
            amount: 5,
            unit: 'dl',
            name: 'mjölk',
            raw: '5 dl mjölk',
            section: 'Fyllning',
          ),
        ],
      ),
      ['Fyllning'],
    );
    expect(seeded.core.embeddedParts!.single.heading, 'Fyllning');
    expect(seeded.hasMissingParts, isTrue);
  });

  test('past the cap a dish with only ready parts still gets one missing', () {
    final ready = [
      for (var i = 0; i < MissingPartSeeder.maxParts; i++)
        _part('Del $i', EmbeddedPartStatus.ready),
    ];
    final seeded = MissingPartSeeder.seed(_recipe(parts: ready), [
      'Vaniljkräm',
    ]);

    expect(seeded.hasMissingParts, isTrue);
    expect(
      seeded.core.embeddedParts,
      hasLength(MissingPartSeeder.maxParts + 1),
    );
  });

  test('past the cap nothing more is added when one is already missing', () {
    final parts = [
      for (var i = 0; i < MissingPartSeeder.maxParts; i++)
        _part(
          'Del $i',
          i == 0 ? EmbeddedPartStatus.missing : EmbeddedPartStatus.ready,
        ),
    ];
    final seeded = MissingPartSeeder.seed(_recipe(parts: parts), [
      'Vaniljkräm',
    ]);
    expect(seeded.core.embeddedParts, hasLength(MissingPartSeeder.maxParts));
    expect(seeded.hasMissingParts, isTrue);
  });

  test('twenty plain headings do not stop a part from being seeded', () {
    final rows = [
      for (var i = 0; i < 20; i++)
        RecipeIngredient(
          amount: 1,
          unit: 'st',
          name: 'vara $i',
          raw: '1 st vara $i',
          section: 'Rubrik $i',
        ),
    ];
    final seeded = MissingPartSeeder.fromImport(
      _recipe(
        lines: [for (final r in rows) r.raw],
        rows: rows,
        steps: ['Bred på vaniljkrämen, sidan 90.'],
      ),
    );
    expect(seeded.hasMissingParts, isTrue);
  });

  test('side dishes go to related and never become a part', () {
    final related = <String>[];
    final seeded = MissingPartSeeder.fromImport(
      _recipe(steps: ['Servera med ratatouille, se sidan 10.']),
      related: related,
    );
    expect(seeded.hasMissingParts, isFalse);
    expect(related, ['Ratatouille']);
  });

  test('a merged photo keeps the missing part of either page', () {
    final first = MissingPartSeeder.fromImport(
      _recipe(lines: ['1 sats vaniljkräm, sidan 90']),
    );
    final second = _recipe(lines: ['5 dl grädde']);
    final merged = mergePhotoRecipes([
      PhotoAiRecipes([first]),
      PhotoAiRecipes([second], firstContinuesFromPreviousPage: true),
    ], untitled: 'Utan namn');

    expect(merged.single.hasMissingParts, isTrue);
  });
}
