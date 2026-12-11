// Duplicate-detection and post-import navigation extracted from
// smart_import_view.dart to keep the parent under the 620-line baseline.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/router/manual_entry_route.dart';
import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/keyboard/app_actions.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/services/tagging/allergen_mismatch.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/import/cache/content_fingerprint.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/widgets/import/batch_import_preview.dart';
import 'package:butlery/widgets/import/allergen_setup_banner.dart';
import 'package:butlery/widgets/recipe/duplicate_merge_sheet.dart';

/// Handles the post-import actions: duplicate detection and navigation.
///
/// Extracted from _SmartImportViewContentState so the parent stays under the
/// 620-line baseline. Call [checkForDuplicatesAndNavigate] after a successful
/// import — it will either navigate to the editor or show the duplicate sheet.
abstract final class ImportResultHandler {
  // Minimum Jaccard similarity to flag as potential duplicate
  static const _contentDuplicateThreshold = 0.6;

  // URL/title matches are at least this similar by definition
  static const _exactMatchMinScore = 0.8;

  /// Returns true when [score] meets or exceeds the content-duplicate
  /// threshold — i.e. the fingerprint similarity is high enough to surface
  /// the recipe as a candidate duplicate.
  ///
  /// Exposed for testing so the threshold boundary (0.6) can be pinned
  /// without any service/dialog scaffolding.
  @visibleForTesting
  static bool meetsContentDuplicateThreshold(double score) =>
      score >= _contentDuplicateThreshold;

  /// Clamps [score] to [_exactMatchMinScore] from below.
  ///
  /// URL / title matches carry [matchScore] == 1.0 as a sentinel; when the
  /// computed content similarity is below the exact-match floor the display
  /// value is clamped so the sheet never shows an unrealistically low
  /// percentage for a match already confirmed by URL or title.
  ///
  /// Exposed for testing so the 0.8 floor boundary can be pinned without
  /// any service/dialog scaffolding.
  @visibleForTesting
  static double clampToExactMatchFloor(double score) =>
      score < _exactMatchMinScore ? _exactMatchMinScore : score;

  /// A pasted or archived recipe carries a source label rather than an
  /// address, and every recipe from that source shares it, so matching on it
  /// would offer any earlier one as the duplicate.
  @visibleForTesting
  static bool isDedupableSourceUrl(String? sourceUrl) =>
      isSafeExternalUrl(sourceUrl);

  /// Checks for duplicates and, if none (or user chose "save as new"),
  /// navigates to the recipe editor.
  ///
  /// Returns true if the caller should continue (save as new), false if
  /// navigation was already handled inside this method.
  static Future<bool> checkForDuplicates(
    BuildContext context,
    Recipe recipe,
  ) async {
    try {
      final recipeService = ServiceLocator.get<UnifiedRecipeService>();
      final fingerprinter = ContentFingerprint();

      // Check by source URL first (most reliable match)
      final sourceUrl = recipe.sourceUrl;
      List<Recipe> matches = [];
      double matchScore = 1.0;

      if (isDedupableSourceUrl(sourceUrl)) {
        matches = await recipeService.findBySourceUrl(sourceUrl!);
      }

      // Fall back to title match
      if (matches.isEmpty && recipe.title.isNotEmpty) {
        matches = await recipeService.findByTitle(recipe.title);
      }

      // Fall back to content fingerprint similarity
      if (matches.isEmpty && recipe.ingredients.isNotEmpty) {
        final allRecipes = recipeService.recipes;

        Recipe? bestMatch;
        double bestScore = 0.0;

        for (final existing in allRecipes) {
          if (existing.ingredients.isEmpty) continue;
          final score = fingerprinter.recipeSimilarity(
            titleA: recipe.title,
            ingredientsA: recipe.ingredients,
            titleB: existing.title,
            ingredientsB: existing.ingredients,
          );
          if (score > bestScore) {
            bestScore = score;
            bestMatch = existing;
          }
        }

        if (bestMatch != null && meetsContentDuplicateThreshold(bestScore)) {
          matches = [bestMatch];
          matchScore = bestScore;
        }
      }

      if (matches.isEmpty || !context.mounted) return true;

      // Compute similarity for display if not already set
      if (matchScore == 1.0 && matches.first.ingredients.isNotEmpty) {
        matchScore = fingerprinter.recipeSimilarity(
          titleA: recipe.title,
          ingredientsA: recipe.ingredients,
          titleB: matches.first.title,
          ingredientsB: matches.first.ingredients,
        );
        matchScore = clampToExactMatchFloor(matchScore);
      }

      final result = await showDuplicateMergeSheet(
        context: context,
        existingRecipe: matches.first,
        newRecipe: recipe,
        similarityScore: matchScore,
      );

      if (!context.mounted || result == null) return false;

      switch (result.choice) {
        case DuplicateMergeChoice.keepExisting:
          // BUT-1779: the detail route needs the Recipe itself — a bare id
          // decodes to null and lands the user on the error screen.
          Navigator.of(context).pushReplacementNamed(
            Routes.recipeDetail,
            arguments: matches.first,
          );
          return false;

        case DuplicateMergeChoice.replaceWithNew:
          final merged = result.buildReplacedRecipe();
          await saveMergeAndOpen(
            context,
            recipeService,
            merged,
            clearStoredSourceText: merged.sourceText?.isNotEmpty != true,
          );
          return false;

        case DuplicateMergeChoice.saveAsNew:
          return true;

        case DuplicateMergeChoice.mergeBestFields:
          final merged = result.buildMergedRecipe();
          await saveMergeAndOpen(context, recipeService, merged);
          return false;
      }
    } catch (_) {
      // If duplicate check fails, let the user proceed with the import
      return true;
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
  ///
  /// [clearStoredSourceText]: "Ersätt" with an import that kept no page
  /// text deletes the replaced page's stored text once the save went
  /// through, so it does not stay with the new content. Not awaited: offline,
  /// the delete answers only when the server does.
  @visibleForTesting
  static Future<void> saveMergeAndOpen(
    BuildContext context,
    UnifiedRecipeService recipeService,
    Recipe merged, {
    bool clearStoredSourceText = false,
  }) async {
    final saved = await recipeService.updateRecipe(merged);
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
            clearStoredSourceText: clearStoredSourceText,
          ),
        ),
      );
      return;
    }
    if (clearStoredSourceText) {
      unawaited(
        Future.sync(() => recipeService.deleteSourceText(merged.id)).catchError(
          (Object e) {
            AppLogger.warning(
              'Replaced recipe page text not deleted: ${e.runtimeType}',
            );
            return false;
          },
        ),
      );
    }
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

    HapticFeedback.mediumImpact();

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
  /// (FranSocialaMedierView._pickAndSaveMultiple): tick, save, land on the list.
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

    final ok = await viewModel.saveSelectedRecipes(selected);
    if (!context.mounted) return;
    if (!ok) {
      SnackBarUtils.showFailure(
        context,
        what: viewModel.error ?? context.l10n.recipeSaveFailed,
      );
      return;
    }
    final prefs = ServiceLocator.get<OwnProfileReader>().allergenPreferences;
    if (AllergenMismatch.anyUnconfigured(selected, prefs)) {
      AllergenSetupBanner.show(context);
    }
    SnackBarUtils.showSuccess(
      context,
      context.l10n.importComplete(selected.length, 0),
    );
    AppActions.returnToHome(Navigator.of(context, rootNavigator: true));
  }
}
