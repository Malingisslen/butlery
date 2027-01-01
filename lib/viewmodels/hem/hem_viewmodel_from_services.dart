// lib/viewmodels/hem/hem_viewmodel_from_services.dart

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';
import 'package:butlery/viewmodels/hem/hem_leftover_dinner.dart';
import 'package:butlery/viewmodels/hem/hem_leftover_evenings.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/read_household_roster.dart';

/// The existing sources: the week's plan (the Meny tab's service), the
/// library's recipes, and the pantry of the signed-in user (as the pantry
/// view reads it, PantryViewModel).
HemViewModel hemViewModelFromServices() {
  final offline = ServiceLocator.tryGet<OfflineService>();
  final weeks = ServiceLocator.get<WeeklyMenuPlanService>();
  final recipes = ServiceLocator.get<UnifiedRecipeService>();
  final recipeById = recipes.libraryRecipeById;
  UserProfile? ownProfile() =>
      ServiceLocator.get<OwnProfileReader>().currentUserProfile;
  Future<UserAllergenPreferences?> prefs() =>
      hemHouseholdPrefs(ServiceLocator.get<OwnProfileReader>());
  final evenings = hemLeftoverEveningsFromServices(weeks, recipes, prefs);
  return HemViewModel(
    readWeek: weeks.readWeek,
    weekSaved: weeks.savedOrWritten,
    allergenScope: MealAllergenScope.resolveFromLocator,
    allergenScopeOn: MealAllergenScope.isOnFromLocator,
    recipeById: recipeById,
    pantry: HemPantryRead.fromServices().items,
    isOnline: () => offline?.isOnline ?? true,
    library: () => recipes.libraryRecipes,
    householdPrefs: prefs,
    currentUserId: () => ServiceLocator.get<PermissionService>().currentUserId,
    replaceDish: (swap) => hemReplaceDish(
      weeks,
      swap,
      recipeById: recipeById,
      profile: ownProfile,
      evenings: evenings,
    ),
    leftoverDinner: HemLeftoverDinner.over(
      weeks,
      recipeById: recipeById,
      profile: ownProfile,
      evenings: evenings,
    ),
    householdRoster: readHouseholdRoster,
    weekWish: ServiceLocator.tryGet<WeekWishes>()?.of,
    moveDinner: (move) => hemMoveDinner(
      weeks,
      move,
      recipeById: recipeById,
      profile: ownProfile,
      evenings: evenings,
    ),
    strikeDinner: (strike, {required undo}) => hemStrikeDinner(
      weeks,
      strike,
      undo: undo,
      recipeById: recipeById,
      profile: ownProfile,
      evenings: evenings,
    ),
    moveEnabled: () =>
        ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
          FeatureFlags.enableNotTonight,
        ) ??
        false,
    fixedDinnerDays: () => {
      for (final r in ownProfile()?.recurringDayRules ?? const [])
        if (r.meal == MealSlot.middag && !r.paused) r.day,
    },
    isAdult: () => ownProfile()?.isAccountAdult ?? false,
    nextWeek: () => ServiceLocator.tryGet<NextWeekService>(),
    portionHousehold: (week) async =>
        ServiceLocator.tryGet<PortionHouseholdReader>()?.forPlan(week),
  );
}
