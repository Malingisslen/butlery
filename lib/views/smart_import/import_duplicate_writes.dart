part of 'import_result_handler.dart';

Future<bool> _saveTicked(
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
Future<bool> _writeMerge(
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
