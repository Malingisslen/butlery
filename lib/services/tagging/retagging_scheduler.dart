import 'dart:async';

import 'package:butlery/core/mixins/stream_management_mixin.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tag_result_choice.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/retag_checked_store.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

/// CRIT-2: Automatic retagging scheduler for recipes that failed tagging.
///
/// Scans for recipes with failed or missing tags and automatically retags them
/// in batches to avoid overloading the system.
///
/// When the ingredient registry has changed it also tries every recipe again,
/// in memory, and saves only those that got another answer (BUT-2710). A
/// recipe a newer app tagged is never tagged here; one whose "free from" the
/// new ingredients contradict is marked, for the newer app to tag (BUT-2709).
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

  final String? Function()? _userId;
  final RetagCheckedStore _checkedStore;

  /// What each recipe was last tried as; see [RetagCheckedStore.noteFor].
  Map<String, String> _checked = {};

  /// Delay before running retagging after app startup (in seconds).
  /// CRIT-15: Reduced from 30s to 5s to ensure failed recipes get retagged quickly.
  static const _startupDelaySeconds = 5;

  /// Number of recipes to process in each batch.
  static const _batchSize = 10;

  /// Delay between batches (in seconds).
  static const _batchDelaySeconds = 5;

  /// Delay after a batch that saved nothing: enough for the app to draw.
  static const _triedBatchDelay = Duration(milliseconds: 200);

  /// Maximum consecutive failures before skipping a recipe.
  static const _maxFailuresBeforeSkip = 3;

  /// Whether a retagging operation is currently in progress.
  bool _isRetagging = false;

  /// The ingredients changed while a run was going on.
  bool _changedDuringRun = false;

  /// Signed out: a run still going stops, and nothing new is scheduled.
  bool _disposed = false;

  /// Tracks consecutive failure counts per recipe ID.
  /// Recipes that fail [_maxFailuresBeforeSkip]+ times are skipped
  /// until ingredient data changes.
  final Map<String, int> _failureCounts = {};

  RetaggingScheduler({
    required TaggingService taggingService,
    required Future<List<Recipe>> Function() getRecipes,
    required Future<Object?> Function(Recipe) saveRecipe,
    Future<Future<bool> Function(Recipe)?> Function()? answerCheck,
    String? Function()? userId,
    RetagCheckedStore checkedStore = const RetagCheckedStore(),
  }) : _answerCheck = answerCheck,
       _userId = userId,
       _checkedStore = checkedStore,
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
    _taggingService
      ..removeIngredientsListener(_onIngredientsChanged)
      ..addIngredientsListener(_onIngredientsChanged);
  }

  void _onIngredientsChanged() {
    if (_disposed) return;
    _failureCounts.clear();
    if (_isRetagging) {
      _changedDuringRun = true;
      return;
    }
    cancelNamedTimer('ingredients');
    createTimer(
      const Duration(seconds: _startupDelaySeconds),
      () => _performRetagging(),
      name: 'ingredients',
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
      final readAt = await _readAtFor(recipes);
      final account = _userId?.call();
      _checked = account == null ? {} : await _checkedStore.read(account);
      final answersDiffer = await _answerCheck?.call();
      final recipesNeedingRetag = [
        for (final recipe in recipes)
          if (await _dueFor(recipe, answersDiffer, readAt) != _Due.nothing)
            recipe,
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
      for (var i = 0; i < idsToProcess.length && !_disposed; i += _batchSize) {
        final batchEnd = (i + _batchSize).clamp(0, idsToProcess.length);
        final batchIds = idsToProcess.sublist(i, batchEnd).toSet();
        // The list again, from memory: a save replaces the whole recipe, so
        // one edited since the run started must not go back to its old text.
        final current = await _getRecipes();
        final batch = <Future<_Outcome>>[
          for (final recipe in current)
            if (batchIds.contains(recipe.id))
              ...switch (await _dueFor(recipe, answersDiffer, readAt)) {
                _Due.nothing => const [],
                _Due.tagging => [_retagRecipe(recipe, readAt)],
                _Due.trying => [_tryAgain(recipe, readAt!)],
              },
        ];

        // Process batch in parallel
        final results = await Future.wait(batch);
        final saved = results.where((r) => r == _Outcome.saved).length;

        retaggedCount += saved;
        failedCount += results.where((r) => r == _Outcome.failed).length;
        if (account != null && account == _userId?.call()) {
          final ids = {for (final r in current) r.id};
          _checked.removeWhere((id, _) => !ids.contains(id));
          await _checkedStore.write(account, _checked);
        }

        AppLogger.debug(
          '🔄 Batch ${(i ~/ _batchSize) + 1}: $saved/${batch.length} saved',
        );

        // Delay between batches to avoid overloading
        if (batchEnd < idsToProcess.length) {
          await Future.delayed(
            saved == 0
                ? _triedBatchDelay
                : const Duration(seconds: _batchDelaySeconds),
          );
        }
      }

      AppLogger.success(
        '✅ Retagging complete: $retaggedCount succeeded, $failedCount failed',
      );
    } catch (e) {
      AppLogger.error('❌ Retagging error: $e');
    } finally {
      _isRetagging = false;
      if (_changedDuringRun) {
        _changedDuringRun = false;
        _onIngredientsChanged();
      }
    }

    return retaggedCount;
  }

  /// How new the registry is, read from the server once first when a recipe
  /// was tagged or marked from a newer one than this phone holds.
  Future<DateTime?> _readAtFor(List<Recipe> recipes) async {
    final readAt = await _taggingService.ingredientsReadAt();
    DateTime? newest;
    for (final recipe in recipes) {
      final at = _basisOf(recipe.core.tagResult);
      if (at != null && (newest == null || at.isAfter(newest))) newest = at;
    }
    if (newest == null || (readAt != null && !_isBefore(readAt, newest))) {
      return readAt;
    }
    return await _taggingService.refreshIngredientsTo(newest)
        ? await _taggingService.ingredientsReadAt()
        : readAt;
  }

  /// The newest ingredient time [result] says anything about.
  static DateTime? _basisOf(TagResult? result) {
    final built = result?.ingredientsAt;
    final stale = result?.staleAt;
    if (built == null || stale == null) return built ?? stale;
    return stale.isAfter(built) ? stale : built;
  }

  // Whole milliseconds, as [TagResult.isBuiltBefore].
  static bool _isBefore(DateTime a, DateTime b) =>
      a.millisecondsSinceEpoch < b.millisecondsSinceEpoch;

  Future<_Due> _dueFor(
    Recipe recipe,
    Future<bool> Function(Recipe)? answersDiffer,
    DateTime? readAt,
  ) async {
    final tagResult = recipe.core.tagResult;

    // No tags at all
    if (tagResult == null) return _Due.tagging;

    // Skip recipes that have failed too many times consecutively
    final failures = _failureCounts[recipe.id] ?? 0;
    if (failures >= _maxFailuresBeforeSkip) return _Due.nothing;

    // Tagged from newer ingredients than this phone has, so what it would find
    // is worth less.
    final basis = _basisOf(tagResult);
    if (basis != null && (readAt == null || _isBefore(readAt, basis))) {
      return _Due.nothing;
    }

    final untried =
        readAt != null &&
        _checked[recipe.id] != RetagCheckedStore.noteFor(recipe, readAt);

    // Before every check that tags: an older app never does that over a newer
    // one, whatever else speaks for it.
    if (tagResult.isFromNewerTagger) {
      return untried &&
              !tagResult.needsRetagging &&
              tagResult.isBuiltBefore(readAt)
          ? _Due.trying
          : _Due.nothing;
    }

    // Nothing to tag, now as when it was saved.
    if (recipe.core.ingredients.isEmpty && tagResult.isEmptyRecipe) {
      return _Due.nothing;
    }

    // Before the check below: an answer is just what a recipe nothing was
    // found in may have been waiting for.
    if (await _answersDiffer(recipe, answersDiffer)) return _Due.tagging;

    // One the current tagger found nothing in gets the same answer until the
    // registry has something new; one an older tagger found nothing in is
    // read again, since the new one may know more (BUT-2483).
    if (tagResult.needsRetagging && !tagResult.isAllUnknownToCurrentTagger) {
      return _Due.tagging;
    }
    // Without the household's answers a new try would drop what they add.
    if (answersDiffer == null && tagResult.household != null) {
      return _Due.nothing;
    }
    return untried ? _Due.trying : _Due.nothing;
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
  /// Tracks consecutive failures per recipe to avoid wasting budget.
  Future<_Outcome> _retagRecipe(Recipe recipe, DateTime? readAt) async {
    try {
      final tagResult = await _taggingService.generateTags(recipe);

      if (tagResult == null) {
        _recordFailure(recipe.id);
        AppLogger.warning('⚠️ Retagging returned null for: ${recipe.id}');
        return _Outcome.failed;
      }

      // Check if this is still a failure result
      if (!tagResult.hasAnswer && !tagResult.isEmptyRecipe) {
        _recordFailure(recipe.id);
        AppLogger.warning(
          '⚠️ Retagging still failed for: ${recipe.title} '
          '(${tagResult.generatorVersion})',
        );
        return _Outcome.failed;
      }

      // Success — clear failure tracking
      _failureCounts.remove(recipe.id);
      return await _keep(recipe, tagResult, readAt);
    } catch (e) {
      _recordFailure(recipe.id);
      AppLogger.warning('⚠️ Failed to retag "${recipe.id}": $e');
      return _Outcome.failed;
    }
  }

  /// Tags the recipe in memory with the ingredients as they are now, and saves
  /// it only when the answer is another.
  Future<_Outcome> _tryAgain(Recipe recipe, DateTime readAt) async {
    try {
      final stored = recipe.core.tagResult!;
      final fresh = await _taggingService.readTags(recipe);
      if (fresh == null || !fresh.hasAnswer || fresh.isPartial) {
        _recordFailure(recipe.id);
        return _Outcome.failed;
      }
      _failureCounts.remove(recipe.id);
      if (stored.isFromNewerTagger) {
        if (_losesFree(stored, fresh)) {
          return await _keep(recipe, stored.marked(staleAt: readAt), readAt);
        }
      } else if (!stored.saysTheSameAs(fresh)) {
        return await _keep(recipe, fresh, readAt);
      }
      _checked[recipe.id] = RetagCheckedStore.noteFor(recipe, readAt);
      return _Outcome.same;
    } catch (e) {
      _recordFailure(recipe.id);
      AppLogger.warning('⚠️ Failed to try "${recipe.id}" again: $e');
      return _Outcome.failed;
    }
  }

  /// Whether something [stored] calls free is not, by [fresh]. A key this
  /// tagger does not have says nothing, unless it found none of the food.
  static bool _losesFree(TagResult stored, TagResult fresh) {
    bool loses(Map<String, TriState> was, Map<String, TriState> now) =>
        was.entries.any(
          (e) =>
              e.value == TriState.free &&
              (now[e.key] != null || fresh.isAllUnknown) &&
              now[e.key] != TriState.free,
        );
    return loses(stored.allergenStatus, fresh.allergenStatus) ||
        loses(stored.dietaryStatus, fresh.dietaryStatus);
  }

  /// Saves [recipe] with [fresh] unless the tagging it has is worth more.
  Future<_Outcome> _keep(
    Recipe recipe,
    TagResult fresh,
    DateTime? readAt,
  ) async {
    final stored = recipe.core.tagResult;
    final kept = keptTagResult(stored: stored, fresh: fresh, sameRows: true);
    if (identical(kept, stored)) return _Outcome.same;
    final updated = Recipe(
      core: recipe.core.copyWith(tagResult: kept),
      type: recipe.type,
      socialData: recipe.socialData,
      realtimeData: recipe.realtimeData,
      offlineData: recipe.offlineData,
      rev: recipe.rev,
    );
    if (!await _saved(updated)) return _Outcome.failed;
    if (readAt != null) {
      _checked[recipe.id] = RetagCheckedStore.noteFor(updated, readAt);
    }
    AppLogger.debug(
      '✅ Retagged "${recipe.title}" with ${kept.tags.length} tags '
      '(${(kept.coverage * 100).toStringAsFixed(0)}% coverage)',
    );
    return _Outcome.saved;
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

  /// Manually triggers a retagging operation.
  ///
  /// Useful for testing or when the user explicitly requests a retag.
  Future<int> triggerManualRetagging() async {
    return await _performRetagging();
  }

  /// Disposes of resources.
  void dispose() {
    _disposed = true;
    _taggingService.removeIngredientsListener(_onIngredientsChanged);
    disposeStreamResources();
  }
}

enum _Due { nothing, tagging, trying }

enum _Outcome { saved, same, failed }
