// lib/services/tagging/missing_part_guard.dart

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';

/// BUT-2519: a dish whose baked-in part is still missing has ingredients
/// nobody has seen, so it can never be "fri från" an allergen or hold a diet
/// (diet keys are positive claims: FREE means the diet holds).
///
/// The guard only ever turns FREE into UNKNOWN. CONTAINS stands, from the
/// tagger or from a person, and a person's FREE does not win while the part
/// is missing. It does win where the import only may have left a food unread
/// (BUT-2842): the person can see the whole recipe. It is applied where results are written
/// (`TaggingService`) and where they are read (`AllergenVerdict`,
/// `TagEditingService`, `RecipeSearchMatcher`), because several paths copy a
/// stored `tagResult` without re-tagging.
class MissingPartGuard {
  MissingPartGuard._();

  static TriState cap(Recipe recipe, TriState status) =>
      status == TriState.free && recipe.hasMissingParts
      ? TriState.unknown
      : status;

  /// [cap] for a status the person has chosen.
  static TriState capOwn(Recipe recipe, TriState status) =>
      status == TriState.free && recipe.lacksPart ? TriState.unknown : status;

  /// [result] with every FREE status UNKNOWN when [recipe] has a missing
  /// part; otherwise [result] itself.
  static TagResult capResult(Recipe recipe, TagResult result) {
    if (!recipe.hasMissingParts) return result;
    final household = result.household;
    return result.copyWith(
      allergenStatus: _capAll(result.allergenStatus),
      dietaryStatus: _capAll(result.dietaryStatus),
      household: household?.copyWith(
        allergenStatus: _capAll(household.allergenStatus),
        dietaryStatus: _capAll(household.dietaryStatus),
      ),
    );
  }

  static Map<String, TriState> _capAll(Map<String, TriState> statuses) => {
    for (final e in statuses.entries)
      e.key: e.value == TriState.free ? TriState.unknown : e.value,
  };
}
