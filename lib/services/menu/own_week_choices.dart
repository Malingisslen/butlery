/// BUT-2483 D3: choices on the dishes a path puts on the person's own week
/// when it holds no allergen scope: "Lägg i menyn" from a recipe, the
/// multi-select and copying a week.
///
/// The choice is made against what the person's own profile avoids
/// ([HouseholdService.ownMenuPreferences]), from memory, so it costs no
/// read. It may not cover a meal's guests or another member; the calendar
/// judges each dish against its own meal, so a choice that does not cover
/// that meal leaves the dish marked.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';

abstract final class OwnWeekChoices {
  /// [next] with choices on each dish that is new since [previous] or has
  /// another recipe there ([EntryChoiceWriter.apply]); [next] itself for a
  /// household week. A dish's recipe is looked up in [recipes] first, then
  /// through [recipeById]; a dish whose recipe neither has gets no choice.
  static WeeklyMenuPlan apply(
    WeeklyMenuPlan next, {
    required WeeklyMenuPlan? previous,
    required UserProfile? profile,
    List<Recipe> recipes = const [],
    Recipe? Function(String recipeId)? recipeById,
  }) {
    // A household week's choices come from what its members share, never
    // from one member's own profile (H-82).
    if (next.householdId != null) return next;
    final avoided = HouseholdService.ownMenuPreferences(profile);
    final given = {for (final r in recipes) r.id: r};
    return EntryChoiceWriter.apply(
      next,
      previous: previous,
      recipeFor: (id) => given[id] ?? recipeById?.call(id),
      avoidedAt: (_, _) => avoided,
    );
  }
}
