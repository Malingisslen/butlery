// lib/services/tagging/allergen_mismatch.dart

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';

/// BUT-1198: pure check for allergens a recipe CONTAINS that the user has not
/// configured to track. Reuses the deterministic Phase-1 allergen tags
/// `ImportManager` already attaches during import (`generatePhase1Preview`) —
/// no LLM or network call. Used by the import-flow allergen-setup banner.
///
/// `TriState.contains` is the only status that warrants the prompt:
/// `free`/`unknown` either pose no risk or carry no actionable signal.
class AllergenMismatch {
  const AllergenMismatch._();

  static Set<String> unconfiguredContainedAllergens(
    Recipe recipe,
    UserAllergenPreferences prefs,
  ) {
    // The shared verdict, so the user's own "Innehåller inte" silences the
    // banner and their own "Innehåller" raises it (BUT-2550).
    final keys = {
      ...?recipe.tagResult?.allergenStatus.keys,
      ...?recipe.tagOverrides?.allergenOverrides.keys,
    };
    return {
      for (final key in keys)
        if (!prefs.trackedAllergens.contains(key) &&
            AllergenVerdict.forAllergen(recipe, key).effective ==
                TriState.contains)
          key,
    };
  }

  /// BUT-1200: true when ANY recipe in [recipes] contains an unconfigured
  /// allergen — the trigger for the import-flow banner on multi-recipe save
  /// paths (e.g. the standalone photo-import picker), where one prompt covers
  /// the whole batch rather than firing per recipe.
  static bool anyUnconfigured(
    Iterable<Recipe> recipes,
    UserAllergenPreferences prefs,
  ) => recipes.any(
    (recipe) => unconfiguredContainedAllergens(recipe, prefs).isNotEmpty,
  );
}
