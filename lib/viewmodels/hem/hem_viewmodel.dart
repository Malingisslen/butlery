// lib/viewmodels/hem/hem_viewmodel.dart
//
// HEM-HERO (package 6): what Hem shows above the recipe library.
//
// Interpretations:
// * "Dagens plats" and IKVÄLL are the dinner slot (MealSlot.middag):
//   "ikväll" is the evening meal.
// * Row 3 (a suggestion from the library) follows the allergy rules of § 1
//   it is drawn only from recipes that pass the menu's
//   allergen and dietary filter with unknown treated as unsafe, and not at
//   all when the household's preferences cannot be resolved or its roster is
//   incomplete. Absence of data is never a safe answer.
// * Row 4 is decided by the library, which the recipe view owns.
library;

import 'package:clock/clock.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/cook_quick_pool.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/hem/hem_dinner_mover.dart';
import 'package:butlery/viewmodels/hem/hem_dish_swap.dart';
import 'package:butlery/viewmodels/hem/hem_hero.dart';
import 'package:butlery/viewmodels/hem/hem_pantry_read.dart';
import 'package:butlery/viewmodels/hem/hem_suggestion_pool.dart';
import 'package:butlery/widgets/menu/calendar/read_household_roster.dart';

export 'package:butlery/viewmodels/hem/hem_dinner_mover.dart';
export 'package:butlery/viewmodels/hem/hem_dish_swap.dart';
export 'package:butlery/viewmodels/hem/hem_hero.dart';
export 'package:butlery/viewmodels/hem/hem_pantry_read.dart';
export 'package:butlery/viewmodels/hem/hem_suggestion_pool.dart';

/// Reads the week and tells Hem what to show above the library.
class HemViewModel extends BaseViewModel {
  HemViewModel({
    required Future<WeeklyMenuPlanRead> Function(DateTime date) readWeek,
    required Recipe? Function(String recipeId) recipeById,
    required Future<List<PantryItem>> Function() pantry,
    required bool Function() isOnline,
    List<Recipe> Function()? library,
    Future<UserAllergenPreferences?> Function()? householdPrefs,
    String? Function()? currentUserId,
    HemReplaceDish? replaceDish,
    HemReadRoster? householdRoster,
    HemMoveDinner? moveDinner,
    HemStrikeDinner? strikeDinner,
    bool Function()? moveEnabled,
    Set<DayOfWeek> Function()? fixedDinnerDays,
    bool Function()? isAdult,
    Future<WeekWish> Function(DateTime week)? weekWish,
  }) : _readWeek = readWeek,
       _recipeById = recipeById,
       _pantry = pantry,
       _isOnline = isOnline,
       _expiryRanking = HemExpiryRanking(pantry),
       _library = library,
       _householdPrefs = householdPrefs,
       _currentUserId = currentUserId,
       _replaceDish = replaceDish,
       _weekWish = weekWish,
       _cooks = HemCookRoster(householdRoster) {
    dinnerMover = HemDinnerMover(
      write: moveDinner,
      strike: strikeDinner,
      fitsTonight: (dish) {
        final minutes = recipeById(dish.recipeId)?.timeMinutes;
        return minutes != null && minutes <= kCookQuickMaxMinutes;
      },
      enabled: moveEnabled ?? () => false,
      plan: () => _plan,
      hero: () => _hero,
      fixedDays: fixedDinnerDays ?? () => const {},
      isAdult: isAdult ?? () => false,
      reload: () => _load(keepPool: true),
      now: () => clock.now(),
    );
  }

  /// The existing sources: the week's plan (the Meny tab's service), the
  /// library's recipes, and the pantry of the signed-in user (as the pantry
  /// view reads it, PantryViewModel).
  factory HemViewModel.fromServices() {
    final offline = ServiceLocator.tryGet<OfflineService>();
    final weeks = ServiceLocator.get<WeeklyMenuPlanService>();
    final recipes = ServiceLocator.get<UnifiedRecipeService>();
    final recipeById = recipes.libraryRecipeById;
    return HemViewModel(
      readWeek: weeks.readWeek,
      recipeById: recipeById,
      pantry: HemPantryRead.fromServices().items,
      isOnline: () => offline?.isOnline ?? true,
      library: () => recipes.libraryRecipes,
      householdPrefs: () =>
          hemHouseholdPrefs(ServiceLocator.get<UserService>()),
      currentUserId: () =>
          ServiceLocator.get<PermissionService>().currentUserId,
      replaceDish: (swap) => hemReplaceDish(
        weeks,
        swap,
        recipeById: recipeById,
        profile: () => ServiceLocator.get<UserService>().currentUserProfile,
      ),
      householdRoster: readHouseholdRoster,
      weekWish: ServiceLocator.tryGet<WeekWishes>()?.of,
      moveDinner: (move) => hemMoveDinner(
        weeks,
        move,
        recipeById: recipeById,
        profile: () => ServiceLocator.get<UserService>().currentUserProfile,
      ),
      strikeDinner: (strike, {required undo}) => hemStrikeDinner(
        weeks,
        strike,
        undo: undo,
        recipeById: recipeById,
        profile: () => ServiceLocator.get<UserService>().currentUserProfile,
      ),
      moveEnabled: () =>
          ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
            FeatureFlags.enableNotTonight,
          ) ??
          false,
      fixedDinnerDays: () => {
        for (final r
            in ServiceLocator.get<UserService>()
                    .currentUserProfile
                    ?.recurringDayRules ??
                const <RecurringDayRule>[])
          if (r.meal == MealSlot.middag && !r.paused) r.day,
      },
      isAdult: () =>
          ServiceLocator.get<UserService>()
              .currentUserProfile
              ?.isAccountAdult ??
          false,
    );
  }

  final Future<WeeklyMenuPlanRead> Function(DateTime date) _readWeek;
  final Recipe? Function(String recipeId) _recipeById;
  final Future<List<PantryItem>> Function() _pantry;
  final bool Function() _isOnline;
  final HemExpiryRanking _expiryRanking;
  final List<Recipe> Function()? _library;
  final Future<UserAllergenPreferences?> Function()? _householdPrefs;
  final String? Function()? _currentUserId;
  final HemReplaceDish? _replaceDish;
  final HemCookRoster _cooks;
  final Future<WeekWish> Function(DateTime week)? _weekWish;
  WeekWish _wish = WeekWish.none;

  /// "Inte i kväll".
  late final HemDinnerMover dinnerMover;
  WeeklyMenuPlan? _plan;

  /// The household-safe recipes: row 3's suggestions and what "Byt rätt"
  /// changes a planned dish to.
  HemSuggestions _suggestions = HemSuggestions(const []);
  List<Recipe> get _suggestionPool => _suggestions.pool;
  int _suggestionSkip = 0;
  int _suggestionLibrarySize = -1;
  bool _suggesting = false;
  DateTime? _weekOf;
  Set<String> _weekRecipeIds = const {};
  int _dishSkip = 0;
  bool _swappingDish = false;

  HemPlanStatus _status = HemPlanStatus.loading;
  HemHero? _hero;
  DateTime? _fetchedAt;
  int _generation = 0;
  bool _resolving = false;

  HemPlanStatus get status => _status;

  /// The dish for the hero card, or null when rows 1 and 2 have none.
  HemHero? get hero => _hero;

  /// Tonight's dish on a household week names the signed-in person as cook.
  /// The entry carries a cook only on a household week.
  bool get cooksTonight {
    final hero = _hero;
    final me = _currentUserId?.call();
    return hero != null &&
        hero.isTonight &&
        me != null &&
        hero.entry?.cookId == me;
  }

  /// When the shown plan was last read while online. Null until then: a
  /// plan read offline comes from the device and its age is not known.
  DateTime? get fetchedAt => _fetchedAt;

  @override
  void dispose() {
    dinnerMover.dispose();
    super.dispose();
  }

  /// Reads the week of today. A second call while one runs wins.
  Future<void> load() => _load(keepPool: false);

  /// [keepPool] after a swap: the pool just used stays, so the household is
  /// not read again and "Byt rätt" does not drop out while it would be.
  Future<void> _load({required bool keepPool}) async {
    final generation = ++_generation;
    final now = clock.now();
    final online = _isOnline();
    if (_status == HemPlanStatus.failed) {
      _status = HemPlanStatus.loading;
      notifyListeners();
    }
    final read = await _readWeek(now);
    if (isDisposed || generation != _generation) return;
    if (read.readFailed) {
      _status = HemPlanStatus.failed;
      _hero = null;
      notifyListeners();
      return;
    }
    final picked = hemHeroEntry(read.plan, now);
    final recipe = picked == null ? null : _recipeById(picked.entry.recipeId);
    final allInPantry = picked == null || recipe == null
        ? false
        : await _allInPantry(recipe, picked.entry);
    final wish = await _weekWish?.call(read.plan.weekStartDate);
    if (isDisposed || generation != _generation) return;
    _wish = wish ?? WeekWish.none;
    if (!keepPool) {
      _suggestions = HemSuggestions(const []);
      _suggestionSkip = 0;
      _suggestionLibrarySize = -1;
      _cooks.reset();
    }
    _plan = read.plan;
    _weekOf = read.plan.weekStartDate;
    _weekRecipeIds = {for (final e in read.plan.entries) e.recipeId};
    _hero = picked == null
        ? null
        : HemHero(
            entry: picked.entry,
            isTonight: picked.isTonight,
            recipe: recipe,
            allInPantry: allInPantry,
          );
    if (online) _fetchedAt = now;
    _status = HemPlanStatus.ready;
    // Before the notify, so the next later dinner is not drawn in between.
    if (_leftTonight != null) await _showSuggestion();
    if (isDisposed || generation != _generation) return;
    notifyListeners();
    await _cooks.ensureFor(picked?.entry.cookId, onRead: notifyListeners);
    if (isDisposed || generation != _generation) return;
    if (keepPool && _hero == null) {
      await _showSuggestion();
    } else {
      await _suggest();
    }
  }

  /// Fills in the hero's recipe once the library has it.
  ///
  /// The week is often read before the library has loaded (both start on the
  /// first frame), and the recipe lookup is a plain read of what is loaded.
  /// Without this the card would keep the planned title only, with no
  /// "Börja laga" and no pantry line, until the next pull-to-refresh. Cheap
  /// when there is nothing to fill in, so the view calls it on every change
  /// of the library.
  Future<void> resolveRecipe() async {
    final hero = _hero;
    if (hero == null) {
      await _suggest();
      return;
    }
    final entry = hero.entry;
    if (entry == null) return;
    await _fillRecipe(hero, entry);
    await _suggest();
  }

  Future<void> _fillRecipe(HemHero hero, WeeklyMenuPlanEntry entry) async {
    if (_resolving || hero.recipe != null) return;
    final recipe = _recipeById(entry.recipeId);
    if (recipe == null) return;
    final generation = _generation;
    _resolving = true;
    final bool allInPantry;
    try {
      allInPantry = await _allInPantry(recipe, entry);
    } finally {
      _resolving = false;
    }
    if (isDisposed || generation != _generation || !identical(_hero, hero)) {
      return;
    }
    _hero = HemHero(
      entry: hero.entry,
      isTonight: hero.isTonight,
      recipe: recipe,
      allInPantry: allInPantry,
    );
    notifyListeners();
  }

  /// The recipe moved or struck from tonight, while nothing took its place.
  String? get _leftTonight {
    final left = dinnerMover.freedRecipeId;
    final plan = _plan;
    if (left == null || plan == null) return null;
    return hemHeroEntry(plan, clock.now())?.isTonight == true ? null : left;
  }

  /// Whether "Byt förslag" has another suggestion to show.
  bool get canSwapSuggestion {
    final left = _leftTonight;
    return _suggestions.without(left).where((r) => r.id != left).length > 1;
  }

  /// Whether "Byt rätt" has a household-safe recipe to change the planned
  /// dish to. False until the household is resolved, and when it cannot be.
  bool get canSwapDish {
    final entry = _hero?.entry;
    return entry != null &&
        _replaceDish != null &&
        _dishCandidates(entry).isNotEmpty;
  }

  List<Recipe> _dishCandidates(WeeklyMenuPlanEntry entry) => hemSwapCandidates(
    _cooks.poolFor(_suggestionPool, entry.cookId),
    fits: (r) => _wish.fits(r, entry.slot),
    currentRecipeId: entry.recipeId,
    inWeek: _weekRecipeIds,
  );

  /// "Byt rätt": the planned dish becomes the next recipe of the safe pool,
  /// in the week itself. The result carries what Ångra
  /// ([undoDishSwap]) needs.
  Future<HemSwapResult> swapPlannedDish() async {
    final entry = _hero?.entry;
    final weekOf = _weekOf;
    if (entry == null || weekOf == null || _swappingDish) {
      return const HemSwapResult(HemSwapStatus.unchanged);
    }
    // Hem stays loaded while the week gets a new wish in Meny.
    _wish = await _weekWish?.call(weekOf) ?? WeekWish.none;
    final candidates = _dishCandidates(entry);
    if (candidates.isEmpty) return const HemSwapResult(HemSwapStatus.unchanged);
    final at = (hemDayNumber(clock.now()) + _dishSkip) % candidates.length;
    final swap = hemDishSwapTo(weekOf, entry, candidates[at]);
    final status = await _writeDish(swap);
    if (status != HemSwapStatus.swapped) return HemSwapResult(status);
    _dishSkip++;
    return HemSwapResult(status, swap);
  }

  /// Ångra for [swapPlannedDish]: the previous recipe back, only while the
  /// dish still holds the one the swap put there.
  Future<HemSwapStatus> undoDishSwap(HemDishSwap swap) =>
      _writeDish(swap.reversed);

  Future<HemSwapStatus> _writeDish(HemDishSwap swap) async {
    final write = _replaceDish;
    if (write == null || _swappingDish) return HemSwapStatus.unchanged;
    _swappingDish = true;
    HemSwapStatus status;
    try {
      status = switch (await write(swap)) {
        HemDishWrite.saved => HemSwapStatus.swapped,
        HemDishWrite.changed => HemSwapStatus.unchanged,
        HemDishWrite.readFailed => HemSwapStatus.readFailed,
      };
    } catch (e) {
      AppLogger.warning('Hem dish swap not saved (${e.runtimeType})');
      status = HemSwapStatus.saveFailed;
    } finally {
      _swappingDish = false;
    }
    if (!isDisposed) await _load(keepPool: true);
    return status;
  }

  /// The household-safe pool ([hemSuggestionPool]). Row 3 suggests from it
  /// when the week has no dinner to show; a planned dish is swapped from it.
  /// The library often lands after the week is read, so [resolveRecipe]
  /// calls this on every change of the library; it only works again when
  /// the library's size has changed.
  Future<void> _suggest() async {
    final library = _library;
    final prefsOf = _householdPrefs;
    final hero = _hero;
    final wantsPool =
        hero == null ||
        (!hero.isSuggestion && (_replaceDish != null || _leftTonight != null));
    if (_status != HemPlanStatus.ready ||
        !wantsPool ||
        library == null ||
        prefsOf == null ||
        _suggesting) {
      return;
    }
    final recipes = hemLibraryFor(_plan, library());
    if (recipes.isEmpty || recipes.length == _suggestionLibrarySize) return;
    final generation = _generation;
    _suggesting = true;
    final UserAllergenPreferences? prefs;
    try {
      prefs = await prefsOf();
    } finally {
      _suggesting = false;
    }
    if (isDisposed ||
        generation != _generation ||
        _hero?.isSuggestion == true) {
      return;
    }
    _suggestionLibrarySize = recipes.length;
    // No answer about the household is not a safe answer: nothing to
    // suggest or swap to.
    if (prefs == null) {
      if (_suggestionPool.isEmpty) return;
      _suggestions = HemSuggestions(const []);
      notifyListeners();
      return;
    }
    _suggestions = HemSuggestions(hemSafeRecipes(recipes, prefs));
    if (_hero == null) {
      await _showSuggestion();
    } else {
      notifyListeners();
      if (_leftTonight != null) await _showSuggestion();
    }
  }

  /// "Byt förslag": the next safe recipe in the pool, or down the expiry
  /// ranking when there is one.
  Future<void> nextSuggestion() async {
    if (_hero?.isSuggestion != true) return;
    _suggestionSkip++;
    await _showSuggestion();
  }

  Future<void> _showSuggestion() async {
    final suggestions = _suggestions;
    final left = _leftTonight;
    final pool = suggestions.without(left);
    if (pool.isEmpty) return;
    final generation = _generation;
    // Started before the ranking so both share one pantry read.
    final pantry = _pantryItems();
    final ranked = await _expiryRanking.rankedFor(pool);
    final (:recipe, :forTonight) = hemPickSuggestion(
      ranked ?? pool,
      ranked != null
          ? _suggestionSkip
          : hemDayNumber(clock.now()) + _suggestionSkip,
      without: left,
    );
    final allInPantry = RecipePantryCheck.allAtHome(recipe, await pantry);
    if (isDisposed ||
        generation != _generation ||
        !identical(suggestions, _suggestions)) {
      return;
    }
    final current = _hero;
    if (current != null && !current.isSuggestion && !forTonight) return;
    _hero = HemHero.suggestion(
      recipe: recipe,
      allInPantry: allInPantry,
      forTonight: forTonight,
    );
    notifyListeners();
  }

  Future<bool> _allInPantry(Recipe recipe, WeeklyMenuPlanEntry entry) async =>
      RecipePantryCheck.allAtHome(
        SwappedRows.shown(recipe, entry.variants),
        await _pantryItems(),
      );

  Future<List<PantryItem>> _pantryItems() async {
    try {
      return await _pantry();
    } catch (_) {
      // The pantry line is extra information; without it the card stands.
      return const [];
    }
  }
}
