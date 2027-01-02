import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/interfaces/ratings_repository.dart';
import 'package:butlery/services/menu/pooled_menu_ratings.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/ingredient_match_service.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/shared_fresh_foods.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/rating/canonical_pool_key.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/menu_run_reads.dart';

/// The optional personalisation reads that feed a generation's scoring
/// context. Both fail open.
abstract final class MenuScoringReads {
  /// Builds the per-generation personalisation context (BUT-1321): pantry
  /// overlap, pooled ratings and [disliked]. Each signal is optional: an
  /// unregistered service or a failed read yields an empty part, so
  /// generation degrades gracefully to the pre-personalisation behaviour.
  ///
  /// (Cuisine-affinity + cooking-skill nudges were removed in BUT-1594 — the
  /// menu is drawn from the user's own already-curated recipes, so weighting by
  /// them double-counted taste.)
  ///
  /// The pantry overlap is fetched ONCE here (a single batch call over the
  /// whole [pool]) and memoised into a map, so the per-candidate weight
  /// function never touches async work.
  ///
  /// [alreadyChosen] are the dishes the week or the rest of the menu holds.
  static Future<MenuScoringContext> context(
    OwnProfileReader userService,
    List<Recipe> pool,
    Future<Set<String>> disliked, {
    bool pantryFocus = false,
    Set<String> eatenIds = const {},
    int freshInWeek = 0,
    int freshInMenu = 0,
    Iterable<Recipe> alreadyChosen = const [],
    Set<String> swappedIds = const {},
    MenuRunReads? reads,
  }) async {
    // The pantry, pooled and dislike reads are independent I/O — all are
    // started before any is awaited, so generation waits for the slowest,
    // not the sum.
    final pantryFuture = buildPantryMatch(userService, pool, reads: reads);
    final pooledFuture = buildPooledStats(pool);
    final foodsFuture = freshFoods([...pool, ...alreadyChosen]);
    return MenuScoringContext(
      pantryMatchByRecipeId: await pantryFuture,
      pooledStatsByRecipeId: await pooledFuture,
      dislikedRecipeIds: await disliked,
      pantryFocus: pantryFocus,
      eatenIds: eatenIds,
      freshInWeek: freshInWeek,
      freshInMenu: freshInMenu,
      freshFoodsById: await foodsFuture,
      foodsInWeek: SharedFreshFoods.count(alreadyChosen, await foodsFuture),
      swappedIds: swappedIds,
    );
  }

  /// The fresh foods of [recipes] by recipe id, from the ingredient registry
  /// in memory. Empty when it cannot be read: no dish is then nudged.
  static Future<Map<String, Map<String, String>>> freshFoods(
    Iterable<Recipe> recipes,
  ) async {
    try {
      return await ServiceLocator.tryGet<IngredientMatchService>()
              ?.freshFoodsOf(recipes) ??
          const {};
    } catch (e) {
      AppLogger.warning('Shared fresh foods skipped (${e.runtimeType})');
      return const {};
    }
  }

  /// Reads pantry ingredient overlap for the candidate [pool] (BUT-1321), keyed
  /// by recipeId. Fail-open: an unregistered [PantryService] or a read failure
  /// yields an empty map and generation proceeds without the pantry boost.
  static Future<Map<String, double>> buildPantryMatch(
    OwnProfileReader userService,
    List<Recipe> pool, {
    MenuRunReads? reads,
  }) async {
    final pantryMatch = <String, double>{};
    final pantryService = ServiceLocator.tryGet<PantryService>();
    final userId = userService.currentUserId;
    if (pantryService != null && userId != null && pool.isNotEmpty) {
      try {
        final matches = await pantryService.getMatchingRecipes(
          userId,
          pool,
          pantryItems: await reads?.pantry(() => pantryService.getAll(userId)),
        );
        for (final match in matches) {
          pantryMatch[match.recipe.id] = match.matchPercent;
        }
      } catch (e) {
        // Never let a pantry read block menu generation — fall through with
        // no pantry boost.
        AppLogger.warning('Pantry-aware menu scoring skipped: $e');
      }
    }
    return pantryMatch;
  }

  /// Reads pooled "Butlery-betyget" community stats for the candidate [pool]
  /// (BUT-1516), keyed by recipeId, so the scorer can apply the shrinkage boost.
  /// Gated on the `enable_pooled_ratings` flag, so it issues ZERO Firestore
  /// reads while the feature is dark. Fail-open: any error (or an unregistered
  /// repository) yields an empty map and generation proceeds unweighted, exactly
  /// like the pantry read.
  static Future<Map<String, PooledStats>> buildPooledStats(
    List<Recipe> pool,
  ) async {
    final pooledOn =
        ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
          FeatureFlags.enablePooledRatings,
        ) ??
        false;
    if (!pooledOn || pool.isEmpty) return const {};

    final ratingsRepo = ServiceLocator.tryGet<RatingsRepository>();
    if (ratingsRepo == null) return const {};

    try {
      // Derive each candidate's poolKey — a current-version hint, else compute it
      // (older recipes saved before the flag went live carry no hint). Both may
      // be null for a generic/no-anchor dish; those simply get no pooled signal.
      final poolKeyByRecipeId = <String, String>{};
      for (final recipe in pool) {
        final hint = recipe.core.ratingPoolKey;
        final key = CanonicalPoolKey.isCurrent(hint)
            ? hint
            : CanonicalPoolKey.compute(
                title: recipe.core.title,
                ingredients: recipe.core.ingredients,
              );
        if (key != null && key.isNotEmpty) {
          poolKeyByRecipeId[recipe.id] = key;
        }
      }
      if (poolKeyByRecipeId.isEmpty) return const {};

      final session =
          ServiceLocator.tryGet<PooledMenuRatings>() ?? PooledMenuRatings();
      final statsByKey = await session.read(
        poolKeyByRecipeId.values,
        ratingsRepo.getBulkPooledStats,
      );
      final byRecipeId = <String, PooledStats>{};
      poolKeyByRecipeId.forEach((recipeId, key) {
        final stats = statsByKey[key];
        if (stats != null) byRecipeId[recipeId] = stats;
      });
      return byRecipeId;
    } catch (e) {
      // Never let a pooled-ratings read block menu generation.
      AppLogger.warning('Pooled-rating menu scoring skipped: $e');
      return const {};
    }
  }
}
