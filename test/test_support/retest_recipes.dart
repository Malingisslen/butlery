/// The real recipes from the whole-app test of 2026-12-22, with the verdicts
/// the app itself gave them, so a wish is tried on what people import and not
/// only on dishes made up for the case. Titles, ingredient names, time and
/// verdicts only.
library;

import 'dart:convert';
import 'dart:io';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

import '../infrastructure/factories/recipe_factory.dart';

const shrimpCocktail = 'ht1-02';
const shrimpCaesar = 'ht1-06';
const shrimpPopcorn = 'ht1-10';
const veganAubergine = 'ht1-15';
const shrimpFishStew = 'ht1-22';
const shrimpSoup = 'ht1-26';
const cashewWokId = 'ht1-27';

const _allergens = [
  'gluten',
  'mjölk',
  'ägg',
  'fisk',
  'kräftdjur',
  'blötdjur',
  'trädnötter',
  'jordnötter',
  'soja',
  'sesam',
  'selleri',
  'senap',
  'lupin',
  'sulfiter',
];
const _diets = ['vegetarisk', 'vegansk', 'pescetarian'];

List<Recipe> retestRecipes() => [
  for (final row
      in jsonDecode(
            File('test/fixtures/retest_recipes.json').readAsStringSync(),
          )
          as List)
    _recipe(row as Map<String, dynamic>),
];

Recipe _recipe(Map<String, dynamic> row) {
  final allergens = _statuses(_allergens, row['allergens'] as String);
  allergens['nötter'] = _either(
    allergens['trädnötter']!,
    allergens['jordnötter']!,
  );
  allergens['skaldjur'] = _either(
    allergens['kräftdjur']!,
    allergens['blötdjur']!,
  );
  final base = RecipeFactory.build(
    id: row['id'] as String,
    title: row['title'] as String,
    mealType: 'Middag',
    ingredients: (row['ingredients'] as List).cast<String>(),
  );
  final recipe = Recipe(
    core: base.core.copyWith(
      tagResult: TagResult(
        tags: const {},
        allergenStatus: allergens,
        dietaryStatus: _statuses(_diets, row['diets'] as String),
        coverage: (row['coverage'] as num).toDouble(),
        generatedAt: DateTime(2026),
        generatorVersion: kTagGeneratorVersion,
      ),
    ),
    type: base.type,
  );
  recipe.core.timeMinutes = row['minutes'] as int?;
  return recipe;
}

Map<String, TriState> _statuses(List<String> keys, String codes) => {
  for (final (i, key) in keys.indexed)
    key: switch (codes[i]) {
      'c' => TriState.contains,
      'f' => TriState.free,
      _ => TriState.unknown,
    },
};

TriState _either(TriState a, TriState b) {
  if (a == TriState.contains || b == TriState.contains) {
    return TriState.contains;
  }
  return a == TriState.free && b == TriState.free
      ? TriState.free
      : TriState.unknown;
}
