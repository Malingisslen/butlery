import 'package:clock/clock.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:butlery/views/veckomeny_view/veckomeny_notices.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/keyboard/app_actions.dart'
    show weekShoppingRequest;
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/active_allergens.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/viewmodels/menu_viewmodel.dart';
import 'package:butlery/widgets/menu/shopping_merge_sheet.dart';

/// The week menu screen's shopping merge, from the footer button to Ångra.
mixin VeckomenyShoppingFlow<T extends StatefulWidget> on State<T> {
  /// A live menu's dishes are not in the user's own week.
  bool get isLiveMenu;

  void initShoppingRequest() =>
      weekShoppingRequest.addListener(_onShoppingRequest);

  void disposeShoppingRequest() =>
      weekShoppingRequest.removeListener(_onShoppingRequest);

  /// "Från veckomenyn" on an empty shopping list. Only a saved week with
  /// dishes starts the flow; a week not read yet or an empty one leaves the
  /// user on Meny, as before.
  void _onShoppingRequest() {
    if (!mounted || isLiveMenu) return;
    final dishes = context.read<WeeklyMenuPlanViewModel>().plannedDishCount;
    if (dishes != null && dishes > 0) unawaited(openShoppingMerge());
  }

  /// P6-U02: flow 02. The user's own week always merges the SAVED week, in
  /// either tab, so a list never comes from a suggestion that was not saved
  /// (Malin 2026-11-26). A live menu merges its dishes into the current
  /// week's list.
  ///
  /// Three outcomes stay apart:
  /// nothing to generate (a warning), failed (what happened, what is kept,
  /// Försök igen) and already running (silence). A confirmed merge opens the
  /// list and offers Ångra for 7 s.
  ///
  /// One flow at a time, from the tap until the sheet has closed and the
  /// write has finished (WeeklyMenuPlanViewModel.runShoppingFlow): a second
  /// tap during the week or pantry read opens no second sheet.
  Future<void> openShoppingMerge() =>
      context.read<WeeklyMenuPlanViewModel>().runShoppingFlow(runShoppingMerge);

  Future<void> runShoppingMerge() async {
    final planVm = context.read<WeeklyMenuPlanViewModel>();
    final menuVm = context.read<MenuViewModel>();
    final source = isLiveMenu
        ? MenuShoppingListGenerator.sourceForMenu(
            menuVm.menu,
            clock.now(),
            variantsByRecipe: {
              for (final MapEntry(:key, :value) in menuVm.dishSwaps.entries)
                key: value.variants,
            },
            avoided: _activeMenuAvoided(),
          )
        : await planVm.shoppingSource();
    if (!mounted) return;
    if (source == null) {
      showWeekShoppingListFailure(
        context,
        onRetry: () => unawaited(openShoppingMerge()),
      );
      return;
    }
    // Every dish is at a meal nobody is home for (BUT-2730). A list made
    // before still goes through the sheet, which takes those rows off.
    final nobodyHome =
        source.isEmpty &&
        source.scaledMeals > 0 &&
        source.unresolvedRecipes == 0;
    if (source.isEmpty &&
        !(nobodyHome && planVm.shoppingListHasRowsFrom(source))) {
      SnackBarUtils.showWarning(
        context,
        nobodyHome
            ? context.l10n.menuShoppingNobodyHome
            : context.l10n.menuShoppingListGenerationEmpty,
      );
      return;
    }
    final pantry = await planVm.readPantryForShopping();
    if (!mounted) return;
    final choice = await showShoppingMergeSheet(
      context,
      source: source,
      pantry: pantry,
      retryPantry: planVm.readPantryForShopping,
      updatesList: planVm.shoppingListHasRowsFrom(source),
      targets: planVm.shoppingListTargets(source),
    );
    if (choice == null || !mounted) return;
    final receipt = await planVm.applyShoppingMerge(
      choice.merge,
      targetListId: choice.targetListId,
    );
    if (!mounted) return;
    if (identical(receipt, shoppingMergeAlreadyRunning)) return;
    if (receipt == null) {
      showWeekShoppingListFailure(
        context,
        onRetry: () => unawaited(openShoppingMerge()),
      );
      return;
    }
    // The list itself is the confirmation (BUT-900); the receipt rides on
    // the root messenger above it. SnackbarRouteObserver clears snackbars on
    // every push, so the receipt is shown after the push.
    unawaited(Navigator.pushNamed(context, Routes.shoppingList));
    showShoppingMergeReceipt(
      context,
      receipt,
      onUndo: () => unawaited(undoShoppingMerge(planVm, receipt)),
    );
  }

  UserAllergenPreferences _activeMenuAvoided() => mergeActiveAllergens(
    own: ServiceLocator.tryGet<OwnProfileReader>()
        ?.currentUserProfile
        ?.allergenPreferences,
    household:
        ServiceLocator.tryGet<HouseholdChoiceSources>()?.latestActive?.avoided,
  );

  /// Ångra failed: says so, and that the rows are still on the list.
  Future<void> undoShoppingMerge(
    WeeklyMenuPlanViewModel planVm,
    MenuShoppingMergeReceipt receipt,
  ) async {
    final undone = await planVm.undoShoppingMerge(receipt);
    if (undone || !mounted) return;
    SnackBarUtils.showFailure(
      context,
      what: context.l10n.shoppingMergeUndoFailed,
      preserved: context.l10n.shoppingMergeUndoFailedKept,
    );
  }
}
