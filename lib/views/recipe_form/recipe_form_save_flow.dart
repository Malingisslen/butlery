// lib/views/recipe_form/recipe_form_save_flow.dart

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/viewmodels/collaborative_status_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_resolution.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_save_blocker.dart';
import 'package:butlery/viewmodels/recipe_form_viewmodel.dart';
import 'package:butlery/views/recipe_detail/recipe_save_navigation.dart';
import 'package:butlery/views/recipe_form/recipe_form_page.dart';
import 'package:butlery/views/skriv_sjalv_recept/unread_lines_dialog.dart';
import 'package:butlery/widgets/common/first_recipe_celebration_overlay.dart';
import 'package:butlery/widgets/recipe/recipe_form/save_part_as_own_prompt.dart';

extension RecipeFormSaveFlow on RecipeFormPageState {
  // ---- New recipe, template and import review ----

  Future<void> createOnSavePressed() async {
    final viewModel = context.read<RecipeFormViewModel>();
    if (showOriginal) {
      // A save problem is shown on the form, so the form comes back first.
      update(() => showOriginal = false);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    if (await blockSaveOnMoreDetailsProblem()) return;
    if (!mounted) return;
    if (!viewModel.isValid) {
      update(() => triedIncompleteSave = true);
      final fieldsOk = formKey.currentState?.validate() ?? false;
      // The form refuses a title too, so this runs whether or not it passed.
      if (fieldsOk || _titleBlocks(viewModel)) {
        await scrollToFirstSaveBlocker(viewModel);
      }
      return;
    }
    await _createSaveAfterUnreadCheck();
  }

  Future<void> _createSaveAfterUnreadCheck() async {
    final unread = context
        .read<RecipeFormViewModel>()
        .unreadIngredientLinesLeft;
    if (unread > 0) {
      final saveAnyway = await confirmSaveWithUnreadLines(context, unread);
      if (!mounted) return;
      if (!saveAnyway) {
        final ingredientsContext = ingredientsKey.currentContext;
        // The list is lazy, so the section may not be built; closing is enough.
        if (ingredientsContext != null && ingredientsContext.mounted) {
          await Scrollable.ensureVisible(
            ingredientsContext,
            duration: AppMotion.micro.respectingMotion(context),
            curve: AppMotion.curve,
            alignment: 0.1,
          );
        }
        return;
      }
    }
    await createSaveRecipe();
  }

  Future<void> createSaveRecipe() async {
    // Prevent multiple simultaneous save operations.
    if (isSaving) {
      AppLogger.warning('Save already in progress, ignoring duplicate request');
      return;
    }

    final currentState = formKey.currentState;
    if (currentState == null || !await _fieldsPass(currentState)) return;
    if (!mounted) return;

    // Saving state also blocks navigation (PopScope).
    update(() => isSaving = true);

    try {
      final viewModel = context.read<RecipeFormViewModel>();
      final typedParts = viewModel.typedPartDrafts();
      _dropUndo(context);
      final savedRecipe = await viewModel.saveRecipe();

      if (mounted) {
        if (savedRecipe != null) {
          if (viewModel.isFirstRecipe) {
            await FirstRecipeCelebrationOverlay.show(
              context,
              recipeTitle: savedRecipe.title,
            );
          } else {
            final tagResult = savedRecipe.tagResult;

            if (tagResult != null && tagResult.hasFailed) {
              SnackBarUtils.showWarning(
                context,
                context.l10n.recipeSavedTaggingFailed,
              );
            } else if (tagResult != null && tagResult.tags.isNotEmpty) {
              final coverage = (tagResult.coverage * 100).toInt();
              SnackBarUtils.showSuccess(
                context,
                context.l10n.recipeSavedWithTags(
                  tagResult.tags.length,
                  coverage,
                ),
              );
            } else {
              SnackBarUtils.showSuccess(context, context.l10n.recipeSaved);
            }
          }
          if (mounted && typedParts.isNotEmpty) {
            await SavePartAsOwnPrompt.ask(
              context,
              viewModel,
              savedRecipe,
              typedParts,
            );
          }
          if (mounted) {
            RecipeSaveNavigation.afterSuccessfulSave(
              context,
              savedRecipe,
              navigateToDetail: widget.navigateToDetailOnSave,
            );
          }
        } else {
          // After in-helper retries are exhausted (`withRetry` in the
          // recipe-save path), surface "Försök igen" so the user can try again
          // without re-typing the form. The form stays on screen with what
          // the user wrote, so the failure says so.
          SnackBarUtils.showFailure(
            context,
            what: viewModel.error ?? context.l10n.recipeCouldNotSave,
            preserved: context.l10n.errorPreservedForm,
            action: FailureAction.retry(createSaveRecipe),
          );
        }
      }
    } finally {
      if (mounted) {
        update(() => isSaving = false);
      }
    }
  }

  // ---- Edit and suggestion ----

  Future<void> editOnSavePressed(
    BuildContext context,
    RecipeFormViewModel viewModel,
  ) async {
    if (await blockSaveOnMoreDetailsProblem()) return;
    if (!context.mounted) return;
    if (viewModel.isValid) {
      editSaveRecipe(context);
      return;
    }
    update(() => triedIncompleteSave = true);
    final fieldsOk = formKey.currentState?.validate() ?? false;
    if (fieldsOk || _titleBlocks(viewModel)) {
      await scrollToFirstSaveBlocker(viewModel);
    }
  }

  static bool _titleBlocks(RecipeFormViewModel viewModel) =>
      switch (viewModel.saveBlockers.firstOrNull?.kind) {
        RecipeSaveBlockerKind.title ||
        RecipeSaveBlockerKind.titleTooShort ||
        RecipeSaveBlockerKind.titleTooLong ||
        RecipeSaveBlockerKind.titleNotAllowed => true,
        _ => false,
      };

  /// Validates the form and, when a field refuses, scrolls to it so its error
  /// text is read. Catches the fields the save blockers do not know, such as
  /// portions and time.
  Future<bool> _fieldsPass(FormState form) async {
    final invalid = form.validateGranularly();
    if (invalid.isEmpty) return true;
    await _ensureVisible(invalid.first.context);
    return false;
  }

  /// Brings the first thing that stops the save into view: its section, then
  /// the row itself, looked up a frame later so it is found where the section
  /// now lays it out.
  Future<void> scrollToFirstSaveBlocker(RecipeFormViewModel viewModel) async {
    final blocker = viewModel.saveBlockers.firstOrNull;
    if (blocker == null) return;
    if (_titleBlocks(viewModel)) {
      final titleContext = titleKey.currentContext;
      if (titleContext == null || !titleContext.mounted) return;
      await _ensureVisible(titleContext);
      if (mounted) titleFocusNode.requestFocus();
      return;
    }
    final section = switch (blocker.kind) {
      RecipeSaveBlockerKind.title ||
      RecipeSaveBlockerKind.titleTooShort ||
      RecipeSaveBlockerKind.titleTooLong ||
      RecipeSaveBlockerKind.titleNotAllowed ||
      RecipeSaveBlockerKind.descriptionTooLong ||
      RecipeSaveBlockerKind.descriptionNotAllowed ||
      RecipeSaveBlockerKind.internal => null,
      _ => blocker.isStep ? stepsKey : ingredientsKey,
    };
    final sectionContext = section?.currentContext;
    if (sectionContext == null || !sectionContext.mounted) return;
    await _ensureVisible(sectionContext);
    final index = blocker.index;
    if (index == null || !mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    final laidOut = section?.currentContext;
    if (laidOut == null || !laidOut.mounted) return;
    final row = _descendantWithKey(
      laidOut,
      ValueKey('${blocker.isStep ? 'step_' : ''}ing_line_$index'),
    );
    if (row != null && row.mounted) await _ensureVisible(row);
  }

  Future<void> _ensureVisible(BuildContext target) => Scrollable.ensureVisible(
    target,
    duration: AppMotion.micro.respectingMotion(context),
    curve: AppMotion.curve,
    alignment: 0.1,
  );

  static BuildContext? _descendantWithKey(BuildContext root, Key key) {
    BuildContext? found;
    void visit(Element element) {
      if (found != null) return;
      if (element.widget.key == key) {
        found = element;
        return;
      }
      element.visitChildElements(visit);
    }

    root.visitChildElements(visit);
    return found;
  }

  Future<void> editSaveRecipe(BuildContext context) async {
    if (await blockSaveOnMoreDetailsProblem()) return;
    if (!context.mounted) return;
    final currentState = formKey.currentState;
    if (currentState == null || !await _fieldsPass(currentState)) {
      AppLogger.warning('Form validation failed for recipe save');
      return;
    }
    if (!context.mounted) return;

    AppLogger.info('Form validation passed, proceeding with recipe save');
    final viewModel = context.read<RecipeFormViewModel>();
    final typedParts = viewModel.suggestsChange
        ? const <TypedPartDraft>[]
        : viewModel.typedPartDrafts();
    _dropUndo(context);
    // Covers the form from the tap: the view model may first wait for an
    // auto-save, and a photo removed then would get an Ångra of its own.
    update(() => isSaving = true);
    final Recipe? savedRecipe;
    try {
      savedRecipe = await viewModel.saveRecipe();
    } finally {
      if (mounted) update(() => isSaving = false);
    }

    if (context.mounted && savedRecipe != null && typedParts.isNotEmpty) {
      await SavePartAsOwnPrompt.ask(
        context,
        viewModel,
        savedRecipe,
        typedParts,
      );
    }

    if (context.mounted) {
      if (savedRecipe != null && viewModel.suggestsChange) {
        // Q6-08 = A: nothing was written to the recipe, so recipe detail has
        // nothing to refresh; its suggestion line now shows the pending one.
        // Q6-12 = B: when it replaced the waiting one, the member is told.
        SnackBarUtils.showSuccess(
          context,
          viewModel.lastSuggestionReplaced
              ? context.l10n.recipeSuggestionReplaced
              : context.l10n.recipeSuggestionSent,
        );
        Navigator.pop(context);
      } else if (savedRecipe != null) {
        final collaborativeViewModel = context
            .read<CollaborativeStatusViewModel>();
        collaborativeViewModel.invalidateRecipeStatus(widget.recipe!.id);

        SnackBarUtils.showSuccess(context, context.l10n.recipeChangesSaved);
        // RecipeManagementHandler.editRecipe reads this `true`.
        Navigator.pop(context, true);
      } else {
        // A failure stays until tapped; a second one replaces it.
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        // P5-U12: the view stays open with the edits, and says so.
        // A cause that trying again cannot
        // fix is named and gets Stäng; otherwise Försök igen saves again.
        // The kind comes from the view model, never from the error text.
        final l10n = context.l10n;
        final failure = viewModel.lastSaveFailure;
        SnackBarUtils.showFailure(
          context,
          what: switch (failure) {
            RecipeSaveFailure.incomplete => l10n.recipeSaveIncomplete,
            RecipeSaveFailure.noPermission => l10n.recipeSaveNoPermission,
            RecipeSaveFailure.nothingChanged =>
              l10n.recipeSuggestionNothingChanged,
            RecipeSaveFailure.photoNotSent => l10n.recipeSuggestionPhotoNotSent,
            _ when viewModel.suggestsChange => l10n.recipeSuggestionSendFailed,
            _ => l10n.recipeSaveFailed,
          },
          preserved: failure == RecipeSaveFailure.nothingChanged
              ? null
              : l10n.errorPreservedRecipeEdits,
          action: _canRetry(failure)
              ? FailureAction.retry(() => editSaveRecipe(context))
              : null,
        );
      }
    }
  }

  /// BUT-2641: the save names the removed photos for the server to delete, so
  /// an Ångra left on screen could bring back a photo whose file is then gone.
  void _dropUndo(BuildContext context) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..removeCurrentSnackBar();

  /// Försök igen only where trying again can help: not for an incomplete
  /// recipe, a missing permission or nothing to copy.
  bool _canRetry(RecipeSaveFailure? failure) =>
      failure == null ||
      failure == RecipeSaveFailure.failed ||
      failure == RecipeSaveFailure.photoNotSent;

  Future<void> editForkRecipe(BuildContext context) async {
    if (await blockSaveOnMoreDetailsProblem()) return;
    if (!context.mounted) return;
    final currentState = formKey.currentState;
    if (currentState == null || !await _fieldsPass(currentState)) {
      AppLogger.warning('Form validation failed for recipe fork');
      return;
    }
    if (!context.mounted) return;

    AppLogger.info('Form validation passed, proceeding with recipe fork');
    final viewModel = context.read<RecipeFormViewModel>();
    final forkedRecipe = await viewModel.forkRecipe();

    if (context.mounted) {
      if (forkedRecipe != null) {
        SnackBarUtils.showSuccess(context, context.l10n.recipeCopySaved);
        Navigator.pop(context, true);
      } else {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        // P5-U12: as for a save; Försök igen saves the copy again.
        final failure = viewModel.lastSaveFailure;
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.recipeCopySaveFailed,
          preserved: context.l10n.errorPreservedRecipeEdits,
          action: _canRetry(failure)
              ? FailureAction.retry(() => editForkRecipe(context))
              : null,
        );
      }
    }
  }
}
