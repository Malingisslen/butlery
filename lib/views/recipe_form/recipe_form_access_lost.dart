// lib/views/recipe_form/recipe_form_access_lost.dart

import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/recipe_form/recipe_form_page.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';

extension RecipeFormAccessLost on RecipeFormPageState {
  /// P6-U05
  ///
  /// Nothing unsaved: the editor closes and a snackbar says why, with Stäng.
  /// Unsaved edits: a dialog that cannot be
  /// dismissed says why and offers them as the user's own copy, or to discard
  /// them by name; either way the editor then closes. The copy goes to the
  /// user's own library ([RecipeFormViewModel.forkRecipe]); nothing is written
  /// to the shared recipe, whose saves the permission manager now refuses. A
  /// failed copy says so, keeps the edits, and asks again.
  Future<void> onEditAccessLost(RecipeFormViewModel viewModel) async {
    final l10n = context.l10n;
    // A sheet, picker or dialog the user had opened from the editor edits
    // something that can no longer be saved. Close it first, so the notice is
    // over the editor and every pop below closes the editor, not that route.
    final editorRoute = ModalRoute.of(context);
    if (editorRoute != null && !editorRoute.isCurrent) {
      Navigator.of(context).popUntil((route) => route == editorRoute);
    }
    if (!viewModel.hasUnsavedChanges) {
      // Shown before the pop: the app's messenger carries the snackbar to the
      // screen underneath.
      SnackBarUtils.showFailure(
        context,
        what: viewModel.suggestion == null
            ? l10n.roleLoweredRecipeClosed
            : l10n.recipeInvitationEndedClosed,
      );
      Navigator.of(context).pop();
      return;
    }
    while (mounted) {
      final keepCopy = await _showRoleLoweredDialog(
        context,
        invited: viewModel.suggestion != null,
      );
      if (!mounted) return;
      if (keepCopy != true) {
        Navigator.of(context).pop();
        return;
      }
      final copy = await viewModel.forkRecipe();
      if (!mounted) return;
      if (copy != null) {
        SnackBarUtils.showSuccess(context, l10n.recipeCopySaved);
        Navigator.of(context).pop(true);
        return;
      }
      SnackBarUtils.showFailure(
        context,
        what: l10n.recipeCopySaveFailed,
        preserved: l10n.errorPreservedRecipeEdits,
      );
    }
  }

  /// True keeps the edits as a copy, false discards them. It cannot be
  /// dismissed any other way: the choice is what closes the editor.
  Future<bool?> _showRoleLoweredDialog(
    BuildContext context, {
    required bool invited,
  }) {
    return showButleryDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: ButleryDialog(
          title: invited
              ? context.l10n.recipeInvitationEndedTitle
              : context.l10n.roleLoweredRecipeTitle,
          message: invited
              ? context.l10n.recipeInvitationEndedBody
              : context.l10n.roleLoweredRecipeBody,
          actions: [
            KeyedSubtree(
              key: const ValueKey('role-lowered-discard'),
              child: ActionButtons.secondaryButton(
                context,
                label: context.l10n.roleLoweredDiscard,
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ),
            KeyedSubtree(
              key: const ValueKey('role-lowered-save-copy'),
              child: ActionButtons.primaryButton(
                context,
                label: context.l10n.roleLoweredSaveCopy,
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
