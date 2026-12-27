import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/widgets/recipe/duplicate_merge_sheet.dart';

import '../../../infrastructure/helpers/correction_reader.dart';

Recipe _makeRecipe({
  String id = 'test-id',
  String title = 'Test Recipe',
  String description = '',
  List<String> ingredients = const [],
  List<String> instructions = const [],
  int? timeMinutes,
  int? portions,
  String? yieldText,
  List<String> imageUrls = const [],
  String? sourceUrl,
}) {
  return Recipe(
    core: RecipeCore(
      id: id,
      title: title,
      description: description,
      ingredients: ingredients,
      instructions: instructions,
      timeMinutes: timeMinutes,
      portions: portions,
      yieldText: yieldText,
      imageUrls: imageUrls,
      sourceUrl: sourceUrl,
      mealType: 'dinner',
    ),
    type: RecipeType.personal,
  );
}

void main() {
  group('portions and yield', () {
    DuplicateMergeResult result(Recipe existing, Recipe imported) =>
        DuplicateMergeResult(
          choice: DuplicateMergeChoice.mergeBestFields,
          existingRecipe: existing,
          newRecipe: imported,
          similarityScore: 0.8,
        );

    test('replacing takes the yield of the import, not the old portions', () {
      final replaced = result(
        _makeRecipe(portions: 4),
        _makeRecipe(yieldText: '20 bullar'),
      ).buildReplacedRecipe();
      expect(replaced.portions, isNull);
      expect(replaced.yieldText, '20 bullar');
    });

    test('merging keeps the portions either of them has', () {
      final merged = result(
        _makeRecipe(yieldText: '20 bullar'),
        _makeRecipe(portions: 10),
      ).buildMergedRecipe();
      expect(merged.portions, 10);
      expect(merged.yieldText, isNull);

      final kept = result(
        _makeRecipe(yieldText: '20 bullar'),
        _makeRecipe(),
      ).buildMergedRecipe();
      expect(kept.yieldText, '20 bullar');

      final taken = result(
        _makeRecipe(),
        _makeRecipe(yieldText: '20 bullar'),
      ).buildMergedRecipe();
      expect(taken.yieldText, '20 bullar');
    });
  });

  group('DuplicateMergeResult.buildMergedRecipe', () {
    test('prefers more ingredients from new recipe', () {
      final existing = _makeRecipe(
        id: 'existing-1',
        ingredients: ['mjol', 'agg'],
      );
      final newRecipe = _makeRecipe(
        id: 'new-1',
        ingredients: ['mjol', 'agg', 'mjolk', 'smor'],
      );

      final result = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: newRecipe,
        similarityScore: 0.8,
      );

      final merged = result.buildMergedRecipe();
      expect(merged.ingredients.length, 4);
      expect(merged.ingredients, newRecipe.ingredients);
    });

    test('prefers more instructions from existing recipe', () {
      final existing = _makeRecipe(
        id: 'existing-1',
        instructions: ['step 1', 'step 2', 'step 3'],
      );
      final newRecipe = _makeRecipe(
        id: 'new-1',
        instructions: ['step 1'],
      );

      final result = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: newRecipe,
        similarityScore: 0.8,
      );

      final merged = result.buildMergedRecipe();
      expect(merged.instructions.length, 3);
    });

    test('step headings come from the side whose steps won (BUT-2518)', () {
      final existing = _makeRecipe(
        id: 'existing-1',
        instructions: ['Forma', 'Stek'],
      ).copyWith(instructionSections: const ['Biffar', 'Biffar']);
      final longer = _makeRecipe(
        id: 'new-1',
        instructions: ['Forma', 'Stek', 'Koka såsen'],
      ).copyWith(instructionSections: const ['Biffar', 'Biffar', 'Sås']);
      final shorter = _makeRecipe(id: 'new-2', instructions: ['Stek']);

      DuplicateMergeResult merge(Recipe newRecipe) => DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: newRecipe,
        similarityScore: 0.8,
      );

      expect(merge(longer).buildMergedRecipe().core.instructionSections, [
        'Biffar',
        'Biffar',
        'Sås',
      ]);
      expect(merge(shorter).buildMergedRecipe().core.instructionSections, [
        'Biffar',
        'Biffar',
      ]);
    });

    test('prefers non-null time from new recipe', () {
      final existing = _makeRecipe(id: 'existing-1', timeMinutes: null);
      final newRecipe = _makeRecipe(id: 'new-1', timeMinutes: 30);

      final result = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: newRecipe,
        similarityScore: 0.8,
      );

      final merged = result.buildMergedRecipe();
      expect(merged.timeMinutes, 30);
    });

    test('keeps existing time when new is null', () {
      final existing = _makeRecipe(id: 'existing-1', timeMinutes: 45);
      final newRecipe = _makeRecipe(id: 'new-1', timeMinutes: null);

      final result = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: newRecipe,
        similarityScore: 0.8,
      );

      final merged = result.buildMergedRecipe();
      expect(merged.timeMinutes, 45);
    });

    test('prefers new recipe images when available', () {
      final existing = _makeRecipe(id: 'existing-1', imageUrls: []);
      final newRecipe = _makeRecipe(
        id: 'new-1',
        imageUrls: ['https://example.com/image.jpg'],
      );

      final result = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: newRecipe,
        similarityScore: 0.8,
      );

      final merged = result.buildMergedRecipe();
      expect(merged.imageUrls.length, 1);
    });

    test('keeps existing images when new has none', () {
      final existing = _makeRecipe(
        id: 'existing-1',
        imageUrls: ['https://example.com/old.jpg'],
      );
      final newRecipe = _makeRecipe(id: 'new-1', imageUrls: []);

      final result = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: newRecipe,
        similarityScore: 0.8,
      );

      final merged = result.buildMergedRecipe();
      expect(merged.imageUrls.length, 1);
    });

    test('preserves existing recipe id', () {
      final existing = _makeRecipe(id: 'existing-1');
      final newRecipe = _makeRecipe(id: 'new-1');

      final result = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: newRecipe,
        similarityScore: 0.8,
      );

      final merged = result.buildMergedRecipe();
      expect(merged.id, 'existing-1');
    });

    test('prefers non-null sourceUrl', () {
      final existing = _makeRecipe(id: 'existing-1', sourceUrl: null);
      final newRecipe = _makeRecipe(
        id: 'new-1',
        sourceUrl: 'https://example.com/recipe',
      );

      final result = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: newRecipe,
        similarityScore: 0.8,
      );

      final merged = result.buildMergedRecipe();
      expect(merged.sourceUrl, 'https://example.com/recipe');
    });

    test('prefers longer description', () {
      final existing = _makeRecipe(
        id: 'existing-1',
        description: 'Short',
      );
      final newRecipe = _makeRecipe(
        id: 'new-1',
        description:
            'A much longer and more detailed description of the recipe',
      );

      final result = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: newRecipe,
        similarityScore: 0.8,
      );

      final merged = result.buildMergedRecipe();
      expect(merged.description, newRecipe.description);
    });

    test('prefers non-null portions', () {
      final existing = _makeRecipe(id: 'existing-1', portions: null);
      final newRecipe = _makeRecipe(id: 'new-1', portions: 4);

      final result = DuplicateMergeResult(
        choice: DuplicateMergeChoice.mergeBestFields,
        existingRecipe: existing,
        newRecipe: newRecipe,
        similarityScore: 0.8,
      );

      final merged = result.buildMergedRecipe();
      expect(merged.portions, 4);
    });
  });

  group('DuplicateMergeResult.buildReplacedRecipe', () {
    test("the new recipe's steps take the new recipe's headings", () {
      final existing = _makeRecipe(
        id: 'existing-1',
        instructions: ['Forma', 'Stek'],
      ).copyWith(instructionSections: const ['Biffar', 'Sås']);
      final result = DuplicateMergeResult(
        choice: DuplicateMergeChoice.replaceWithNew,
        existingRecipe: existing,
        newRecipe: _makeRecipe(id: 'new-1', instructions: ['Stek', 'Forma']),
        similarityScore: 0.9,
      );

      final replaced = result.buildReplacedRecipe();
      expect(replaced.instructions, ['Stek', 'Forma']);
      expect(replaced.core.instructionSections, isNull);

      final withHeadings = DuplicateMergeResult(
        choice: DuplicateMergeChoice.replaceWithNew,
        existingRecipe: existing,
        newRecipe: _makeRecipe(
          id: 'new-2',
          instructions: ['Stek', 'Forma'],
        ).copyWith(instructionSections: const ['Sås', 'Biffar']),
        similarityScore: 0.9,
      ).buildReplacedRecipe();
      expect(withHeadings.core.instructionSections, ['Sås', 'Biffar']);
    });
  });

  DuplicateMergeResult resultOf(Recipe existing, Recipe incoming) =>
      DuplicateMergeResult(
        choice: DuplicateMergeChoice.replaceWithNew,
        existingRecipe: existing,
        newRecipe: incoming,
        similarityScore: 0.9,
      );

  final builds = <String, Recipe Function(DuplicateMergeResult)>{
    'replace': (r) => r.buildReplacedRecipe(),
    'merge': (r) => r.buildMergedRecipe(),
  };

  for (final MapEntry(key: name, value: build) in builds.entries) {
    group("$name: the user's corrections", () {
      Recipe corrected() =>
          _makeRecipe(
                id: 'existing-1',
                ingredients: ['rismjöl', 'ägg'],
              )
              .copyWith(
                tagOverrides: const TagOverrides(
                  allergenOverrides: {
                    'gluten': TriState.free,
                    'soja': TriState.unknown,
                    'mjölk': TriState.contains,
                  },
                  dietaryOverrides: {
                    'vegansk': TriState.free,
                    'vegetarisk': TriState.contains,
                  },
                  addedTags: {'fredagsmys'},
                  removedTags: {'vardag'},
                ),
              )
              .correctedBy();

      test('"free from" does not hide an allergen in the new ingredients', () {
        readRecipesAs(kViewerId);
        final tags = TagResult(
          tags: const {},
          allergenStatus: const {'gluten': TriState.contains},
          dietaryStatus: const {},
          coverage: 1,
          unknownIngredients: const [],
          generatedAt: DateTime.utc(2026, 12, 20),
          generatorVersion: 'test',
        );
        // The mistake this guards against: the correction still counts.
        expect(
          AllergenVerdict.forAllergen(
            corrected().copyWith(tagResult: tags),
            'gluten',
          ).effective,
          TriState.free,
        );

        final built = build(
          resultOf(
            corrected(),
            _makeRecipe(id: 'new-1', ingredients: ['vetemjöl', 'ägg']),
          ),
        ).copyWith(tagResult: tags);
        expect(built.ingredients, ['vetemjöl', 'ägg']);
        expect(
          AllergenVerdict.forAllergen(built, 'gluten').effective,
          TriState.contains,
        );
      });

      test('only "contains" and the tags stay when the ingredients change', () {
        final kept = build(
          resultOf(
            corrected(),
            _makeRecipe(id: 'new-1', ingredients: ['vetemjöl', 'ägg']),
          ),
        ).tagOverrides!;
        expect(kept.allergenOverrides, {'mjölk': TriState.contains});
        expect(kept.allergenEditedAt.keys, ['mjölk']);
        expect(kept.dietaryOverrides, {'vegetarisk': TriState.contains});
        expect(kept.addedTags, {'fredagsmys'});
        expect(kept.removedTags, {'vardag'});
      });

      test('all stay when the ingredients are the same', () {
        final existing = corrected();
        final built = build(
          resultOf(
            existing,
            _makeRecipe(id: 'new-1', ingredients: ['rismjöl', 'ägg']),
          ),
        );
        expect(built.tagOverrides!.toJson(), existing.tagOverrides!.toJson());
      });
    });

    group('$name: baked-in parts', () {
      EmbeddedPart part(EmbeddedPartStatus status, [String name = 'Fond']) =>
          EmbeddedPart(heading: name, sourceTitle: name, status: status);
      const ready = EmbeddedPartStatus.ready;
      const missing = EmbeddedPartStatus.missing;

      Recipe recipe(
        String id, {
        List<String> rows = const ['ris', 'lök'],
        List<String> steps = const ['Koka'],
        List<EmbeddedPart>? parts,
      }) => _makeRecipe(
        id: id,
        ingredients: rows,
        instructions: steps,
      ).copyWith(embeddedParts: parts);

      // As the tagger leaves a recipe whose own rows hold no gluten.
      TriState gluten(Recipe built) => AllergenVerdict.forAllergen(
        built.copyWith(
          tagResult: TagResult(
            tags: const {},
            allergenStatus: const {'gluten': TriState.free},
            dietaryStatus: const {},
            coverage: 1,
            unknownIngredients: const [],
            generatedAt: DateTime.utc(2026, 12, 20),
            generatorVersion: kTagGeneratorVersion,
          ),
        ),
        'gluten',
      ).effective;

      List<(String, EmbeddedPartStatus)> partsOf(Recipe r) => [
        for (final p in r.core.embeddedParts ?? const <EmbeddedPart>[])
          (p.heading, p.status),
      ];

      test('without any, the dish may read free from', () {
        final built = build(resultOf(recipe('old'), recipe('new')));
        expect(built.core.embeddedParts, isNull);
        expect(gluten(built), TriState.free);
      });

      test("the import's signal of a food left unread comes along", () {
        final built = build(
          resultOf(
            recipe('old'),
            recipe('new', parts: const [EmbeddedPart.unreadFood]),
          ),
        );
        expect(built.hasMissingParts, isTrue);
        expect(gluten(built), TriState.unknown);
      });

      test("the import's missing part comes along", () {
        final built = build(
          resultOf(recipe('old'), recipe('new', parts: [part(missing)])),
        );
        expect(partsOf(built), [('Fond', missing)]);
        expect(gluten(built), TriState.unknown);
      });

      test("the recipe's own missing part stays, once", () {
        final old = recipe('old', parts: [part(missing)]);
        for (final parts in [
          null,
          [part(missing, ' fond ')],
        ]) {
          final built = build(
            resultOf(old, recipe('new', rows: ['ris', 'purjo'], parts: parts)),
          );
          expect(partsOf(built), [('Fond', missing)]);
          expect(gluten(built), TriState.unknown);
        }
      });

      test('a ready part whose rows are gone does not hide the missing one '
          'with its name', () {
        final built = build(
          resultOf(
            recipe('old', parts: [part(ready)]),
            recipe(
              'new',
              rows: ['ris', 'purjo'],
              steps: ['Fräs'],
              parts: [part(missing)],
            ),
          ),
        );
        expect(partsOf(built), [('Fond', missing)]);
        expect(gluten(built), TriState.unknown);
      });

      test('a ready part goes with its rows and steps', () {
        final built = build(
          resultOf(
            recipe('old', parts: [part(ready)]),
            recipe('new', rows: ['ris', 'purjo'], steps: ['Fräs']),
          ),
        );
        expect(built.core.embeddedParts, isNull);
      });

      test(
        'a ready part whose rows are still there answers the missing one',
        () {
          final built = build(
            resultOf(
              recipe('old', parts: [part(ready)]),
              recipe('new', parts: [part(missing)]),
            ),
          );
          expect(partsOf(built), [('Fond', ready)]);
        },
      );

      test('a part that could not be read is never dropped as a repeat', () {
        final built = build(
          resultOf(
            recipe('old', parts: [part(ready, '')]),
            recipe('new', parts: [part(missing, '')]),
          ),
        );
        expect(gluten(built), TriState.unknown);
      });
    });

    group('$name: picture and source', () {
      const image = 'https://exempel.se/gammal.jpg';
      const link = 'https://exempel.se/recept';
      Recipe existing() => _makeRecipe(
        id: 'existing-1',
        imageUrls: [image],
        sourceUrl: link,
      ).copyWith(sourceAuthor: 'Anna', sourceText: 'Gammal text');

      for (final MapEntry(key: what, value: url) in const {
        'no source': null,
        'an empty source': '',
        'only a label': 'Importerat från text',
      }.entries) {
        test('stay when the import has no picture and $what', () {
          final built = build(
            resultOf(existing(), _makeRecipe(id: 'new-1', sourceUrl: url)),
          );
          expect(built.imageUrls, [image]);
          expect(built.sourceUrl, link);
          expect(built.sourceAuthor, 'Anna');
          expect(built.sourceText, 'Gammal text');
        });
      }

      test("are the import's when it has them, the author with its link", () {
        final built = build(
          resultOf(
            existing(),
            _makeRecipe(
              id: 'new-1',
              imageUrls: ['https://annan.se/ny.jpg'],
              sourceUrl: 'https://annan.se/recept',
            ),
          ),
        );
        expect(built.imageUrls, ['https://annan.se/ny.jpg']);
        expect(built.sourceUrl, 'https://annan.se/recept');
        expect(built.sourceAuthor, isNull);
        expect(built.sourceText, isNull);
      });
    });
  }

  group('merge: baked-in parts when each side wins one half', () {
    const fond = EmbeddedPart(
      heading: 'Fond',
      sourceTitle: 'Fond',
      sourceRecipeId: 'fond-1',
      status: EmbeddedPartStatus.ready,
    );
    const missing = EmbeddedPart(
      heading: 'Sås',
      sourceTitle: 'Sås',
      status: EmbeddedPartStatus.missing,
    );

    test("only the import's steps win: its missing part comes along", () {
      final merged = resultOf(
        _makeRecipe(ingredients: ['ris', 'lök'], instructions: ['Koka']),
        _makeRecipe(
          ingredients: ['ris'],
          instructions: ['Koka', 'Häll på såsen'],
        ).copyWith(embeddedParts: const [missing]),
      ).buildMergedRecipe();
      expect(merged.ingredients, ['ris', 'lök']);
      expect(merged.hasMissingParts, isTrue);
    });

    test('a ready part that keeps its steps but not its rows is missing', () {
      final merged = resultOf(
        _makeRecipe(
          ingredients: ['ris', 'vetemjöl'],
          instructions: ['Koka', 'Red av fonden'],
        ).copyWith(embeddedParts: const [fond]),
        _makeRecipe(ingredients: ['ris', 'lök'], instructions: ['Koka']),
      ).buildMergedRecipe();
      expect(merged.instructions, ['Koka', 'Red av fonden']);
      final part = merged.core.embeddedParts!.single;
      expect(part.isMissing, isTrue);
      expect(part.sourceRecipeId, 'fond-1');
    });
  });

  group('DuplicateMergeChoice', () {
    test('all enum values exist', () {
      expect(DuplicateMergeChoice.values, hasLength(4));
      expect(
        DuplicateMergeChoice.values,
        contains(DuplicateMergeChoice.keepExisting),
      );
      expect(
        DuplicateMergeChoice.values,
        contains(DuplicateMergeChoice.replaceWithNew),
      );
      expect(
        DuplicateMergeChoice.values,
        contains(DuplicateMergeChoice.saveAsNew),
      );
      expect(
        DuplicateMergeChoice.values,
        contains(DuplicateMergeChoice.mergeBestFields),
      );
    });
  });
}
