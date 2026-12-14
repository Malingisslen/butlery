/// BUT-2483: a choice line's index is a position in `core.ingredients`, the
/// list tagging reads (`LineChoicesBuilder` refuses a lookup of another
/// length). The shopping list substitutes by position in
/// `Recipe.structuredIngredients`, so the two must line up even when a
/// heading or a blank row sits above the choice line, and whether or not the
/// stored structured rows line up themselves.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/factories/recipe_factory.dart';
import '../menu/entry_choice_fixtures.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

const _rows = ['Deg:', '', '2 dl vetemjöl', smorEllerMargarin];

/// [_rows] with the choice line at index 3, below a heading and a blank row.
Recipe _pie({List<RecipeIngredient>? structured}) {
  final base = RecipeFactory.build(
    id: 'paj',
    title: 'paj',
    mealType: 'middag',
    ingredients: _rows,
  );
  return base.copyWith(
    structuredIngredients: structured,
    tagResult: TagResult(
      tags: const {},
      allergenStatus: const {'mjölk': TriState.contains},
      dietaryStatus: const {},
      coverage: 1.0,
      generatedAt: DateTime(2026, 12, 9),
      generatorVersion: kTagGeneratorVersion,
      lineChoices: LineChoices(
        lines: [
          ChoosableLine(
            index: 3,
            hash: LineChoices.hashOf(smorEllerMargarin),
            alternatives: const [
              LineAlternative(
                name: 'smör',
                allergens: {'mjölk'},
                diets: {},
                known: true,
              ),
              LineAlternative(
                name: 'margarin',
                allergens: {},
                diets: {},
                known: true,
              ),
            ],
          ),
        ],
        freeAllergens: const {'mjölk'},
        freeDiets: const {},
      ),
    ),
  );
}

const _vetemjol = RecipeIngredient(
  amount: 2,
  unit: 'dl',
  name: 'vetemjöl',
  raw: '2 dl vetemjöl',
);
const _smorRow = RecipeIngredient(
  amount: 50,
  unit: 'g',
  name: 'smör eller margarin',
  raw: smorEllerMargarin,
);

final _margarin = EntryVariant(
  ingredientIndex: 3,
  lineHash: LineChoices.hashOf(smorEllerMargarin),
  chosen: 'margarin',
);

List<AggregatedShoppingItem> _aggregate(Recipe recipe) =>
    MenuShoppingAggregator.aggregateForMerge(
      [(recipe: recipe, factor: 1.0)],
      choices: [
        [_margarin],
      ],
    ).items;

void _expectSubstitutedOnTheChoiceRow(List<AggregatedShoppingItem> items) {
  final byName = {for (final i in items) i.name: i};
  expect((byName['margarin']?.amount, byName['margarin']?.unit), (50.0, 'g'));
  expect((byName['vetemjöl']?.amount, byName['vetemjöl']?.unit), (2.0, 'dl'));
  expect(byName.keys, isNot(contains('smör eller margarin')));
}

void main() {
  test('raw rows only: the choice lands on its own row', () {
    final pie = _pie();
    expect(pie.structuredIngredients.map((e) => e.raw), _rows);

    _expectSubstitutedOnTheChoiceRow(_aggregate(pie));
  });

  test('stored structured rows that line up: the choice lands on its own '
      'row', () {
    final pie = _pie(
      structured: const [
        RecipeIngredient(name: 'Deg:', raw: 'Deg:'),
        RecipeIngredient(name: '', raw: ''),
        _vetemjol,
        _smorRow,
      ],
    );
    expect(
      pie.structuredIngredients.map((e) => e.raw),
      _rows,
      reason: 'premise: the stored rows are used as they are',
    );
    expect(pie.structuredIngredients[3].isStructured, isTrue);

    _expectSubstitutedOnTheChoiceRow(_aggregate(pie));
  });

  test('stored structured rows without the heading and blank row are not '
      'used, so positions still follow core.ingredients', () {
    final pie = _pie(structured: const [_vetemjol, _smorRow]);
    expect(
      pie.structuredIngredients.map((e) => e.raw),
      _rows,
      reason: 'premise: the getter falls back to one raw row per line',
    );

    _expectSubstitutedOnTheChoiceRow(_aggregate(pie));
  });

  test('"Byt rätt" gives the dish no variants from the recipe it replaced', () {
    final service = WeeklyMenuPlanService(
      repository: _MockRepo(),
      userService: _MockUserService(),
    );
    addTearDown(service.onDispose);
    final plan = WeeklyMenuPlan(
      id: 'u_w',
      userId: 'u',
      weekStartDate: DateTime(2026, 12, 7),
      entries: [
        WeeklyMenuPlanEntry(
          id: 'a',
          day: DayOfWeek.mon,
          slot: MealSlot.middag,
          recipeId: 'kaka',
          recipeTitle: 'kaka',
          variants: [_margarin],
        ),
      ],
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 1),
    );

    final swapped = service.replaceEntryRecipe(
      plan: plan,
      entryId: 'a',
      recipeId: 'paj',
      recipeTitle: 'paj',
    );

    expect(swapped.entries.single.recipeId, 'paj');
    expect(swapped.entries.single.variants, isEmpty);
  });
}
