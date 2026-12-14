/// BUT-2483: recipes with a choice line ("smör eller margarin"), tagged by
/// hand so a test reads exactly which line and which alternatives the
/// recipe offers.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;

import '../../../infrastructure/factories/recipe_factory.dart';

const smorEllerMargarin = '50 g smör eller margarin';

const gradde = '2 dl grädde eller havregrädde';

/// [butterOrMargarine] with a second choice line, [gradde] at index 1, whose
/// oat alternative is free of milk.
Recipe butterAndCream({String id = 'gratang'}) {
  final base = butterOrMargarine(
    id: id,
    ingredients: const [smorEllerMargarin, gradde],
  );
  final choices = base.tagResult!.lineChoices!;
  return base.copyWith(
    tagResult: base.tagResult!.copyWith(
      lineChoices: LineChoices(
        lines: [
          ...choices.lines,
          ChoosableLine(
            index: 1,
            hash: LineChoices.hashOf(gradde),
            alternatives: const [
              LineAlternative(
                name: 'grädde',
                allergens: {'mjölk'},
                diets: {'vegansk'},
                known: true,
              ),
              LineAlternative(
                name: 'havregrädde',
                allergens: {'gluten'},
                diets: {},
                known: true,
              ),
            ],
          ),
        ],
        freeAllergens: choices.freeAllergens,
        freeDiets: choices.freeDiets,
      ),
    ),
  );
}

/// A recipe whose line 0 is [smorEllerMargarin] unless [ingredients] says
/// otherwise: butter carries milk, margarine is known and free of it, and
/// the rest of the recipe is known free of milk, so a household avoiding
/// milk reads it "fritt med val". [taggedLine] is the line's text when it
/// was tagged, for a recipe edited since.
Recipe butterOrMargarine({
  String id = 'kaka',
  List<String> ingredients = const [smorEllerMargarin, '2 dl vetemjöl'],
  String? taggedLine,
  int portions = 4,
}) {
  final base = RecipeFactory.build(
    id: id,
    title: id,
    mealType: 'middag',
    ingredients: ingredients,
    portions: portions,
  );
  return base.copyWith(
    tagResult: TagResult(
      tags: const {},
      allergenStatus: const {'mjölk': TriState.contains},
      dietaryStatus: const {'vegansk': TriState.contains},
      coverage: 1.0,
      generatedAt: DateTime(2026, 12, 9),
      generatorVersion: kTagGeneratorVersion,
      lineChoices: LineChoices(
        lines: [
          ChoosableLine(
            index: 0,
            hash: LineChoices.hashOf(taggedLine ?? ingredients[0]),
            alternatives: const [
              LineAlternative(
                name: 'smör',
                allergens: {'mjölk'},
                diets: {'vegansk'},
                known: true,
              ),
              LineAlternative(
                name: 'margarin',
                allergens: {},
                diets: {},
                known: true,
                checkPackage: true,
              ),
            ],
          ),
        ],
        freeAllergens: const {'mjölk'},
        freeDiets: const {'vegansk'},
      ),
    ),
  );
}
