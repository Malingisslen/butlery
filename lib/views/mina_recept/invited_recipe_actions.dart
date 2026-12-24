/// What a view does with a recipe the user is invited to, in place of editing
/// and deleting it (BUT-2660).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';

/// Whether there can be invited recipes to sort out of a selection.
bool recipeInvitationsOn() =>
    ServiceLocator.tryGet<RecipeInvitationsGate>()?.isOn ?? false;

/// The editor filled with [recipe], to be saved as a recipe of one's own.
Future<void> copyInvitedRecipe(BuildContext context, Recipe recipe) =>
    Navigator.pushNamed(
      context,
      Routes.manualEntry,
      arguments: {
        'initialRecipe': recipe.copyWith(
          title: context.l10n.recipeDuplicateTitle(recipe.title),
        ),
        'isTemplate': true,
      },
    );

/// Asks, and then leaves every one of [recipes]. True when all were left.
Future<bool> confirmAndLeaveRecipes(
  BuildContext context,
  List<Recipe> recipes,
) async {
  if (recipes.isEmpty) return false;
  final l10n = context.l10n;
  final one = recipes.length == 1;
  final confirmed = await showButleryDialog<bool>(
    context: context,
    builder: (dialogContext) => ButleryDialog.confirm(
      title: one
          ? l10n.recipeLeaveTitle
          : l10n.recipeLeaveManyTitle(recipes.length),
      message: one ? l10n.recipeLeaveBody : l10n.recipeLeaveManyBody,
      primaryLabel: l10n.recipeLeaveAction,
    ),
  );
  if (confirmed != true || !context.mounted) return false;

  final service = ServiceLocator.get<UnifiedRecipeService>();
  var left = 0;
  for (final recipe in recipes) {
    if (await service.leaveInvitedRecipe(recipe)) left++;
  }
  if (!context.mounted) return left == recipes.length;
  if (left < recipes.length) {
    SnackBarUtils.showFailure(context, what: l10n.recipeLeaveFailed);
    return false;
  }
  SnackBarUtils.showSuccess(
    context,
    one ? l10n.recipeLeft : l10n.recipeLeftMany(left),
  );
  return true;
}

/// [recipes] without the invited ones, which are not the user's to share or
/// export, saying how many are left out.
List<Recipe> withoutInvited(BuildContext context, List<Recipe> recipes) {
  final own = [
    for (final recipe in recipes)
      if (recipe.invitation == null) recipe,
  ];
  if (own.length < recipes.length) {
    SnackBarUtils.showInfo(
      context,
      context.l10n.bulkInvitedSkipped(recipes.length - own.length),
    );
  }
  return own;
}
