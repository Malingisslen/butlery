import 'dart:async';

import 'package:butlery/core/mixins/stream_management_mixin.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

/// CRIT-2: Automatic retagging scheduler for recipes that failed tagging.
///
/// Scans for recipes with failed or missing tags and automatically retags them
/// in batches to avoid overloading the system.
///
/// Usage:
/// ```dart
/// final scheduler = RetaggingScheduler(
///   taggingService: taggingService,
///   getRecipes: () => recipeService.getPersonalRecipes(),
///   saveRecipe: (recipe) => recipeService.saveRetagged(recipe),
/// );
/// scheduler.scheduleRetaggingCheck();
/// ```
class RetaggingScheduler with StreamManagementMixin {
  final TaggingService _taggingService;
  final Future<List<Recipe>> Function() _getRecipes;

  /// Throws or answers false when the recipe was not saved.
  final Future<Object?> Function(Recipe) _saveRecipe;

  /// Whether a recipe was tagged with other household answers than its lines
  /// have now (`HouseholdMeaningService.answerCheck`); null while there is
  /// nothing to compare with.
  final Future<Future<bool> Function(Recipe)?> Function()? _answerCheck;

  /// Delay before running retagging after app startup (in seconds).
  /// CRIT-15: Reduced from 30s to 5s to ensure failed recipes get retagged quickly.
  static const _startupDelaySeconds = 5;

  /// Number of recipes to process in each batch.
  static const _batchSize = 10;

  /// Delay between batches (in seconds).
  static const _batchDelaySeconds = 5;

  /// Maximum consecutive failures before skipping a recipe.
  static const _maxFailuresBeforeSkip = 3;

  /// Whether a retagging operation is currently in progress.
  bool _isRetagging = false;

  /// Tracks consecutive failure counts per recipe ID.
  /// Recipes that fail [_maxFailuresBeforeSkip]+ times are skipped
  /// until ingredient data changes (cache cleared via [resetFailureTracking]).
  final Map<String, int> _failureCounts = {};

  RetaggingScheduler({
    required TaggingService taggingService,
    required Future<List<Recipe>> Function() getRecipes,
    required Future<Object?> Function(Recipe) saveRecipe,
    Future<Future<bool> Function(Recipe)?> Function()? answerCheck,
  }) : _answerCheck = answerCheck,
       _taggingService = taggingService,
       _getRecipes = getRecipes,
       _saveRecipe = saveRecipe;

  /// Schedules a retagging check after the startup delay.
  ///
  /// Call this once when the app starts. It will wait for [_startupDelaySeconds]
  /// before checking for recipes that need retagging.
  void scheduleRetaggingCheck() {
    AppLogger.info(
      '📅 Scheduling retagging check in $_startupDelaySeconds seconds',
    );

    createTimer(
      const Duration(seconds: _startupDelaySeconds),
      () => _performRetagging(),
      name: 'startup',
    );
  }

  /// Starts periodic retagging checks.
  ///
  /// Runs a retagging check every [intervalHours] hours.
  void startPeriodicChecks({int intervalHours = 24}) {
    cancelNamedTimer('periodic');
    createPeriodicTimer(
      Duration(hours: intervalHours),
      () => _performRetagging(),
      name: 'periodic',
    );
    AppLogger.info(
      '📅 Started periodic retagging checks every $intervalHours hours',
    );
  }

  /// Stops periodic retagging checks.
  void stopPeriodicChecks() {
    cancelNamedTimer('periodic');
    AppLogger.info('📅 Stopped periodic retagging checks');
  }

  /// Performs a retagging operation for all recipes that need it.
  ///
  /// Returns the number of successfully retagged recipes.
  Future<int> _performRetagging() async {
    if (_isRetagging) {
      AppLogger.info('🔄 Retagging already in progress, skipping');
      return 0;
    }

    _isRetagging = true;
    var retaggedCount = 0;
    var failedCount = 0;

    try {
      AppLogger.info('🔄 Starting automatic retagging check...');

      final recipes = await _getRecipes();
      final answersDiffer = await _answerCheck?.call();
      final recipesNeedingRetag = [
        for (final recipe in recipes)
          if (await _needsRetagging(recipe, answersDiffer)) recipe,
      ];

      if (recipesNeedingRetag.isEmpty) {
        AppLogger.info('✅ No recipes need retagging');
        return 0;
      }

      // Every one, once: a run that stopped short would leave the rest
      // unchecked until the next day.
      final idsToProcess = [for (final r in recipesNeedingRetag) r.id];

      AppLogger.info(
        '🔄 Found ${idsToProcess.length} recipes needing retagging',
      );

      // Process in batches
      for (var i = 0; i < idsToProcess.length; i += _batchSize) {
        final batchEnd = (i + _batchSize).clamp(0, idsToProcess.length);
        final batchIds = idsToProcess.sublist(i, batchEnd).toSet();
        // The list again, from memory: a save replaces the whole recipe, so
        // one edited since the run started must not go back to its old text.
        final batch = [
          for (final recipe in await _getRecipes())
            if (batchIds.contains(recipe.id) &&
                await _needsRetagging(recipe, answersDiffer))
              recipe,
        ];

        // Process batch in parallel
        final results = await Future.wait(
          batch.map((recipe) => _retagRecipe(recipe)),
        );

        retaggedCount += results.where((success) => success).length;
        failedCount += results.where((success) => !success).length;

        AppLogger.debug(
          '🔄 Batch ${(i ~/ _batchSize) + 1}: '
          '${results.where((s) => s).length}/${batch.length} succeeded',
        );

        // Delay between batches to avoid overloading
        if (batchEnd < idsToProcess.length) {
          await Future.delayed(const Duration(seconds: _batchDelaySeconds));
        }
      }

      AppLogger.success(
        '✅ Retagging complete: $retaggedCount succeeded, $failedCount failed',
      );
    } catch (e) {
      AppLogger.error('❌ Retagging error: $e');
    } finally {
      _isRetagging = false;
    }

    return retaggedCount;
  }

  /// Checks if a recipe needs retagging.
  Future<bool> _needsRetagging(
    Recipe recipe,
    Future<bool> Function(Recipe)? answersDiffer,
  ) async {
    final tagResult = recipe.core.tagResult;

    // No tags at all
    if (tagResult == null) return true;

    // Skip recipes that have failed too many times consecutively
    final failures = _failureCounts[recipe.id] ?? 0;
    if (failures >= _maxFailuresBeforeSkip) return false;

    // Before the check below: an answer is just what a recipe nothing was
    // found in may have been waiting for.
    if (await _answersDiffer(recipe, answersDiffer)) return true;

    // Skip a recipe the current tagger found nothing in — retagging gives
    // the same result until new ingredients are added to the database. One
    // an older tagger found nothing in is read again: the new one may know
    // more (BUT-2483).
    if (tagResult.isAllUnknownToCurrentTagger) return false;

    // Explicitly marked as failed
    if (tagResult.hasFailed) return true;

    // Lookup timeout (safe defaults, but should retry)
    if (tagResult.isLookupTimeout) return true;

    // Use the TagResult's own needsRetagging check
    return tagResult.needsRetagging;
  }

  /// A comparison that fails leaves the recipe to the other checks, so that
  /// one recipe never stops the run.
  Future<bool> _answersDiffer(
    Recipe recipe,
    Future<bool> Function(Recipe)? check,
  ) async {
    if (check == null) return false;
    try {
      return await check(recipe);
    } catch (e) {
      AppLogger.warning('⚠️ Household answers not compared: $e');
      return false;
    }
  }

  /// Retags a single recipe.
  ///
  /// Returns true if retagging succeeded, false otherwise.
  /// Tracks consecutive failures per recipe to avoid wasting budget.
  Future<bool> _retagRecipe(Recipe recipe) async {
    try {
      final tagResult = await _taggingService.generateTags(recipe);

      if (tagResult == null) {
        _recordFailure(recipe.id);
        AppLogger.warning('⚠️ Retagging returned null for: ${recipe.id}');
        return false;
      }

      // Check if this is still a failure result
      if (tagResult.hasFailed || tagResult.isLookupTimeout) {
        _recordFailure(recipe.id);
        AppLogger.warning(
          '⚠️ Retagging still failed for: ${recipe.title} '
          '(${tagResult.generatorVersion})',
        );
        return false;
      }

      // Success — clear failure tracking
      _failureCounts.remove(recipe.id);

      // Create updated recipe with new tags
      final updatedRecipe = Recipe(
        core: recipe.core.copyWith(tagResult: tagResult),
        type: recipe.type,
        socialData: recipe.socialData,
        realtimeData: recipe.realtimeData,
        offlineData: recipe.offlineData,
        rev: recipe.rev,
      );

      if (!await _saved(updatedRecipe)) return false;

      AppLogger.debug(
        '✅ Retagged "${recipe.title}" with ${tagResult.tags.length} tags '
        '(${(tagResult.coverage * 100).toStringAsFixed(0)}% coverage)',
      );

      return true;
    } catch (e) {
      _recordFailure(recipe.id);
      AppLogger.warning('⚠️ Failed to retag "${recipe.id}": $e');
      return false;
    }
  }

  /// A save that failed is no failure to tag, so it is not counted toward
  /// giving the recipe up: the next run takes it again.
  Future<bool> _saved(Recipe recipe) async {
    try {
      if (await _saveRecipe(recipe) != false) return true;
      AppLogger.warning('⚠️ Retagged recipe not saved: ${recipe.id}');
    } catch (e) {
      AppLogger.warning('⚠️ Retagged recipe not saved: ${recipe.id}: $e');
    }
    return false;
  }

  void _recordFailure(String recipeId) {
    _failureCounts[recipeId] = (_failureCounts[recipeId] ?? 0) + 1;
    final count = _failureCounts[recipeId]!;
    if (count >= _maxFailuresBeforeSkip) {
      AppLogger.info(
        '⏭️ Recipe $recipeId skipped after $_maxFailuresBeforeSkip consecutive failures',
      );
    }
  }

  /// Resets failure tracking, allowing previously-skipped recipes to retry.
  /// Call when ingredient data changes (e.g., new ingredients added to DB).
  void resetFailureTracking() {
    _failureCounts.clear();
    AppLogger.info('🔄 Retagging failure tracking reset');
  }

  /// Manually triggers a retagging operation.
  ///
  /// Useful for testing or when the user explicitly requests a retag.
  Future<int> triggerManualRetagging() async {
    return await _performRetagging();
  }

  /// Disposes of resources.
  void dispose() {
    disposeStreamResources();
  }
}
