/// Menu ViewModel for AI meal planning, social sharing, and storage with modular architecture.
/// ```dart
/// final vm = MenuViewModel(); await vm.generateMenu('Veckomeny');

// lib/viewmodels/menu_viewmodel.dart

import 'package:butlery/services/menu/parser/trace_entry_label.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:clock/clock.dart';
import 'dart:async';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/shared_menu.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/menu/recurring_rule_pins.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/menu/dish_shortfall.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/shared_fresh_foods.dart';
import 'package:butlery/services/menu/wish_tally.dart';
import 'package:butlery/services/menu/menu_pick_reasons.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/menu/weekly_menu_draft_store.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_draft.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/services/unified/operations/social_menu_operations.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/services/household_service.dart';

// Focused modules
import 'package:butlery/viewmodels/menu/menu_generator/own_week_library.dart';
import 'package:butlery/viewmodels/menu/menu_run_reads.dart';
import 'package:butlery/viewmodels/menu/menu_state_manager.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_prefs.dart';
import 'package:butlery/viewmodels/menu/menu_generator/shared_household_pool.dart';
import 'package:butlery/viewmodels/menu/menu_storage.dart';
import 'package:butlery/viewmodels/menu/menu_social_manager.dart';
import 'package:butlery/viewmodels/menu/menu_generation_run.dart';
import 'package:butlery/viewmodels/menu/menu_draft_manager.dart';
import 'package:butlery/viewmodels/menu/menu_live_session.dart';
import 'package:butlery/viewmodels/menu_voting_viewmodel.dart';
import 'package:butlery/viewmodels/recipe_list/recipe_choice_filter.dart';

export 'package:butlery/viewmodels/menu/menu_generation_run.dart'
    show MenuGenerationEnd;

/// BUT-2157: what the screen showed when a run began, put back on cancel.
typedef _MenuScreen = ({
  Map<String, List<Recipe>> menu,
  String prompt,
  String? error,
  Map<String, int> requested,
  Set<String> ruleDishIds,
  MenuNoMatchOutcome? noMatch,
  DishShortfall? whyFew,
  MenuPoolStats? poolStats,
  bool recencyReadFailed,
  MenuWeekScope? scope,
  ChoiceAdmitted? choiceAdmitted,
  Map<String, SuggestedSwap> dishSwaps,
  DishWishPlacementResult dishWishes,
  MenuPickSignals? pickSignals,
  Set<String> drawnIds,
  int unmetSoftWishes,
});

/// P5-U25: one meal type the generation could not fill.
@immutable
class MenuMissingMeal {
  const MenuMissingMeal({
    required this.mealType,
    required this.found,
    required this.requested,
  });

  /// The meal type as the menu keys it ("middag").
  final String mealType;
  final int found;
  final int requested;

  int get missing => requested - found;
}

/// P5-U25: a generation that found fewer dishes than were asked for.
@immutable
class MenuPartialOutcome {
  const MenuPartialOutcome({
    required this.found,
    required this.requested,
    required this.missing,
    this.why,
  });

  final int found;
  final int requested;

  /// What kept the other dishes out; null when that is not known.
  final DishShortfall? why;

  /// Each meal type that got fewer than asked, in the order it was asked.
  final List<MenuMissingMeal> missing;
}

/// P6-U01: a generation where nothing matched ("0 recept placerade ->
/// inga matchningar").
///
/// It is its own outcome and never an error; an empty library stays the
/// error errorNoRecipesAvailable.
@immutable
class MenuNoMatchOutcome {
  const MenuNoMatchOutcome({
    required this.poolSize,
    required this.constraints,
    this.missed = const [],
    this.why,
  });

  /// What kept the dishes out; null when that is not known.
  final DishShortfall? why;

  /// How many recipes the generation could choose from.
  final int poolSize;

  /// The requirements the prompt was read as ("Under 30 min",
  /// "Vegetariskt"), in the parser's order. Counts, meal types and days are
  /// left out: they say how many, not what stopped it.
  final List<String> constraints;

  /// The words of the prompt that were not understood, so the user can see
  /// what the suggestion did not use.
  final List<String> missed;
}

typedef MenuMapSink = void Function(Map<String, List<Recipe>> menu);

/// Menu ViewModel with focused modules for generation, storage, and social sharing (MVVM).
class MenuViewModel extends BaseViewModel {
  StreamSubscription? _recipeServiceSubscription;
  final UnifiedRecipeService _recipeService;
  final MenuService _menuService;
  final AnalyticsService _analyticsService;

  // Local disposal flag, kept alongside BaseViewModel's own guard. It is set at
  // the very START of dispose() (before super.dispose()) so the module/stream
  // callbacks below (_onStateChanged, _onRecipesChanged) are already inert
  // during teardown, before the base flag flips. BaseViewModel.isDisposed only
  // becomes true inside super.dispose() at the end, which would be too late for
  // this VM's own guarded callbacks.
  bool _isDisposed = false;

  /// P5-U25: how many dishes the last generated prompt asked for, per meal
  /// type (lower-cased). Empty for a menu that was not generated here (a
  /// loaded or shared menu), which then never reads as partial.
  Map<String, int> _requestedByMealType = const {};
  Set<String> _ruleDishIds = const {};

  /// P6-U01: set when the last generation matched nothing.
  MenuNoMatchOutcome? _noMatch;

  /// Counted when a run finished short; gone with the counts it explains.
  DishShortfall? _whyFew;

  // BUT-2530: the part of the week the prompt on screen was generated for.
  // Placing it reads the prompt again, and must read it the same way.
  MenuWeekScope? _scope;

  ChoiceAdmitted? _choiceAdmitted;

  /// BUT-2483 D2: the dishes of the menu on screen that the generation took
  /// only because a saved choice frees them. Null for a menu not generated
  /// here.
  ChoiceAdmitted? get choiceAdmitted => _choiceAdmitted;

  Map<String, SuggestedSwap> _dishSwaps = const {};

  /// BUT-2488: the swaps the dishes of the menu on screen were taken with, by
  /// recipe id. Empty for a menu not generated here.
  Map<String, SuggestedSwap> get dishSwaps => _dishSwaps;

  /// The swaps on [recipe], for its row to write out.
  List<ShownSwap> swapsOn(Recipe recipe) =>
      ShownSwaps.of(recipe, _dishSwaps[recipe.id]?.variants ?? const []);

  Recipe _asCooked(Recipe recipe) => SwappedDish.asCooked(
    recipe,
    _dishSwaps[recipe.id]?.variants ?? const [],
  ).recipe;

  /// Hushållet del 6b: the dish wishes the last generation placed.
  DishWishPlacementResult get lastDishWishes => _generator.lastDishWishes;

  /// [menu] without the dishes of [choiceAdmitted] and [dishSwaps], for a
  /// path that saves neither a choice nor a swap on what it takes.
  Map<String, List<Recipe>> get menuWithoutChoiceAdmitted {
    return _menuWithout({...?_choiceAdmitted?.recipeIds, ..._dishSwaps.keys});
  }

  /// [menu] without the dishes of [dishSwaps]: a menu that is saved or shared
  /// carries recipes as they are written.
  Map<String, List<Recipe>> get menuWithoutSwapped =>
      _menuWithout(_dishSwaps.keys.toSet());

  int get countWithoutSwapped =>
      menuWithoutSwapped.values.fold(0, (sum, list) => sum + list.length);

  /// A meal left with no dish goes too, so no empty heading is saved.
  Map<String, List<Recipe>> _menuWithout(Set<String> ids) {
    if (ids.isEmpty) return menu;
    return {
      for (final MapEntry(:key, :value) in menu.entries)
        if (value.where((r) => !ids.contains(r.id)).toList() case final kept
            when kept.isNotEmpty)
          key: kept,
    };
  }

  // Modules
  late final MenuStateManager _stateManager;
  late final MenuGenerator _generator;
  late final MenuStorage _storage;
  late final MenuSocialManager _socialManager;
  late final MenuDraftManager _drafts;
  MenuLiveSession? _live;
  final MenuLiveSession Function(MenuMapSink onMenu)? _liveSessionFactory;
  final MenuGenerationRuns<_MenuScreen> _runs = MenuGenerationRuns();
  late final VoidCallback _onStateChanged;

  /// [draftStore] and [draftOwnerId] are seams for tests (BUT-2157).
  MenuViewModel({
    UnifiedRecipeService? recipeService,
    MenuService? menuService,
    AnalyticsService? analyticsService,
    WeeklyMenuDraftStore? draftStore,
    String? Function()? draftOwnerId,
    MenuLiveSession Function(MenuMapSink onMenu)? liveSessionFactory,
    Future<UserAllergenPreferences> Function()? householdAllergens,
    bool Function()? mealAllergenScopeOn,
  }) : _liveSessionFactory = liveSessionFactory,
       _readHouseholdAllergens = householdAllergens,
       _mealAllergenScopeOn = mealAllergenScopeOn,
       _recipeService =
           recipeService ?? ServiceLocator.get<UnifiedRecipeService>(),
       _menuService = menuService ?? ServiceLocator.get<MenuService>(),
       _analyticsService =
           analyticsService ?? ServiceLocator.get<AnalyticsService>() {
    // Initialize focused modules
    _stateManager = MenuStateManager();
    _generator =
        MenuGenerator(
            menuService: _menuService,
            recipeService: _recipeService,
            userService: ServiceLocator.get<OwnProfileReader>(),
            // BUT-1318: reuse the registered plan service to down-weight recipes
            // used in the last 1-2 weeks. tryGet keeps construction safe in tests
            // that don't register it (recent-use dedup is simply skipped then).
            weeklyMenuPlanService:
                ServiceLocator.tryGet<WeeklyMenuPlanService>(),
            // BUT-1317 (safety): personal weekly-menu generation must respect the
            // user's tracked allergens/dietary prefs by default, mirroring the group
            // flow. Filtering honors includeUnknownInMenu; the household toggle and
            // prompt-inline constraints still layer on top.
            filterByAllergens: true,
            filterByDietary: true,
          )
          ..includeHouseholdShared = true
          ..forOwnWeek = () => !isLiveMenu;
    _storage = MenuStorage();
    _drafts = MenuDraftManager(
      safePool: () async {
        await _generator.ensureRecipeServiceInitialized();
        return _generator.getAvailableRecipesAsync();
      },
      store: draftStore,
      ownerId: draftOwnerId,
    );
    _socialManager = MenuSocialManager(
      socialMenuOps: ServiceLocator.get<SocialMenuOperations>(),
    );

    // Forward state manager notifications
    _onStateChanged = () {
      if (!_isDisposed) notifyListeners();
    };
    _stateManager.addListener(_onStateChanged);

    // Listen to recipe service changes
    _recipeServiceSubscription = _recipeService.stateStream.listen(
      (_) => _onRecipesChanged(),
    );

    // Load all menus at startup
    _loadAllMenus();
  }

  // Getters
  Map<String, List<Recipe>> get menu => _stateManager.menu;
  bool get isGenerating => _planning || _stateManager.isGenerating;

  /// A suggestion of several steps is under way ([whilePlanning]).
  bool _planning = false;

  /// BUT-2548: [steps] as one wait on screen, also between its generations.
  /// [cancelGeneration] ends the wait at once.
  Future<T> whilePlanning<T>(Future<T> Function() steps) async {
    _setPlanning(true);
    try {
      return await steps();
    } finally {
      _setPlanning(false);
    }
  }

  void _setPlanning(bool planning) {
    if (_isDisposed || planning == _planning) return;
    _planning = planning;
    notifyListeners();
  }

  /// Whether a wish may ask for two weeks (BUT-2548).
  bool get readsWeeks => _menuService.readsWeeks ?? false;

  /// How [text] is read, both its weeks together; null while [readsWeeks] is
  /// off, or when it cannot be read as a wish for more than one.
  Future<ParsedMenuRequest?> readTwoWeekWish(String text) async {
    if (!readsWeeks || text.trim().isEmpty) return null;
    try {
      final parsed = await _menuService.parsePrompt(text.trim());
      return parsed == null || parsed.weeks < 2 ? null : parsed;
    } catch (e) {
      AppLogger.error('Could not read how many weeks were asked for', e);
      return null;
    }
  }

  // Error state is owned by _stateManager, NOT BaseViewModel's own _error store.
  // These getters (and clearError below) override the base to read _stateManager.
  // Consequence: the INHERITED setError/setLoading/reset write BaseViewModel's
  // inert _error/_isLoading, which nothing here reads — so route menu errors
  // through _stateManager.setError, never the inherited setError, and don't wrap
  // menu ops in executeAsync (its catch calls the inherited setError → a silent,
  // never-displayed error). Cross-cutting cleanup for the delegate-pattern VMs
  // tracked in BUT-1462.
  @override
  String? get error => _stateManager.error;
  @override
  bool get hasError => _stateManager.hasError;
  bool get hasMenu => _stateManager.hasMenu;
  String get lastPrompt => _stateManager.lastPrompt;
  List<SavedMenuInfo> get savedMenus => _stateManager.savedMenus;
  int get totalRecipeCount => _stateManager.totalRecipeCount;

  /// P5-U25: the generated menu has fewer dishes than the prompt asked for
  /// (n < requested), or null. A saved weekly rule's dish is not one of the n
  /// (BUT-2553). Read from the menu
  /// as it is now, so a re-rolled section that filled the gap clears it.
  MenuPartialOutcome? get partialOutcome {
    if (_requestedByMealType.isEmpty || !hasMenu) return null;
    final foundByType = <String, int>{};
    for (final entry in menu.entries) {
      final key = entry.key.toLowerCase();
      final asked = entry.value.where((r) => !_ruleDishIds.contains(r.id));
      foundByType[key] = (foundByType[key] ?? 0) + asked.length;
    }
    var requested = 0;
    var found = 0;
    final missing = <MenuMissingMeal>[];
    for (final entry in _requestedByMealType.entries) {
      final got = foundByType[entry.key] ?? 0;
      requested += entry.value;
      found += got < entry.value ? got : entry.value;
      if (got < entry.value) {
        missing.add(
          MenuMissingMeal(
            mealType: entry.key,
            found: got,
            requested: entry.value,
          ),
        );
      }
    }
    if (found >= requested) return null;
    return MenuPartialOutcome(
      found: found,
      requested: requested,
      missing: List.unmodifiable(missing),
      why: _whyFew,
    );
  }

  /// P5-U25: dishes asked for per meal type, read the same way generation
  /// read the prompt (MenuService.generateMenuFromParsedRequest: each day
  /// pin asks for one, each slot request for its count). Empty when the
  /// prompt cannot be parsed, so a failed parse never invents a gap.
  Future<Map<String, int>> _requestedCountsFor(String prompt) async {
    try {
      final parsed = await _menuService.parsePrompt(prompt, scope: _scope);
      if (parsed == null) return const {};
      final counts = <String, int>{};
      for (final pin in parsed.dayPins) {
        // A saved rule's dish is not one the prompt asked for; a rule with
        // nothing to pick has its own notice (BUT-2490).
        if (pin.fromRule) continue;
        final key = pin.mealType.toLowerCase();
        counts[key] = (counts[key] ?? 0) + 1;
      }
      for (final slot in parsed.slotRequests) {
        final key = slot.mealType.toLowerCase();
        counts[key] = (counts[key] ?? 0) + slot.totalCount;
      }
      counts.removeWhere((_, count) => count <= 0);
      return counts;
    } catch (e) {
      AppLogger.error('Could not read the requested dish count', e);
      return const {};
    }
  }

  /// Why the run that just ended came up short, for the one meal it was about.
  /// Several meals would need a sentence each, so they get none.
  Future<DishShortfall?> _whyFewFor(String prompt, Set<String> offered) async {
    try {
      final parsed = await _menuService.parsePrompt(prompt, scope: _scope);
      final meals = {
        for (final key in (await _requestedCountsFor(prompt)).keys)
          menuMealKey(key),
      };
      if (parsed == null || meals.length != 1) return null;
      final slot = mapMealTypeToSlot(meals.single);
      final wish = WeekWish([parsed]);
      final admits = _scope?.admits;
      return DishShortfall.count(
        hidden: _generator.lastPoolStats?.hiddenRecipes ?? const [],
        pool: _generator.lastPool,
        meal: meals.single,
        fitsWish: (r) =>
            (admits?.call(r) ?? true) && wish.joins(r, slot, asked: false),
        inWeekIds: _scope?.excludeRecipeIds ?? const {},
        offered: offered,
      );
    } catch (e) {
      AppLogger.warning('Why few dishes: not counted (${e.runtimeType})');
      return null;
    }
  }

  String? _pantryFocusPrompt;

  /// Whether a retry of [prompt] should stay pantry-first: only the prompt
  /// the last pantry-first generation was run for.
  bool pantryFocusFor(String prompt) =>
      _pantryFocusPrompt != null && prompt.trim() == _pantryFocusPrompt;

  /// The last pantry-first generation found nothing the pantry covers.
  bool get pantryFocusFoundNothing => _generator.lastPantryFocusFoundNothing;

  /// BUT-2490: the saved weekly rules the last generation found no recipe
  /// for, so the week menu can say which fixed day it skipped.
  List<RecurringDayRule> get unmatchedRules => _generator.lastUnmatchedRules;

  /// Those of [unmatchedRules] the week's diet is the reason for (BUT-2768).
  RulesLostToDiet? get rulesLostToDiet => _menuService.lastRulesLostToDiet;

  /// Soft wishes of the last generation that found no recipe (BUT-2523).
  int get unmetSoftWishCount => hasMenu ? _generator.lastUnmetSoftWishCount : 0;

  /// How far the suggestion on screen came toward the safe cards the wish
  /// asked for (BUT-2537), or null when it got there.
  WishTally? get wishTally => wishTallies.safe;

  /// The same for the cheap dishes the wish asked for (BUT-2495).
  WishTally? get cheapTally => wishTallies.cheap;

  WishTallies get wishTallies => wishTalliesWithout(const {});

  /// [wishTallies] of the suggestion without [recipeIds]: the dishes an
  /// evening of leftovers took the place of never came to the week
  /// (BUT-2540), so they neither meet the wish nor count toward it.
  WishTallies wishTalliesWithout(
    Set<String> recipeIds, {
    bool whenMet = false,
  }) {
    if (!hasMenu || isLiveMenu) return (safe: null, cheap: null);
    final dishes = [
      for (final dish in menu.values.expand((dishes) => dishes))
        if (!recipeIds.contains(dish.id)) dish,
    ];
    final signals = _generator.lastPickSignals;
    return (
      safe: WishTally.safeCards(dishes, signals, whenMet: whenMet),
      cheap: WishTally.cheap(dishes, signals, whenMet: whenMet),
    );
  }

  /// The fresh food [recipe] shares with another dish of the menu as it is
  /// now, so the reason goes when that dish is swapped out.
  SharedFood? sharedFoodOf(Recipe recipe) {
    final signals = _generator.lastPickSignals;
    if (signals == null || isLiveMenu) return null;
    return SharedFreshFoods.sharedBy(
      recipe,
      menu.values.expand((dishes) => dishes),
      signals.context.freshFoodsById,
    );
  }

  /// Whether the menu on screen came from a generation this session, so a
  /// dish can be explained.
  bool canExplainPick(Recipe recipe) =>
      !isLiveMenu &&
      _generator.lastPickSignals != null &&
      _generator.drawnRecipeIds.contains(recipe.id);

  /// Why [recipe] was suggested, from the signals of the last generation.
  /// Empty when nothing can be proven (a loaded menu, or pure chance).
  List<MenuPickReason> pickReasonsFor(Recipe recipe) {
    final signals = _generator.lastPickSignals;
    if (signals == null || isLiveMenu) return const [];
    return MenuPickReasons.forRecipe(recipe, signals);
  }

  /// P6-U01: the last generation matched nothing, or null.
  MenuNoMatchOutcome? get noMatchOutcome => hasMenu ? null : _noMatch;

  /// The requirements the prompt was read as, and the words it missed, for
  /// the no-match state.
  Future<({List<String> labels, List<String> missed})> _constraintLabelsFor(
    String prompt,
  ) async {
    const none = (labels: <String>[], missed: <String>[]);
    try {
      final parsed = await _menuService.parsePrompt(prompt);
      if (parsed == null) return none;
      return (
        labels: [
          for (final entry in parsed.trace.understood)
            if (entry.category != TraceCategory.count &&
                entry.category != TraceCategory.mealType &&
                entry.category != TraceCategory.day)
              traceEntryText(entry, AppLocale.current),
        ],
        missed: parsed.trace.notUnderstood,
      );
    } catch (e) {
      AppLogger.error('Could not read the requirements of the prompt', e);
      return none;
    }
  }

  /// The words in [prompt] that may name an allergy the app did not read
  /// (Malin 2026-12-04: stanna och fråga). The view asks about each one
  /// before [generateMenu] may run.
  ///
  /// A prompt that cannot be read at all asks nothing.
  Future<List<AllergyDoubt>> allergyDoubtsFor(String prompt) async {
    try {
      final parsed = await _menuService.parsePrompt(prompt.trim());
      return parsed?.trace.allergyDoubts ?? const [];
    } catch (e) {
      AppLogger.error('Could not read the prompt for allergy words', e);
      return const [];
    }
  }

  /// Tracked allergens the user explicitly attributed to themselves in
  /// [prompt] (`"inga nötter, jag är allergisk"`), so the view can offer to
  /// add them without ever saving automatically or saving someone else's.
  Future<Set<String>> selfAllergensFor(String prompt) async {
    try {
      return await _menuService.selfAllergensFor(prompt.trim());
    } catch (e) {
      AppLogger.error('Could not read self-attributed allergens', e);
      return const {};
    }
  }

  /// The misspelled words [prompt] was read with put right.
  Future<List<WishSlip>> wishSlipsFor(String prompt) async {
    try {
      final parsed = await _menuService.parsePrompt(prompt.trim());
      return parsed?.trace.slips ?? const [];
    } catch (e) {
      AppLogger.error('Could not read the prompt for misspelled words', e);
      return const [];
    }
  }

  bool get hasAvailableRecipes => _generator.hasAvailableRecipes;

  /// The pool a user may pick a recipe FROM (vote alternatives): filtered for
  /// the whole household including diner profiles, like generation and swap.
  Future<List<Recipe>> getAvailableRecipesAsync() =>
      _generator.getAvailableRecipesAsync();

  /// Whether the user has a household group configured.
  bool get hasHousehold {
    final service = ServiceLocator.tryGet<HouseholdService>();
    return service?.hasHousehold ?? false;
  }

  /// Whether menu generation uses the whole household's allergens (BUT-1465:
  /// now driven by the persisted per-user opt-out that the generator reads live
  /// from the profile — the settings toggle persists via UserService, so there
  /// is no in-memory setter here anymore).
  bool get useHouseholdAllergens => _generator.useHouseholdAllergens;

  /// Recipes hidden from the last generated pool by the family/household
  /// allergen+dietary filter (BUT-1464, PM condition 1 — a smaller menu must
  /// never look like a bug). 0 until a generation has run. A dish the menu
  /// took with a swap is on screen, so it is not counted (BUT-2488).
  int get hiddenByFamilyCount {
    final stats = _generator.lastPoolStats;
    if (stats == null) return 0;
    final shown = {
      for (final dishes in menu.values)
        for (final r in dishes)
          if (_dishSwaps.containsKey(r.id)) r.id,
    };
    return stats.hiddenByAllergenFilter -
        stats.hiddenRecipes.where((r) => shown.contains(r.id)).length;
  }

  /// BUT-1625: see [MenuGenerator.unplaceableIds].
  void setUnplaceableIdsSource(
    Future<Set<String>> Function(List<Recipe> pool)? source,
  ) => _generator.unplaceableIds = source;

  /// BUT-2362: what the whole household avoids, for marking listed dishes
  /// not everyone can eat. Null (tests, and any caller that wires none)
  /// marks nothing.
  final Future<UserAllergenPreferences> Function()? _readHouseholdAllergens;
  final bool Function()? _mealAllergenScopeOn;
  UserAllergenPreferences? _householdAllergens;
  bool _householdAllergensLoading = false;
  int _householdAllergensGeneration = 0;

  /// BUT-2362: whether the per-meal allergen choice applies, so the list can
  /// say that some dishes only suit meals when someone is away.
  bool get mealAllergenScopeOn =>
      !isLiveMenu && (_mealAllergenScopeOn?.call() ?? false);

  /// BUT-2362: whether someone in the household cannot eat [recipe]. Marks
  /// any menu shown here, generated, restored from a draft or loaded, since
  /// a dish kept for a meal when someone is away must not read as safe for
  /// everyone. Not a dish [choiceOn] says the choice for. False until the household's allergens have been read.
  bool isHouseholdUnsafe(Recipe recipe) {
    if (isLiveMenu) return false;
    final prefs = _householdAllergens;
    if (prefs == null) {
      _loadHouseholdAllergens();
      return false;
    }
    if (choiceOn(recipe) != null) return false;
    return MenuGenerator.filterByPrefs(
      [_asCooked(recipe)],
      prefs,
      allergens: true,
    ).isEmpty;
  }

  /// The choice that frees [recipe] for the household and the week's wish
  /// together, when the suggestion on screen took it because of one, for its
  /// row to write out. Null when no choice does both, so the row then names
  /// none that holds what a guest avoids. Judged on what the household avoids
  /// now, not when the menu was made. Null until that has been read.
  ChoiceFilterMatch? choiceOn(Recipe recipe) {
    final prefs = _householdAllergens;
    if (isLiveMenu || prefs == null) return null;
    final admitted = _choiceAdmitted;
    if (admitted == null || !admitted.recipeIds.contains(recipe.id)) {
      return null;
    }
    return MenuPoolPrefs.choiceOn(
      recipe,
      prefs.copyWith(
        trackedAllergens: {
          ...prefs.trackedAllergens,
          ...admitted.wishAllergens,
        },
      ),
    );
  }

  /// Whether [recipe] carries an allergen the household tracks that nobody has
  /// settled, however the dish got into the menu (generated, typed prompt,
  /// placed by hand). False until the household's allergens have been read.
  bool hasUncheckedTrackedAllergen(Recipe recipe) {
    if (isLiveMenu) return false;
    final prefs = _householdAllergens;
    if (prefs == null) return false;
    final cooked = _asCooked(recipe);
    return prefs.trackedAllergens.any(
      (allergen) =>
          AllergenVerdict.forAllergen(cooked, allergen).effective ==
          TriState.unknown,
    );
  }

  void _loadHouseholdAllergens() {
    final read = _readHouseholdAllergens;
    if (read == null || _householdAllergensLoading) return;
    // Stays set after a failed read, so cards built while the read fails do
    // not read again; the next generation starts a fresh read.
    _householdAllergensLoading = true;
    final generation = _householdAllergensGeneration;
    unawaited(() async {
      try {
        final prefs = await read();
        if (_isDisposed || generation != _householdAllergensGeneration) return;
        _householdAllergens = prefs;
        _householdAllergensLoading = false;
        notifyListeners();
      } catch (e) {
        AppLogger.warning('Household allergens unreadable (${e.runtimeType})');
      }
    }());
  }

  /// BUT-2362: see [MenuGenerator.mealScopedIds].
  void setMealScopedIdsSource(
    Future<Set<String>> Function(List<Recipe> removed)? source,
  ) => _generator.mealScopedIds = source;

  /// Whose preferences hid those recipes — the hint says "familjens
  /// allergier" only when a household/present union actually filtered; a
  /// solo user's own filter gets neutral wording (BUT-1464 review M2).
  MenuPrefSource get hiddenPrefSource =>
      _generator.lastPoolStats?.prefSource ?? MenuPrefSource.singleUser;

  /// Whether [recipeId] stayed in the last pool despite an UNKNOWN effective
  /// status for a tracked allergen (the `includeUnknownInMenu` soft path) —
  /// the menu card shows an "allergener okända" chip for these.
  bool isUnknownSoft(String recipeId) =>
      _generator.lastPoolStats?.unknownSoftRecipeIds.contains(recipeId) ??
      false;

  /// Whether the menu on screen was made without knowing which dishes the
  /// last two weeks used, so the same dish may appear again. A shared live
  /// menu was not made by this session's generator.
  bool get recencyReadFailed => !isLiveMenu && _generator.lastRecencyReadFailed;

  // BUT-1820: the pool stats must describe the menu on screen. A loaded menu
  // was never filtered by this session's pool, so a stale roster-incomplete
  // source would put the warning over a friend's menu.
  void _forgetPoolStats() {
    _generator.lastPoolStats = null;
    _generator.lastRecencyReadFailed = false;
    _generator.lastPickSignals = null;
    _generator.drawnRecipeIds.clear();
    _generator.lastUnmetSoftWishCount = 0;
    _scope = null;
    _choiceAdmitted = null;
    _dishSwaps = const {};
    _generator.lastDishWishes = DishWishPlacementResult.none;
  }

  /// A prompt with an allergy word the parser could not read is not used
  /// until the user has answered for it: each such phrase must be in
  /// [answeredDoubts], or the call ends [MenuGenerationEnd.needsAllergyAnswer]
  /// without touching the screen.
  ///
  /// [admission] reads what the week it is for can save on a dish
  /// (see [MenuGenerator.generateMenuFromPrompt]).
  ///
  /// [reads] is given by a run over two weeks (BUT-2548), which does not wait
  /// for the statistics either.
  Future<MenuGenerationEnd> generateMenu(
    String prompt, {
    bool pantryFocus = false,
    Set<String> answeredDoubts = const {},
    MenuWeekScope? scope,
    Future<WeekAdmission?> Function()? admission,
    MenuRunReads? reads,
  }) async {
    Future<void> log(Future<void> event) async {
      if (reads == null) return event;
      unawaited(
        event.catchError(
          (Object e) => AppLogger.warning('Menu event lost: ${e.runtimeType}'),
        ),
      );
    }

    _leaveLiveMenu();
    // BUT-2362: someone's allergens may have changed since the last read.
    _householdAllergens = null;
    _householdAllergensLoading = false;
    _householdAllergensGeneration++;
    if (!_stateManager.validatePrompt(prompt)) {
      _stateManager.setError(AppLocale.current.errorEnterMenuDescription);
      return MenuGenerationEnd.rejected;
    }

    final run = _runs.start(_screenNow());
    _stateManager.setGenerating(true);

    try {
      final doubts = await run.guard(allergyDoubtsFor(prompt));
      if (doubts.any((d) => !answeredDoubts.contains(d.phrase))) {
        return MenuGenerationEnd.needsAllergyAnswer;
      }
      _stateManager.setLastPrompt(prompt.trim());
      _scope = scope;
      _pantryFocusPrompt = pantryFocus ? prompt.trim() : null;
      _requestedByMealType = const {};
      _ruleDishIds = const {};
      _noMatch = null;
      _whyFew = null;

      await log(
        _analyticsService.logMenuGenerationStarted(
          promptLength: prompt.trim().length,
        ),
      );
      if (!run.isCurrent) return MenuGenerationEnd.cancelled;

      final startTime = clock.now();
      final weekTakes = admission == null ? null : await run.guard(admission());
      final generatedMenu = await run.guard(
        _generator.generateMenuFromPrompt(
          prompt.trim(),
          isCancelled: run.isCancelled,
          pantryFocus: pantryFocus,
          scope: scope,
          admission: weekTakes,
          reads: reads,
        ),
      );
      if (generatedMenu.values.every((dishes) => dishes.isEmpty)) {
        // P6-U01: nothing matched. Its own outcome, never an error, and the
        // earlier suggestion gives way to it like any new generation.
        _noMatch = await run.guard(_noMatchFor(prompt.trim()));
        _choiceAdmitted = null;
        _dishSwaps = const {};
        _stateManager.setMenu(const {});
        _stateManager.clearErrorAfterSuccess();
        _drafts.stopTracking();
        await _analyticsService.logMenuGenerationFailed(
          errorCode: 'menu_generation_no_match',
          errorMessage: 'menu_generation_no_match',
        );
        return _endOf(run);
      }
      _requestedByMealType = await run.guard(
        _requestedCountsFor(prompt.trim()),
      );
      _ruleDishIds = _generator.lastRuleDishIds;
      final offered = {
        for (final dishes in generatedMenu.values)
          for (final r in dishes) r.id,
      };
      if (offered.difference(_ruleDishIds).length <
          _requestedByMealType.values.sum) {
        _whyFew = await run.guard(_whyFewFor(prompt.trim(), offered));
      }
      _choiceAdmitted = _generator.lastChoiceAdmitted;
      _dishSwaps = _generator.lastDishSwaps;
      _stateManager.setMenu(generatedMenu);
      _stateManager.clearErrorAfterSuccess();

      final generationTime = clock.now().difference(startTime).inMilliseconds;
      await log(
        _analyticsService.logMenuGenerated(
          recipeCount: totalRecipeCount,
          method: 'ai_prompt',
        ),
      );

      if (generationTime > 10000) {
        await log(
          _analyticsService.logSlowOperation(
            operationName: 'menu_generation',
            durationMs: generationTime,
            thresholdMs: 10000,
          ),
        );
      }
      // The awaits above leave the cancel button on screen. A cancel that
      // landed there has already put the earlier suggestion back, and that
      // suggestion must neither be recorded as this run's draft nor placed.
      if (!run.isCurrent) return MenuGenerationEnd.cancelled;
      unawaited(
        _drafts.record(
          prompt: lastPrompt,
          menu: menuWithoutChoiceAdmitted,
          requestedByMealType: _requestedByMealType,
        ),
      );
      return MenuGenerationEnd.completed;
    } on MenuGenerationCancelled {
      return MenuGenerationEnd.cancelled;
    } on MenuNoRecipesException catch (e) {
      // P6-U01: an empty library keeps its own message. The sanitizer below
      // would turn it into "Ett fel uppstod".
      _stateManager.setError(e.toString());
      await _analyticsService.logMenuGenerationFailed(
        errorCode: 'menu_generation_no_recipes',
        errorMessage: 'menu_generation_no_recipes',
      );
      return MenuGenerationEnd.completed;
    } catch (e) {
      _stateManager.handleOperationError(
        AppLocale.current.errorImportFailed,
        e,
      );

      // Track menu generation failure — log generic code, not full exception
      await _analyticsService.logMenuGenerationFailed(
        errorCode: 'menu_generation_error',
        errorMessage: 'menu_generation_failed',
      );
      return MenuGenerationEnd.completed;
    } finally {
      // A cancelled or superseded run leaves the busy state to whoever owns
      // the screen now.
      if (_runs.finish(run) && !_isDisposed) {
        _stateManager.setGenerating(false);
      }
    }
  }

  /// BUT-2157: "Avbryt planeringen". Returns at once: steps not yet started
  /// never start, a read already in flight is dropped when it lands, and the
  /// screen goes back to what it showed before the run (the earlier
  /// suggestion, its prompt and outcome). Nothing is written.
  void cancelGeneration() {
    if (_isDisposed) return;
    _setPlanning(false);
    final before = _runs.cancel();
    if (before == null) return;
    _show(before);
    _stateManager.setGenerating(false);
    unawaited(
      _analyticsService
          .logEvent(name: AnalyticsEvents.menuGenerationCancelled)
          .catchError((Object _) {}),
    );
  }

  MenuGenerationEnd _endOf(MenuGenerationRun<_MenuScreen> run) =>
      run.isCurrent ? MenuGenerationEnd.completed : MenuGenerationEnd.cancelled;

  _MenuScreen _screenNow() => (
    menu: {for (final e in menu.entries) e.key: List<Recipe>.of(e.value)},
    prompt: lastPrompt,
    error: error,
    requested: _requestedByMealType,
    ruleDishIds: _ruleDishIds,
    noMatch: _noMatch,
    whyFew: _whyFew,
    poolStats: _generator.lastPoolStats,
    recencyReadFailed: _generator.lastRecencyReadFailed,
    scope: _scope,
    choiceAdmitted: _choiceAdmitted,
    dishSwaps: _dishSwaps,
    dishWishes: _generator.lastDishWishes,
    pickSignals: _generator.lastPickSignals,
    drawnIds: {..._generator.drawnRecipeIds},
    unmetSoftWishes: _generator.lastUnmetSoftWishCount,
  );

  /// Remembers the suggestion on screen, as a run does for its cancel; the
  /// answer puts it back.
  void Function() keepScreen() {
    final kept = _screenNow();
    return () {
      if (!_isDisposed) _show(kept);
    };
  }

  void _show(_MenuScreen before) {
    _requestedByMealType = before.requested;
    _ruleDishIds = before.ruleDishIds;
    _noMatch = before.noMatch;
    _whyFew = before.whyFew;
    _scope = before.scope;
    _choiceAdmitted = before.choiceAdmitted;
    _dishSwaps = before.dishSwaps;
    _generator.lastPoolStats = before.poolStats;
    _generator.lastRecencyReadFailed = before.recencyReadFailed;
    _generator.lastDishWishes = before.dishWishes;
    _generator.lastPickSignals = before.pickSignals;
    _generator.lastUnmetSoftWishCount = before.unmetSoftWishes;
    _generator.drawnRecipeIds
      ..clear()
      ..addAll(before.drawnIds);
    _stateManager.loadMenuFromData(
      menu: before.menu,
      lastPrompt: before.prompt,
    );
    if (before.error != null) _stateManager.setError(before.error);
  }

  /// BUT-2157: the kept draft found by [checkForDraft], until it is restored
  /// or discarded. A resume prompt binds here.
  WeeklyMenuDraft? get pendingDraft => _drafts.pending;

  /// Looks for a kept draft. Ignored once the screen holds a menu or a run.
  Future<void> checkForDraft() async {
    final draft = await _drafts.check();
    if (_isDisposed || draft == null) return;
    if (hasMenu || isGenerating) {
      _drafts.takePending();
      return;
    }
    notifyListeners();
  }

  /// Puts [pendingDraft] back on screen through the allergen-safe pool.
  /// Returns how many dishes were dropped, or null when nothing was
  /// restored.
  Future<int?> restoreDraft() async {
    _leaveLiveMenu();
    final restored = await _drafts.restore();
    if (_isDisposed || restored == null) return null;
    _ruleDishIds = const {};
    _requestedByMealType = restored.menu.isEmpty
        ? const {}
        : restored.requestedByMealType;
    _noMatch = null;
    _whyFew = null;
    _scope = null;
    _choiceAdmitted = null;
    _dishSwaps = const {};
    _generator.lastDishWishes = DishWishPlacementResult.none;
    _stateManager.loadMenuFromData(
      menu: restored.menu,
      lastPrompt: restored.prompt,
    );
    return restored.dropped;
  }

  /// Hides [pendingDraft] for a discard with undo; [undoDiscardDraft] offers
  /// it again, [discardDraft] deletes it once the undo window has closed.
  WeeklyMenuDraft? hideDraft() {
    final draft = _drafts.takePending();
    if (draft != null) notifyListeners();
    return draft;
  }

  void undoDiscardDraft(WeeklyMenuDraft draft) {
    if (_isDisposed) return;
    _drafts.offerAgain(draft);
    notifyListeners();
  }

  Future<void> discardDraft(WeeklyMenuDraft draft) =>
      _drafts.discard(only: draft);

  /// The suggestion reached the week or a saved menu, so it is no longer a
  /// draft.
  Future<void> markDraftSaved() => _drafts.markSaved();

  // A draft is personal and must not capture a shared menu.
  Future<void> _recordDraftEdit() => isLiveMenu
      ? Future<void>.value()
      : _drafts.recordEdit(
          prompt: lastPrompt,
          menu: menuWithoutChoiceAdmitted,
          requestedByMealType: _requestedByMealType,
        );

  Future<MenuNoMatchOutcome> _noMatchFor(String prompt) async {
    final constraints = await _constraintLabelsFor(prompt);
    return MenuNoMatchOutcome(
      poolSize: _generator.lastPoolSize,
      constraints: List.unmodifiable(constraints.labels),
      missed: List.unmodifiable(constraints.missed),
      why: await _whyFewFor(prompt, const {}),
    );
  }

  /// Re-rolls one section using the original prompt constraints.
  ///
  /// When nothing matched, the dishes that still pass the allergy filter stay
  /// and the answer is how many were taken off (BUT-2553). Null otherwise.
  Future<int?> regenerateSection(String section) async {
    if (!hasMenu || !canEditMenu) return null;

    final run = _runs.start(_screenNow());
    _stateManager.setGenerating(true);

    try {
      final newRecipes = await run.guard(
        _generator.regenerateMenuSection(
          section,
          menu,
          originalPrompt: _stateManager.lastPrompt.isNotEmpty
              ? _stateManager.lastPrompt
              : null,
          isCancelled: run.isCancelled,
          applyRecurringRules: !isLiveMenu,
          keptFollowWish: !isLiveMenu,
          scope: _scope,
        ),
      );

      if (newRecipes != null) {
        if (isLiveMenu) {
          await _live!.writeSection(section, newRecipes);
        } else {
          _ruleDishIds = {..._ruleDishIds, ..._generator.lastRuleDishIds};
          _stateManager.updateMenuSection(section, newRecipes);
        }
        // Counted against the dishes the section had before.
        _whyFew = null;
        _stateManager.clearErrorAfterSuccess();
        unawaited(_recordDraftEdit());
        return null;
      }
      final kept = _generator.lastRerollKept;
      final dropped = (menu[section]?.length ?? 0) - kept.length;
      if (dropped > 0) {
        _whyFew = null;
        if (isLiveMenu) {
          await _live!.writeSection(section, kept);
        } else {
          final emptied = kept.isEmpty && menu.length == 1;
          final noMatch = emptied
              ? await run.guard(_noMatchFor(lastPrompt))
              : null;
          _stateManager.keepInSection(section, kept);
          _noMatch = noMatch;
          if (emptied) {
            _drafts.stopTracking();
          } else {
            unawaited(_recordDraftEdit());
          }
        }
      }
      _stateManager.clearErrorAfterSuccess();
      return dropped;
    } on MenuGenerationCancelled {
      return null;
    } catch (e) {
      _stateManager.handleOperationError(
        AppLocale.current.errorCouldNotUpdate(section),
        e,
      );
      return null;
    } finally {
      if (_runs.finish(run) && !_isDisposed) {
        _stateManager.setGenerating(false);
      }
    }
  }

  /// Swaps a recipe with the best-scoring alternative. When none is found,
  /// [SwapResult.recipe] is null and [SwapResult.exhaustedMessage] is set.
  Future<SwapResult> swapRecipe(Recipe recipe, String category) async {
    if (!hasMenu || !canEditMenu) {
      return SwapResult(
        recipe: null,
        alternativesRemaining: 0,
        exhaustedMessage: AppLocale.current.errorNoMoreRecipesForSwap,
      );
    }

    final result = await _generator.swapSingleRecipe(
      recipe,
      category,
      menu,
      scope: _scope,
      prompt: lastPrompt,
    );
    if (result.recipe == null) {
      _stateManager.setError(
        result.exhaustedMessage ?? AppLocale.current.errorNoMoreRecipesForSwap,
      );
      return result;
    }

    // Update the menu with the swapped recipe
    final updatedRecipes = List<Recipe>.from(menu[category] ?? []);
    final index = updatedRecipes.indexWhere((r) => r.id == recipe.id);
    if (index != -1) {
      final before = menu[category];
      updatedRecipes[index] = result.recipe!;
      _stateManager.updateMenuSection(category, updatedRecipes);
      unawaited(_recordDraftEdit());
      if (isLiveMenu) {
        try {
          await _live!.replaceRecipe(category, index, result.recipe!);
        } catch (e) {
          // A snapshot that arrived meanwhile has replaced the list, and must stay.
          if (before != null && identical(menu[category], updatedRecipes)) {
            _stateManager.updateMenuSection(category, before);
          }
          _stateManager.handleOperationError(
            AppLocale.current.errorCouldNotUpdate(category),
            e,
          );
        }
      }
    }

    return result;
  }

  /// BUT-1241: parsed constraint trace for the last generation prompt, used
  /// to thread day pins ("tacofredag") and the extraction-chip strip into
  /// the calendar distribution. Re-parses on demand — the parser is
  /// deterministic and lexicon-cached, so this costs no LLM call and stays
  /// consistent with what generation saw.
  Future<ParsedMenuRequest?> parsedRequestForLastPrompt() async {
    final prompt = lastPrompt;
    if (prompt.isEmpty) return null;
    try {
      return await _menuService.parsePrompt(prompt, scope: _scope);
    } catch (e) {
      AppLogger.error('Could not re-parse menu prompt', e);
      return null;
    }
  }

  void clearMenu() {
    _leaveLiveMenu();
    _requestedByMealType = const {};
    _noMatch = null;
    _forgetPoolStats();
    _stateManager.clearMenu();
    unawaited(_drafts.discard());
  }

  @override
  void clearError() {
    // dispose() disposes _stateManager; a call after it would throw.
    if (isDisposed) return;

    _stateManager.clearError();
  }

  /// Loads menu content from a SharedMenu for viewing/editing.
  void loadFromSharedMenu(SharedMenu sharedMenu) {
    _leaveLiveMenu();
    _requestedByMealType = const {};
    _forgetPoolStats();
    _drafts.stopTracking();
    _stateManager.setMenu(sharedMenu.menuSnapshot);
    AppLogger.info('Loaded shared menu: ${sharedMenu.menuTitle}');
  }

  bool get isLiveMenu => _live?.isLive ?? false;
  String? get liveMenuId => _live?.resourceId;
  MenuVotingViewModel? get votingViewModel => _live?.voting;

  /// Not live: the user's own menu, always editable. Live: the viewer's role.
  bool get canEditMenu => !isLiveMenu || _live!.canEdit;

  Future<void> startLiveMenu(String resourceId) async {
    _requestedByMealType = const {};
    _forgetPoolStats();
    _drafts.stopTracking();
    _live ??= (_liveSessionFactory ?? (sink) => MenuLiveSession(onMenu: sink))(
      (menu) {
        if (!_isDisposed) _stateManager.setMenu(menu);
      },
    );
    await _live!.start(resourceId);
  }

  // Putting another menu on screen ends the live session first, so its edits
  // are never written into the shared menu.
  void _leaveLiveMenu() {
    if (isLiveMenu) unawaited(_live!.stop());
  }

  /// Saves menu with comprehensive metadata and optional social sharing coordination.
  /// [menuName] Display name for saved menu identification
  /// [comment] User comment describing menu characteristics
  /// [shareWithFriends] Whether to share menu with selected friends
  /// [selectedFriendIds] List of friend user IDs for sharing
  /// [shareMessage] Optional custom message for social sharing
  /// [weekEntries] Where the shared dishes sit in the sender's week
  /// Returns true if save operation succeeds, false if validation fails or save errors occur.
  /// Performs complete menu save flow including validation, local storage, social sharing coordination,
  /// and saved menus list refresh for comprehensive menu persistence management.
  /// **Save Process:**
  /// - Menu and name validation with Swedish localized feedback
  /// - Local menu storage with metadata and recipe content
  /// - Optional social sharing with friend coordination
  /// - Saved menus list refresh for UI synchronization
  /// **Usage Example:**
  /// ```dart
  /// final saved = await menuViewModel.saveMenuWithNameAndComment(
  ///   'Familjevänlig Veckomeny',
  ///   'Näringsrik meny som barnen älskar',
  ///   shareWithFriends: true,
  ///   selectedFriendIds: ['friend1', 'friend2'],
  ///   shareMessage: 'Perfekt meny för familjer!',
  /// );
  /// ```
  Future<bool> saveMenuWithNameAndComment(
    String menuName,
    String comment, {
    bool shareWithFriends = false,
    List<String>? selectedFriendIds,
    String? shareMessage,
    List<WeekTemplateEntry> weekEntries = const [],
  }) async {
    final l = AppLocale.current;
    // Another adult's household-shared recipe stays in the household week, and
    // one the person is only invited to is not theirs to pass on, and one taken
    // with a swap would lose it; a saved or shared menu leaves them out, and
    // the heading of a meal that held nothing else.
    final ownMenu = SharedHouseholdPool.withoutShared(
      OwnWeekLibrary.withoutInvited(menuWithoutSwapped),
    )..removeWhere((_, dishes) => dishes.isEmpty);
    if (!_stateManager.validateMenuForSaving() || ownMenu.isEmpty) {
      _stateManager.setError(l.errorNoMenuToSave);
      return false;
    }

    if (!_storage.validateMenuName(menuName)) {
      _stateManager.setError(l.errorEnterMenuName);
      return false;
    }

    try {
      // Save to Firestore
      final menuId = await _storage.saveMenu(
        menuName: menuName,
        comment: comment,
        menu: ownMenu,
        lastPrompt: lastPrompt,
        totalRecipeCount: countWithoutSwapped,
      );

      // Track menu saved analytics
      await _analyticsService.logMenuSaved(
        menuId: menuId,
        recipeCount: totalRecipeCount,
        isShared: shareWithFriends && (selectedFriendIds?.isNotEmpty ?? false),
      );

      // First-meal-plan milestone fires at most once per user (BUT-576).
      final userService = ServiceLocator.tryGet<OwnProfileReader>();
      await _analyticsService.menu.logFirstMealPlanIfMilestone(
        userId: userService?.currentUserId,
        recipeCountInPlan: totalRecipeCount,
        joinedAt: userService?.currentUserProfile?.joinedAt,
      );

      // Handle social sharing if requested
      if (shareWithFriends &&
          selectedFriendIds != null &&
          selectedFriendIds.isNotEmpty) {
        try {
          final shareSuccess = await _socialManager.shareMenuWithFriends(
            menu: ownMenu,
            friendUserIds: selectedFriendIds,
            menuName: menuName,
            shareMessage: shareMessage,
            originalMenuId: menuId,
            weekEntries: weekEntries,
          );

          if (shareSuccess) {
            // Track menu shared analytics
            await _analyticsService.logMenuShared(
              menuId: menuId,
              recipientCount: selectedFriendIds.length,
              shareMethod: 'social',
            );
          } else {
            _stateManager.setError(AppLocale.current.errorSomeSharesFailed);
          }
        } catch (e) {
          _stateManager.setError(AppLocale.current.errorSomeSharesFailed);
        }
      }

      await markDraftSaved();

      // Refresh saved menus list
      await _loadAllMenus();
      return true;
    } catch (e) {
      _stateManager.handleOperationError(
        AppLocale.current.errorCouldNotSaveRecipe,
        e,
      );
      return false;
    }
  }

  /// Loads saved menu with comprehensive source detection and state coordination.
  /// [menuKey] Unique identifier for saved menu retrieval
  /// Returns true if menu loads successfully, false if menu not found or load errors occur.
  /// Performs intelligent menu loading attempting local storage first, then imported menus,
  /// with automatic state management and error handling for seamless menu retrieval.
  /// **Load Process:**
  /// - Local storage menu retrieval attempt
  /// - Imported menu fallback for social menu access
  /// - Menu state coordination with recipe and prompt data
  /// - Error handling with Swedish localized feedback
  /// **Usage Example:**
  /// ```dart
  /// final loaded = await menuViewModel.loadSavedMenu('menu_key_123');
  /// if (loaded) {
  ///   // Menu loaded successfully, update UI
  /// } else {
  ///   // Handle load failure
  /// }
  /// ```
  Future<bool> loadSavedMenu(String menuKey) async {
    _leaveLiveMenu();
    try {
      // Try loading from local storage first
      final localMenuData = await _storage.loadMenuByKey(menuKey);
      if (localMenuData != null) {
        _requestedByMealType = const {};
        _forgetPoolStats();
        _drafts.stopTracking();
        _stateManager.loadMenuFromData(
          menu: localMenuData.menu,
          lastPrompt: localMenuData.lastPrompt,
        );
        return true;
      }

      // Try loading from imported menus
      final importedMenuData = await _socialManager.loadImportedMenuData(
        menuKey,
      );
      if (importedMenuData != null) {
        _requestedByMealType = const {};
        _forgetPoolStats();
        _drafts.stopTracking();
        _stateManager.loadMenuFromData(
          menu: importedMenuData.menu,
          lastPrompt: importedMenuData.lastPrompt,
        );
        return true;
      }

      _stateManager.setError(AppLocale.current.errorMenuNotFound);
      return false;
    } catch (e) {
      _stateManager.handleOperationError(
        AppLocale.current.errorCouldNotLoad('meny'),
        e,
      );
      return false;
    }
  }

  /// Saved menu id -> who the menu was shared with, for the saved-menus sheet.
  Future<Map<String, Set<String>>> getOwnMenuShares() =>
      _socialManager.getOwnMenuShares();

  Future<List<UserProfile>> getShareRecipientProfiles(List<String> ids) =>
      _socialManager.getShareRecipientProfiles(ids);

  /// Deletes saved menu with automatic list refresh and comprehensive error handling.
  /// [menuKey] Unique identifier for menu deletion
  /// Returns true if deletion succeeds, false if operation fails.
  /// Performs menu deletion through MenuStorage with automatic saved menus list refresh
  /// for immediate UI synchronization and comprehensive error handling.
  /// **Usage Example:**
  /// ```dart
  /// final deleted = await menuViewModel.deleteSavedMenu('menu_key_123');
  /// ```
  Future<bool> deleteSavedMenu(String menuKey) async {
    try {
      final success = await _storage.deleteMenuByKey(menuKey);
      if (success) {
        await _loadAllMenus();
      }
      return success;
    } catch (e) {
      _stateManager.handleOperationError(
        AppLocale.current.errorCouldNotDelete('meny'),
        e,
      );
      return false;
    }
  }

  /// Marks menu as modified for change tracking and version management.
  /// [menuKey] Unique identifier for menu modification marking
  /// Returns true if marking succeeds, false if operation fails.
  /// Delegates to MenuStorage for modification tracking enabling
  /// menu version management and change detection capabilities.
  Future<bool> markMenuAsModified(String menuKey) async {
    try {
      return await _storage.markMenuAsModified(menuKey);
    } catch (e) {
      _stateManager.handleOperationError(
        AppLocale.current.errorCouldNotUpdate('meny'),
        e,
      );
      return false;
    }
  }

  /// Retrieves available shared menus from social network with comprehensive error handling.
  /// Returns list of shared menu metadata for social menu discovery and import functionality.
  /// Delegates to MenuSocialManager for social menu retrieval with automatic error handling
  /// and empty list fallback for robust social feature integration.
  /// **Usage Example:**
  /// ```dart
  /// final sharedMenus = await menuViewModel.getAvailableSharedMenus();
  /// for (final menuData in sharedMenus) {
  ///   // Display shared menu information
  /// }
  /// ```
  Future<List<Map<String, dynamic>>> getAvailableSharedMenus() async {
    try {
      return await _socialManager.getAvailableSharedMenus();
    } catch (e) {
      _stateManager.handleOperationError(
        AppLocale.current.errorCouldNotLoad('delade menyer'),
        e,
      );
      return <Map<String, dynamic>>[];
    }
  }

  /// Imports shared menu with automatic list refresh and comprehensive state management.
  /// [sharedMenuId] Unique identifier for shared menu import
  /// Returns true if import succeeds, false if operation fails.
  /// Performs shared menu import through MenuSocialManager with automatic saved menus refresh
  /// for immediate UI synchronization and comprehensive error handling with Swedish feedback.
  /// **Usage Example:**
  /// ```dart
  /// final imported = await menuViewModel.importSharedMenu('shared_menu_123');
  /// if (imported) {
  ///   // Menu imported successfully, update UI
  /// }
  /// ```
  Future<bool> importSharedMenu(String sharedMenuId) async {
    try {
      final success = await _socialManager.importSharedMenu(sharedMenuId);
      if (success) {
        await _loadAllMenus();
      }
      return success;
    } catch (e) {
      _stateManager.handleOperationError(
        AppLocale.current.errorCouldNotImportRecipes,
        e,
      );
      return false;
    }
  }

  /// Marks shared menu as viewed for social engagement tracking and notification management.
  /// [sharedMenuId] Unique identifier for shared menu view tracking
  /// Delegates to MenuSocialManager for view tracking enabling social engagement metrics
  /// and notification management for shared menu interactions.
  Future<void> markSharedMenuAsViewed(String sharedMenuId) async {
    await _socialManager.markSharedMenuAsViewed(sharedMenuId);
  }

  /// Retrieves comprehensive sharing statistics for social engagement insights.
  /// Returns sharing statistics data for social engagement analysis and user insights.
  /// Delegates to MenuSocialManager for comprehensive sharing metrics including
  /// share counts, view statistics, and engagement data for social feature optimization.
  Future<Map<String, dynamic>> getSharingStats() async {
    return await _socialManager.getSharingStats();
  }

  /// Refreshes saved menus list for UI synchronization and data consistency.
  /// Reloads complete saved menus list including local and imported menus
  /// with sorting and organization for UI display and menu management operations.
  Future<void> refreshSavedMenus() async {
    await _loadAllMenus(rethrowErrors: true);
  }

  /// Handles reactive updates from recipe service changes with automatic UI synchronization.
  /// Provides seamless state synchronization between UnifiedRecipeService and ViewModel ensuring
  /// all recipe availability changes are immediately reflected in menu generation capabilities
  /// for consistent user experience and real-time recipe status updates.
  void _onRecipesChanged() {
    if (_isDisposed) return;
    notifyListeners();
  }

  /// Loads all saved menus with comprehensive organization and intelligent sorting.
  /// Performs complete menu loading from both local storage and social imports
  /// with intelligent sorting prioritizing user-owned menus and chronological organization.
  /// Includes comprehensive error handling and success logging for menu management operations.
  /// **Loading Process:**
  /// - Local menus retrieval from MenuStorage
  /// - Imported menus retrieval from MenuSocialManager
  /// - Intelligent sorting with ownership priority and date organization
  /// - State management update with organized menu list
  Future<void> _loadAllMenus({bool rethrowErrors = false}) async {
    try {
      final localMenus = await _storage.loadUserMenus(
        rethrowErrors: rethrowErrors,
      );
      final importedMenus = await _socialManager.loadImportedMenus(
        rethrowErrors: rethrowErrors,
      );

      // Combine and sort menus
      final allMenus = <SavedMenuInfo>[...localMenus, ...importedMenus];
      allMenus.sort((a, b) {
        // Own menus first
        if (a.isOwned && !b.isOwned) return -1;
        if (!a.isOwned && b.isOwned) return 1;

        // Within same type, sort by date (newest first)
        return b.savedDate.compareTo(a.savedDate);
      });

      _stateManager.setSavedMenus(allMenus);

      AppLogger.success(
        '✅ Alla menyer laddade: ${localMenus.length} lokala, ${importedMenus.length} importerade',
      );
    } catch (e) {
      AppLogger.error('❌ Fel vid laddning av menyer: $e');
      if (rethrowErrors) rethrow;
    }
  }

  /// Performs comprehensive ViewModel disposal with module cleanup and memory management.
  /// Disposes all focused modules, removes service listeners, and performs complete resource cleanup
  /// to prevent memory leaks and ensure proper ViewModel lifecycle management
  /// in dynamic menu management scenarios with ViewModel creation and disposal.
  @override
  void dispose() {
    _isDisposed = true;
    _runs.cancel();
    _live?.dispose();
    _stateManager.removeListener(_onStateChanged);
    _stateManager.dispose();
    _recipeServiceSubscription?.cancel();
    super.dispose();
  }
}
