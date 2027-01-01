// Duplicate detection and post-import navigation for every import view.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:butlery/core/utils/haptics.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/router/manual_entry_route.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/keyboard/app_actions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/services/tagging/allergen_mismatch.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/import/duplicate_recipe_finder.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/utils/text/import_fractions.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/widgets/import/batch_import_preview.dart';
import 'package:butlery/widgets/import/allergen_setup_banner.dart';
import 'package:butlery/widgets/import/recipe_form_handoff.dart';
import 'package:butlery/widgets/recipe/duplicate_merge_sheet.dart';

part 'import_duplicate_writes.dart';

/// Handles the post-import actions: duplicate detection and navigation.
///
/// Extracted from _SmartImportViewContentState so the parent stays under the
/// 620-line baseline. Every import view goes through [openInForm],
/// [openInEditor] or [saveTicked], so none skips the duplicate question.
abstract final class ImportResultHandler {
  /// Returns true when [score] meets or exceeds the content-duplicate
  /// threshold — i.e. the fingerprint similarity is high enough to surface
  /// the recipe as a candidate duplicate.
  ///
  /// Exposed for testing so the threshold boundary (0.6) can be pinned
  /// without any service/dialog scaffolding.
  @visibleForTesting
  static bool meetsContentDuplicateThreshold(double score) =>
      DuplicateRecipeFinder.meetsContentThreshold(score);

  /// Clamps [score] from below for a URL or title match.
  @visibleForTesting
  static double clampToExactMatchFloor(double score) =>
      DuplicateRecipeFinder.clampToExactMatchFloor(score);

  @visibleForTesting
  static bool isDedupableSourceUrl(String? sourceUrl) =>
      DuplicateRecipeFinder.isDedupableSourceUrl(sourceUrl);

  /// Contexts with a duplicate question open, so a double tap asks once.
  static final Set<int> _asking = {};

  /// Asks what to do when the user already has [recipe].
  ///
  /// Returns true if the caller should continue (no duplicate, or "save as
  /// new"), false if it was handled here or the question was dismissed.
  ///
  /// [prepareUpdate] adds what the import holds outside the recipe (a
  /// heirloom scan) to the one that replaces or is merged into the stored one;
  /// null from it means it could not, and nothing is written.
  ///
  /// [onSaved] runs when the import was written to the stored recipe here.
  ///
  /// [stayHere] keeps the current page: no answer leaves it. It is the review
  /// of a row with unread lines, so it offers no write to the stored recipe.
  static Future<bool> checkForDuplicates(
    BuildContext context,
    Recipe recipe, {
    Future<Recipe?> Function(Recipe)? prepareUpdate,
    VoidCallback? onSaved,
    bool stayHere = false,
    bool bySource = true,
  }) async {
    final asked = identityHashCode(context);
    if (!_asking.add(asked)) return false;
    try {
      final match = await DuplicateRecipeFinder.find(
        ServiceLocator.get<UnifiedRecipeService>(),
        recipe,
        bySource: bySource,
      );
      if (match == null || !context.mounted) return true;

      final result = await showDuplicateMergeSheet(
        context: context,
        existingRecipe: match.existing,
        newRecipe: recipe,
        similarityScore: match.score,
        canUpdate: !stayHere,
      );

      if (!context.mounted || result == null) return false;

      switch (result.choice) {
        case DuplicateMergeChoice.keepExisting:
          // BUT-1779: the detail route needs the Recipe itself — a bare id
          // decodes to null and lands the user on the error screen.
          if (!stayHere) {
            Navigator.of(context).pushReplacementNamed(
              Routes.recipeDetail,
              arguments: match.existing,
            );
          }
          return false;

        case DuplicateMergeChoice.replaceWithNew:
          final merged = result.buildReplacedRecipe();
          await _prepareAndOpen(
            context,
            merged,
            prepareUpdate,
            onSaved: onSaved,
            clearStoredSourceText: merged.sourceText?.isNotEmpty != true,
          );
          return false;

        case DuplicateMergeChoice.saveAsNew:
          return true;

        case DuplicateMergeChoice.mergeBestFields:
          await _prepareAndOpen(
            context,
            result.buildMergedRecipe(),
            prepareUpdate,
            onSaved: onSaved,
          );
          return false;
      }
    } finally {
      _asking.remove(asked);
    }
  }

  static Future<void> _prepareAndOpen(
    BuildContext context,
    Recipe merged,
    Future<Recipe?> Function(Recipe)? prepareUpdate, {
    VoidCallback? onSaved,
    bool clearStoredSourceText = false,
  }) async {
    final prepared = prepareUpdate == null
        ? merged
        : await prepareUpdate(merged);
    if (!context.mounted) return;
    if (prepared == null) {
      SnackBarUtils.showFailure(context, what: context.l10n.recipeSaveFailed);
      return;
    }
    await saveMergeAndOpen(
      context,
      ServiceLocator.get<UnifiedRecipeService>(),
      prepared,
      onSaved: onSaved,
      clearStoredSourceText: clearStoredSourceText,
    );
  }

  /// The single-recipe handoff to the form for the photo and text imports.
  /// [beforeOpen] runs only when the form is about to open, [onFinished] when
  /// it is left with the import saved or thrown away, or when the import was
  /// written to a recipe the user already had.
  static Future<void> openInForm(
    BuildContext context,
    Recipe? recipe, {
    bool replace = true,
    List<String> relatedRecipeNames = const [],
    VoidCallback? beforeOpen,
    VoidCallback? onFinished,
    Future<Recipe?> Function(Recipe)? prepareUpdate,
  }) async {
    if (recipe != null &&
        !await checkForDuplicates(
          context,
          recipe,
          prepareUpdate: prepareUpdate,
          onSaved: onFinished,
        )) {
      return;
    }
    if (!context.mounted) return;
    beforeOpen?.call();
    handOffRecipeToForm(
      context,
      recipe,
      replace: replace,
      relatedRecipeNames: relatedRecipeNames,
      onFinished: onFinished,
    );
  }

  /// [openInForm] for Smart import.
  static Future<void> openInEditor(
    BuildContext context,
    Recipe recipe, {
    List<String> relatedNames = const [],
  }) async {
    if (!await checkForDuplicates(context, recipe) || !context.mounted) return;
    navigateToRecipeEditor(context, recipe, relatedNames: relatedNames);
  }

  /// Says what the reading of a link left out.
  static void tellAboutReading(BuildContext context, ImportSucceeded result) {
    final l10n = context.l10n;
    if (result.aiDidNotRead) {
      SnackBarUtils.showFailure(
        context,
        what: l10n.importAiDidNotRead,
        preserved: l10n.importAiOwnReading,
      );
    } else if (result.commentsOmitted) {
      SnackBarUtils.showInfo(context, l10n.importReaderCommentsOmitted);
    }
  }

  /// Takes what "Läs med AI" gave a recipe under review. Only a recipe AI read
  /// replaces the one on screen; after anything else the user is told, and
  /// the recipe is as it was.
  static Future<void> showAiReading(
    BuildContext context,
    SmartImportResult result,
  ) async {
    if (result is ImportSucceeded && !result.aiDidNotRead) {
      tellAboutReading(context, result);
      return openInEditor(
        context,
        result.recipe,
        relatedNames: result.relatedNames,
      );
    }
    final l10n = context.l10n;
    SnackBarUtils.showFailure(
      context,
      what: switch (result) {
        ImportFailed(:final message) => message,
        ImportAiNotRead(reason: AiNotRead.quotaUsed) => l10n.textAiQuotaTitle,
        ImportAiNotRead(reason: AiNotRead.unavailable) =>
          l10n.textAiUnavailableTitle,
        ImportSavedForLater() => l10n.importWaitingSaved,
        ImportRateLimited(:final rateLimitResult) =>
          rateLimitResult.swedishMessage,
        _ => l10n.importAiDidNotRead,
      },
      preserved: l10n.importAiRecipeKept,
    );
  }

  /// Saves the recipes ticked in a multi-recipe picker, first asking about each
  /// one the user already has, and says how it went. Nothing is written until
  /// the last question is answered; a dismissed question leaves that recipe out.
  ///
  /// [parsed] is everything that was read, ticked or not. [failedSaves] is the
  /// count for a [save] that goes on past a refused recipe.
  ///
  /// True when something was written, so the caller can leave the import.
  static Future<bool> saveTicked(
    BuildContext context, {
    required List<Recipe> ticked,
    required List<Recipe> parsed,
    required Future<bool> Function(List<Recipe>) save,
    required String Function() saveError,
    int Function()? failedSaves,
    Future<Recipe?> Function(Recipe)? prepareUpdate,
    bool localOnly = false,
  }) async {
    // A second tap while the lookups run would save the batch twice.
    final asked = identityHashCode(context);
    if (!_asking.add(asked)) return false;
    try {
      return await _saveTicked(
        context,
        ticked: ticked,
        parsed: parsed,
        save: save,
        saveError: saveError,
        failedSaves: failedSaves,
        prepareUpdate: prepareUpdate,
        localOnly: localOnly,
      );
    } finally {
      _asking.remove(asked);
    }
  }

  /// Saves a merged duplicate and opens it.
  ///
  /// BUT-1784 class: `updateRecipe` returns a bool and a refused write used
  /// to land on the error screen. Since BUT-1779 routes to the detail view
  /// with the in-memory object, discarding this would show a success
  /// snackbar AND a screen rendering content that was never saved.
  ///
  /// P5-U06: a refused save is three-part (content-style-guide.md:87-97):
  /// what happened, that the existing recipe is unchanged (the write was
  /// refused), and Försök igen, which saves the same merge again.

  @visibleForTesting
  static Future<void> saveMergeAndOpen(
    BuildContext context,
    UnifiedRecipeService recipeService,
    Recipe merged, {
    VoidCallback? onSaved,
    bool clearStoredSourceText = false,
  }) async {
    final saved = await _writeMerge(
      recipeService,
      merged,
      clearStoredSourceText: clearStoredSourceText,
    );
    if (!context.mounted) return;
    if (!saved) {
      SnackBarUtils.showFailure(
        context,
        what: context.l10n.duplicateMergeFailed,
        preserved: context.l10n.duplicateMergeFailedPreserved,
        action: FailureAction.retry(
          () => saveMergeAndOpen(
            context,
            recipeService,
            merged,
            onSaved: onSaved,
            clearStoredSourceText: clearStoredSourceText,
          ),
        ),
      );
      return;
    }
    onSaved?.call();
    SnackBarUtils.showSuccess(context, context.l10n.duplicateMergeSuccess);
    // BUT-1779: pass the just-persisted Recipe — a bare id decodes to null on
    // the detail route, and the matched recipe is now stale.
    Navigator.of(context).pushReplacementNamed(
      Routes.recipeDetail,
      arguments: merged,
    );
  }

  /// Navigates to the recipe editor with the imported recipe.
  ///
  /// BUT-1198: shows a non-blocking allergen-setup banner when the imported
  /// recipe contains an allergen the user hasn't configured. Reuses the
  /// deterministic Phase-1 allergen tags ImportManager already attached during
  /// import — no new LLM/network call. Shown via the app-level
  /// ScaffoldMessenger so it survives the pushReplacement and never gates the
  /// import.
  static void navigateToRecipeEditor(
    BuildContext context,
    Recipe recipe, {
    List<String> relatedNames = const [],
  }) {
    final prefs = ServiceLocator.get<OwnProfileReader>().allergenPreferences;
    if (AllergenMismatch.unconfiguredContainedAllergens(
      recipe,
      prefs,
    ).isNotEmpty) {
      AllergenSetupBanner.show(context);
    }

    AppHaptics.medium();

    Navigator.of(context).pushReplacementNamed(
      Routes.manualEntry,
      arguments: {
        'initialRecipe': recipe,
        'isTemplate': true,
        ManualEntryRoute.importedWithoutIngredientsKey:
            ManualEntryRoute.hasNoIngredients(recipe),
        ManualEntryRoute.relatedRecipeNamesKey: relatedNames,
      },
    );
  }

  /// The text import's multi-recipe handoff
  /// (PastedTextImport): tick, save, land on the list.
  static Future<void> pickAndSaveMultiple(
    BuildContext context,
    SmartImportViewModel viewModel,
    List<Recipe> recipes,
  ) async {
    final selected = await Navigator.push<List<Recipe>>(
      context,
      MaterialPageRoute(
        builder: (_) => BatchImportPreview(
          recipes: recipes,
          backTo: context.l10n.importRecipeTitle,
        ),
      ),
    );
    if (!context.mounted || selected == null || selected.isEmpty) return;

    final wrote = await saveTicked(
      context,
      ticked: selected,
      parsed: recipes,
      save: viewModel.saveSelectedRecipes,
      saveError: () => viewModel.error ?? context.l10n.recipeSaveFailed,
    );
    if (!context.mounted || !wrote) return;
    AppActions.returnToHome(Navigator.of(context, rootNavigator: true));
  }
}
