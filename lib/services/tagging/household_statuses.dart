import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/config/package_check_ingredients.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_base.dart';

/// What the allergen and diet verdicts read with the household's answers
/// counted (BUT-2483), judged by the same [phase1] as the recipe itself.
abstract final class HouseholdStatuses {
  static HouseholdTagResult? read(
    HouseholdLookup? household,
    Recipe recipe,
    TagPhase1Base phase1,
  ) {
    if (household == null) return null;
    final result = phase1.calculate(household.lookup, recipe);
    final mayCarry = {
      for (final i in household.given) ...?kPackageCheckIngredients[i.id],
    };
    final worst = mayCarry.isEmpty
        ? result
        : phase1.calculate(_carrying(household.lookup, mayCarry), recipe);
    return HouseholdTagResult(
      answers: household.answers,
      coverage: household.lookup.coverage,
      allergenStatus: _doubted(result.allergenStatus, worst.allergenStatus),
      dietaryStatus: _doubted(result.dietaryStatus, worst.dietaryStatus),
    );
  }

  /// [lookup] as if a given ingredient that varies by brand did hold what
  /// some brands put in it. Only the package can tell, so what is free only
  /// without it stays unknown.
  static IngredientLookupResult _carrying(
    IngredientLookupResult lookup,
    Set<String> mayCarry,
  ) => IngredientLookupResult(
    matched: [
      for (final i in lookup.matched)
        kPackageCheckIngredients.containsKey(i.id)
            ? i.copyWith(properties: {...i.properties, ...mayCarry})
            : i,
    ],
    unmatched: lookup.unmatched,
    coverage: lookup.coverage,
    lines: lookup.lines,
  );

  static Map<String, TriState> _doubted(
    Map<String, TriState> read,
    Map<String, TriState> worst,
  ) => {
    for (final e in read.entries)
      e.key: e.value == TriState.free && worst[e.key] != TriState.free
          ? TriState.unknown
          : e.value,
  };
}
