import 'package:flutter/foundation.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_models.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_prefs.dart';
import 'package:butlery/viewmodels/menu/menu_generator/own_week_library.dart';
import 'package:butlery/viewmodels/menu/menu_generator/shared_household_pool.dart';

/// Which recipes a suggestion, re-roll or swap may draw from: the library
/// after the allergen and diet filters of those who eat.
abstract class MenuPoolReader {
  MenuPoolReader({
    required this.recipeService,
    required this.userService,
    this.filterByAllergens = false,
    this.filterByDietary = false,
  });

  @protected
  final UnifiedRecipeService recipeService;
  @protected
  final OwnProfileReader userService;

  /// Whether to filter out recipes containing user's tracked allergens.
  bool filterByAllergens;

  /// Whether to filter out recipes that don't match user's dietary preferences.
  bool filterByDietary;

  /// BUT-2561 del 3b: the person's own week, which is the household's week
  /// when they plan in one, also draws on recipes other adults share with
  /// the household. Off for a group's vote, whose members may not be able
  /// to open them.
  bool includeHouseholdShared = false;

  /// Whether the pool may hold recipes the person is only invited to
  /// (BUT-2660): on their own week, never for a household's, a group's or a
  /// shared menu ([OwnWeekLibrary]). Asked at each pool read. Null means no.
  bool Function()? forOwnWeek;

  /// Whether to use aggregated household allergens instead of single-user.
  ///
  /// Defaults to TRUE (safety-by-default, BUT-1464): once a household exists,
  /// one member's allergy keeps those recipes out of everyone's menus without
  /// any setup step. With no household this is a no-op.
  ///
  /// BUT-1465: now driven by the persisted per-user opt-out — read live from the
  /// profile so the settings toggle takes effect immediately. A missing/unreadable value reads as `true`
  /// (fail-safe: never silently stop filtering a household member's allergens).
  bool get useHouseholdAllergens =>
      userService.currentUserProfile?.useHouseholdAllergens ?? true;

  /// Present-aware allergen filtering (family Phase 4, opt-in). When set, the
  /// async menu pool is filtered against the UNION of just these present
  /// diners' allergens (resolved from the family roster — accounts AND diner
  /// profiles, so a present child's allergens count), instead of the whole
  /// household. Null = the default whole-household union behaviour. The present
  /// set is supplied by the caller (e.g. the who's-eating pick); this is the
  /// generator-side capability the per-night UI will drive.
  List<String>? presentMemberIds;

  /// BUT-1625: asked once per generation, re-roll and swap, AFTER the
  /// allergen-safe pool exists, for the ids in that pool that no meal this
  /// week could take without someone at home disliking them. Those are
  /// down-weighted or tried last; the pool itself never changes. Null, or a
  /// call that throws, means no dislikes.
  Future<Set<String>> Function(List<Recipe> pool)? unplaceableIds;

  @protected
  Future<Set<String>> unplaceableIn(List<Recipe> pool) async {
    final provider = unplaceableIds;
    if (provider == null || pool.isEmpty) return const {};
    try {
      return await provider(pool);
    } catch (e) {
      AppLogger.warning('Menu dislikes skipped (${e.runtimeType})');
      return const {};
    }
  }

  /// BUT-2362: asked on every generation, re-roll and swap with the dishes
  /// the household allergen filter removed, for the ids among them some
  /// lunch or middag this week can still take because the person who reacts
  /// is away. Those stay in the pool; placement then puts them only on such
  /// a meal. Null, or a call that throws, adds nothing.
  Future<Set<String>> Function(List<Recipe> removed)? mealScopedIds;

  Future<Set<String>> _mealScopedIn(List<Recipe> removed) async {
    final provider = mealScopedIds;
    if (provider == null || removed.isEmpty) return const {};
    try {
      return await provider(removed);
    } catch (e) {
      AppLogger.warning('Meal allergen scope skipped (${e.runtimeType})');
      return const {};
    }
  }

  List<Recipe> get availableRecipes {
    if (!recipeService.isInitialized) {
      return [];
    }
    var recipes = recipeService.recipes;
    if (filterByAllergens) {
      recipes = _filterByAllergenPreferences(recipes);
    }
    if (filterByDietary) {
      recipes = _filterByDietaryPreferences(recipes);
    }
    return recipes;
  }

  /// Stats from the most recent [getAvailableRecipesAsync] run, so the UI
  /// can explain a shrunken pool (hint row) and mark UNKNOWN-soft recipes.
  MenuPoolStats? lastPoolStats;

  /// What a saved choice may free in this run's pool (BUT-2483).
  @protected
  ChoicePool? choicePool;

  /// What the last [getAvailableRecipesAsync] filtered by.
  @protected
  UserAllergenPreferences poolPrefs = UserAllergenPreferences.none;

  /// [poolPrefs] when they are everyone's allergens and diets, else null.
  @protected
  UserAllergenPreferences? get wholeHouseholdPrefs =>
      filterByAllergens && filterByDietary && presentMemberIds == null
      ? poolPrefs
      : null;

  /// A run cancelled while the preferences are read leaves [lastPoolStats]
  /// alone, since the screen has gone back to the suggestion they describe.
  /// [admission] (the suggested week only) also takes the dishes a choice
  /// saved on that week lets in ([ChoicePool]).
  Future<List<Recipe>> getAvailableRecipesAsync({
    bool Function()? isCancelled,
    WeekAdmission? admission,
  }) async {
    if (!recipeService.isInitialized) return [];

    var recipes = await OwnWeekLibrary.read(
      recipeService,
      forOwnWeek: forOwnWeek?.call() ?? false,
    );

    poolPrefs = UserAllergenPreferences.none;
    if (!filterByAllergens && !filterByDietary) {
      lastPoolStats = MenuPoolStats.empty;
      return recipes;
    }

    final (prefs, prefSource) = await MenuPoolPrefs.resolveActive(
      userService,
      presentMemberIds,
    );
    poolPrefs = prefs;
    final before = recipes;
    final unknownSoft = <String>{};
    if (filterByAllergens) {
      final safe = MenuPoolPrefs.filterByPrefs(
        recipes,
        prefs,
        allergens: true,
        unknownSoftCollector: unknownSoft,
      );
      final safeIds = {for (final r in safe) r.id};
      final removed = [
        for (final r in recipes)
          if (!safeIds.contains(r.id)) r,
      ];
      final scoped = await _mealScopedIn(removed);
      final byChoice = admission == null
          ? null
          : ChoicePool.of(removed, prefs, shared: admission.shared);
      if (byChoice != null) choicePool = byChoice;
      final kept = {...safeIds, ...scoped, ...?byChoice?.ids};
      recipes = [
        for (final r in recipes)
          if (kept.contains(r.id)) r,
      ];
    }
    if (filterByDietary) {
      recipes = MenuPoolPrefs.filterByPrefs(recipes, prefs, allergens: false);
    }
    if (isCancelled?.call() ?? false) return recipes;
    final left = {for (final r in recipes) r.id};
    final hidden = [
      for (final r in before)
        if (!left.contains(r.id)) r,
    ];
    lastPoolStats = MenuPoolStats(
      hiddenByAllergenFilter: hidden.length,
      hiddenRecipes: hidden,
      unknownSoftRecipeIds: unknownSoft,
      prefSource: prefSource,
    );
    if (!filterByAllergens || !includeHouseholdShared) return recipes;
    return SharedHouseholdPool.merge(
      recipes,
      prefs,
      userService,
      presentScoped: presentMemberIds != null,
    );
  }

  /// Single-user allergen filtering (sync pool only) — same trust-guarded
  /// filter as the async paths, fed by the user's own preferences.
  List<Recipe> _filterByAllergenPreferences(List<Recipe> recipes) =>
      MenuPoolPrefs.filterByPrefs(recipes, _ownPrefs, allergens: true);

  /// Single-user dietary filtering (sync pool only) — see
  /// [_filterByAllergenPreferences].
  List<Recipe> _filterByDietaryPreferences(List<Recipe> recipes) =>
      MenuPoolPrefs.filterByPrefs(recipes, _ownPrefs, allergens: false);

  /// The signed-in user's own preferences as the MENU filters by them —
  /// see [HouseholdService.ownMenuPreferences] (BUT-2085, BUT-1694).
  UserAllergenPreferences get _ownPrefs =>
      HouseholdService.ownMenuPreferences(userService.currentUserProfile);

  bool get hasAvailableRecipes => availableRecipes.isNotEmpty;

  Future<void> ensureRecipeServiceInitialized() async {
    if (!recipeService.isInitialized) {
      AppLogger.info('🔄 Initialiserar recept-service för meny-generering...');
      await recipeService.initialize();
    }
  }
}
