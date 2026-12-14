/// BUT-2483 D1: the calendar's verdict on a dish reads the choice stored on
/// that dish ("Använd margarin"), not only the recipe's own tags.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

import '../../services/menu/entry_choice_fixtures.dart';

const _avoidsMilk = UserAllergenPreferences(
  trackedAllergens: {'mjölk'},
  trackedDietary: {},
);

WeeklyMenuPlanEntry _entry(
  Recipe recipe, {
  List<EntryVariant> variants = const [],
}) => WeeklyMenuPlanEntry(
  id: 'e1',
  day: DayOfWeek.mon,
  slot: MealSlot.middag,
  recipeId: recipe.id,
  recipeTitle: recipe.title,
  variants: variants,
);

({Set<String> unsafe, Set<String> unchecked}) _verdicts(
  Recipe recipe,
  List<EntryVariant> variants, {
  UserAllergenPreferences household = _avoidsMilk,
}) {
  final plan = WeeklyMenuPlan(
    id: 'u_2026-W50',
    userId: 'u',
    weekStartDate: DateTime(2026, 12, 7),
    entries: [_entry(recipe, variants: variants)],
    createdAt: DateTime(2026, 12, 1),
    updatedAt: DateTime(2026, 12, 1),
  );
  return MealAllergenScope(
    household: household,
  ).entryVerdicts(plan, (_) => recipe);
}

EntryVariant _pick(String chosen, {String line = smorEllerMargarin}) =>
    EntryVariant(
      ingredientIndex: 0,
      lineHash: LineChoices.hashOf(line),
      chosen: chosen,
      reasonKey: 'mjölk',
      auto: true,
    );

void main() {
  final recipe = butterOrMargarine();

  test('a dish with margarine chosen is neither unsafe nor unchecked for a '
      'household avoiding milk', () {
    final v = _verdicts(recipe, [_pick('margarin')]);
    expect(v.unsafe, isEmpty);
    expect(v.unchecked, isEmpty);
  });

  test('the same dish with the choice removed ("Använd smör") is unsafe', () {
    expect(_verdicts(recipe, const []).unsafe, {'e1'});
    expect(_verdicts(recipe, [_pick('smör')]).unsafe, {'e1'});
  });

  test('a choice made for the line before it was edited does not free the '
      'dish', () {
    final v = _verdicts(recipe, [
      _pick('margarin', line: '50 g smör eller olja'),
    ]);
    expect(v.unsafe, {'e1'});
  });

  test('a choice that frees milk leaves the dish unsafe for another avoided '
      'allergen it contains', () {
    final withNuts = recipe.copyWith(
      tagResult: recipe.tagResult!.copyWith(
        allergenStatus: const {
          'mjölk': TriState.contains,
          'nötter': TriState.contains,
        },
      ),
    );
    final variants = [_pick('margarin')];
    expect(_verdicts(withNuts, variants).unsafe, isEmpty);
    expect(
      _verdicts(
        withNuts,
        variants,
        household: const UserAllergenPreferences(
          trackedAllergens: {'mjölk', 'nötter'},
          trackedDietary: {},
        ),
      ).unsafe,
      {'e1'},
    );
  });
}
