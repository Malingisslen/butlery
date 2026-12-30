/// The one rule for "does this recipe fit this meal" in the menu, shared by
/// generation, swap and the calendar. Menu keys are the parser's lowercase
/// slot keys ('lunch', 'middag', 'ovrigt', ...); a recipe's `mealType` is one
/// of `MealTypes.all` or free text. The calendar has only three slots
/// (lunch / middag / övrigt), so several source types collapse onto `övrigt`.
/// Pure functions, easy to unit test.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/meal_types.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_nutrition.dart';

const _ovrigtKey = 'ovrigt';

final _nonPlannableKeys = {
  MealTypes.tillbehor.toLowerCase(),
  MealTypes.grundrecept.toLowerCase(),
};

const _mainMealKeys = {'frukost', 'lunch', 'middag'};

/// Tags that on their own indicate a sauce, dip, cake, dessert or fika item
/// rather than a standalone main meal (BUT-2793).
const _nonMainMealTags = {'sås', 'dipp', 'kaka', 'dessert', 'fika'};

/// Dish-type and carb-base tags that mark a recipe as a real main meal even
/// when its title mentions a sauce/dip (e.g. "Pasta med tomatsås", "Pannkakor",
/// "Belgiska våfflor").
const _mainMealDishTags = {
  'soppa',
  'sallad',
  'gryta',
  'gratäng',
  'curry',
  'smörgås',
  'hamburgare',
  'pizza',
  'taco',
  'bowl',
  'paj',
  'köttbullar',
  'omelett',
  'pannkaka',
  'våffla',
  'wok',
  'risotto',
  'lasagne',
  'pytt',
  'biff',
  'pasta-dish',
  'rice-dish',
  'noodle-dish',
  'potato-dish',
  'bread-dish',
  'pastabaserad',
  'risbaserad',
  'potatisbaserad',
  'nudelbaserad',
  'brödbaserad',
};

/// Main-dish protein tags (meat, fish, shellfish, legumes/plant proteins).
/// `'ägg'` is excluded because cakes, cookies and bearnaise carry egg too.
final _mainMealProteinTags = Phase1NutritionCalculator.proteinTags.difference(
  const {'ägg'},
);

bool _isOvrigt(String raw) {
  final key = raw.trim().toLowerCase();
  return key == _ovrigtKey || key == 'övrigt';
}

/// Canonical lowercase menu key for a meal type (a recipe's or a request's).
///
/// Unknown or empty text becomes 'middag': the same default the app gives a
/// recipe saved without a meal type, so such a recipe is still plannable.
String menuMealKey(String rawMealType) {
  if (_isOvrigt(rawMealType)) return _ovrigtKey;
  return (MealTypes.match(rawMealType) ?? MealTypes.middag).toLowerCase();
}

/// Whether [rawMealType] may ever be suggested as a standalone meal in a
/// weekly menu (BUT-2519 del 7 / BUT-2793: `Tillbehör` and `Grundrecept` are
/// never suggested as their own meal, not even under `Övrigt`).
bool isMenuPlannableMealType(String rawMealType) =>
    !_nonPlannableKeys.contains(menuMealKey(rawMealType));

/// Whether a recipe with [recipeMealType] fits the requested menu key.
///
/// `Tillbehör` and `Grundrecept` never fit any suggested slot, not even
/// `'ovrigt'`. Otherwise an `'ovrigt'` request accepts any plannable recipe:
/// that slot is not a meal type, so its own constraint (for example a tag)
/// does the selecting.
bool fitsMealSlot(String recipeMealType, String requestedKey) {
  if (!isMenuPlannableMealType(recipeMealType)) return false;
  if (_isOvrigt(requestedKey)) return true;
  return menuMealKey(recipeMealType) == menuMealKey(requestedKey);
}

/// Whether [recipe] fits [requestedKey] as a suggested meal, combining
/// [fitsMealSlot] with a safeguard against older recipes saved with a main
/// meal type (typically `'Middag'`) whose tags show they are pure sauces,
/// dips, cakes, desserts or fika with no main-dish or main-protein tag
/// (BUT-2793).
bool fitsMealSlotForRecipe(Recipe recipe, String requestedKey) {
  if (!fitsMealSlot(recipe.mealType, requestedKey)) return false;
  if (!_mainMealKeys.contains(menuMealKey(requestedKey))) return true;
  final autoTags = recipe.tagResult?.tags;
  if (autoTags == null || autoTags.isEmpty) return true;
  final overrides = recipe.tagOverrides;
  final effectiveTags = overrides == null
      ? autoTags
      : autoTags.union(overrides.addedTags).difference(overrides.removedTags);
  if (!effectiveTags.any(_nonMainMealTags.contains)) return true;
  if (effectiveTags.any(_mainMealDishTags.contains)) return true;
  if (effectiveTags.any(_mainMealProteinTags.contains)) return true;
  return false;
}

/// Maps a raw mealType string to its calendar [MealSlot]: lunch and middag
/// keep their slot, everything else (including 'ovrigt', 'Tillbehör' and
/// 'Grundrecept' when placed manually) lands in `övrigt`, and unknown text
/// falls back to middag like [menuMealKey].
MealSlot mapMealTypeToSlot(String rawMealType) {
  switch (menuMealKey(rawMealType)) {
    case 'lunch':
      return MealSlot.lunch;
    case 'middag':
      return MealSlot.middag;
    default:
      return MealSlot.ovrigt;
  }
}
