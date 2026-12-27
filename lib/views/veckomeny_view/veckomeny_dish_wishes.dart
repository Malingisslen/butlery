import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/widgets/menu/next_week/next_week_page.dart';
import 'package:butlery/viewmodels/family/household_dish_wishes_viewmodel.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/dish_wishes/dish_wish_sheet.dart';
import 'package:butlery/widgets/menu/dish_wishes/household_dish_wishes_page.dart';

/// Hushållet del 6b from the household week: the wishes page under ⋮ and, for
/// an account that cannot edit the week, "Önska en rätt" in its empty state.
/// Nothing here reads when the week opens; the page reads when it is opened.
class VeckomenyDishWishes {
  VeckomenyDishWishes._();

  /// The household week on screen, or null when the week is not a
  /// household's or the signed-in account is not known.
  static HouseholdDishWishesViewModel? _viewModel(
    BuildContext context,
    WeeklyMenuPlanViewModel planVm,
  ) {
    final household = context.read<HouseholdWeekViewModel?>();
    final householdId = planVm.plan?.householdId;
    final me = household?.currentUserId;
    if (household == null || householdId == null || me == null) return null;
    return HouseholdDishWishesViewModel(
      householdId: householdId,
      currentUserId: me,
      isAdult: !household.isTeen,
      roster: household.roster,
    );
  }

  /// The ⋮ row is offered on a household week and, without a household, on
  /// the person's own.
  static bool offered(BuildContext context, WeeklyMenuPlanViewModel planVm) {
    final plan = planVm.plan;
    if (plan == null) return false;
    if (plan.householdId == null) {
      return ServiceLocator.tryGet<NextWeekService>() != null;
    }
    return context.read<HouseholdWeekViewModel?>()?.active ?? false;
  }

  static void openPage(BuildContext context, WeeklyMenuPlanViewModel planVm) {
    if (planVm.plan?.householdId == null) {
      unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => NextWeekPage(
              service: ServiceLocator.get<NextWeekService>(),
              plannedRecipeIds: {
                for (final e in planVm.plan?.entries ?? const [])
                  e.recipeId as String,
              },
            ),
          ),
        ),
      );
      return;
    }
    final vm = _viewModel(context, planVm);
    if (vm == null) return;
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => HouseholdDishWishesPage(
            viewModel: vm,
            recipes: DishWishRecipes.fromLocator(vm.currentUserId),
            plannedIds: HouseholdDishWishesViewModel.plannedIds(
              planVm.plan,
              vm.currentUserId,
            ),
          ),
        ),
      ),
    );
  }

  static Future<void> openSheet(
    BuildContext context,
    WeeklyMenuPlanViewModel planVm,
  ) async {
    final vm = _viewModel(context, planVm);
    if (vm == null) return;
    try {
      final made = await showDishWishSheet(
        context,
        viewModel: vm,
        recipes: DishWishRecipes.fromLocator(vm.currentUserId),
        plannedIds: HouseholdDishWishesViewModel.plannedIds(
          planVm.plan,
          vm.currentUserId,
        ),
      );
      if (made == true && context.mounted) {
        SnackBarUtils.showSuccess(context, context.l10n.dishWishSaved);
      }
    } finally {
      vm.dispose();
    }
  }
}
