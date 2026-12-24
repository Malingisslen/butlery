/// BUT-2663: `localOnly` finds a duplicate among the recipes already in memory
/// and reads nothing, for a file that can hold hundreds of recipes.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/duplicate_recipe_finder.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

Recipe _recipe(
  String id,
  String title, {
  List<String> ingredients = const ['ägg', 'mjölk', 'vetemjöl'],
  String? sourceUrl,
}) => Recipe(
  core: RecipeCore(
    id: id,
    title: title,
    description: '',
    ingredients: ingredients,
    instructions: const ['Blanda.'],
    mealType: 'Middag',
    sourceUrl: sourceUrl,
  ),
  type: RecipeType.personal,
);

void main() {
  const page = 'https://exempel.se/pannkakor';
  late MockUnifiedRecipeService service;

  void stored(List<Recipe> recipes) =>
      service.setRecipeState(recipes: recipes, isInitialized: true);

  Future<({Recipe existing, double score})?> find(
    Recipe recipe, {
    bool bySource = true,
  }) async {
    final match = await DuplicateRecipeFinder.find(
      service,
      recipe,
      bySource: bySource,
      localOnly: true,
    );
    verifyNever(() => service.findByTitle(any()));
    verifyNever(() => service.findBySourceUrl(any()));
    return match;
  }

  setUp(() {
    service = MockUnifiedRecipeService();
  });

  test('a title that differs only in case and outer space is found', () async {
    stored([
      _recipe('other', 'Fisksoppa', ingredients: const ['torsk']),
      _recipe('s', 'Ärtsoppa', ingredients: const ['gula ärtor']),
    ]);

    final match = await find(_recipe('n', '  ÄRTSOPPA ', ingredients: []));

    expect(match?.existing.id, 's');
  });

  test('the same address is found under another title', () async {
    stored([
      _recipe('s', 'Mormors', ingredients: const ['smör'], sourceUrl: page),
    ]);

    final match = await find(
      _recipe('n', 'Pannkakor', ingredients: const ['ägg'], sourceUrl: page),
    );

    expect(match?.existing.id, 's');
  });

  test('bySource false leaves a shared address out', () async {
    stored([
      _recipe('s', 'Mormors', ingredients: const ['smör'], sourceUrl: page),
    ]);

    final match = await find(
      _recipe('n', 'Pannkakor', ingredients: const ['ägg'], sourceUrl: page),
      bySource: false,
    );

    expect(match, isNull);
  });

  test('near-identical content under another title is found', () async {
    stored([
      _recipe('s', 'Tunna pannkakor'),
      _recipe(
        'other',
        'Gulaschsoppa',
        ingredients: const ['högrev', 'paprika'],
      ),
    ]);

    final match = await find(_recipe('n', 'Pannkakor'));

    expect(match?.existing.id, 's');
  });

  test('an unrelated recipe is no duplicate', () async {
    stored([
      _recipe('s', 'Gulaschsoppa', ingredients: const ['högrev', 'paprika']),
    ]);

    expect(await find(_recipe('n', 'Pannkakor', sourceUrl: page)), isNull);
  });
}
