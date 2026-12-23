/// Recipes for the week-wish tests (BUT-2628): one dish with nuts and four
/// that differ from it in one thing each.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

import '../infrastructure/factories/recipe_factory.dart';

Recipe wishRecipe(
  String id, {
  String? title,
  TriState? nuts = TriState.free,
  TriState? vegetarian = TriState.free,
  int? minutes = 20,
  List<String> ingredients = const ['1 paprika'],
  Set<String> tags = const {},
  bool tagged = true,
  String mealType = 'Middag',
}) {
  final base = RecipeFactory.build(
    id: id,
    title: title ?? id,
    mealType: mealType,
    ingredients: ingredients,
  );
  final recipe = tagged
      ? Recipe(
          core: base.core.copyWith(
            tagResult: TagResult(
              tags: tags,
              allergenStatus: {
                'nötter': ?nuts,
                'trädnötter': ?nuts,
                'kräftdjur': TriState.free,
              },
              dietaryStatus: {'vegetarisk': ?vegetarian},
              coverage: 1.0,
              generatedAt: DateTime(2026),
              generatorVersion: kTagGeneratorVersion,
              hasCoverageAnomaly: false,
            ),
          ),
          type: base.type,
        )
      : base;
  recipe.core.timeMinutes = minutes;
  return recipe;
}

const cashewTitle = 'Vegansk grönsakswok med rostade cashewnötter';

/// Vegetarian and quick: only the nuts keep it out of "utan nötter".
Recipe cashewWok() => wishRecipe(
  'cashew',
  title: cashewTitle,
  nuts: TriState.contains,
  ingredients: const ['100 g cashewnötter', '1 paprika'],
);

/// Nut-free, vegetarian and quick.
Recipe safeVeg([String id = 'safe']) => wishRecipe(id, title: 'Linsgryta $id');

/// Nut-free and quick, but meat.
Recipe meatDish() => wishRecipe(
  'meat',
  title: 'Köttfärssås',
  vegetarian: TriState.contains,
);

/// Nut-free and vegetarian, but an hour.
Recipe slowVeg() => wishRecipe('slow', title: 'Rotfruktsgratäng', minutes: 60);
