// BUT-1508: the services the menu-to-shopping-list generator reaches for. Each
// is a lookup because the services are user-scoped and replaced at sign-in.
library;

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';

class MenuShoppingLinks {
  const MenuShoppingLinks({
    required this.menuPlans,
    required this.recipes,
    required this.auth,
    required this.pantry,
    required this.shopping,
    required this.analytics,
    this.householdSize,
    this.portionHousehold,
    this.twoWeekMenu,
  });

  final WeeklyMenuPlanService Function() menuPlans;
  final UnifiedRecipeService Function() recipes;
  final AuthRepository Function() auth;
  final PantryService Function() pantry;
  final UnifiedShoppingService Function() shopping;

  /// Null when analytics is not available: the list is made all the same.
  final AnalyticsService? Function() analytics;

  /// How many eat a week's middagar when no day says otherwise, from memory;
  /// null when it is not filled in (BUT-2540).
  final int? Function(WeeklyMenuPlan week)? householdSize;

  /// Who in the household gets a swap on their own portion in a week; answers
  /// null when that could not be read.
  final Future<PortionHousehold?> Function(WeeklyMenuPlan week)?
  portionHousehold;

  /// Whether two weeks can be filled together (BUT-2548).
  final bool Function()? twoWeekMenu;
}
