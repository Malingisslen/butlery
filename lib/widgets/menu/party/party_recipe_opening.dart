/// The recipe page for a party dish, opened as from the week.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/menu/calendar/household_recipe_flow.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/widgets/menu/calendar/week_recipe_route.dart';

Future<void> openPartyRecipe(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required WeeklyMenuPlanEntry entry,
  required HouseholdWeekViewModel? household,
}) async {
  final recipe = vm.resolveForNavigation(entry.recipeId);
  if (recipe == null) {
    return openHouseholdRecipe(
      context,
      plan: vm.plan,
      recipeId: entry.recipeId,
      currentUserId: ServiceLocator.get<PermissionService>().currentUserId,
      roster: household?.roster ?? const [],
      cookedPortionsOf: vm.cookedPortionsOf,
      entryId: entry.id,
      week: vm,
      household: household,
    );
  }
  await openDetail(
    context,
    Routes.recipeDetail,
    selectionKey: recipe.id,
    arguments: WeekRecipeRoute.args(
      recipe,
      entry: entry,
      week: WeekDishLink(week: vm, entryId: entry.id, household: household),
      cookedPortions: vm.cookedPortionsOf(entry, recipe),
    ),
  );
}
