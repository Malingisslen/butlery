/// The part of the week on screen a suggestion may fill (BUT-2530): which
/// days get a middag, which day the week is counted from, and which dishes
/// the week already holds.
library;

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/menu_week_pass.dart';
import 'package:butlery/models/recipe_unified.dart';

class MenuWeekScope {
  const MenuWeekScope({
    required this.dinnerDays,
    required this.fromWeekday,
    this.excludeRecipeIds = const {},
    this.variantsById = const {},
    this.choiceAllergens,
    this.admits,
    this.wishDiets = const {},
    this.takesWishes = true,
    this.pass,
    this.repeatRecipeIds = const {},
  });

  /// ISO weekdays that get a middag. Empty means none, not every day: a week
  /// whose only open meals are lunchboxes gets no middag.
  final Set<int> dinnerDays;

  /// ISO weekday the week is counted from: today in this week, Monday in a
  /// later one, so a later week is not cut to the days left of this one.
  final int fromWeekday;

  /// Dishes already in the week. They leave the pool rather than the result,
  /// so the generator picks another dish instead of losing a place.
  final Set<String> excludeRecipeIds;

  /// How those of [excludeRecipeIds] that are changed for the week are cooked.
  final Map<String, List<EntryVariant>> variantsById;

  /// BUT-2483: what the household avoids, when the suggestion may take a
  /// dish the week's wish ("utan mjölk") refuses only because a choice line
  /// ("smör eller margarin") carries the allergen. Null keeps the wish as
  /// strict as before.
  final Set<String>? choiceAllergens;

  /// What the dishes already in the week were asked to be: a recipe this
  /// refuses leaves the pool, as those in the week do. Null admits all.
  final bool Function(Recipe recipe)? admits;

  /// The diets [admits] asks for, so a fixed day they leave without a dish can
  /// be explained.
  final Set<String> wishDiets;

  /// Whether the suggestion places the dishes asked for next week ("Ta med
  /// nästa vecka" and the household's wishes, BUT-2541).
  final bool takesWishes;

  /// Which week of a wish for two this is; null when one week is filled.
  final MenuWeekPass? pass;

  /// The dishes the other week of a wish for two holds: they stay in the pool,
  /// so a small one still fills the week, but every other dish goes first.
  final Set<String> repeatRecipeIds;

  MenuWeekScope admitting(
    bool Function(Recipe recipe) admits, {
    Set<String> diets = const {},
  }) => _copy(admits: admits, wishDiets: diets);

  MenuWeekScope withChoiceAllergens(Set<String> allergens) =>
      _copy(choiceAllergens: allergens);

  /// This week as [pass] of a wish for two, beside one that holds [repeats].
  MenuWeekScope besideWeek(MenuWeekPass? pass, Set<String> repeats) =>
      _copy(pass: pass, repeatRecipeIds: repeats);

  MenuWeekScope _copy({
    bool Function(Recipe recipe)? admits,
    Set<String>? wishDiets,
    Set<String>? choiceAllergens,
    MenuWeekPass? pass,
    Set<String>? repeatRecipeIds,
  }) => MenuWeekScope(
    dinnerDays: dinnerDays,
    fromWeekday: fromWeekday,
    excludeRecipeIds: excludeRecipeIds,
    variantsById: variantsById,
    choiceAllergens: choiceAllergens ?? this.choiceAllergens,
    admits: admits ?? this.admits,
    wishDiets: wishDiets ?? this.wishDiets,
    takesWishes: takesWishes,
    pass: pass ?? this.pass,
    repeatRecipeIds: repeatRecipeIds ?? this.repeatRecipeIds,
  );

  List<Recipe> poolOf(List<Recipe> recipes) => [
    for (final r in recipes)
      if (!excludeRecipeIds.contains(r.id) && (admits?.call(r) ?? true)) r,
  ];
}
