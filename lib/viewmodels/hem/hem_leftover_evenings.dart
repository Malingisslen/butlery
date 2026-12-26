// lib/viewmodels/hem/hem_leftover_evenings.dart
//
// Hem's edits of the week and the evenings that are leftovers (BUT-2540).
library;

import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/menu/leftover_dinner_follow.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/menu/own_week_choices.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/hem/hem_suggestion_pool.dart';
import 'package:butlery/viewmodels/menu/leftover_evenings.dart';
import 'package:butlery/viewmodels/menu/leftover_judge.dart';

/// The leftover evenings as Hem judges them: by the whole household's
/// allergens and diets, read before each edit that concerns one. When they
/// cannot be read no evening an edit touches is kept.
LeftoverEvenings hemLeftoverEvenings({
  required WeeklyMenuPlanService service,
  required Recipe? Function(String recipeId) recipeById,
  required List<Recipe> Function() library,
  required Future<UserAllergenPreferences?> Function() householdPrefs,
  Future<WeekWish> Function(DateTime weekStart)? weekWish,
  Future<Map<String, Set<String>>> Function()? readDislikes,
  int? Function(WeeklyMenuPlan week) householdSize = leftoverHouseholdSize,
}) {
  UserAllergenPreferences? prefs;
  var disliked = const <String, Set<String>>{};
  return LeftoverEvenings(
    judge: LeftoverJudge(
      recipeFor: recipeById,
      prefsAt: (_, _) => prefs,
      householdSize: householdSize,
      dislikesFor: (week) =>
          MealDislikes(dislikesByMember: disliked, plan: week),
    ),
    library: (week) => hemLibraryFor(week, library()),
    addMiddag: (week, day, recipe) => service.addEntry(
      plan: week,
      day: day,
      slot: MealSlot.middag,
      recipe: recipe,
    ),
    weekWish: weekWish,
    warmUp: () async {
      prefs = null;
      prefs = await householdPrefs();
      disliked = await readDislikes?.call() ?? const {};
    },
  );
}

LeftoverEvenings hemLeftoverEveningsFromServices(
  WeeklyMenuPlanService weeks,
  UnifiedRecipeService recipes,
  Future<UserAllergenPreferences?> Function() householdPrefs,
) => hemLeftoverEvenings(
  service: weeks,
  recipeById: recipes.libraryRecipeById,
  library: () => recipes.libraryRecipes,
  householdPrefs: householdPrefs,
  weekWish: ServiceLocator.tryGet<WeekWishes>()?.of,
  readDislikes: MealDislikesResolver(householdLinksFromLocator()).readDislikes,
);

/// [after] as Hem saves it: the choices on a new dish, and the leftover
/// evenings the edit of [before] touched settled.
Future<WeeklyMenuPlan> hemSettled(
  LeftoverEvenings? evenings, {
  required WeeklyMenuPlan before,
  required WeeklyMenuPlan after,
  required Map<DayOfWeek, Lunchbox> opened,
  required UserProfile? Function() profile,
  required Recipe? Function(String recipeId) recipeById,
}) async {
  WeeklyMenuPlan withChoices(WeeklyMenuPlan week, WeeklyMenuPlan previous) =>
      OwnWeekChoices.apply(
        week,
        previous: previous,
        profile: profile(),
        recipeById: recipeById,
      );
  if (evenings == null) {
    return LeftoverDinnerFollow.afterMerge(
      withChoices(after, before),
      mine: before,
      theirs: before,
    );
  }
  if (evenings.concern(before) || evenings.concern(after)) {
    await evenings.warm(before);
  }
  final chosen = withChoices(after, before);
  final settled = evenings.settle(
    before: before,
    after: chosen,
    opened: opened,
  );
  return identical(settled, chosen) ? chosen : withChoices(settled, chosen);
}
