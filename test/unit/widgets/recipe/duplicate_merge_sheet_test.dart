import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/widgets/recipe/duplicate_merge_sheet.dart';

Recipe _makeRecipe({
  String id = 'test-id',
  String title = 'Test Recipe',
  String description = '',
  List<String> ingredients = const [],
  List<String> instructions = const [],
  int? timeMinutes,
  int? portions,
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
      imageUrls: imageUrls,
      sourceUrl: sourceUrl,
      mealType: 'dinner',
    ),
    type: RecipeType.personal,
  );
}

void main() {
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
