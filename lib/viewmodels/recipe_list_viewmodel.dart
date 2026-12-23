/// Recipe list ViewModel with search, multi-criteria filtering, sorting, and caching.
/// ```dart
/// final vm = RecipeListViewModel(recipeService: sl.get());
/// vm.updateSearch('pasta'); vm.toggleTimeFilter('quick');

// lib/viewmodels/recipe_list_viewmodel.dart

import 'dart:async';
import 'package:butlery/models/recipe/meal_types.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/search_service.dart';
import 'package:butlery/services/persistence_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/tag_editing_service.dart';
import 'package:butlery/viewmodels/onboarding_banner_decision.dart';
import 'package:butlery/viewmodels/recipe_list/recipe_selection_manager.dart';
import 'package:butlery/viewmodels/recipe_list/recipe_delete_manager.dart';
import 'package:butlery/viewmodels/recipe_list/recipe_choice_filter.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/widgets/common/search_filter/filter_models.dart';
import 'package:butlery/repositories/interfaces/ratings_repository.dart';
import 'package:butlery/services/rating/canonical_pool_key.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';

/// Recipe list ViewModel for search, filtering, sorting, and caching (MVVM).
class RecipeListViewModel extends BaseViewModel {
  // Deliberately kept alongside BaseViewModel's own disposed-guard — NOT
  // removable duplication. dispose() sets this at the START of teardown, so
  // notifications fired while the managers below are being disposed are
  // suppressed. BaseViewModel only sets its private flag inside super.dispose()
  // (the end of teardown), so relying on the inherited guard alone would let a
  // mid-disposal notify through. Removing this would reintroduce that bug.
  bool _isDisposed = false;
  StreamSubscription? _recipeServiceSubscription;
  final UnifiedRecipeService _recipeService;
  final SearchService _searchService;
  final TagEditingService _tagEditingService;

  // Search history
  static const _searchHistoryKey = 'butlery_search_history';
  static const _maxHistoryEntries = 10;
  List<String> _searchHistory = [];
  List<String> get searchHistory => List.unmodifiable(_searchHistory);

  // State
  String _searchQuery = '';
  Timer? _searchDebounceTimer;

  /// BUT-1018: coalesces rapid filter toggles into one prefs write.
  Timer? _persistFiltersDebounceTimer;

  /// BUT-1012: snapshot of (tagIds, personalTags) per recipeId captured before
  /// the most recent bulk-tag apply, so the undo snackbar can restore exactly
  /// what was there. Cleared on the next bulk-apply or once undo runs.
  ///
  /// Reentrancy: a second `bulkApplyPersonalTag` before undo overwrites this
  /// snapshot (last-write-wins). The earlier snackbar's undo therefore reverts
  /// only the *most recent* apply — matching the snackbar's own single-action
  /// affordance.
  Map<String, _RecipeTagSnapshot>? _lastBulkTagSnapshot;
  SortCriteria _sortCriteria = SortCriteria.title;
  bool _sortAscending = true;
  static const int _initialPageSize = 50;
  int _displayLimit = _initialPageSize;
  bool get canLoadMore => _displayLimit < matchingCount;

  /// Everything the library holds, regardless of search, filters and paging.
  int get libraryTotal => _recipeService.recipes.length;

  /// Recipes matching the current search and filters, before paging.
  int get matchingCount {
    _getFilteredAndSortedRecipes();
    return _cachedFilteredRecipes?.length ?? 0;
  }

  List<Recipe> get _allMatching {
    _getFilteredAndSortedRecipes();
    return _cachedFilteredRecipes ?? const [];
  }

  final Set<String> _activeTimeFilters = {};

  /// Active meal type filters for category-based recipe filtering with Swedish localization.
  final Set<String> _activeMealTypeFilters = {};

  /// Active rating filters for quality-based recipe filtering with threshold management.
  final Set<String> _activeRatingFilters = {};

  /// Active allergen-free filters for allergen-based recipe filtering.
  final Set<String> _activeAllergenFilters = {};

  /// Active dietary filters for diet-based recipe filtering.
  final Set<String> _activeDietaryFilters = {};

  /// Active personal tag filters for user-defined tag-based filtering.
  /// Stores tag UUIDs matched against recipe.core.personalTagIds.
  final Set<String> _activePersonalTagFilters = {};

  /// Excluded personal tag filters - recipes with ANY of these are filtered out.
  /// Stores tag UUIDs matched against recipe.core.personalTagIds.
  final Set<String> _excludedPersonalTagFilters = {};

  /// Whether to show only favorite recipes.
  bool _favoritesOnly = false;

  /// When enabled, the recipe list is filtered to recipes that the pantry
  /// can (partially) cover, with a match-percent attached for badge display.
  bool _pantryOnly = false;

  /// Recipe id → match percent for the currently loaded pantry filter.
  /// Populated lazily in [_refreshPantryMatches] — empty when the filter
  /// is inactive or still loading.
  Map<String, double> _pantryMatches = const {};
  bool _isLoadingPantryMatches = false;

  /// Recipe id → pooled "Butlery-betyget" stats for the currently loaded window.
  /// Populated by [_refreshPooledStats] when the `enable_pooled_ratings` flag is
  /// on; empty when the flag is off, still loading, or no recipe has a pool.
  Map<String, PooledStats> _pooledStats = const {};

  /// The unique poolKey set + the poolKey→stats map of the last successful
  /// pooled-stats read. Lets [_refreshPooledStats] skip the Firestore READ when
  /// the visible pools are unchanged (cost-minimisation) while STILL rebuilding
  /// the recipe-id map every call — because the same poolKey set can back a
  /// different set of visible recipe copies (loadMore reveals more copies of one
  /// dish; a same-pool id swaps in on a stream tick), the id map must never be
  /// memoised, only the network read.
  Set<String> _lastPooledKeyQuery = const {};
  Map<String, PooledStats> _lastPooledByKey = const {};

  // Grid/list view toggle
  bool _isGridView = false;
  bool get isGridView => _isGridView;

  // Multi-select and delete managers
  final RecipeSelectionManager _selectionManager = RecipeSelectionManager();
  late final RecipeDeleteManager _deleteManager;

  /// Cached filtered recipe results for performance optimization and responsiveness.
  List<Recipe>? _cachedFilteredRecipes;

  /// Last search query for cache invalidation and state comparison optimization.
  String? _lastSearchQuery;

  /// Last sorting criteria for cache validation and performance optimization.
  SortCriteria? _lastSortCriteria;

  /// Last sorting direction for cache consistency and state management.
  bool? _lastSortAscending;

  Set<String>? _lastTimeFilters;
  Set<String>? _lastMealTypeFilters;
  Set<String>? _lastRatingFilters;
  Set<String>? _lastAllergenFilters;
  Set<String>? _lastDietaryFilters;
  Set<String>? _lastPersonalTagFilters;
  Set<String>? _lastExcludedPersonalTagFilters;
  bool? _lastFavoritesOnly;

  /// Last pantry-only state for cache validation.
  bool? _lastPantryOnly;

  RecipeListViewModel({
    UnifiedRecipeService? recipeService,
    SearchService? searchService,
    TagEditingService? tagEditingService,
  }) : _recipeService =
           recipeService ?? ServiceLocator.get<UnifiedRecipeService>(),
       _searchService = searchService ?? ServiceLocator.get<SearchService>(),
       _tagEditingService =
           tagEditingService ?? ServiceLocator.get<TagEditingService>() {
    _deleteManager = RecipeDeleteManager(
      recipeService: _recipeService,
      invalidateCache: _invalidateCache,
      notifyParent: notifyListeners,
      onError: (_) => notifyListeners(),
    );
    _selectionManager.addListener(notifyListeners);
    _recipeServiceSubscription = _recipeService.stateStream.listen(
      (_) => _onRecipesChanged(),
    );
    CorrectionTrust.changes.addListener(_onCorrectionTrustChanged);
    _recipeService.initialize();
    _loadDisplayPreferences();
    _loadOnboardingBannerState();
  }

  Future<void> _loadDisplayPreferences() async {
    try {
      final persistence = ServiceLocator.get<PersistenceService>();
      _isGridView = await persistence.getIsGridView();
      final savedCriteria = await persistence.getSortCriteria();
      if (savedCriteria != null) {
        _sortCriteria = SortCriteria.values.firstWhere(
          (c) => c.name == savedCriteria,
          orElse: () => SortCriteria.title,
        );
        _sortAscending = await persistence.getSortAscending();
        _invalidateCache();
      }
      // BUT-921 / BUT-1015: restore active filters so navigating away + back
      // doesn't erase the user's filter context. Same persistence pattern as
      // sort, extended in BUT-1015 to cover all filter dimensions.
      final savedTimeFilters = await persistence.getRecipeTimeFilters();
      if (savedTimeFilters.isNotEmpty) {
        _activeTimeFilters
          ..clear()
          ..addAll(savedTimeFilters);
        _invalidateCache();
      }
      final savedMealTypeFilters = await persistence.getRecipeMealTypeFilters();
      if (savedMealTypeFilters.isNotEmpty) {
        _activeMealTypeFilters
          ..clear()
          ..addAll(savedMealTypeFilters);
        _invalidateCache();
      }
      final savedRatingFilters = await persistence.getRecipeRatingFilters();
      if (savedRatingFilters.isNotEmpty) {
        _activeRatingFilters
          ..clear()
          ..addAll(savedRatingFilters);
        _invalidateCache();
      }
      final savedAllergenFilters = await persistence.getRecipeAllergenFilters();
      if (savedAllergenFilters.isNotEmpty) {
        _activeAllergenFilters
          ..clear()
          ..addAll(savedAllergenFilters);
        _invalidateCache();
      }
      final savedDietaryFilters = await persistence.getRecipeDietaryFilters();
      if (savedDietaryFilters.isNotEmpty) {
        _activeDietaryFilters
          ..clear()
          ..addAll(savedDietaryFilters);
        _invalidateCache();
      }
      final savedPersonalTagFilters = await persistence
          .getRecipePersonalTagFilters();
      if (savedPersonalTagFilters.isNotEmpty) {
        _activePersonalTagFilters
          ..clear()
          ..addAll(savedPersonalTagFilters);
        _invalidateCache();
      }
      final savedExcludedPersonalTagFilters = await persistence
          .getRecipeExcludedPersonalTagFilters();
      if (savedExcludedPersonalTagFilters.isNotEmpty) {
        _excludedPersonalTagFilters
          ..clear()
          ..addAll(savedExcludedPersonalTagFilters);
        _invalidateCache();
      }
      final savedFavoritesOnly = await persistence.getRecipeFavoritesOnly();
      if (savedFavoritesOnly) {
        _favoritesOnly = true;
        _invalidateCache();
      }
      notifyListeners();
    } catch (_) {
      // Persistence not available, keep defaults
    }
  }

  /// BUT-921 / BUT-1015 / BUT-1018: fire-and-forget persistence of active
  /// filters across ALL filter dimensions. Coalesced via a 300ms debounce
  /// so rapid chip taps produce one disk write instead of N.
  ///
  /// BUT-1203 exception: deliberately NOT migrated to `AutoSaveManager<T>`.
  /// That primitive owns a single SharedPreferences key; this writes 8 typed
  /// per-dimension entries through the `PersistenceService` facade (not one
  /// JSON blob), so it doesn't fit the single-key shape. Left as-is.
  void _persistActiveFilters() {
    _persistFiltersDebounceTimer?.cancel();
    _persistFiltersDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (_isDisposed) return;
      try {
        final persistence = ServiceLocator.get<PersistenceService>();
        unawaited(
          persistence.setRecipeTimeFilters(_activeTimeFilters.toList()),
        );
        unawaited(
          persistence.setRecipeMealTypeFilters(_activeMealTypeFilters.toList()),
        );
        unawaited(
          persistence.setRecipeRatingFilters(_activeRatingFilters.toList()),
        );
        unawaited(
          persistence.setRecipeAllergenFilters(_activeAllergenFilters.toList()),
        );
        unawaited(
          persistence.setRecipeDietaryFilters(_activeDietaryFilters.toList()),
        );
        unawaited(
          persistence.setRecipePersonalTagFilters(
            _activePersonalTagFilters.toList(),
          ),
        );
        unawaited(
          persistence.setRecipeExcludedPersonalTagFilters(
            _excludedPersonalTagFilters.toList(),
          ),
        );
        unawaited(persistence.setRecipeFavoritesOnly(_favoritesOnly));
      } catch (_) {
        // Persistence not available — keep in-memory filters working.
      }
    });
  }

  List<Recipe> get recipes => _getFilteredAndSortedRecipes();

  @override
  bool get isLoading => _recipeService.isLoading;
  @override
  String? get error => _recipeService.error;
  @override
  bool get hasError => _recipeService.hasError;

  String get searchQuery => _searchQuery;
  SortCriteria get sortCriteria => _sortCriteria;
  bool get sortAscending => _sortAscending;

  Set<String> get activeTimeFilters => Set.unmodifiable(_activeTimeFilters);
  Set<String> get activeMealTypeFilters =>
      Set.unmodifiable(_activeMealTypeFilters);
  Set<String> get activeRatingFilters => Set.unmodifiable(_activeRatingFilters);
  Set<String> get activeAllergenFilters =>
      Set.unmodifiable(_activeAllergenFilters);
  Set<String> get activeDietaryFilters =>
      Set.unmodifiable(_activeDietaryFilters);
  Set<String> get activePersonalTagFilters =>
      Set.unmodifiable(_activePersonalTagFilters);
  Set<String> get excludedPersonalTagFilters =>
      Set.unmodifiable(_excludedPersonalTagFilters);

  bool get favoritesOnly => _favoritesOnly;

  /// The alternatives a recipe in the list [recipes] last returned is free
  /// with ("margarin") under the allergen and diet filters, or null when it
  /// is plainly free or no such filter is on (BUT-2483).
  List<String>? choicePicksFor(String recipeId) => _choicePicks[recipeId];
  Map<String, List<String>> _choicePicks = const {};

  /// The allergen and diet keys [choicePicksFor] is the way to, for the same
  /// recipe; the tile names them ("Blir mjölkfritt om du väljer margarin").
  List<String>? choiceKeysFor(String recipeId) => _choiceKeys[recipeId];
  Map<String, List<String>> _choiceKeys = const {};

  /// Whether the "Laga med vad jag har" (cook with what I have) pantry
  /// filter is active.
  bool get pantryOnly => _pantryOnly;

  /// Match percent (0..1) per recipe id while the pantry filter is active.
  /// Returns an empty map when the filter is off or still loading.
  Map<String, double> get pantryMatches => _pantryMatches;

  /// Whether the pantry match list is currently being fetched.
  bool get isLoadingPantryMatches => _isLoadingPantryMatches;

  /// Pooled "Butlery-betyget" stats per recipe id for the loaded window.
  /// Empty when the feature flag is off or the stats haven't loaded yet — the
  /// card then shows the per-copy number (decision 9 fallback).
  Map<String, PooledStats> get pooledStats => _pooledStats;

  /// Whether local writes are pending server confirmation (Firestore metadata).
  bool get hasPendingWrites => _recipeService.hasPendingWrites;

  /// Whether data came from local cache — device is offline (Firestore metadata).
  bool get isFromCache => _recipeService.isFromCache;

  bool get hasActiveFilters =>
      _activeTimeFilters.isNotEmpty ||
      _activeMealTypeFilters.isNotEmpty ||
      _activeRatingFilters.isNotEmpty ||
      _activeAllergenFilters.isNotEmpty ||
      _activeDietaryFilters.isNotEmpty ||
      _activePersonalTagFilters.isNotEmpty ||
      _excludedPersonalTagFilters.isNotEmpty ||
      _favoritesOnly ||
      _pantryOnly;

  /// Whether allergen or status-backed dietary filters are active.
  /// These filters require tagResult to be present, so untagged recipes are excluded.
  bool get hasTagBasedFilters =>
      _activeAllergenFilters.isNotEmpty ||
      _activeDietaryFilters.any(
        (id) => !RecipeFilters.tagBackedDietaryFilterIds.contains(id),
      );

  /// Count of recipes the allergen and diet filters keep out only because an
  /// answer is UNKNOWN (no CONTAINS), judged by the same verdict the filters
  /// use, so a recipe the user corrected is not counted.
  int get untaggedRecipeCount {
    if (!hasTagBasedFilters) return 0;
    final statusDiets = _activeDietaryFilters.where(
      (id) => !RecipeFilters.tagBackedDietaryFilterIds.contains(id),
    );
    return _recipeService.recipes.where((r) {
      if (r.tagResult == null && _isSeedRecipe(r)) return false;
      final statuses = [
        for (final id in _activeAllergenFilters)
          if (RecipeFilters.allergenFilterValue(id) case final key?)
            _tagEditingService.getEffectiveAllergenStatus(r, key),
        for (final id in statusDiets)
          if (RecipeFilters.dietaryFilterValue(id) case final key?)
            _tagEditingService.getEffectiveDietaryStatus(r, key),
      ];
      return !statuses.contains(TriState.contains) &&
          statuses.contains(TriState.unknown);
    }).length;
  }

  /// Message to show when untagged recipes are excluded from filter results.
  /// Returns null if no untagged recipes are being excluded.
  String? get untaggedExclusionMessage {
    final count = untaggedRecipeCount;
    if (count == 0) return null;
    if (count == 1) {
      return '1 recept analyseras fortfarande och visas inte med valda filter.';
    }
    return '$count recept analyseras fortfarande och visas inte med valda filter.';
  }

  /// Updates search query with intelligent caching and debounced filtering coordination.
  /// [query] New search query for recipe filtering and search functionality
  /// Performs search query update with debouncing (300ms delay) to prevent excessive
  /// filtering operations on every keystroke. Provides optimal user experience while
  /// maintaining performance during rapid typing. Only triggers updates when query changes.
  void updateSearch(String query) {
    if (_searchQuery != query) {
      _searchQuery = query;

      // PERFORMANCE FIX: Cancel previous timer and start new one for debouncing
      _searchDebounceTimer?.cancel();
      _searchDebounceTimer = Timer(const Duration(milliseconds: 300), () {
        _invalidateCache();
        notifyListeners();
        // Save meaningful queries (3+ chars) to history after debounce
        if (query.trim().length >= 3) {
          unawaited(_saveSearchToHistory(query.trim()));
        }
      });
    }
  }

  /// Load search history from SharedPreferences.
  Future<void> loadSearchHistory() async {
    final prefs = await SharedPreferences.getInstance();
    _searchHistory = prefs.getStringList(_searchHistoryKey) ?? [];
    notifyListeners();
  }

  Future<void> _saveSearchToHistory(String query) async {
    _searchHistory.remove(query);
    _searchHistory.insert(0, query);
    if (_searchHistory.length > _maxHistoryEntries) {
      _searchHistory = _searchHistory.sublist(0, _maxHistoryEntries);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_searchHistoryKey, _searchHistory);
  }

  /// Remove a single entry from search history.
  Future<void> removeFromSearchHistory(String query) async {
    _searchHistory.remove(query);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_searchHistoryKey, _searchHistory);
  }

  /// Updates sorting criteria with intelligent toggle functionality and performance optimization.
  /// [criteria] New sorting criteria for recipe list organization
  /// Performs dynamic sorting update with toggle functionality - if same criteria is selected,
  /// toggles ascending/descending direction; if new criteria, resets to ascending.
  /// Includes automatic cache invalidation and UI notification for immediate sorting changes.
  void updateSort(SortCriteria criteria) {
    if (_sortCriteria == criteria) {
      _sortAscending = !_sortAscending;
    } else {
      _sortCriteria = criteria;
      _sortAscending = true;
    }
    _invalidateCache();
    notifyListeners();
    try {
      ServiceLocator.get<PersistenceService>().setSortPreferences(
        _sortCriteria.name,
        _sortAscending,
      );
    } catch (_) {
      // PersistenceService not registered yet during early init
    }
  }

  /// Toggles time-based filter with intelligent state management and cache coordination.
  /// [filterId] Time filter identifier ('quick', 'medium', 'long')
  /// Performs time filter toggle with automatic cache invalidation and UI notification.
  /// Supports multiple active filters with OR logic for flexible time-based recipe filtering.
  /// Filters: 'quick' (< 30 min), 'medium' (30-60 min), 'long' (> 60 min).
  void toggleTimeFilter(String filterId) {
    if (_activeTimeFilters.contains(filterId)) {
      _activeTimeFilters.remove(filterId);
    } else {
      _activeTimeFilters.add(filterId);
    }
    _invalidateCache();
    _persistActiveFilters();
    notifyListeners();
  }

  /// Toggles meal type filter with Swedish localization and comprehensive category management.
  /// [filterId] Meal type filter identifier ('breakfast', 'lunch', 'dinner', 'snack', 'dessert')
  /// Performs meal type filter toggle with automatic cache invalidation and UI notification.
  /// Maps English filter IDs to Swedish meal types for localized filtering:
  /// 'breakfast' → 'Frukost', 'lunch' → 'Lunch', 'dinner' → 'Middag', etc.
  void toggleMealTypeFilter(String filterId) {
    if (_activeMealTypeFilters.contains(filterId)) {
      _activeMealTypeFilters.remove(filterId);
    } else {
      _activeMealTypeFilters.add(filterId);
    }
    _invalidateCache();
    _persistActiveFilters();
    notifyListeners();
  }

  /// Toggles rating filter with quality threshold management and performance optimization.
  /// [filterId] Rating filter identifier ('high_rated', 'top_rated')
  /// Performs rating filter toggle with automatic cache invalidation and UI notification.
  /// Supports quality-based filtering: 'high_rated' (4+ stars), 'top_rated' (5 stars).
  /// Uses highest threshold when multiple rating filters are active.
  void toggleRatingFilter(String filterId) {
    if (_activeRatingFilters.contains(filterId)) {
      _activeRatingFilters.remove(filterId);
    } else {
      _activeRatingFilters.add(filterId);
    }
    _invalidateCache();
    _persistActiveFilters();
    notifyListeners();
  }

  /// Toggles allergen-free filter for allergen-based recipe filtering.
  /// [filterId] Allergen filter identifier matching RecipeFilters.allergenFreeFilters
  void toggleAllergenFilter(String filterId) {
    if (_activeAllergenFilters.contains(filterId)) {
      _activeAllergenFilters.remove(filterId);
    } else {
      _activeAllergenFilters.add(filterId);
    }
    _invalidateCache();
    _persistActiveFilters();
    notifyListeners();
  }

  /// Toggles dietary filter for diet-based recipe filtering.
  /// [filterId] Dietary filter identifier matching RecipeFilters.dietaryFilters
  void toggleDietaryFilter(String filterId) {
    if (_activeDietaryFilters.contains(filterId)) {
      _activeDietaryFilters.remove(filterId);
    } else {
      _activeDietaryFilters.add(filterId);
    }
    _invalidateCache();
    _persistActiveFilters();
    notifyListeners();
  }

  /// Toggles personal tag filter for user-defined tag-based filtering.
  /// Uses AND logic: recipes must have ALL selected personal tags.
  /// [tagId] is the tag UUID (matching recipe.core.personalTagIds which stores UUIDs).
  void togglePersonalTagFilter(String tagId) {
    if (_activePersonalTagFilters.contains(tagId)) {
      _activePersonalTagFilters.remove(tagId);
    } else {
      _activePersonalTagFilters.add(tagId);
    }
    _invalidateCache();
    _persistActiveFilters();
    notifyListeners();
  }

  /// Toggles excluded personal tag filter for exclusion-based filtering.
  /// Uses OR logic: recipes with ANY excluded tag are filtered out.
  /// [tagId] is the tag UUID (matching recipe.core.personalTagIds which stores UUIDs).
  void toggleExcludedPersonalTagFilter(String tagId) {
    if (_excludedPersonalTagFilters.contains(tagId)) {
      _excludedPersonalTagFilters.remove(tagId);
    } else {
      _excludedPersonalTagFilters.add(tagId);
    }
    _invalidateCache();
    _persistActiveFilters();
    notifyListeners();
  }

  /// Toggles favorites-only filter for quick access to favorite recipes.
  void toggleFavoritesFilter() {
    _favoritesOnly = !_favoritesOnly;
    _invalidateCache();
    _persistActiveFilters();
    notifyListeners();
  }

  /// Toggles the "cook with what I have" pantry filter. When turned on,
  /// kicks off an async load of the match map; when turned off, clears
  /// the cached matches so they can't leak into other filters.
  void togglePantryFilter() {
    _pantryOnly = !_pantryOnly;
    _invalidateCache();
    if (_pantryOnly) {
      unawaited(_refreshPantryMatches());
    } else {
      _pantryMatches = const {};
    }
    notifyListeners();
  }

  Future<void> _refreshPantryMatches() async {
    final userId = ServiceLocator.get<PermissionService>().currentUserId;
    if (userId == null) {
      _pantryMatches = const {};
      return;
    }
    _isLoadingPantryMatches = true;
    try {
      final service = ServiceLocator.get<PantryService>();
      final matches = await service.getMatchingRecipes(
        userId,
        _recipeService.recipes,
      );
      _pantryMatches = {
        for (final m in matches) m.recipe.id: m.matchPercent,
      };
    } catch (_) {
      _pantryMatches = const {};
    } finally {
      _isLoadingPantryMatches = false;
      _invalidateCache();
      if (!_isDisposed) notifyListeners();
    }
  }

  /// Fetch pooled "Butlery-betyget" stats for the currently displayed recipes,
  /// batched into `whereIn` chunks (kFirestoreWhereInLimit per query) — never
  /// one read per card. Flag-gated and fail-soft: any error leaves the map empty
  /// and the cards fall back to the per-copy number. The Firestore READ is
  /// memoised on the visible poolKey set, but the recipe-id map is ALWAYS rebuilt
  /// from the current window — the same pool set can back a different set of
  /// visible copies (loadMore reveals more copies of one dish), so memoising the
  /// id map would drop pills from the newly-shown copies.
  Future<void> _refreshPooledStats() async {
    final on =
        ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
          FeatureFlags.enablePooledRatings,
        ) ??
        false;
    if (!on) {
      if (_pooledStats.isNotEmpty ||
          _lastPooledKeyQuery.isNotEmpty ||
          _lastPooledByKey.isNotEmpty) {
        _pooledStats = const {};
        _lastPooledKeyQuery = const {};
        _lastPooledByKey = const {};
        if (!_isDisposed) notifyListeners();
      }
      return;
    }
    final visible = recipes; // already limited to the display window
    // A hint from another key version names a pool the server no longer
    // aggregates into; that card shows no pooled pill, like a hint-less one.
    final poolKeys = <String>[
      for (final r in visible)
        if (CanonicalPoolKey.isCurrent(r.core.ratingPoolKey))
          r.core.ratingPoolKey!,
    ];
    if (poolKeys.isEmpty) {
      if (_pooledStats.isNotEmpty ||
          _lastPooledKeyQuery.isNotEmpty ||
          _lastPooledByKey.isNotEmpty) {
        _pooledStats = const {};
        _lastPooledKeyQuery = const {};
        _lastPooledByKey = const {};
        if (!_isDisposed) notifyListeners();
      }
      return;
    }
    final keySet = poolKeys.toSet();
    // Skip only the NETWORK read when the visible pools are unchanged (a busy
    // real-time list ticks often without the dish set changing) — but still fall
    // through to rebuild the recipe-id map below from the cached stats.
    final sameKeys =
        keySet.length == _lastPooledKeyQuery.length &&
        keySet.containsAll(_lastPooledKeyQuery);
    Map<String, PooledStats> byKey;
    if (sameKeys) {
      byKey = _lastPooledByKey;
    } else {
      try {
        byKey = await ServiceLocator.get<RatingsRepository>()
            .getBulkPooledStats(poolKeys);
        _lastPooledByKey = byKey;
        _lastPooledKeyQuery = keySet;
      } catch (_) {
        _pooledStats = const {};
        _lastPooledByKey = const {};
        _lastPooledKeyQuery = const {};
        if (!_isDisposed) notifyListeners();
        return;
      }
    }
    // Always rebuild the recipe-id map from the CURRENT visible list.
    final byRecipe = <String, PooledStats>{};
    for (final r in visible) {
      final k = r.core.ratingPoolKey;
      final s = (k == null) ? null : byKey[k];
      if (s != null) byRecipe[r.id] = s;
    }
    _pooledStats = byRecipe;
    if (!_isDisposed) notifyListeners();
  }

  void clearAllFilters() {
    _activeTimeFilters.clear();
    _activeMealTypeFilters.clear();
    _activeRatingFilters.clear();
    _activeAllergenFilters.clear();
    _activeDietaryFilters.clear();
    _activePersonalTagFilters.clear();
    _excludedPersonalTagFilters.clear();
    _favoritesOnly = false;
    _pantryOnly = false;
    _pantryMatches = const {};
    _invalidateCache();
    _persistActiveFilters();
    notifyListeners();
  }

  /// Immediate UI response on slow connections — the service stream
  /// listener handles rebuilds, so no explicit notifyListeners needed here.
  Future<void> toggleFavorite(String recipeId) async {
    final recipe = _recipeService.getRecipeById(recipeId);
    if (recipe == null) return;
    final newValue = !recipe.isFavorite;

    _recipeService.optimisticUpdate(recipe.copyWith(isFavorite: newValue));

    final success = await _recipeService.toggleFavorite(recipeId, newValue);
    if (!success) {
      // Re-read current state to avoid overwriting concurrent changes
      final current = _recipeService.getRecipeById(recipeId);
      if (current != null) {
        _recipeService.optimisticUpdate(
          current.copyWith(isFavorite: !newValue),
        );
      }
    }
  }

  void toggleViewMode() {
    _isGridView = !_isGridView;
    notifyListeners();
    try {
      final persistence = ServiceLocator.get<PersistenceService>();
      persistence.setIsGridView(_isGridView);
    } catch (_) {
      // Persistence not available, toggle still works in-memory
    }
  }

  // Selection delegation
  bool get isSelectionMode => _selectionManager.isSelectionMode;
  Set<String> get selectedIds => _selectionManager.selectedIds;
  int get selectedCount => _selectionManager.selectedCount;

  /// BUT-933: resolve selected ids to full Recipe objects for bulk actions
  /// (share, tag, add-to-menu, export). Returns recipes in iteration order
  /// of the selection set; callers that need a stable order should sort
  /// themselves. Skips ids whose recipe is missing (e.g. mid-delete).
  List<Recipe> get selectedRecipes {
    final result = <Recipe>[];
    for (final id in _selectionManager.selectedIds) {
      final recipe = _recipeService.getRecipeById(id);
      if (recipe != null) result.add(recipe);
    }
    return result;
  }

  void enterSelectionMode(String firstId) =>
      _selectionManager.enterSelectionMode(firstId);
  void toggleSelection(String id) => _selectionManager.toggleSelection(id);
  void selectAll() =>
      _selectionManager.selectAll(_allMatching.map((r) => r.id));
  void clearSelection() => _selectionManager.clearSelection();

  /// "Välj" in the top bar (B-46): selection mode with nothing selected.
  void startSelection() => _selectionManager.startSelection();

  /// "Markera alla" as a toggle: untick everything,
  /// stay in selection mode.
  void deselectAll() => _selectionManager.deselectAll();

  /// Whether every recipe in the list is ticked, for the toggle's label.
  bool get allSelected =>
      _allMatching.isNotEmpty &&
      _allMatching.every((r) => _selectionManager.selectedIds.contains(r.id));

  // Delete delegation
  void deleteRecipe(String recipeId) => _deleteManager.deleteRecipe(recipeId);
  void undoDeleteById(String id) => _deleteManager.undoDeleteById(id);
  void undoLastDelete() => _deleteManager.undoLastDelete();

  /// Returns the ids that became pending, for [commitDeletes].
  Set<String> deleteSelected() =>
      _deleteManager.deleteSelected(Set.from(_selectionManager.selectedIds));

  /// Commits pending deletes once their Ångra snackbar has closed.
  Future<void> commitDeletes(Iterable<String> ids) =>
      _deleteManager.commitDeletes(ids);
  void undoBulkDelete() {
    _deleteManager.undoBulkDelete();
    _selectionManager.clearSelection();
  }

  /// BUT-1012: append [tagId] (named [tagName]) to every selected recipe whose
  /// personalTagIds doesn't already contain it. Recipes already tagged are
  /// silently skipped — they're not "changed". Returns the count actually
  /// modified, so the caller can show "tag added to N recipes" or a
  /// "all already tagged" snackbar when 0.
  ///
  /// Snapshot of each modified recipe's prior tag state is captured into
  /// [_lastBulkTagSnapshot] so [undoBulkApplyPersonalTag] can restore it.
  /// Per-recipe save errors are swallowed: one bad recipe must not block
  /// the rest of the bulk apply. The stream-driven optimistic update via
  /// `UnifiedRecipeService.updateRecipe` repaints the list as each save lands.
  Future<int> bulkApplyPersonalTag({
    required String tagId,
    required String tagName,
  }) async {
    if (_isDisposed) return 0;
    final targets = selectedRecipes;
    if (targets.isEmpty) return 0;

    final snapshot = <String, _RecipeTagSnapshot>{};
    var modified = 0;
    for (final recipe in targets) {
      final currentIds = recipe.core.personalTagIds ?? const <String>[];
      if (currentIds.contains(tagId)) continue;

      snapshot[recipe.id] = _RecipeTagSnapshot(
        personalTagIds: recipe.core.personalTagIds == null
            ? null
            : List<String>.from(recipe.core.personalTagIds!),
        personalTags: recipe.core.personalTags == null
            ? null
            : List<RecipePersonalTag>.from(recipe.core.personalTags!),
      );

      final newIds = <String>[...currentIds, tagId];
      final newTags = <RecipePersonalTag>[
        ...?recipe.core.personalTags,
        RecipePersonalTag.manual(tagId: tagId, name: tagName),
      ];
      final updated = Recipe(
        core: recipe.core.copyWith(
          personalTagIds: newIds,
          personalTags: newTags,
        ),
        type: recipe.type,
        socialData: recipe.socialData,
        realtimeData: recipe.realtimeData,
        offlineData: recipe.offlineData,
        rev: recipe.rev,
      );
      try {
        if (await _recipeService.updateRecipe(updated)) {
          modified++;
        } else {
          snapshot.remove(recipe.id);
        }
      } catch (_) {
        snapshot.remove(recipe.id);
      }
      if (_isDisposed) break;
    }

    _lastBulkTagSnapshot = snapshot.isEmpty ? null : snapshot;
    return modified;
  }

  /// BUT-1012: revert the most recent [bulkApplyPersonalTag] using the
  /// snapshot taken at apply time. Restores `personalTagIds` and
  /// `personalTags` to exactly their prior values per recipe. Clears the
  /// snapshot once consumed.
  Future<void> undoBulkApplyPersonalTag() async {
    if (_isDisposed) return;
    final snapshot = _lastBulkTagSnapshot;
    if (snapshot == null || snapshot.isEmpty) return;

    for (final entry in snapshot.entries) {
      final recipe = _recipeService.getRecipeById(entry.key);
      if (recipe == null) continue;
      final restored = Recipe(
        core: recipe.core.copyWith(
          personalTagIds: entry.value.personalTagIds,
          personalTags: entry.value.personalTags,
        ),
        type: recipe.type,
        socialData: recipe.socialData,
        realtimeData: recipe.realtimeData,
        offlineData: recipe.offlineData,
        rev: recipe.rev,
      );
      try {
        await _recipeService.updateRecipe(restored);
      } catch (_) {
        // Best-effort restore: skip recipes that fail.
      }
      if (_isDisposed) break;
    }

    _lastBulkTagSnapshot = null;
  }

  /// Refreshes recipe data with pull-to-refresh coordination and service integration.
  /// Performs comprehensive data refresh through UnifiedRecipeService for pull-to-refresh
  /// functionality with automatic state management and UI synchronization.
  /// Essential for data consistency and user-initiated refresh operations.
  Future<void> refresh() async {
    await _recipeService.refresh();
  }

  /// Clears error state with service coordination and comprehensive state management.
  /// Delegates to UnifiedRecipeService for error state cleanup enabling
  /// error recovery and clean user experience after error resolution.
  @override
  void clearError() {
    // _recipeService outlives this ViewModel — clearing its error after
    // disposal would wipe an error another live listener is still showing.
    if (isDisposed) return;

    _recipeService.clearError();
  }

  /// Loads more recipes for pagination with performance optimization.
  /// Increases display limit to show more recipes progressively,
  /// preventing initial performance issues while allowing access to all recipes.
  void loadMore() {
    if (canLoadMore) {
      _displayLimit += _initialPageSize;
      // The newly revealed page needs its pooled stats too (decision 9).
      unawaited(_refreshPooledStats());
      notifyListeners();
    }
  }

  /// Retrieves filtered and sorted recipe collection with intelligent caching and comprehensive optimization.
  /// Returns processed recipe list with applied search, filtering, and sorting operations
  /// through sophisticated caching system for optimal performance and responsive user experience.
  /// Validates cache state against all filter criteria for accurate result delivery.
  List<Recipe> _getFilteredAndSortedRecipes() {
    // Use cache if possible
    if (_cachedFilteredRecipes != null &&
        _lastSearchQuery == _searchQuery &&
        _lastSortCriteria == _sortCriteria &&
        _lastSortAscending == _sortAscending &&
        _setEquals(_lastTimeFilters, _activeTimeFilters) &&
        _setEquals(_lastMealTypeFilters, _activeMealTypeFilters) &&
        _setEquals(_lastRatingFilters, _activeRatingFilters) &&
        _setEquals(_lastAllergenFilters, _activeAllergenFilters) &&
        _setEquals(_lastDietaryFilters, _activeDietaryFilters) &&
        _setEquals(_lastPersonalTagFilters, _activePersonalTagFilters) &&
        _setEquals(
          _lastExcludedPersonalTagFilters,
          _excludedPersonalTagFilters,
        ) &&
        _lastFavoritesOnly == _favoritesOnly &&
        _lastPantryOnly == _pantryOnly) {
      return _cachedFilteredRecipes!.take(_displayLimit).toList();
    }

    var filtered = List<Recipe>.from(_recipeService.recipes);

    // Applicera tidsfilter
    if (_activeTimeFilters.isNotEmpty) {
      filtered = _applyTimeFilters(filtered);
    }

    // Apply meal type filter
    if (_activeMealTypeFilters.isNotEmpty) {
      filtered = _applyMealTypeFilters(filtered);
    }

    // Applicera betygsfilter
    if (_activeRatingFilters.isNotEmpty) {
      filtered = _applyRatingFilters(filtered);
    }

    _choicePicks = const {};
    _choiceKeys = const {};
    if (_activeAllergenFilters.isNotEmpty || _activeDietaryFilters.isNotEmpty) {
      filtered = _applyAllergenAndDietFilters(filtered);
    }

    // Applicera personliga taggar filter
    if (_activePersonalTagFilters.isNotEmpty) {
      filtered = _applyPersonalTagFilters(filtered);
    }

    // Applicera exkluderade personliga taggar filter
    if (_excludedPersonalTagFilters.isNotEmpty) {
      filtered = _searchService.filterByExcludedTags(
        filtered,
        _excludedPersonalTagFilters.toList(),
      );
    }

    // Applicera favoritfilter
    if (_favoritesOnly) {
      filtered = filtered.where((r) => r.isFavorite).toList();
    }

    // Pantry match filter — keep only recipes that have a known match
    // percent from the last pantry lookup. An empty map means the lookup
    // hasn't resolved yet or returned nothing, which correctly yields an
    // empty list until the view rebuilds after notifyListeners().
    if (_pantryOnly) {
      filtered = filtered
          .where((r) => _pantryMatches.containsKey(r.id))
          .toList();
    }

    // Search
    if (_searchQuery.isNotEmpty) {
      filtered = _searchService.searchRecipes(filtered, _searchQuery);
    }

    // Sortera
    final sorted = _searchService.sortRecipes(
      filtered,
      _sortCriteria,
      ascending: _sortAscending,
    );

    // Cacha resultat
    _cachedFilteredRecipes = sorted;
    _lastSearchQuery = _searchQuery;
    _lastSortCriteria = _sortCriteria;
    _lastSortAscending = _sortAscending;
    _lastTimeFilters = Set.from(_activeTimeFilters);
    _lastMealTypeFilters = Set.from(_activeMealTypeFilters);
    _lastRatingFilters = Set.from(_activeRatingFilters);
    _lastAllergenFilters = Set.from(_activeAllergenFilters);
    _lastDietaryFilters = Set.from(_activeDietaryFilters);
    _lastPersonalTagFilters = Set.from(_activePersonalTagFilters);
    _lastExcludedPersonalTagFilters = Set.from(_excludedPersonalTagFilters);
    _lastFavoritesOnly = _favoritesOnly;
    _lastPantryOnly = _pantryOnly;

    // PERFORMANCE FIX: Apply pagination limit to prevent UI performance issues
    return sorted.take(_displayLimit).toList();
  }

  /// Applies time-based filters with intelligent OR logic and comprehensive range management.
  /// [recipes] Recipe collection to filter by cooking time
  /// Returns filtered recipes matching any active time criteria using OR logic.
  /// Time ranges: 'quick' (< 30 min), 'medium' (30-60 min), 'long' (> 60 min).
  /// Handles missing time data with fallback values for robust filtering.
  List<Recipe> _applyTimeFilters(List<Recipe> recipes) {
    // If multiple time filters are selected, show recipes matching ANY of them (OR)
    return recipes.where((recipe) {
      final time = recipe.timeMinutes ?? 999;

      for (final filterId in _activeTimeFilters) {
        switch (filterId) {
          case 'quick':
            if (time < 30) return true;
            break;
          case 'medium':
            if (time >= 30 && time <= 60) return true;
            break;
          case 'long':
            if (time > 60) return true;
            break;
        }
      }
      return false;
    }).toList();
  }

  /// Applies meal type filters with Swedish localization and comprehensive category mapping.
  /// [recipes] Recipe collection to filter by meal type categories
  /// Returns filtered recipes matching selected meal types with Swedish localized categories.
  /// Maps English filter IDs to Swedish meal types: 'breakfast' → 'Frukost', 'lunch' → 'Lunch',
  /// 'dinner' → 'Middag', 'snack' → 'Mellanmål', 'dessert' → 'Dessert'.
  List<Recipe> _applyMealTypeFilters(List<Recipe> recipes) {
    // Map filter ID to meal type
    final mealTypeMap = {
      'breakfast': MealTypes.frukost,
      'lunch': MealTypes.lunch,
      'dinner': MealTypes.middag,
      'snack': MealTypes.mellanmal,
      'dessert': MealTypes.dessert,
    };

    final selectedMealTypes = _activeMealTypeFilters
        .map((id) => mealTypeMap[id])
        .where((type) => type != null)
        .toSet();

    if (selectedMealTypes.isEmpty) return recipes;

    return recipes.where((recipe) {
      return selectedMealTypes.contains(recipe.mealType);
    }).toList();
  }

  /// Applies rating filters with intelligent threshold management and quality-based filtering.
  /// [recipes] Recipe collection to filter by rating thresholds
  /// Returns filtered recipes meeting minimum rating requirements with highest threshold priority.
  /// Rating filters: 'high_rated' (4+ stars), 'top_rated' (5 stars).
  /// Uses highest active threshold when multiple rating filters are selected.
  List<Recipe> _applyRatingFilters(List<Recipe> recipes) {
    double minRating = 0;

    // Find the highest requirement
    if (_activeRatingFilters.contains('top_rated')) {
      minRating = 5.0;
    } else if (_activeRatingFilters.contains('high_rated')) {
      minRating = 4.0;
    }

    if (minRating == 0) return recipes;

    return recipes.where((recipe) {
      return recipe.rating != null && recipe.rating! >= minRating;
    }).toList();
  }

  /// Applies the allergen and diet filters on the shared verdict
  /// (`AllergenVerdict`): a recipe must hold every selected tag-backed diet
  /// and pass [RecipeChoiceFilter] for the allergens and the other diets
  /// together. A stale or not fully known FREE reads UNKNOWN there and is
  /// excluded; the user's own correction wins, as in the menu.
  List<Recipe> _applyAllergenAndDietFilters(List<Recipe> recipes) {
    final tagValues = {
      for (final id in _activeDietaryFilters)
        if (RecipeFilters.tagBackedDietaryFilterIds.contains(id))
          RecipeFilters.dietaryFilterValue(id)!,
    };
    final filter = RecipeChoiceFilter(
      allergens: {
        for (final id in _activeAllergenFilters)
          ?RecipeFilters.allergenFilterValue(id),
      },
      diets: {
        for (final id in _activeDietaryFilters)
          if (!RecipeFilters.tagBackedDietaryFilterIds.contains(id))
            ?RecipeFilters.dietaryFilterValue(id),
      },
    );
    final picks = <String, List<String>>{};
    final keys = <String, List<String>>{};

    final kept = recipes.where((recipe) {
      if (tagValues.isNotEmpty &&
          !_tagEditingService.getEffectiveTags(recipe).containsAll(tagValues)) {
        return false;
      }
      if (filter.isEmpty) return true;
      // Seeded starter recipes ship without allergen analysis. Treat their
      // unknown status as "show" so default/persisted filters don't hide the
      // very first content a new user sees. This does NOT claim allergen-free
      // — it only declines to exclude system seeds for missing analysis.
      if (recipe.tagResult == null && _isSeedRecipe(recipe)) return true;
      final match = filter.match(recipe);
      if (match == null) return false;
      if (match.picks.isNotEmpty) {
        picks[recipe.id] = match.picks;
        keys[recipe.id] = match.keys;
      }
      return true;
    }).toList();
    _choicePicks = picks;
    _choiceKeys = keys;
    return kept;
  }

  /// Identifies system-seeded starter recipes (RecipeSeeds), which ship without
  /// allergen/dietary analysis. Used to keep them visible under default filters
  /// instead of excluding them for a missing tagResult.
  bool _isSeedRecipe(Recipe recipe) => recipe.createdBy == 'system';

  /// Applies personal tag filters for user-defined tag-based filtering.
  /// Uses AND logic: recipe must contain ALL selected personal tag IDs.
  /// Both _activePersonalTagFilters and recipe.core.personalTagIds store tag UUIDs.
  List<Recipe> _applyPersonalTagFilters(List<Recipe> recipes) {
    return recipes.where((recipe) {
      final recipeTags = recipe.core.personalTagIds ?? [];
      if (recipeTags.isEmpty) return false;

      // Recipe must have ALL selected tags (AND logic)
      for (final tagId in _activePersonalTagFilters) {
        if (!recipeTags.contains(tagId)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  /// Compares two sets for equality with null safety and performance optimization.
  /// [a] First set for comparison
  /// [b] Second set for comparison
  /// Returns true if sets contain identical elements, false otherwise.
  /// Handles null values and performs efficient equality checking for cache validation.
  bool _setEquals<T>(Set<T>? a, Set<T>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    return a.containsAll(b);
  }

  /// Invalidates performance cache for fresh result computation on next access.
  /// Clears cached filter results forcing fresh computation on next recipe list access.
  /// Essential for maintaining data consistency when filter or sort criteria change.
  void _invalidateCache() {
    _cachedFilteredRecipes = null;
    // PERFORMANCE FIX: Reset pagination when filters change
    _displayLimit = _initialPageSize;
  }

  /// A confirmed "free from" changes which recipes the allergen and diet
  /// filters let through, though no recipe changed.
  void _onCorrectionTrustChanged() {
    _cachedFilteredRecipes = null;
    notifyListeners();
  }

  void _onRecipesChanged() {
    _invalidateCache();
    // Once a first recipe exists the greeting is spent for good, not just
    // hidden until the list is emptied again.
    if (_showWelcomeBanner && _recipeService.hasRecipes) {
      dismissWelcomeBanner();
    }
    if (_pantryOnly) {
      unawaited(_refreshPantryMatches());
    }
    unawaited(_refreshPooledStats());
    notifyListeners();
  }

  // Onboarding banner state — two mutually-exclusive one-time banners (skipped
  // vs welcome); precedence + gating live in decideOnboardingBanner (BUT-1369).
  static const _bannerDismissedKey = 'butlery_onboarding_banner_dismissed';
  static const _welcomeBannerDismissedKey =
      'butlery_onboarding_welcome_dismissed';
  bool _showOnboardingBanner = false;
  bool _showWelcomeBanner = false;

  bool get showOnboardingBanner => _showOnboardingBanner;

  /// The welcome banner greets a user with no recipes ("lägg till ditt första
  /// recept"), so it is hidden as soon as any recipe is known.
  bool get showWelcomeBanner =>
      _showWelcomeBanner && !_recipeService.hasRecipes;

  void dismissOnboardingBanner() {
    _showOnboardingBanner = false;
    notifyListeners();
    _persistBannerDismissed(_bannerDismissedKey);
  }

  void dismissWelcomeBanner() {
    _showWelcomeBanner = false;
    notifyListeners();
    _persistBannerDismissed(_welcomeBannerDismissedKey);
  }

  void _persistBannerDismissed(String key) {
    try {
      ServiceLocator.get<PersistenceService>().setBool(key, true);
    } catch (_) {}
  }

  Future<void> _loadOnboardingBannerState() async {
    try {
      final persistence = ServiceLocator.get<PersistenceService>();
      final profile = ServiceLocator.get<OwnProfileReader>().currentUserProfile;
      // Profile not yet loaded at ViewModel init — banners stay hidden (this
      // runs once from init; same observable outcome as the prior guard).
      if (profile == null) return;
      final kind = decideOnboardingBanner(
        skippedBannerDismissed:
            await persistence.getBool(_bannerDismissedKey) ?? false,
        welcomeBannerDismissed:
            await persistence.getBool(_welcomeBannerDismissedKey) ?? false,
        hasCompletedOnboarding: profile.hasCompletedOnboarding,
        onboardingSkippedAt: profile.onboardingSkippedAt,
      );
      _showOnboardingBanner = kind == OnboardingBannerKind.skipped;
      _showWelcomeBanner = kind == OnboardingBannerKind.welcome;
      if (_showOnboardingBanner || _showWelcomeBanner) notifyListeners();
    } catch (_) {}
  }

  /// Performs comprehensive ViewModel disposal with service listener cleanup and memory management.
  /// Removes UnifiedRecipeService listener connections and performs complete resource cleanup
  /// to prevent memory leaks and ensure proper ViewModel lifecycle management
  /// in dynamic recipe list scenarios with ViewModel creation and disposal.
  @override
  void notifyListeners() {
    if (!_isDisposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    _searchDebounceTimer?.cancel();
    _persistFiltersDebounceTimer?.cancel();
    _deleteManager.dispose();
    _selectionManager.removeListener(notifyListeners);
    _selectionManager.dispose();
    _recipeServiceSubscription?.cancel();
    CorrectionTrust.changes.removeListener(_onCorrectionTrustChanged);
    super.dispose();
  }
}

/// BUT-1012: per-recipe snapshot of the personal-tag fields before a bulk
/// apply, used to drive undo. Lists are defensively copied so later mutations
/// to the live recipe object don't leak into the saved state.
class _RecipeTagSnapshot {
  final List<String>? personalTagIds;
  final List<RecipePersonalTag>? personalTags;

  const _RecipeTagSnapshot({
    required this.personalTagIds,
    required this.personalTags,
  });
}
