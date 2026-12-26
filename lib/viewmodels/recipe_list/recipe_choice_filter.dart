import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';

/// A recipe the allergen and diet filters keep.
class ChoiceFilterMatch {
  /// The alternatives the recipe is free with ("margarin"), in recipe order;
  /// empty when it is plainly free of every key.
  final List<String> picks;

  /// The allergen and diet keys that are free only with [picks], in the
  /// order the filter holds them; empty when the recipe is plainly free.
  final List<String> keys;

  const ChoiceFilterMatch(this.picks, {this.keys = const []});

  /// The keys of [verdict] that are free with a choice, or null when there
  /// are none.
  static ChoiceFilterMatch? of(HouseholdVerdict verdict) {
    final freed = [
      for (final e in [
        ...verdict.allergens.entries,
        ...verdict.diets.entries,
      ])
        if (e.value.verdict == ChoiceVerdict.freeWithChoice) e,
    ];
    final picks = <int, String>{
      for (final e in freed)
        for (final p in e.value.picks.entries) p.key: p.value.name,
    };
    if (picks.isEmpty) return null;
    final lines = picks.keys.toList()..sort();
    return ChoiceFilterMatch(
      {for (final i in lines) picks[i]!}.toList(),
      keys: [for (final e in freed) e.key],
    );
  }
}

/// The recipe list's allergen and status-diet filters as ONE set (BUT-2483):
/// a recipe passes when it is free of every key, or when one
/// [AllergenVerdict.forHousehold] call over the whole set reads every key
/// free or free with a choice, so a single pick per line serves all of them.
class RecipeChoiceFilter {
  final Set<String> allergens;
  final Set<String> diets;

  const RecipeChoiceFilter({required this.allergens, required this.diets});

  bool get isEmpty => allergens.isEmpty && diets.isEmpty;

  /// Null when the recipe fails the filters.
  ChoiceFilterMatch? match(Recipe recipe) {
    final plain =
        allergens.every(
          (k) =>
              AllergenVerdict.forAllergen(recipe, k).effective == TriState.free,
        ) &&
        diets.every(
          (k) =>
              AllergenVerdict.forDietary(recipe, k).effective == TriState.free,
        );
    if (plain) return const ChoiceFilterMatch([]);

    final verdict = AllergenVerdict.forHousehold(
      recipe,
      allergens: allergens,
      diets: diets,
    );
    final answers = [...verdict.allergens.values, ...verdict.diets.values];
    final passes = answers.every(
      (a) =>
          a.verdict == ChoiceVerdict.free ||
          a.verdict == ChoiceVerdict.freeWithChoice,
    );
    return passes ? ChoiceFilterMatch.of(verdict) : null;
  }
}
