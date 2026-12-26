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
import 'package:butlery/utils/text/import_fractions.dart';
import 'package:butlery/viewmodels/smart_import_viewmodel.dart';
import 'package:butlery/widgets/import/batch_import_preview.dart';
import 'package:butlery/widgets/import/allergen_setup_banner.dart';
import 'package:butlery/widgets/import/recipe_form_handoff.dart';
import 'package:butlery/widgets/recipe/duplicate_merge_sheet.dart';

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

  static Future<bool> _saveTicked(
    BuildContext context, {
    required List<Recipe> ticked,
    required List<Recipe> parsed,
    required Future<bool> Function(List<Recipe>) save,
    required String Function() saveError,
    int Function()? failedSaves,
    Future<Recipe?> Function(Recipe)? prepareUpdate,
    required bool localOnly,
  }) async {
    final urls = <String>{};
    final sharedUrls = <String>{
      for (final recipe in parsed)
        if (recipe.sourceUrl != null && !urls.add(recipe.sourceUrl!))
          recipe.sourceUrl!,
    };
    final matches = await Future.wait([
      for (final recipe in ticked)
        DuplicateRecipeFinder.find(
          ServiceLocator.get<UnifiedRecipeService>(),
          recipe,
          bySource: !sharedUrls.contains(recipe.sourceUrl),
          localOnly: localOnly,
        ),
    ]);

    final fresh = <Recipe>[];
    // Keyed by id, so a second answer about one recipe builds on the first.
    final updates = <String, ({Recipe recipe, bool clearSourceText})>{};
    var skipped = 0;
    for (var i = 0; i < ticked.length; i++) {
      final match = matches[i];
      if (match == null) {
        fresh.add(ticked[i]);
        continue;
      }
      if (!context.mounted) return false;
      final id = match.existing.id;
      final result = await showDuplicateMergeSheet(
        context: context,
        existingRecipe: updates[id]?.recipe ?? match.existing,
        // These skip the editor, which writes an import's amounts as fractions.
        newRecipe: ImportFractions.recipe(ticked[i]),
        similarityScore: match.score,
      );
      switch (result?.choice) {
        case null || DuplicateMergeChoice.keepExisting:
          skipped++;
        case DuplicateMergeChoice.saveAsNew:
          fresh.add(ticked[i]);
        case DuplicateMergeChoice.replaceWithNew:
          final merged = result!.buildReplacedRecipe();
          updates[id] = (
            recipe: merged,
            clearSourceText: merged.sourceText?.isNotEmpty != true,
          );
        case DuplicateMergeChoice.mergeBestFields:
          updates[id] = (
            recipe: result!.buildMergedRecipe(),
            // An earlier "Ersätt" of the same recipe still stands.
            clearSourceText: updates[id]?.clearSourceText ?? false,
          );
      }
    }
    if (!context.mounted) return false;

    final written = <Recipe>[];
    var failed = 0;
    if (updates.isNotEmpty) {
      final recipeService = ServiceLocator.get<UnifiedRecipeService>();
      for (final update in updates.values) {
        final prepared = prepareUpdate == null
            ? update.recipe
            : await prepareUpdate(update.recipe);
        if (prepared != null &&
            await _writeMerge(
              recipeService,
              prepared,
              clearStoredSourceText: update.clearSourceText,
            )) {
          written.add(prepared);
        } else {
          failed++;
        }
      }
    }
    var saveRefused = false;
    var refused = 0;
    if (fresh.isNotEmpty) {
      if (await save(fresh)) {
        refused = failedSaves?.call() ?? 0;
        failed += refused;
        // Which ones were refused is not known, so the allergen prompt reads
        // them all.
        written.addAll(fresh);
      } else {
        saveRefused = true;
      }
    }
    if (!context.mounted) return false;

    final count = written.length - refused;
    if (saveRefused || (count == 0 && failed > 0)) {
      SnackBarUtils.showFailure(context, what: saveError());
      return false;
    }
    final skippedText = skipped > 0
        ? context.l10n.importSkippedDuplicates(skipped)
        : null;
    if (count == 0) {
      if (skippedText != null) {
        SnackBarUtils.showSuccess(context, skippedText);
      }
      return false;
    }
    final prefs = ServiceLocator.get<OwnProfileReader>().allergenPreferences;
    if (AllergenMismatch.anyUnconfigured(written, prefs)) {
      AllergenSetupBanner.show(context);
    }
    SnackBarUtils.showSuccess(
      context,
      [
        context.l10n.importComplete(count, failed),
        ?skippedText,
      ].join('. '),
    );
    return true;
  }

  /// Writes a replaced or merged recipe; false when the write was refused.
  ///
  /// [clearStoredSourceText]: "Ersätt" with an import that kept no page
  /// text deletes the replaced page's stored text once the save went
  /// through, so it does not stay with the new content. Not awaited: offline,
  /// the delete answers only when the server does.
  static Future<bool> _writeMerge(
    UnifiedRecipeService recipeService,
    Recipe merged, {
    required bool clearStoredSourceText,
  }) async {
    try {
      if (!await recipeService.updateRecipe(merged)) return false;
    } catch (e) {
      AppLogger.warning('Duplicate merge not saved: ${e.runtimeType}');
      return false;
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
    return true;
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
