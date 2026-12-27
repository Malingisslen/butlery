// lib/views/recipe_detail/handlers/recipe_tagging_handler.dart

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result_choice.dart';
import 'package:butlery/viewmodels/recipe_detail_viewmodel.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';

/// Recipe tagging action handler.
/// Handles manual re-tagging of recipes from the detail view.
class RecipeTaggingHandler {
  /// Re-tag recipe with confirmation dialog.
  /// Generates new tags from ingredients and updates the recipe.
  static Future<void> retagRecipe(
    BuildContext context,
  ) async {
    if (!context.mounted) return;

    final viewModel = context.read<RecipeDetailViewModel>();
    final taggingService = ServiceLocator.get<TaggingService>();
    final recipeService = ServiceLocator.get<UnifiedRecipeService>();

    // Confirm with user
    final confirmed = await CommonDialogActions.showActionConfirmation(
      context: context,
      title: context.l10n.taggingUpdateTagsTitle,
      message: context.l10n.taggingUpdateTagsMessage(viewModel.recipe.title),
      confirmText: context.l10n.commonUpdate,
    );

    if (confirmed != true || !context.mounted) return;

    // Show blocking loading dialog — track route so closeDialog pops the
    // correct route even if generateTags throws before the dialog's first frame.
    bool dialogShown = false;
    final dialogRoute = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: ButleryProgressDialog(
          message: context.l10n.taggingAnalyzingIngredients,
        ),
      ),
    );
    Navigator.of(context).push(dialogRoute);
    dialogShown = true;

    void closeDialog() {
      if (dialogShown && dialogRoute.isActive && context.mounted) {
        dialogShown = false;
        Navigator.of(context).removeRoute(dialogRoute);
      }
    }

    try {
      // Generate new tags
      final fresh = await taggingService.generateTags(viewModel.recipe);
      final tagResult = fresh == null
          ? null
          : keptTagResult(
              stored: viewModel.recipe.core.tagResult,
              fresh: fresh,
              sameRows: true,
            );

      if (!context.mounted) {
        closeDialog();
        return;
      }

      closeDialog();

      if (tagResult == null) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.taggingCouldNotAnalyze,
        );
        return;
      }

      // A newer app's or a better tagging won: nothing to save.
      if (identical(tagResult, viewModel.recipe.core.tagResult)) {
        SnackBarUtils.showInfo(context, context.l10n.taggingTagsKept);
        return;
      }

      // Create updated recipe with new tags
      final updatedRecipe = Recipe(
        core: viewModel.recipe.core.copyWith(tagResult: tagResult),
        type: viewModel.recipe.type,
        socialData: viewModel.recipe.socialData,
        realtimeData: viewModel.recipe.realtimeData,
        offlineData: viewModel.recipe.offlineData,
        rev: viewModel.recipe.rev,
      );

      // Save to database
      if (!await recipeService.updateRecipe(updatedRecipe)) {
        throw StateError('The tagging was not saved');
      }

      // Update view model
      viewModel.updateRecipe(updatedRecipe);

      if (!context.mounted) return;

      // Show success with tag summary
      final coverage = (tagResult.coverage * 100).toInt();
      SnackBarUtils.showSuccess(
        context,
        context.l10n.taggingTagsGenerated(tagResult.tags.length, coverage),
      );
    } catch (e) {
      closeDialog();
      if (!context.mounted) return;
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.taggingError(
          SnackBarUtils.userFriendlyMessage(context, e),
        ),
      );
    }
  }
}
