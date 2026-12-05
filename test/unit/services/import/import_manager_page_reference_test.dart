/// A pasted or photographed cookbook recipe reaches the editor without its
/// page references: the cleaner runs on what `ImportManager` hands back.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/import/import_links.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/models/photo_ai_recipes.dart';
import 'package:butlery/services/import/photo_recipe_merge.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';
import 'package:butlery/services/unified/types/recipe_types.dart'
    show RecipeOperationResult;
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';

class _NoopPersonalOps extends Mock implements PersonalRecipeOperations {}

Recipe _aiRecipe(String id, String row) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    mealType: 'Middag',
    ingredients: [row],
    instructions: const ['Blanda.'],
  ),
  type: RecipeType.personal,
);

TagResult _allFree() => TagResult(
  tags: const {},
  allergenStatus: const {'dairy': TriState.free, 'nuts': TriState.free},
  dietaryStatus: const {'vegetarisk': TriState.free},
  coverage: 1.0,
  generatedAt: DateTime(2026),
  generatorVersion: kTagGeneratorVersion,
);

class _Lookup extends Mock implements IngredientLookupService {}

class _Generator extends Mock implements TagGenerator {}

class _Permissions extends Mock implements PermissionService {}

/// The real preview tagging over a tagger that finds every allergen and diet
/// free, as it would for "1 sats vaniljkräm" with nothing else known.
TaggingService _tagging() {
  final lookup = _Lookup();
  final generator = _Generator();
  when(
    () => lookup.lookupFromRaw(any(), userId: any(named: 'userId')),
  ).thenAnswer(
    (_) async =>
        const IngredientLookupResult(matched: [], unmatched: [], coverage: 1),
  );
  when(
    () => generator.generatePhase1Only(
      ingredients: any(named: 'ingredients'),
      recipe: any(named: 'recipe'),
      timeout: any(named: 'timeout'),
    ),
  ).thenAnswer((_) => _allFree());
  return TaggingService(
    lookupService: lookup,
    permissionService: _Permissions(),
    tagGenerator: generator,
  );
}

ImportLinks _links(TaggingService tagging) =>
    ImportLinks(tagging: () => tagging);

void _expectMissingAndNotFree(Recipe recipe) {
  expect(recipe.hasMissingParts, isTrue);
  final tags = recipe.tagResult;
  expect(tags, isNotNull);
  expect(tags!.allergenStatus, isNotEmpty);
  expect(tags.allergenStatus.values, everyElement(TriState.unknown));
  expect(tags.dietaryStatus.values, everyElement(TriState.unknown));
}

/// Answers like the photo AI reading, one page per call.
class _AiReading extends ImportStrategy {
  _AiReading([List<PhotoAiRecipes>? pages])
    : _pages =
          pages ??
          [
            PhotoAiRecipes([
              _aiRecipe('a', '1 sats vaniljkräm, sidan 90'),
              _aiRecipe('b', '1 sats mördeg (se s. 12)'),
            ]),
          ];

  final List<PhotoAiRecipes> _pages;
  var _next = 0;

  @override
  String get strategyName => 'Text Import';
  @override
  bool canHandle(String input) => true;
  @override
  bool validateInput(String input) => true;
  @override
  String get inputExample => '';
  @override
  String get description => '';

  @override
  Future<ImportResult> import(
    String input, {
    Map<String, dynamic>? options,
  }) async {
    final page = _pages[_next++];
    return ImportResult.success(page.recipes.first, aiRecipes: page);
  }
}

const _page =
    'Vaniljbullar\n'
    'Ingredienser\n'
    '5 dl vetemjöl\n'
    '2 dl mjölk\n'
    '1 sats vaniljkräm, sidan 90\n'
    'Gör så här\n'
    'Baka ut degen till bullar.\n'
    'Fyll med vaniljkrämen (recept på sidan 90) och grädda.';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    await TestServiceLocator.initialize();
    registerFallbackValue(
      const IngredientLookupResult(matched: [], unmatched: [], coverage: 1),
    );
    registerFallbackValue(_aiRecipe('x', 'x'));
    registerFallbackValue(Duration.zero);
  });

  test('page references are gone from the parsed rows and steps', () async {
    final manager = ImportManager(_NoopPersonalOps());

    final batch = await manager.autoParseMulti(_page, reflow: true);

    expect(batch.successfulRecipes, isNotEmpty);
    final core = batch.successfulRecipes.first.core;
    // Premise: the row and the step survived parsing at all.
    expect(core.ingredients.any((l) => l.contains('vaniljkräm')), isTrue);
    expect(core.instructions.any((l) => l.contains('vaniljkrämen')), isTrue);
    expect(core.ingredients.join('\n'), isNot(contains('sidan')));
    expect(core.instructions.join('\n'), isNot(contains('sidan')));
    for (final row in core.structuredIngredients ?? const []) {
      expect(row.name, isNot(contains('sidan')));
      expect(row.raw, isNot(contains('sidan')));
    }
  });

  test(
    'every recipe of an AI photo reading is cleaned, not only the first',
    () async {
      final manager = ImportManager.withStrategies(_NoopPersonalOps(), [
        _AiReading(),
      ]);

      final result = await manager.importWithStrategy('Text Import', 'foto');

      final recipes = result.aiRecipes!.recipes;
      expect(recipes.map((r) => r.core.ingredients.single), [
        '1 sats vaniljkräm',
        '1 sats mördeg',
      ]);
    },
  );

  test(
    'a single import carries the part and its preview is not free',
    () async {
      final manager = ImportManager(
        _NoopPersonalOps(),
        links: _links(_tagging()),
      );

      final batch = await manager.autoParseMulti(_page, reflow: true);

      final recipe = batch.successfulRecipes.first;
      expect(
        recipe.core.embeddedParts!.map((p) => p.heading),
        contains('Vaniljkräm'),
      );
      _expectMissingAndNotFree(recipe);
    },
  );

  test('every recipe of an AI photo reading gets its part and a preview '
      'that is not free', () async {
    final manager = ImportManager.withStrategies(
      _NoopPersonalOps(),
      [_AiReading()],
      links: _links(_tagging()),
    );

    final result = await manager.importWithStrategy('Text Import', 'foto');

    final recipes = result.aiRecipes!.recipes;
    expect(recipes.map((r) => r.core.embeddedParts!.single.heading), [
      'Vaniljkräm',
      'Mördeg',
    ]);
    recipes.forEach(_expectMissingAndNotFree);
  });

  test('the picker\'s save keeps the part and the preview on each', () async {
    final ops = _NoopPersonalOps();
    when(
      () => ops.addUnifiedRecipe(any()),
    ).thenAnswer((_) async => RecipeOperationResult.success());
    final manager = ImportManager.withStrategies(
      ops,
      [_AiReading()],
      links: _links(_tagging()),
    );
    final result = await manager.importWithStrategy('Text Import', 'foto');
    final viewModel = SmartImportViewModel(importManager: manager);

    final ok = await viewModel.saveSelectedRecipes(result.aiRecipes!.recipes);

    expect(ok, isTrue);
    final saved = verify(
      () => ops.addUnifiedRecipe(captureAny()),
    ).captured.cast<Recipe>();
    expect(saved, hasLength(2));
    saved.forEach(_expectMissingAndNotFree);
  });

  test('a photo joined across pages keeps the part and previews as not '
      'free', () async {
    final tagging = _tagging();
    final manager = ImportManager.withStrategies(
      _NoopPersonalOps(),
      [
        _AiReading([
          PhotoAiRecipes([
            _aiRecipe('a', '2 dl mjölk'),
            _aiRecipe('b', '1 sats mördeg (se s. 12)'),
          ]),
          PhotoAiRecipes([
            _aiRecipe('', '3 dl grädde'),
          ], firstContinuesFromPreviousPage: true),
        ]),
      ],
      links: _links(tagging),
    );
    final first = await manager.importWithStrategy('Text Import', 'sida 1');
    final second = await manager.importWithStrategy('Text Import', 'sida 2');

    final merged = mergePhotoRecipes([
      first.aiRecipes!,
      second.aiRecipes!,
    ], untitled: 'Utan namn');

    expect(merged, hasLength(2));
    final joined = merged.last;
    expect(joined.core.ingredients, contains('3 dl grädde'));
    // The picker tags a joined recipe again before it is shown.
    final preview = joined.core.copyWith(
      tagResult: await tagging.generatePhase1Preview(joined),
    );
    _expectMissingAndNotFree(
      Recipe(core: preview, type: joined.type),
    );
  });

  test('a recipe the strategy already tagged free reads "ej kontrollerat" '
      'once a part is missing', () async {
    final tagged = _aiRecipe('a', '1 sats vaniljkräm, sidan 90');
    final manager = ImportManager.withStrategies(
      _NoopPersonalOps(),
      [
        _AiReading([
          PhotoAiRecipes([
            Recipe(
              core: tagged.core.copyWith(tagResult: _allFree()),
              type: tagged.type,
            ),
          ]),
        ]),
      ],
      links: _links(_tagging()),
    );

    final result = await manager.importWithStrategy('Text Import', 'foto');

    final recipe = result.recipe!;
    expect(recipe.hasMissingParts, isTrue);
    // Premise: the strategy's own free verdict is what the recipe carries.
    expect(
      recipe.tagResult!.allergenStatus.values,
      everyElement(TriState.free),
    );
    for (final key in ['dairy', 'nuts']) {
      expect(
        AllergenVerdict.forAllergen(recipe, key).effective,
        TriState.unknown,
      );
    }
    expect(
      AllergenVerdict.forDietary(recipe, 'vegetarisk').effective,
      TriState.unknown,
    );
  });
}
