// lib/viewmodels/hem/hem_suggestion_pool.dart
//
// The recipes Hem may suggest or swap a planned dish to, and the household
// preferences they are filtered for (HemViewModel).
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';

/// Dinners quicker than this are what a suggestion prefers ("snabblaga").
const int hemQuickMinutes = 45;

/// The recipes row 3 may suggest, in a stable order: those that pass the
/// menu's allergen and dietary filter for [prefs] with an unknown status
/// counted as unsafe whatever the household's own "include unknown" choice
/// is. Quick dishes ([hemQuickMinutes] or less) come alone when there are
/// any, so the suggestion is something that can be cooked tonight.
List<Recipe> hemSuggestionPool(
  List<Recipe> library,
  UserAllergenPreferences prefs,
) {
  final strict = UserAllergenPreferences(
    trackedAllergens: prefs.trackedAllergens,
    trackedDietary: prefs.trackedDietary,
    includeUnknownInMenu: false,
  );
  final allergenSafe = MenuGenerator.filterByPrefs(
    library,
    strict,
    allergens: true,
  );
  final safe =
      MenuGenerator.filterByPrefs(
          allergenSafe,
          strict,
          allergens: false,
        ).where((r) => r.title.trim().isNotEmpty).toList()
        ..sort((a, b) => a.id.compareTo(b.id));
  final quick = safe.where((r) {
    final minutes = r.timeMinutes;
    return minutes != null && minutes <= hemQuickMinutes;
  }).toList();
  return quick.isNotEmpty ? quick : safe;
}

/// The household's [prefs] when everyone's allergies are known, else null:
/// with someone unknown no suggestion is safe.
UserAllergenPreferences? hemPrefsOrNull(
  UserAllergenPreferences prefs,
  MenuPrefSource source,
) => source.isRosterIncomplete ? null : prefs;

/// The preferences a suggestion is made for: the household's, or null when
/// the profile is not loaded, the roster is incomplete or the read fails.
Future<UserAllergenPreferences?> hemHouseholdPrefs(
  UserService userService, {
  Future<(UserAllergenPreferences, MenuPrefSource)> Function(UserService)
      resolve =
      MenuGenerator.resolveHouseholdPrefs,
}) async {
  try {
    if (userService.currentUserProfile == null) return null;
    final (prefs, source) = await resolve(userService);
    return hemPrefsOrNull(prefs, source);
  } catch (_) {
    return null;
  }
}

/// Whether every normalised ingredient of [recipe] is among
/// [pantryIngredientIds]. False when the recipe has no normalised
/// ingredients: "Frånvaro av data är aldrig ett säkert svar"
/// holds for the pantry claim too.
bool hemAllInPantry(Recipe recipe, Set<String> pantryIngredientIds) {
  final needed = recipe.core.ingredientsNormalized;
  if (needed == null || needed.isEmpty) return false;
  return needed.every(pantryIngredientIds.contains);
}
