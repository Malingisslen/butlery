/// BUT-2483 D5: the recipe list's allergen and diet filters read "fritt med
/// val" as ONE set, so a recipe passes with a choice only when one pick per
/// line frees it of every active key at once.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/viewmodels/recipe_list/recipe_choice_filter.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../services/menu/entry_choice_fixtures.dart';
import '../../../infrastructure/helpers/correction_reader.dart';

/// [butterAndCream] where the cream line's alternatives split the two keys:
/// grädde carries milk, havregrädde gluten, and the recipe's own verdict is
/// CONTAINS for both.
Recipe _creamSplitsMilkAndGluten() {
  final base = butterAndCream();
  final result = base.tagResult!;
  return base.copyWith(
    tagResult: result.copyWith(
      allergenStatus: const {
        'mjölk': TriState.contains,
        'gluten': TriState.contains,
      },
      lineChoices: LineChoices(
        lines: result.lineChoices!.lines,
        freeAllergens: const {'mjölk', 'gluten'},
        freeDiets: const {'vegansk'},
      ),
    ),
  );
}

void main() {
  setUp(() => readRecipesAs(kViewerId));

  const milk = RecipeChoiceFilter(allergens: {'mjölk'}, diets: {});

  test('a choice recipe passes dairy-free and names the pick', () {
    final match = milk.match(butterOrMargarine());

    expect(match, isNotNull);
    expect(match!.picks, ['margarin']);
    expect(match.keys, ['mjölk']);
  });

  test('two choice lines name both picks in recipe order', () {
    expect(milk.match(butterAndCream())!.picks, ['margarin', 'havregrädde']);
  });

  test('a manual "innehåller" keeps the recipe out', () {
    final corrected = butterOrMargarine().copyWith(
      tagOverrides: const TagOverrides(
        allergenOverrides: {'mjölk': TriState.contains},
      ),
    );

    expect(milk.match(corrected), isNull);
  });

  test('a manual "fri" is a plain pass with no name', () {
    final corrected = butterOrMargarine()
        .copyWith(
          tagOverrides: const TagOverrides(
            allergenOverrides: {'mjölk': TriState.free},
          ),
        )
        .correctedBy();

    final match = milk.match(corrected);
    expect(match, isNotNull);
    expect(match!.picks, isEmpty);
    expect(match.keys, isEmpty);
  });

  test('two keys whose alternatives conflict on one line keep it out, '
      'though each key alone lets it in', () {
    final recipe = _creamSplitsMilkAndGluten();
    const gluten = RecipeChoiceFilter(allergens: {'gluten'}, diets: {});
    const both = RecipeChoiceFilter(allergens: {'mjölk', 'gluten'}, diets: {});

    expect(milk.match(recipe)!.picks, ['margarin', 'havregrädde']);
    expect(gluten.match(recipe)!.picks, ['grädde']);
    expect(both.match(recipe), isNull);
  });

  test('an allergen and a diet in one set share the pick', () {
    const milkAndVegan = RecipeChoiceFilter(
      allergens: {'mjölk'},
      diets: {'vegansk'},
    );

    final match = milkAndVegan.match(butterOrMargarine())!;
    expect(match.picks, ['margarin']);
    expect(match.keys, ['mjölk', 'vegansk']);
  });

  test('a line edited since it was tagged is no choice', () {
    final edited = butterOrMargarine(taggedLine: '50 g smör eller olja');

    expect(milk.match(edited), isNull);
  });
}
