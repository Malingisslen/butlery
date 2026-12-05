/// A pasted or photographed cookbook recipe reaches the editor without its
/// page references: the cleaner runs on what `ImportManager` hands back.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_manager.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/models/photo_ai_recipes.dart';
import 'package:butlery/services/unified/operations/personal_recipe_operations.dart';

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

/// Answers like the photo AI reading: two recipes from one photo.
class _AiReading extends ImportStrategy {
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
    final first = _aiRecipe('a', '1 sats vaniljkräm, sidan 90');
    return ImportResult.success(
      first,
      aiRecipes: PhotoAiRecipes([
        first,
        _aiRecipe('b', '1 sats mördeg (se s. 12)'),
      ]),
    );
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
}
