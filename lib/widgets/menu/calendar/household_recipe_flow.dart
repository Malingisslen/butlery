import 'package:flutter/material.dart';

import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/menu/guest_dish_verdict.dart';
import 'package:butlery/viewmodels/menu/household_recipe_opener.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';

/// A tap on a dish another household member put in the week, when the recipe
/// is not in the reader's own cache: reads it from the owner and opens it
/// read-only, or says calmly why it cannot be opened. Does nothing for a dish
/// that is not such a recipe. [entryId] is the dish tapped: the same recipe
/// twice in a week may be cooked in two ways (BUT-2488). [opener] is for tests.
Future<void> openHouseholdRecipe(
  BuildContext context, {
  required WeeklyMenuPlan? plan,
  required String recipeId,
  required String? currentUserId,
  required List<HouseholdRosterMember> roster,
  int? presentServings,
  int? Function(WeeklyMenuPlanEntry entry, Recipe recipe)? cookedPortionsOf,
  String? entryId,
  HouseholdRecipeOpener? opener,
  WeeklyMenuPlanViewModel? week,
  HouseholdWeekViewModel? household,
}) async {
  final entry = plan?.entries
      .where((e) => e.recipeId == recipeId)
      .where((e) => entryId == null || e.id == entryId)
      .where((e) => e.recipeOwnerId != null)
      .firstOrNull;
  if (plan == null || entry == null) return;
  final ownerId = HouseholdRecipeOpener.foreignOwnerOf(
    plan,
    entry,
    currentUserId,
  );
  if (ownerId == null) return;

  final reader =
      opener ??
      HouseholdRecipeOpener(
        read: ({required ownerId, required recipeId}) =>
            ServiceLocator.get<RecipeRepository>().readSharedRecipe(
              ownerId: ownerId,
              recipeId: recipeId,
            ),
      );
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  final outcome = await reader.open(
    plan: plan,
    ownerId: ownerId,
    recipeId: recipeId,
    onFetching: () =>
        SnackBarUtils.showLoading(context, l10n.householdRecipeFetching),
  );
  messenger.hideCurrentSnackBar();
  if (!context.mounted) return;

  void retry() => openHouseholdRecipe(
    context,
    plan: plan,
    recipeId: recipeId,
    currentUserId: currentUserId,
    roster: roster,
    presentServings: presentServings,
    cookedPortionsOf: cookedPortionsOf,
    entryId: entryId,
    opener: opener,
    week: week,
    household: household,
  );

  switch (outcome) {
    case HouseholdRecipeOpened(:final recipe):
      final name = roster
          .where((m) => m.isUser && m.memberId == ownerId)
          .map((m) => m.displayName.trim())
          .where((n) => n.isNotEmpty)
          .firstOrNull;
      await openDetail(
        context,
        Routes.recipeDetail,
        selectionKey: recipe.id,
        arguments: {
          'recipe': recipe,
          'readOnly': true,
          'householdRecipe': true,
          'householdOwnerName': ?name,
          'presentServings': ?presentServings,
          'cookedPortions': ?cookedPortionsOf?.call(entry, recipe),
          'weekVariants':
              week?.variantsToShow(entry, recipe: recipe) ?? entry.variants,
          'weekEntryId': entry.id,
          'guestNeeds': ?GuestDishVerdict.needsOf(
            week?.plan ?? plan,
            entry,
            on: partyDinnerEnabled(),
          ),
          if (week != null)
            'weekDish': WeekDishLink(
              week: week,
              entryId: entry.id,
              household: household,
            ),
        },
      );
    case HouseholdRecipeTooFarAhead():
      SnackBarUtils.showInfo(context, l10n.householdRecipeTooFarAhead);
    case HouseholdRecipeNotOpenable():
      SnackBarUtils.showInfo(context, l10n.householdRecipeNotOpenable);
    case HouseholdRecipeReadFailed():
      SnackBarUtils.showNetworkError(context, onRetry: retry);
  }
}
