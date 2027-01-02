import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/novelty_wish.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/thrift_wish.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/menu/dish_familiarity.dart';
import 'package:butlery/services/menu/menu_scoring.dart';
import 'package:butlery/services/menu/recurring_rule_pins.dart';
import 'package:butlery/services/menu/shared_fresh_foods.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/hem/hem_pantry_read.dart';
import 'package:butlery/viewmodels/menu/menu_generation_run.dart';
import 'package:butlery/viewmodels/menu/menu_quality_analyzer.dart';
import 'package:butlery/viewmodels/menu/menu_run_reads.dart';
import 'package:butlery/services/menu/menu_pick_reasons.dart';
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_models.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_reader.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_prefs.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_scoring_reads.dart';
import 'package:butlery/viewmodels/menu/menu_generator/recent_plan_reader.dart';
import 'package:butlery/viewmodels/menu/menu_generator/section_recheck.dart';
import 'package:butlery/viewmodels/menu/menu_generator/recipe_swap.dart';
import 'package:butlery/viewmodels/menu/menu_generator/section_reroll.dart';
import 'package:butlery/viewmodels/menu/menu_generator/swap_pool.dart';

export 'package:butlery/viewmodels/menu/menu_generator/menu_pool_models.dart';

/// Generates and re-rolls a menu from the allergen-safe pool.
class MenuGenerator extends MenuPoolReader {
  final MenuService _menuService;

  /// Whether to use smart swap (cuisine/category/season scoring) vs random.
  bool useSmartSwap;

  /// Hushållet del 6b: the dish wishes the last generation placed.
  DishWishPlacementResult lastDishWishes = DishWishPlacementResult.none;

  /// Optional source of recent weekly plans for cross-week dedup (BUT-1318).
  /// When null (e.g. group flow, tests without the service registered) the
  /// recent-use down-weighting is simply skipped — no Firestore read happens
  /// and generation behaves exactly as before.
  final WeeklyMenuPlanService? _weeklyMenuPlanService;

  MenuGenerator({
    required MenuService menuService,
    required super.recipeService,
    required super.userService,
    WeeklyMenuPlanService? weeklyMenuPlanService,
    super.filterByAllergens,
    super.filterByDietary,
    this.useSmartSwap = true,
  }) : _menuService = menuService,
       _weeklyMenuPlanService = weeklyMenuPlanService;

  static const resolveHouseholdPrefs = MenuPoolPrefs.resolveHousehold;
  static const filterByPrefs = MenuPoolPrefs.filterByPrefs;

  /// BUT-2345: the allergen-safe household pool for a caller with no
  /// generator of its own (the overflow-tray restore). Filters allergens and
  /// diet, as MenuViewModel's generator does.
  static Future<List<Recipe>> readHouseholdSafePool({
    required MenuService menuService,
    required UnifiedRecipeService recipeService,
    required OwnProfileReader userService,
  }) async {
    final generator =
        MenuGenerator(
            menuService: menuService,
            recipeService: recipeService,
            userService: userService,
            filterByAllergens: true,
            filterByDietary: true,
          )
          ..includeHouseholdShared = true
          ..forOwnWeek = () => true;
    await generator.ensureRecipeServiceInitialized();
    return generator.getAvailableRecipesAsync();
  }

  /// P6-U01: how many recipes the last [generateMenuFromPrompt] could choose
  /// from (the allergen-safe pool), so a result with no matches can say
  /// "bland dina 84 recept".
  int get lastPoolSize => lastPool.length;

  /// The recipes behind [lastPoolSize].
  List<Recipe> lastPool = const [];

  /// True when the last generation, re-shuffle or swap could not read the
  /// earlier weeks, so it ran without the repeat down-weighting. A new
  /// generation replaces it; a re-shuffle or swap only ever raises it, since
  /// the menu on screen still came from the unread generation.
  bool lastRecencyReadFailed = false;

  /// True when the last pantry-first generation found no recipe the pantry
  /// covers at all, so the week was drawn as usual.
  bool lastPantryFocusFoundNothing = false;

  /// BUT-2490: the saved weekly rules the last [generateMenuFromPrompt]
  /// found no recipe for. Empty when the user has no active rule.
  List<RecurringDayRule> lastUnmatchedRules = const [];

  List<RecurringDayRule> get _activeRules => [
    for (final rule
        in userService.currentUserProfile?.recurringDayRules ??
            const <RecurringDayRule>[])
      if (rule.isActive) rule,
  ];

  /// How many soft wishes of the last generation found nothing and were
  /// filled from the whole pool (BUT-2523).
  int lastUnmetSoftWishCount = 0;

  /// The dishes the last generation or re-roll took for saved weekly rules,
  /// which the wish did not ask for.
  Set<String> get lastRuleDishIds => _menuService.lastRuleDishIds ?? const {};

  /// What the last generation or re-roll knew, so a dish can be explained
  /// without another read. Null before any generation.
  MenuPickSignals? lastPickSignals;

  /// The dishes the generator itself drew (a full run or a section re-roll).
  /// A swapped-in or hand-edited dish is not here, so it is never explained
  /// as if it had been drawn.
  final Set<String> drawnRecipeIds = {};

  /// BUT-2483: what the last [generateMenuFromPrompt] took only because a
  /// choice line frees it ([MenuPoolPrefs.admittedByChoice] and the week
  /// wish), for the week to keep only where that choice is saved.
  ChoiceAdmitted? lastChoiceAdmitted;

  /// BUT-2488: the swaps the last [generateMenuFromPrompt] took dishes with,
  /// by recipe id, for the week to save on them.
  Map<String, SuggestedSwap> lastDishSwaps = const {};

  /// Throws when the library is empty (errorNoRecipesAvailable). Returns an
  /// empty map when the library has recipes but none matched (P6-U01).
  ///
  /// BUT-2157: [isCancelled] is asked after each step; once it answers true
  /// no further read starts and [MenuGenerationCancelled] is thrown.
  ///
  /// [admission] with a [scope] also takes dishes that fit only with a saved
  /// choice ([lastChoiceAdmitted]) or swap ([lastDishSwaps]); otherwise the
  /// pool and the wish are strict. [reads] is what a run over two weeks holds.
  Future<Map<String, List<Recipe>>> generateMenuFromPrompt(
    String prompt, {
    bool Function()? isCancelled,
    bool pantryFocus = false,
    MenuWeekScope? scope,
    WeekAdmission? admission,
    MenuRunReads? reads,
  }) async {
    // A failed or cancelled run must not repeat the last run's misses.
    lastUnmatchedRules = const [];
    lastChoiceAdmitted = choicePool = null;
    lastDishSwaps = const {};
    lastDishWishes = DishWishPlacementResult.none;
    await ensureRecipeServiceInitialized();
    _stopIfCancelled(isCancelled);

    // BUT-1464: the async pool is THE allergen-safe pool (household union +
    // trust guards), never the sync single-user one.
    final available = await getAvailableRecipesAsync(
      isCancelled: isCancelled,
      admission: scope == null ? null : admission,
    );
    _stopIfCancelled(isCancelled);
    lastPool = available;
    var swaps = await _swapsFor(
      prompt,
      available,
      scope: scope,
      admission: admission,
      isCancelled: isCancelled,
      reads: reads,
    );
    _stopIfCancelled(isCancelled);
    final pool = swaps.into(available);
    if (pool.isEmpty) {
      throw MenuNoRecipesException(
        allHidden: lastPoolStats?.hiddenRecipes.isNotEmpty ?? false,
      );
    }

    final recent = await readRecentPlans(_weeklyMenuPlanService, reads: reads);
    _stopIfCancelled(isCancelled);
    lastRecencyReadFailed = recent.readFailed;
    final recentIds = recent.ids;
    final inWeek = _inWeek(scope, available);
    final scoringContext = await MenuScoringReads.context(
      userService,
      pool,
      unplaceableIn(pool),
      pantryFocus: pantryFocus,
      eatenIds: recent.eatenIds,
      freshInWeek: DishFamiliarities.countFresh(inWeek),
      alreadyChosen: inWeek,
      swappedIds: swaps.ids,
      reads: reads,
    );
    _stopIfCancelled(isCancelled);
    lastPantryFocusFoundNothing =
        pantryFocus && scoringContext.pantryMatchByRecipeId.isEmpty;

    Future<Map<String, List<Recipe>>> draw(List<Recipe> from) =>
        _menuService.generateMenuFromPrompt(
          prompt,
          from,
          recentlyUsedRecipeIds: recentIds,
          scoringContext: scoringContext,
          scope: choicePool?.widen(scope) ?? scope,
        );
    var cooked = await draw(pool);
    final roomFor = admission == null
        ? null
        : swaps.fitting(
            cooked,
            room: admission.swapRoom,
            avoided: admission.shared ?? poolPrefs,
          );
    if (roomFor != null) {
      swaps = roomFor;
      cooked = await draw(swaps.into(available));
    }
    // As cooked: only then does a fixed day's swapped dish meet the diet.
    final wished = await DishWishPlacement.fromLocator(
      users: userService,
      menuService: _menuService,
      recipeService: recipeService,
      prompt: prompt,
      scope: scope,
      ownWeek: includeHouseholdShared,
      poolPrefs: wholeHouseholdPrefs,
      eatenIds: recent.eatenIds,
    ).place(cooked, scope: scope);
    _stopIfCancelled(isCancelled);
    lastDishWishes = wished.result;
    final generatedMenu = swaps.written(wished.menu);
    lastDishSwaps = swaps.of(generatedMenu);
    lastChoiceAdmitted = choicePool?.withWish(_menuService.lastChoiceAdmitted);
    final rules = _activeRules;
    lastUnmatchedRules = rules.isEmpty
        ? const []
        : RecurringRulePins.rulesFor(_menuService.lastUnmatchedRuleIds, rules);
    lastUnmetSoftWishCount = _menuService.lastSoftFallbackCount ?? 0;
    drawnRecipeIds
      ..clear()
      ..addAll(generatedMenu.values.expand((l) => l).map((r) => r.id));
    lastPickSignals = MenuPickSignals.now(
      recentIds: recentIds,
      recentKnown: !recent.readFailed,
      context: scoringContext,
      novelty: _menuService.lastNovelty ?? NoveltyWish.none,
      thrift: _menuService.lastThrift ?? ThriftWish.none,
    );

    // P6-U01: nothing matched is an outcome, not an error.
    // An empty LIBRARY is still the error above.
    return generatedMenu;
  }

  Future<SwapPool> _swapsFor(
    String prompt,
    List<Recipe> available, {
    required MenuWeekScope? scope,
    required WeekAdmission? admission,
    required bool Function()? isCancelled,
    required MenuRunReads? reads,
  }) async {
    if (scope == null || admission == null || admission.swapRoom <= 0) {
      return SwapPool.empty;
    }
    final parsed = await _menuService.parsePrompt(prompt, scope: scope);
    if (parsed == null) return SwapPool.empty;
    // Another household member's recipe cannot be read again when it is
    // cooked, and one a choice already makes free needs no swap.
    final own = {
      for (final r in recipeService.libraryRecipes)
        if (!(choicePool?.ids.contains(r.id) ?? false)) r.id,
    };
    return SwapPool.find(
      admission: admission,
      parsed: parsed,
      prefs: poolPrefs,
      removed: [
        for (final r in lastPoolStats?.hiddenRecipes ?? const <Recipe>[])
          if (own.contains(r.id)) r,
      ],
      available: [
        for (final r in available)
          if (own.contains(r.id)) r,
      ],
      inWeekIds: scope.excludeRecipeIds,
      pantry: () {
        final pantry = HemPantryRead.fromServices().items;
        return reads?.pantry(pantry) ?? pantry();
      },
      stopIfCancelled: () => _stopIfCancelled(isCancelled),
    );
  }

  /// The dishes the week already holds, as they are cooked there. One planned
  /// earlier this week still counts, so filling the rest does not add two more
  /// brand new dishes to it.
  List<Recipe> _inWeek(MenuWeekScope? scope, List<Recipe> available) {
    final ids = scope?.excludeRecipeIds ?? const <String>{};
    if (ids.isEmpty) return const [];
    return {
      for (final r in [...available, ...recipeService.libraryRecipes])
        if (ids.contains(r.id))
          r.id: SwappedDish.asCooked(
            r,
            scope?.variantsById[r.id] ?? const [],
          ).recipe,
    }.values.toList();
  }

  static void _stopIfCancelled(bool Function()? isCancelled) {
    if (isCancelled?.call() ?? false) throw const MenuGenerationCancelled();
  }

  /// The dishes of the section that may stay after a [regenerateMenuSection]
  /// that found nothing to put in their place.
  List<Recipe> lastRerollKept = const [];

  /// Regenerate specific menu section using the original prompt if available.
  /// Null when nothing matched ([lastRerollKept]).
  ///
  /// The saved weekly rules (BUT-2490) steer it only when it re-runs the
  /// user's own prompt and [applyRecurringRules] is true: a live menu is
  /// shared, and the count-only fallback prompt already counts the rules'
  /// dishes, so adding them again would grow the section.
  ///
  /// [keptFollowWish] false judges [lastRerollKept] by the allergy filter
  /// alone: a live menu's dishes were never picked for this user's own wish.
  Future<List<Recipe>?> regenerateMenuSection(
    String section,
    Map<String, List<Recipe>> currentMenu, {
    String? originalPrompt,
    bool Function()? isCancelled,
    bool applyRecurringRules = true,
    bool keptFollowWish = true,
    MenuWeekScope? scope,
  }) async {
    _stopIfCancelled(isCancelled);

    final currentCount = currentMenu[section]?.length ?? 1;
    // Preserve original constraints (e.g. "utan linser") on refresh
    final prompt = originalPrompt ?? '$currentCount $section';

    // BUT-1329: a re-roll gets the same cross-week freshness down-weighting.
    final recent = await readRecentPlans(_weeklyMenuPlanService);
    _stopIfCancelled(isCancelled);
    if (recent.readFailed) lastRecencyReadFailed = true;
    // BUT-1464: re-rolls draw from the same allergen-safe pool as generation.
    final available = await getAvailableRecipesAsync(isCancelled: isCancelled);
    _stopIfCancelled(isCancelled);

    final inWeek = _inWeek(scope, available);
    final others = [
      for (final MapEntry(:key, :value) in currentMenu.entries)
        if (key != section) ...value,
    ];
    final drawn = await SectionReroll.draw(
      _menuService,
      section: section,
      prompt: prompt,
      available: available,
      recentIds: recent.ids,
      // With no active rule the two calls draw the same menu.
      withRules:
          (applyRecurringRules && originalPrompt != null) ||
          _activeRules.isEmpty,
      contextFor: (pool) => MenuScoringReads.context(
        userService,
        pool,
        unplaceableIn(pool),
        eatenIds: recent.eatenIds,
        freshInWeek: DishFamiliarities.countFresh(inWeek),
        freshInMenu: DishFamiliarities.countFresh(
          others,
          eatenIds: recent.eatenIds,
        ),
        alreadyChosen: [...inWeek, ...others],
      ),
      scope: scope,
      stopIfCancelled: () => _stopIfCancelled(isCancelled),
    );
    if (drawn.isNotEmpty) {
      drawnRecipeIds.addAll(drawn.map((r) => r.id));
      return drawn;
    }

    lastPool = available;
    lastRerollKept = await SectionRecheck.stillAllowed(
      currentMenu[section] ?? const [],
      section: section,
      pool: available,
      library: recipeService.libraryRecipes,
      wish: keptFollowWish ? await _wishOf(originalPrompt) : WeekWish.none,
      userService: userService,
      presentMemberIds: presentMemberIds,
      allergens: filterByAllergens,
      diets: filterByDietary,
    );
    _stopIfCancelled(isCancelled);
    return null;
  }

  Future<WeekWish> _wishOf(String? prompt) async =>
      prompt == null || prompt.trim().isEmpty
      ? WeekWish.none
      : await WeekWishes.ofPrompt(prompt, _menuService);

  /// Swap a single recipe with the best-scoring alternative.
  ///
  /// When [useSmartSwap] is true, candidates are scored:
  /// - +3 same cuisine tag as [currentRecipe]
  /// - +2 same category tag (mealType match)
  /// - +1 seasonal match
  /// Ties are broken randomly. Returns [SwapResult] with alternatives count.
  ///
  /// Async since BUT-1464: candidates come from the allergen-safe async pool
  /// so a manual swap can never return an allergen-unsafe replacement.
  Future<SwapResult> swapSingleRecipe(
    Recipe currentRecipe,
    String category,
    Map<String, List<Recipe>> currentMenu, {
    MenuWeekScope? scope,
    String prompt = '',
  }) async {
    final swap = RecipeSwap(
      current: currentRecipe,
      category: category,
      menu: currentMenu,
      wish: await _wishOf(prompt),
      scope: scope,
    );
    final available = await getAvailableRecipesAsync();
    final eligible = swap.eligible(available);
    final disliked = await unplaceableIn(eligible);
    final recent = await readRecentPlans(_weeklyMenuPlanService);
    if (recent.readFailed) lastRecencyReadFailed = true;

    final inWeek = _inWeek(scope, available);
    final chosen = [...inWeek, ...swap.others];
    final foods = await MenuScoringReads.freshFoods([...eligible, ...chosen]);

    final result = swap.pick(
      eligible,
      recentIds: recent.ids,
      context: MenuScoringContext(
        dislikedRecipeIds: disliked,
        eatenIds: recent.eatenIds,
        freshInWeek: DishFamiliarities.countFresh(inWeek),
        freshInMenu: DishFamiliarities.countFresh(
          swap.others,
          eatenIds: recent.eatenIds,
        ),
        freshFoodsById: foods,
        foodsInWeek: SharedFreshFoods.count(chosen, foods),
      ),
      smart: useSmartSwap,
    );
    if (result.recipe == null) return result;

    // BUT-1474: a swap actually produced a replacement — this is the single
    // chokepoint for every user-initiated recipe swap (MenuViewModel.swapRecipe
    // is the only caller), so the swap-rate signal is emitted here. Fire-and-
    // forget via tryLog (BUT-766) so analytics can never throw or delay a swap.
    AnalyticsService.tryLog(
      AnalyticsEvents.menuRecipeSwapped,
      parameters: {'category': category},
    );

    return result;
  }

  /// Analyze generated menu quality (delegates to [MenuQualityAnalyzer]).
  Map<String, dynamic> analyzeMenuQuality(Map<String, List<Recipe>> menu) =>
      MenuQualityAnalyzer.analyzeMenuQuality(menu);

  /// Get menu generation suggestions (delegates to [MenuQualityAnalyzer]).
  List<String> getGenerationSuggestions() =>
      MenuQualityAnalyzer.getGenerationSuggestions();

  /// Check if prompt is likely to generate good results
  /// (delegates to [MenuQualityAnalyzer]).
  bool isPromptOptimal(String prompt) =>
      MenuQualityAnalyzer.isPromptOptimal(prompt);
}
