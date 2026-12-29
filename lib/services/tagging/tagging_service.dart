import 'package:clock/clock.dart';
import 'dart:async';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tag_result_choice.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/interfaces/ingredient_freshness.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/nutrition/nutrition_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/tagging/config/property_registry.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/tagging/tag_config_service.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/tagging/missing_part_guard.dart';
import 'package:butlery/services/tagging/tagging_events_tracker.dart';
import 'package:butlery/services/tagging/tagging_pipeline_runner.dart';

/// Main entry point for the automatic tagging system.
///
/// Orchestrates ingredient lookup and tag generation.
/// Supports user overrides for unknown ingredients.
class TaggingService extends BaseService {
  final IngredientLookupService _lookupService;
  final PermissionService _permissionService;
  final TagGenerator _tagGenerator;
  final UserIngredientRepository? _userIngredientRepository;
  final TaggingEventsTracker? _eventsTracker;
  final NutritionService? _nutritionService;
  final HouseholdMeanings? _householdMeanings;

  /// BUT-553: per-phase budgeted pipeline. Replaces the previous single
  /// 30s wrapper-timeout so a slow Phase doesn't starve downstream phases.
  /// Built lazily after lookup service is initialised.
  late final TaggingPipelineRunner _pipelineRunner = TaggingPipelineRunner(
    lookupService: _lookupService,
    generator: _tagGenerator,
    nutritionTable: _nutritionService?.table,
    householdMeanings: _householdMeanings,
  );

  /// MED-5: Tracks if config validation failed during initialization.
  /// When true, tagging results may be unreliable.
  bool _configValidationFailed = false;

  @override
  String get serviceName => 'TaggingService';

  /// MED-5: Returns true if the service is in degraded mode due to config validation failure.
  /// UI can use this to show warnings about potentially unreliable allergen/dietary info.
  bool get isInDegradedMode => _configValidationFailed;

  TaggingService({
    required IngredientLookupService lookupService,
    required PermissionService permissionService,
    TagConfigService? tagConfigService,
    TagGenerator? tagGenerator,
    UserIngredientRepository? userIngredientRepository,
    TaggingEventsTracker? eventsTracker,
    NutritionService? nutritionService,
    FeatureFlagService? featureFlags,
    HouseholdMeanings? householdMeanings,
  }) : _lookupService = lookupService,
       _permissionService = permissionService,
       _tagGenerator =
           tagGenerator ??
           TagGenerator(
             firebaseConfig: tagConfigService?.configOrNull,
             featureFlags: featureFlags,
             getTagConfig: () => tagConfigService,
           ),
       _userIngredientRepository = userIngredientRepository,
       _eventsTracker = eventsTracker,
       _nutritionService = nutritionService,
       _householdMeanings = householdMeanings;

  /// Generates tags for a recipe.
  ///
  /// Returns [TagResult] with:
  /// - Generated tags from all 4 phases
  /// - Allergen status (tri-valued)
  /// - Dietary status
  /// - Coverage percentage
  /// - List of unknown ingredients
  ///
  /// Throws [TimeoutException] if generation takes longer than 30 seconds.
  Future<TagResult?> generateTags(Recipe recipe) async {
    return await executeServiceOperation(
      () => _generateTagsCore(recipe),
      operationName: 'Generate tags',
      requiresAuth: false, // Tagging doesn't require auth
    );
  }

  /// Core tag generation without error wrapping.
  /// Used directly by retagUserRecipes to get actionable error messages
  /// instead of silent nulls from executeServiceOperation.
  Future<TagResult> _generateTagsCore(Recipe recipe) async {
    AppLogger.info('🏷️ Generating tags for: ${recipe.core.title}');

    // The lines as written, not `ingredientsNormalized`: that keeps one name
    // per line and so drops the alternatives a line offers (BUT-2549).
    final ingredients = recipe.core.ingredients;

    if (ingredients.isEmpty) {
      AppLogger.warning('No ingredients found for recipe');
      return TagResult.empty();
    }

    // Before the lookup: read after it, the time could be of a registry
    // refreshed meanwhile, and what was looked up would never be tried again.
    final readAt = await ingredientsReadAt();
    final result = await _withholdFreeOnMentionedFood(
      recipe,
      await _generateTagsWithBudgets(recipe, ingredients),
    );
    return readAt == null ? result : result.copyWith(ingredientsAt: readAt);
  }

  IngredientFreshness? get _freshness => _lookupService.freshness;

  /// [IngredientFreshness.readAt], or null when it takes longer than a lookup
  /// may.
  Future<DateTime?> ingredientsReadAt() async {
    try {
      return await _freshness?.readAt().timeout(_readAtBudget);
    } catch (e) {
      AppLogger.warning('Ingredient registry time not read: $e');
      return null;
    }
  }

  static const _readAtBudget = Duration(seconds: 5);

  /// [IngredientFreshness.refreshTo]; false when the server did not answer.
  Future<bool> refreshIngredientsTo(DateTime time) async =>
      await _freshness?.refreshTo(time) ?? false;

  void addIngredientsListener(void Function() listener) =>
      _freshness?.addCacheInvalidationListener(listener);

  void removeIngredientsListener(void Function() listener) =>
      _freshness?.removeCacheInvalidationListener(listener);

  /// BUT-553: Runs the per-phase-budgeted pipeline (lookup + Phase 1..5)
  /// via [TaggingPipelineRunner]. Each phase has its own timeout budget,
  /// so a slow phase no longer starves downstream phases. Replaces the
  /// previous single 30s wrapper-timeout that fell back to
  /// `generatePhase1Only` whenever any phase exceeded its share.
  ///
  /// Phase budgets live in `tagging_phase_budgets.dart` so they can be
  /// tuned without touching orchestration code.
  Future<TagResult> _generateTagsWithBudgets(
    Recipe recipe,
    List<String> ingredients,
  ) async {
    final totalStopwatch = Stopwatch()..start();

    final pipelineResult = await _pipelineRunner.run(
      recipe: recipe,
      ingredients: ingredients,
      userId: _getCurrentUserId(),
    );

    totalStopwatch.stop();
    // Whichever of the runner's paths returned, a dish with a missing
    // baked-in part is never stored as FREE (BUT-2519).
    final tagResult = MissingPartGuard.capResult(
      recipe,
      pipelineResult.tagResult,
    );
    final lookupOutcome = pipelineResult.outcomes.firstWhere(
      (o) => o.phaseIndex == 0,
      orElse: () => const TaggingPhaseOutcome(
        phaseName: 'lookup',
        phaseIndex: 0,
        elapsedMs: 0,
        budgetMs: 0,
        result: 'unknown',
      ),
    );
    final generateMs = pipelineResult.outcomes
        .where((o) => o.phaseIndex >= 1)
        .fold<int>(0, (sum, o) => sum + o.elapsedMs);

    // Map outcome → legacy status string so the metrics dashboard keeps
    // working without a schema change.
    final status = _statusFromPipeline(pipelineResult);

    if (tagResult.isPartial) {
      AppLogger.warning(
        '⏱️ Tag generation partial '
            '(elapsed ${totalStopwatch.elapsedMilliseconds}ms, status=$status) '
            'for recipe "${recipe.core.title}"',
        'TaggingService',
      );
    } else {
      AppLogger.info(
        '✅ Generated ${tagResult.tags.length} tags '
        '(coverage: ${(tagResult.coverage * 100).toStringAsFixed(0)}%)',
      );
    }

    _logTaggingMetrics(
      recipeId: recipe.id,
      totalMs: totalStopwatch.elapsedMilliseconds,
      lookupMs: lookupOutcome.elapsedMs,
      generateMs: generateMs,
      ingredientCount: ingredients.length,
      tagCount: tagResult.tags.length,
      coveragePercent: (tagResult.coverage * 100).round(),
      status: status,
    );

    // Wire analytics events for recipe tagging and unknown ingredients
    _eventsTracker?.logRecipeTagged(
      recipeId: recipe.id,
      tagCount: tagResult.tags.length,
      coverage: tagResult.coverage,
      hasAllergens: tagResult.allergenStatus.isNotEmpty,
      hasDietary: tagResult.dietaryStatus.isNotEmpty,
    );
    if (tagResult.unknownIngredients.isNotEmpty) {
      _eventsTracker?.logUnknownIngredients(
        unknownIngredients: tagResult.unknownIngredients,
        totalIngredients: ingredients.length,
      );
    }

    return tagResult;
  }

  /// Maps a pipeline trace to the legacy status string set
  /// (`complete`, `partial`, `lookup_timeout`, `phase1_only`,
  /// `all_unknown`). Keeps `_logTaggingMetrics` schema unchanged so the
  /// existing dashboard queries still resolve.
  String _statusFromPipeline(TaggingPipelineResult pipeline) {
    final lookup = pipeline.outcomes
        .where((o) => o.phaseIndex == 0)
        .firstOrNull;
    if (lookup != null && lookup.result == 'timeout') {
      return 'lookup_timeout';
    }
    if (lookup != null && lookup.result == 'error') {
      return 'lookup_error';
    }
    final tags = pipeline.tagResult.tags;
    if (tags.length == 1 && tags.contains('timeout-warning')) {
      return 'lookup_timeout';
    }
    if (pipeline.tagResult.coverage == 0 &&
        pipeline.tagResult.unknownIngredients.isNotEmpty &&
        tags.isEmpty) {
      return 'all_unknown';
    }
    return pipeline.tagResult.isPartial ? 'partial' : 'complete';
  }

  /// Logs tagging performance metrics for monitoring.
  void _logTaggingMetrics({
    required String recipeId,
    required int totalMs,
    required int lookupMs,
    required int? generateMs,
    required int ingredientCount,
    required int tagCount,
    required int coveragePercent,
    required String status,
  }) {
    AppLogger.info(
      '📊 Tagging metrics: '
      'total=${totalMs}ms, '
      'lookup=${lookupMs}ms, '
      'generate=${generateMs ?? "N/A"}ms, '
      'ingredients=$ingredientCount, '
      'tags=$tagCount, '
      'coverage=$coveragePercent%, '
      'status=$status',
    );

    // Log to analytics if tracker is available
    _eventsTracker?.logTaggingPerformance(
      totalMs: totalMs,
      lookupMs: lookupMs,
      generateMs: generateMs,
      ingredientCount: ingredientCount,
      tagCount: tagCount,
      coveragePercent: coveragePercent.toDouble(),
      status: status,
    );
  }

  /// The tags [recipe] would get, worked out by the pipeline that stores
  /// them, for a dish that is only judged and never saved (BUT-2488) and a
  /// recipe tried again in the background: no analytics, so neither counts as
  /// a tagged recipe. Null when
  /// it failed; the caller decides what an incomplete result is worth.
  ///
  /// [swappedOut] are the rows a swap replaced: the title and steps may still
  /// name them (BUT-2609).
  Future<TagResult?> readTags(
    Recipe recipe, {
    List<String> swappedOut = const [],
  }) => executeServiceOperation(
    () async {
      final ingredients = recipe.core.ingredients;
      if (ingredients.isEmpty) return TagResult.empty();
      final readAt = await ingredientsReadAt();
      final read = await _pipelineRunner.run(
        recipe: recipe,
        ingredients: ingredients,
        userId: _getCurrentUserId(),
      );
      final result = await _withholdFreeOnMentionedFood(
        recipe,
        MissingPartGuard.capResult(recipe, read.tagResult),
        swappedOut: swappedOut,
      );
      return readAt == null ? result : result.copyWith(ingredientsAt: readAt);
    },
    operationName: 'Read tags',
    requiresAuth: false,
  );

  /// Looks up ingredients without generating tags.
  ///
  /// Useful for showing unknown ingredients to the user.
  Future<IngredientLookupResult?> lookupIngredients(
    List<String> ingredients,
  ) async {
    return await executeServiceOperation(
      // M2: Pass userId for user-defined ingredient lookup
      () => _lookupService.lookupFromRaw(
        ingredients,
        userId: _getCurrentUserId(),
      ),
      operationName: 'Lookup ingredients',
      requiresAuth: false,
    );
  }

  /// HIGH-1: Quick Phase 1 preview tags for import preview UI.
  ///
  /// Generates only Phase 1 tags (allergens, dietary, proteins) with a shorter
  /// timeout (5s) for responsive UI during recipe parsing. Returns null if
  /// lookup times out or fails.
  ///
  /// Use this for showing immediate allergen/dietary status in the import
  /// preview before the full tagging is done at save time.
  Future<TagResult?> generatePhase1Preview(Recipe recipe) async {
    try {
      final ingredients = recipe.core.ingredients;

      if (ingredients.isEmpty) {
        return null;
      }

      // Shorter timeout for preview (5 seconds)
      const previewTimeout = Duration(seconds: 5);

      final lookupResult = await _lookupService
          .lookupFromRaw(ingredients, userId: _getCurrentUserId())
          .timeout(previewTimeout);

      // Generate Phase 1 only (allergens, dietary, proteins)
      final phase1Result = _tagGenerator.generatePhase1Only(
        ingredients: lookupResult,
        recipe: recipe,
      );

      AppLogger.debug(
        'Phase 1 preview: ${phase1Result.tags.length} tags, '
        '${(phase1Result.coverage * 100).toStringAsFixed(0)}% coverage',
      );

      return await _withholdFreeOnMentionedFood(
        recipe,
        MissingPartGuard.capResult(recipe, phase1Result),
        allergensOf: _readPhase1ForMentions,
      );
    } on TimeoutException {
      AppLogger.debug('Phase 1 preview timed out, skipping preview');
      return null;
    } catch (e) {
      AppLogger.debug('Phase 1 preview failed: $e');
      return null;
    }
  }

  /// Holds back "free from" when [recipe]'s title, description, or steps
  /// mention an allergen-bearing food that [recipe.core.ingredients] does not
  /// account for (BUT-2609).
  Future<TagResult> _withholdFreeOnMentionedFood(
    Recipe recipe,
    TagResult result, {
    Future<TagResult?> Function(Recipe)? allergensOf,
    List<String> swappedOut = const [],
  }) async {
    if (recipe.hasMissingParts ||
        result.hasFailed ||
        result.isAllUnknown ||
        result.isEmptyRecipe ||
        !_hasAnyFree(result)) {
      return result;
    }
    final texts = [
      if (recipe.core.title.trim().isNotEmpty) recipe.core.title,
      if (recipe.core.description.trim().isNotEmpty) recipe.core.description,
      for (final step in recipe.core.instructions)
        if (step.trim().isNotEmpty) step,
    ];
    if (texts.isEmpty) return result;
    final read = allergensThrough(allergensOf ?? _readTagsForMentions);
    final food = LeftOutFood(read, title: recipe.core.title);
    final inDoubt = await food.mentionsLeaveDoubt(
      texts,
      recipe.core.ingredients,
      namesSwappedOut: await _namesOneOf(swappedOut, read),
    );
    return inDoubt ? result.withoutFree() : result;
  }

  /// Whether a food mentioned in the title or steps names one of [rows] (a
  /// swapped-out ingredient) without carrying any allergen that row lacks:
  /// "kycklingen"/"chicken" for "500 g kycklingfilé", "noodles" for "200 g
  /// äggnudlar", never "mjölk" for "2 dl mjöl" or "2 dl havremjölk", never
  /// "jordnötssmör"/"smördeg" for "50 g smör", never "mjöl" for "2 dl
  /// mandelmjöl". Null when [rows] is empty.
  Future<Future<bool> Function(String food)?> _namesOneOf(
    List<String> rows,
    AllergenReader read,
  ) async {
    if (rows.isEmpty) return null;
    final entries = <({String row, Set<String> words})>[];
    for (final row in rows) {
      final words = await _knownWordsOf(row);
      if (words != null) entries.add((row: row, words: words));
    }
    if (entries.isEmpty) return null;
    final cachedAllergens = <String, Set<String>?>{};
    Future<Set<String>?> containsOf(String row) async {
      if (cachedAllergens.containsKey(row)) return cachedAllergens[row];
      final said = await read([row]);
      return cachedAllergens[row] = said == null
          ? null
          : {
              for (final e in said.entries)
                if (e.value == TriState.contains) e.key,
            };
    }

    return (food) async {
      final mentionWords = await _knownWordsOf(food);
      if (mentionWords == null) return false;
      final matched = [
        for (final entry in entries)
          if (mentionWords.any(
            (mention) =>
                entry.words.any((swapped) => isNameOf(mention, swapped)),
          ))
            entry.row,
      ];
      if (matched.isEmpty) return false;
      final said = await read([food]);
      if (said == null) return false;
      final foodAllergens = {
        for (final e in said.entries)
          if (e.value != TriState.free) e.key,
      };
      for (final row in matched) {
        final rowAllergens = await containsOf(row);
        if (rowAllergens != null && rowAllergens.containsAll(foodAllergens)) {
          return true;
        }
      }
      return false;
    };
  }

  /// The food words of [row] and its matched registry ingredients, or null
  /// when lookup cannot resolve [row] to known ingredients.
  Future<Set<String>?> _knownWordsOf(String row) async {
    final lookup = await _lookupService.lookupFromRaw(
      [row],
      userId: _getCurrentUserId(),
    );
    if (lookup.lines.isEmpty) return null;
    if (lookup.lines.any((line) => !line.known)) return null;
    return {
      for (final food in PostFoodWords.foodsIn(row))
        ...PostFoodWords.wordsOf(food),
      for (final line in lookup.lines)
        for (final ingredient in line.ingredients)
          ...PostFoodWords.wordsOf(ingredient.swedish),
    };
  }

  /// Whether [mention] names [swappedWord]: the same word (including Swedish
  /// inflections), or a compound's >=4-letter prefix/suffix of a [swappedWord]
  /// at least 3 letters longer ("kyckling" in "kycklingfilé", "nudlar" in
  /// "äggnudlar", "korv" in "falukorv", never "mjöl" in "mjölk", never shorter
  /// swapped-out "smör" swallowing "jordnötssmör"/"smördeg", never "ost" in
  /// "gräddost").
  @visibleForTesting
  static bool isNameOf(String mention, String swappedWord) =>
      ReadingCover.isSameWord(mention, swappedWord) ||
      (mention.length >= 4 &&
          swappedWord.length >= mention.length + 3 &&
          (swappedWord.startsWith(mention) || swappedWord.endsWith(mention)));

  Future<TagResult?> _readPhase1ForMentions(Recipe recipe) async {
    final ingredients = recipe.core.ingredients;
    if (ingredients.isEmpty) return TagResult.empty();
    final lookup = await _lookupService.lookupFromRaw(
      ingredients,
      userId: _getCurrentUserId(),
    );
    final phase1 = _tagGenerator.generatePhase1Only(
      ingredients: lookup,
      recipe: recipe,
    );
    if (phase1.hasFailed) return phase1;
    // generatePhase1Only stamps isPartial=true and '-phase1', which
    // AllergenVerdict downgrades; strip those only for this in-memory read.
    return phase1.copyWith(
      isPartial: false,
      generatorVersion: kTagGeneratorVersion,
    );
  }

  Future<TagResult?> _readTagsForMentions(Recipe recipe) async {
    final ingredients = recipe.core.ingredients;
    if (ingredients.isEmpty) return TagResult.empty();
    final read = await _pipelineRunner.run(
      recipe: recipe,
      ingredients: ingredients,
      userId: _getCurrentUserId(),
    );
    return read.tagResult;
  }

  static bool _hasAnyFree(TagResult result) {
    bool anyFree(Map<String, TriState> status) =>
        status.values.any((s) => s == TriState.free);
    final household = result.household;
    return anyFree(result.allergenStatus) ||
        anyFree(result.dietaryStatus) ||
        result.lineChoices != null ||
        (household != null &&
            (anyFree(household.allergenStatus) ||
                anyFree(household.dietaryStatus)));
  }

  /// M2: Gets the current user ID from PermissionService for user-defined ingredient lookup.
  String? _getCurrentUserId() {
    try {
      return _permissionService.currentUser?.uid;
    } catch (e) {
      return null;
    }
  }

  /// Saves a user-defined ingredient for unknown ingredient handling.
  ///
  /// Requires [userId] and [_userIngredientRepository] to be configured.
  Future<void> saveUserIngredient({
    required String userId,
    required String ingredientName,
    required Set<String> properties,
    String? group,
  }) async {
    if (_userIngredientRepository == null) {
      AppLogger.warning('User ingredient repository not configured');
      return;
    }

    await executeServiceOperation(
      () async {
        final ingredient = IngredientData(
          id: _generateIngredientId(ingredientName),
          swedish: ingredientName,
          english: ingredientName,
          group: group ?? 'unknown',
          properties: properties,
        );

        await _userIngredientRepository.create(userId, ingredient);

        // Invalidate LRU cache so the new ingredient is found immediately
        _lookupService.clearLookupCache();

        AppLogger.info('💾 Saved user ingredient: $ingredientName');
      },
      operationName: 'Save user ingredient',
      requiresAuth: true,
    );
  }

  /// Gets unknown ingredients from a recipe.
  ///
  /// Returns ingredients that couldn't be matched in the database.
  Future<List<String>> getUnknownIngredients(Recipe recipe) async {
    final result = await lookupIngredients(recipe.core.ingredients);

    return result?.unmatched.toList() ?? [];
  }

  /// Checks if a recipe needs retagging.
  ///
  /// Delegates to TagResult.needsRetagging for consistent behavior
  /// between the UI banner and the retag-all service operation. A recipe a
  /// newer app tagged is that app's to tag again.
  bool needsRetagging(Recipe recipe) {
    final existingResult = recipe.core.tagResult;
    if (existingResult == null) return true;
    return existingResult.needsRetagging && !existingResult.isFromNewerTagger;
  }

  /// Re-tags all recipes for a user.
  ///
  /// Use after ingredient database updates or when user requests retag.
  /// Processes in batches of 50 for scalability.
  ///
  /// [forceRetag] skips the needsRetagging filter, retagging ALL recipes.
  /// Use when the user explicitly requests a full retag (e.g. from settings).
  /// [onProgress] is called with (current, total) counts after each batch.
  /// A recipe counts as retagged unless [saveRecipe] throws or answers false.
  /// [current] is asked for each recipe just before its batch, since a save
  /// replaces the whole recipe: it gives the recipe as it is now, or null to
  /// skip it.
  Future<int> retagUserRecipes({
    required String userId,
    required Future<List<Recipe>> Function() getRecipes,
    required Future<Object?> Function(Recipe) saveRecipe,
    void Function(int current, int total)? onProgress,
    bool forceRetag = false,
    Future<Recipe?> Function(Recipe)? current,
  }) async {
    // Don't use executeServiceOperation here — errors must propagate
    // to the RetagProgressDialog so the user sees what went wrong
    // instead of a silent "0 recept omtaggade"
    final recipes = await getRecipes();
    AppLogger.info(
      'Retag: fetched ${recipes.length} recipes for user ${userId.maskedUserId}'
          ' (forceRetag: $forceRetag)',
      'TaggingService',
    );
    final recipesToRetag = forceRetag
        ? recipes
              .where((r) => !(r.core.tagResult?.isFromNewerTagger ?? false))
              .toList()
        : recipes.where(needsRetagging).toList();
    final total = recipesToRetag.length;

    if (total == 0) {
      AppLogger.info(
        'No recipes need retagging for user ${userId.maskedUserId}',
      );
      onProgress?.call(0, 0);
      return 0;
    }

    var retaggedCount = 0;
    const batchSize = 10;

    // M9: Track failures for debugging
    final failedRecipes = <String>[];

    // Process in batches for scalability
    for (var i = 0; i < recipesToRetag.length; i += batchSize) {
      final batchEnd = (i + batchSize).clamp(0, recipesToRetag.length);
      final batch = [
        for (final recipe in recipesToRetag.sublist(i, batchEnd))
          ?(current == null ? recipe : await current(recipe)),
      ];

      // Process batch in parallel
      final results = await Future.wait(
        batch.map((recipe) async {
          try {
            // Use _generateTagsCore directly to bypass executeServiceOperation
            // so errors propagate instead of being silently swallowed as null
            final fresh = await _generateTagsCore(recipe);
            final tagResult = keptTagResult(
              stored: recipe.core.tagResult,
              fresh: fresh,
              sameRows: true,
            );
            // Nothing better was found, so there is nothing to save.
            if (identical(tagResult, recipe.core.tagResult)) {
              if (!fresh.hasAnswer) failedRecipes.add(recipe.id);
              return false;
            }
            // MED-9: Validate tagResult before saving to prevent corrupt data
            if (_isValidTagResult(tagResult)) {
              final updatedRecipe = Recipe(
                core: recipe.core.copyWith(tagResult: tagResult),
                type: recipe.type,
                socialData: recipe.socialData,
                realtimeData: recipe.realtimeData,
                offlineData: recipe.offlineData,
                rev: recipe.rev,
              );
              if (await saveRecipe(updatedRecipe) == false) {
                throw StateError('The recipe was not saved');
              }
              return true;
            } else if (!_isValidTagResult(tagResult)) {
              AppLogger.warning(
                'MED-9: Invalid tagResult for recipe ${recipe.id}, skipping',
                'TaggingService',
              );
            }
            // M9: Track failed recipe
            failedRecipes.add(recipe.id);
            return false;
          } catch (e) {
            // M9: Log individual recipe failures with browser-visible output
            final msg = 'Failed to retag recipe ${recipe.id}: $e';
            AppLogger.warning(msg, 'TaggingService');
            failedRecipes.add(recipe.id);
            return false;
          }
        }),
      );

      retaggedCount += results.where((success) => success).length;
      // H12: Report actual completed count, not batch end position
      onProgress?.call(retaggedCount, total);

      // Delay between batches to avoid Firestore write spikes
      if (i + batchSize < recipesToRetag.length) {
        await Future.delayed(const Duration(seconds: 1));
      }
    }

    // M9: Log summary of failures
    if (failedRecipes.isNotEmpty) {
      AppLogger.warning(
        'Retagging completed with ${failedRecipes.length} failures: ${failedRecipes.take(5).join(', ')}${failedRecipes.length > 5 ? '...' : ''}',
        'TaggingService',
      );
    }

    // Surface total failure to user instead of silent "0 recept omtaggade"
    if (retaggedCount == 0 && failedRecipes.isNotEmpty) {
      throw Exception(
        'All ${failedRecipes.length} recipes failed to retag',
      );
    }

    AppLogger.info(
      'Retagged $retaggedCount recipes for user ${userId.maskedUserId}',
    );
    return retaggedCount;
  }

  /// MED-9: Basic validation of TagResult before saving.
  /// Checks for obvious issues that would indicate corrupt/invalid data.
  bool _isValidTagResult(TagResult result) {
    // Coverage must be in valid range (already clamped by constructor, but check anyway)
    if (result.coverage < 0.0 || result.coverage > 1.0) {
      return false;
    }

    // generatedAt should be reasonable (not in future, not too old)
    final now = clock.now();
    if (result.generatedAt.isAfter(now.add(const Duration(minutes: 1)))) {
      return false; // Future date indicates clock issue
    }

    // generatorVersion should be present for non-empty results
    if (result.generatorVersion == null && result.tags.isNotEmpty) {
      return false;
    }

    return true;
  }

  String _generateIngredientId(String name) {
    return name
        .toLowerCase()
        .replaceAll(RegExp(r'[åä]'), 'a')
        .replaceAll('ö', 'o')
        .replaceAll(RegExp(r'[^a-z0-9]'), '-')
        .replaceAll(RegExp(r'-+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');
  }

  @override
  Future<void> onInitialize() async {
    // MED-3: Validate configs at startup with proper error surfacing
    // Catches errors instead of crashing the app - logs and continues with
    // potentially degraded functionality.
    try {
      PropertyRegistry.validateAllConfigs();
    } catch (e) {
      // Log critical error but don't crash - allow app to continue
      AppLogger.error(
        'CRITICAL: Tagging config validation failed: $e. '
            'Some allergen/dietary detection may not work correctly.',
        'TaggingService',
      );
      // MED-5: Track degraded state for UI to query
      _configValidationFailed = true;
      // Track in analytics for monitoring
      _eventsTracker?.logConfigValidationError(e.toString());
    }

    await _lookupService.initialize();
    AppLogger.info('TaggingService ready with $kTagGeneratorVersion');
  }

  @override
  Future<void> onDispose() async {
    await _lookupService.dispose();
  }
}
