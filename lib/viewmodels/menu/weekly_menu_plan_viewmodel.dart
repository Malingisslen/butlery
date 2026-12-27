/// ViewModel backing the calendar weekly menu view.
library;

import 'dart:async';
import 'dart:math' show Random;

import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/models/menu/box_swaps.dart';
import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:clock/clock.dart';

import 'package:butlery/core/utils/iso_week_utils.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/leftover_wish.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/recurring_day_rule.dart';
import 'package:butlery/models/menu/slot_count_map.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';
import 'package:butlery/services/family/household_trip_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/services/menu/last_party.dart';
import 'package:butlery/services/menu/meal_dislikes.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu_service.dart' show ChoiceAdmitted;
import 'package:butlery/services/shopping/cooked_portions.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/two_week_pair_store.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/menu/menu_generator/own_week_library.dart';
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';
import 'package:butlery/viewmodels/menu/overflow_pool_sort.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';
import 'package:butlery/viewmodels/menu/household_recipe_opener.dart';
import 'package:butlery/viewmodels/menu/suggested_swap_fill.dart';
import 'package:butlery/viewmodels/menu/week_entry_choices.dart';
import 'package:butlery/viewmodels/menu/stock_lunch_fill.dart';
import 'package:butlery/viewmodels/menu/week_fill_rest.dart';
import 'package:butlery/viewmodels/menu/two_week_run.dart';
import 'package:butlery/viewmodels/menu/week_pass.dart';
import 'package:butlery/viewmodels/menu/week_trip_overlay_manager.dart';
import 'package:butlery/viewmodels/menu/week_trip_view.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/viewmodels/menu/fixed_day_allergen_marks.dart';
import 'package:butlery/viewmodels/menu/guest_questions.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/viewmodels/menu/weekly_lunchboxes.dart';
import 'package:butlery/services/menu/lunchbox_follow.dart';
import 'package:butlery/viewmodels/menu/leftover_evening_view.dart';
import 'package:butlery/viewmodels/menu/leftover_evenings.dart';
import 'package:butlery/viewmodels/menu/leftover_judge.dart';
import 'package:butlery/viewmodels/menu/leftover_outcome.dart';
import 'package:butlery/viewmodels/menu/leftover_lunch_fill.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/menu/household_week_live_service.dart';
import 'package:butlery/viewmodels/menu/household_put_back.dart';
import 'package:butlery/viewmodels/menu/week_conflict_manager.dart';
import 'package:butlery/services/menu/leftover_dinner_rules.dart';
import 'package:butlery/services/menu/reheat_rule.dart';
import 'package:butlery/services/menu/week_wish.dart';
export 'package:butlery/viewmodels/menu/week_conflict_manager.dart'
    show WeekConflict, HouseholdMerge, HouseholdWeekChange;
export 'package:butlery/viewmodels/menu/week_trip_view.dart' show WeekPlanView;

part 'weekly_menu_plan_tray_dishes.dart';
part 'weekly_menu_plan_place_self.dart';
part 'weekly_menu_plan_party_again.dart';
part 'weekly_menu_plan_week_edit.dart';
part 'weekly_menu_plan_week_pair.dart';

/// P6-U02: the re-entrancy sentinel of [WeeklyMenuPlanViewModel
/// .applyShoppingMerge]. Compare with [identical].
const shoppingMergeAlreadyRunning = MenuShoppingMergeReceipt(
  listId: '',
  listName: '',
  addedItemIds: [],
  removedItems: [],
  previousMenuItemIds: null,
  createdList: false,
);

/// What became of [WeeklyMenuPlanViewModel.swapRows].
enum DishSwapOutcome {
  saved,

  /// Nothing was changed: swaps are switched off, a row cannot be swapped, or
  /// the week has no room for them all.
  refused,

  /// The save failed; the week's own error message says so.
  failed,
}

class WeeklyMenuPlanViewModel extends BaseViewModel {
  final WeeklyMenuPlanService _service;
  final UnifiedRecipeService _recipeService;
  final MenuShoppingListGenerator _shoppingListGenerator;
  final StockLunchFill _stockLunchFill;

  /// [overflowTrayStore] keeps the overflow tray on this device (P5-U24). It
  /// defaults to the SharedPreferences store; tests pass their own.
  ///
  /// [safePool] is the allergen-safe household pool menu generation draws
  /// from. A kept tray is brought back through it (BUT-2345); without one the
  /// tray is restored by id alone.
  WeeklyMenuPlanViewModel({
    required WeeklyMenuPlanService service,
    required UnifiedRecipeService recipeService,
    required MenuShoppingListGenerator shoppingListGenerator,
    TwoWeekPairStore? weekPairs,
    WeeklyMenuOverflowTrayStore? overflowTrayStore,
    Future<List<Recipe>> Function()? safePool,
    Future<Map<String, Set<String>>> Function()? readDislikes,
    Future<MealAllergenScope> Function(WeeklyMenuPlan plan)? allergenScope,
    bool Function()? allergenScopeOn,
    StockLunchFill stockLunchFill = const StockLunchFill(),
    List<RecurringDayRule> Function()? fixedDayRules,
    Future<Lexicon> Function()? fixedDayLexicon,
    HouseholdWeekLiveService? householdLive,
    Stream<WeekRevision>? revisions,
    HouseholdChoiceSources? householdChoices,
    PortionHouseholdReader? portionHousehold,
    HouseholdTripService? householdTrips,
    Future<List<String>?> Function()? tripRoster,
    bool Function() leftoverDinnersOn = leftoverDinnersEnabled,
    Future<bool> Function() wantsLeftoverDinners = leftoverDinnersWanted,
    int? Function(WeeklyMenuPlan week) householdSize = leftoverHouseholdSize,
    Future<WeekWish> Function(DateTime weekStart)? weekWish,
    Random? random,
  }) : _service = service,
       _leftoverDinnersOn = leftoverDinnersOn,
       _leftoverDinnersWanted = wantsLeftoverDinners,
       _householdChoices = householdChoices ?? HouseholdChoiceSources(),
       _portionHousehold = portionHousehold,
       _stockLunchFill = stockLunchFill,
       _recipeService = recipeService,
       _shoppingListGenerator = shoppingListGenerator,
       _weekPairs = weekPairs,
       _trayStore = overflowTrayStore ?? WeeklyMenuOverflowTrayStore(),
       _safePool = safePool,
       _readDislikes =
           readDislikes ??
           MealDislikesResolver(householdLinksFromLocator()).readDislikes,
       _allergenScope = allergenScope,
       _allergenScopeOn = allergenScopeOn ?? _never {
    _evenings = LeftoverEvenings(
      judge: LeftoverJudge(
        recipeFor: _recipeService.libraryRecipeById,
        prefsAt: (week, day) => _allergenMarks
            ?.scopeFor(_trips.overlaid(week)!)
            ?.knownPrefsAt(day, MealSlot.middag),
        householdSize: householdSize,
        dislikesFor: (week) =>
            _dislikesFor(week, _dislikesByMember ?? const {}),
        overlaid: (week) => _trips.overlaid(week)!,
      ),
      library: _libraryFor,
      addMiddag: (week, day, recipe) => _service.addEntry(
        plan: week,
        day: day,
        slot: MealSlot.middag,
        recipe: recipe,
      ),
      weekWish: weekWish,
      warmUp: () async {
        _dislikesByMember ??= await _readDislikesOrNone();
      },
      random: random,
    );
    _trips = WeekTripOverlayManager(
      trips: householdTrips,
      loadRoster: tripRoster ?? () async => null,
      onChanged: notifyListeners,
    );
    _tripView = WeekTripView(
      trips: householdTrips,
      shownWeek: () => currentWeekStart,
      onTripGone: () {
        if (!isDisposed) unawaited(_load(currentWeekStart));
      },
    );
    _weekWritesSub = _service.weekWrites.listen(_onWeekWritten);
    _revisionsSub = revisions?.listen(_onRevision);
    _conflicts = WeekConflictManager(
      service: service,
      live: householdLive ?? ServiceLocator.tryGet<HouseholdWeekLiveService>(),
      host: WeekConflictHost(
        shown: () => _plan,
        show: (plan) {
          _plan = plan;
          notifyListeners();
        },
        isDisposed: () => isDisposed,
        publishThenSave: _publishThenSave,
        clearError: clearError,
        setError: setError,
        refresh: _onWeekWritten,
        suitsLunchbox: _suitsLunchbox,
        recipeFor: _recipeService.libraryRecipeById,
        readRosterIds: _trips.readRosterIds,
      ),
    );
    if (allergenScope != null) {
      _allergenMarks = WeeklyAllergenMarks(
        resolve: allergenScope,
        recipeFor: _recipeService.libraryRecipeById,
        onChanged: notifyListeners,
        scopeOn: _allergenScopeOn,
        tripKeyFor: _trips.tripKeyFor,
      );
    }
    if (fixedDayRules != null && fixedDayLexicon != null) {
      _fixedDayMarks = FixedDayAllergenMarks(
        rules: fixedDayRules,
        loadLexicon: fixedDayLexicon,
        recipeFor: _recipeService.libraryRecipeById,
        onChanged: notifyListeners,
      );
    }
    // Allergen marks and dish titles both read the loaded recipes, so the
    // calendar redraws when the recipe list arrives or a recipe changes.
    _recipesForMarksSub = _recipeService.stateStream.listen((_) {
      if (!isDisposed) notifyListeners();
    });
    // So does a "free from" the person confirms on the recipe page.
    CorrectionTrust.changes.addListener(notifyListeners);
  }

  static bool _never() => false;

  /// The two weeks a wish filled that are not sent yet; null (tests that
  /// wire none) keeps none.
  final TwoWeekPairStore? _weekPairs;
  ({MenuShoppingMergeReceipt receipt, FilledWeekPair pair})? _sentPair;

  /// The pair the last [clearWeek] ended, for its Ångra.
  FilledWeekPair? _clearedPair;

  final bool Function() _leftoverDinnersOn;

  /// Whether the usual week lets the app add evenings of leftovers on its
  /// own. Asked only while [_leftoverDinnersOn].
  final Future<bool> Function() _leftoverDinnersWanted;

  /// BUT-2540: the evenings that are leftovers from an earlier middag.
  late final LeftoverEvenings _evenings;

  /// The dislikes as last read, for the dish put on an evening that stops
  /// being leftovers.
  Map<String, Set<String>>? _dislikesByMember;

  /// Reads what an edit of a week with leftover evenings needs, before the
  /// edit takes the week it builds on. Null, and no wait, for other weeks.
  /// False when another week is on screen by then: the edit was not for it.
  Future<bool>? _warmEvenings() {
    final plan = _plan;
    return plan != null && _evenings.concern(plan)
        ? _evenings.warm(plan).then((_) => _plan?.id == plan.id)
        : null;
  }

  /// BUT-2362: the allergens each meal of a week has to avoid. Null (tests,
  /// and any caller that wires none) leaves placement unguarded by meal and
  /// the calendar unmarked.
  final Future<MealAllergenScope> Function(WeeklyMenuPlan plan)? _allergenScope;

  /// BUT-2362: whether the user's per-meal choice applies right now.
  final bool Function() _allergenScopeOn;

  WeeklyAllergenMarks? _allergenMarks;
  FixedDayAllergenMarks? _fixedDayMarks;

  /// Hushållet del 5b: only who-eats readers see the trips, never `_plan`.
  late final WeekTripOverlayManager _trips;
  WeekTripOverlayManager get tripOverlay => _trips;

  /// Reads the week's trips afresh: the trip sheet, Få förslag, "Vilka äter?".
  Future<void> refreshTrips() => _trips.refresh(_plan);

  /// "Hushållets vecka" / "Min resa" (hushållet del 5b, Vägval B).
  late final WeekTripView _tripView;
  WeekPlanView get weekView => _tripView.view;
  bool get onTrip => _tripView.onTrip;
  String? get tripHouseholdId => _tripView.householdIdFor(_plan);

  /// The signed-in person's own trip days in the shown week: the tabs show
  /// only while there are some.
  Set<DayOfWeek> get tripDays => _tripView.tripDaysIn(_plan, currentWeekStart);

  /// The days the calendar draws; null means every day.
  Set<DayOfWeek>? get shownDays => _tripView.shownDays(currentWeekStart);

  /// [days] cut to the days "Min resa" fills; [days] itself otherwise.
  Set<DayOfWeek> fillDaysOf(Set<DayOfWeek> days) {
    final shown = shownDays;
    return shown == null ? days : days.intersection(shown);
  }

  /// Copy to next week and multi-select read and write the week the scope
  /// names, so "Min resa" does not offer them.
  bool get wholeWeekToolsOn => !_tripView.onTrip;

  /// Shows [view] and reads the shown week again in it. "Min resa" opens
  /// only while the own trip touches the shown household week.
  Future<void> showWeekView(WeekPlanView view) async {
    if (view == _tripView.view) return;
    final weekStart = currentWeekStart;
    if (view == WeekPlanView.trip) {
      if (!_tripView.enter(_plan, weekStart)) return;
    } else {
      _tripView.leave();
    }
    notifyListeners();
    await _load(weekStart);
  }

  StreamSubscription<Object?>? _recipesForMarksSub;

  final HouseholdChoiceSources _householdChoices;

  /// Who may get a swap on their own portion (BUT-2488 del 5).
  final PortionHouseholdReader? _portionHousehold;

  late final _choices = WeekEntryChoices(
    recipeFor: _recipeService.libraryRecipeById,
    scopeFor: (plan) => _allergenMarks?.scopeFor(plan),
    householdFor: (plan) => _householdChoices.latest(plan.householdId!),
    portionsFor: _portionHousehold?.latest,
  );

  /// H-56/H-57: reads who a household week's choices are for in the
  /// background, so a save never waits for it, and redraws when it lands.
  void _refreshHouseholdChoices(WeeklyMenuPlan? plan) {
    _refreshPortions(plan);
    final householdId = plan?.householdId;
    if (householdId == null || plan!.entries.isEmpty) return;
    final before = _householdChoices.latest(householdId);
    unawaited(
      _householdChoices.ensure(householdId).then((snapshot) {
        if (!isDisposed && snapshot != null && !identical(snapshot, before)) {
          notifyListeners();
        }
      }),
    );
  }

  void _refreshPortions(WeeklyMenuPlan? plan) {
    final reader = _portionHousehold;
    if (reader == null || plan == null || plan.entries.isEmpty) return;
    final before = reader.latest(plan);
    unawaited(
      reader.forPlan(plan).then((now) {
        if (isDisposed || now == null || identical(now, before)) return;
        // Until this answer a swap was shown as made, for somebody.
        if (before == null &&
            !now.on &&
            !PortionHouseholdReader.carriesSwap(plan)) {
          return;
        }
        // Who eats what has changed under the marks.
        _allergenMarks?.invalidate();
        notifyListeners();
      }),
    );
  }

  /// [entry]'s dish as it is cooked at its meal, for a view of it: a swap on
  /// one person's portion says who it is for and how much, and one that is not
  /// made there is left out.
  List<EntryVariant> variantsToShow(
    WeeklyMenuPlanEntry entry, {
    Recipe? recipe,
  }) {
    if (!entry.variants.any((v) => v.isPortionSwap)) return entry.variants;
    final week = _trips.overlaid(_plan);
    final dish = recipe ?? _recipeService.libraryRecipeById(entry.recipeId);
    final household = week == null ? null : _portionHousehold?.latest(week);
    if (week == null || dish == null || household == null) {
      return entry.variants;
    }
    // The portions the shopping list buys, the lunch boxes' included, so a
    // swap the list bought is not called unused.
    final boxes = LunchboxShoppingPortions.of(
      week,
      _recipeService.libraryRecipeById,
      householdSize: _evenings.judge.householdSize(week),
    );
    return household
        .portionsAt(
          week,
          entry,
          dish,
          total: cookedPortionsFor(week, entry, dish, boxes),
        )
        .shown;
  }

  /// Who eats [entry]'s [recipe], for a swap on one person's portion. Null when
  /// the household keeps to dishes that fit everyone, or it cannot be read.
  Future<PortionMeal?> portionMealAt(
    WeeklyMenuPlanEntry entry,
    Recipe recipe,
  ) async {
    final week = _trips.overlaid(_plan);
    final reader = _portionHousehold;
    if (week == null || reader == null || !reader.isOn) return null;
    return (await reader.forPlan(week))?.mealAt(week, entry, recipe);
  }

  /// What a suggestion for the week on screen may take besides dishes that
  /// fit as written (BUT-2483, BUT-2488). [base] is that week as the
  /// suggestion leaves it. Null with the per-meal choice on (its placement
  /// guard reads the recipe without choices), before the allergen scope is in
  /// memory, and on a household's week whose sources cannot be read (H-82).
  Future<WeekAdmission?> admissionFor(WeeklyMenuPlan base) async {
    if (_allergenScope != null && _allergenScopeOn()) return null;
    if (_allergenMarks?.scopeFor(base) == null) return null;
    final householdId = base.householdId;
    final sources = householdId == null
        ? null
        : await _householdChoices.ensure(householdId);
    if (householdId != null && sources == null) return null;
    final used = base.entries.fold(0, (sum, e) => sum + e.variants.length);
    final reader = _portionHousehold;
    return WeekAdmission(
      portions: reader != null && reader.isOn
          ? await reader.read(householdId)
          : null,
      householdId: householdId,
      shared: sources?.avoided,
      swapRoom: _dishSwapsOn ? EntryChoiceWriter.maxVariantsOn(base) - used : 0,
    );
  }

  /// The flag stops new swaps, never one a week already carries.
  bool get _dishSwapsOn =>
      ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
        FeatureFlags.enableDishSwaps,
      ) ??
      false;

  /// BUT-2362: whether someone eating [entryId]'s meal cannot eat its dish.
  bool isAllergenUnsafe(String entryId) =>
      _allergenMarks?.isUnsafe(entryId) ?? false;

  /// BUT-2490: whether [entryId]'s dish breaks the allergen demand of the
  /// fixed day on its place. Marked, never blocked.
  bool isFixedDayBroken(String entryId) {
    final marks = _fixedDayMarks;
    if (marks == null) return false;
    for (final e in _plan?.entries ?? const <WeeklyMenuPlanEntry>[]) {
      if (e.id == entryId) return marks.isBroken(e);
    }
    return false;
  }

  /// BUT-2550: whether [entryId]'s dish is kept out of its meal only because
  /// an allergen could not be checked; shown in words, never as "contains".
  bool isAllergenUnchecked(String entryId) =>
      _allergenMarks?.isUnchecked(entryId) ?? false;

  @override
  void notifyListeners() {
    _allergenMarks?.refresh(_trips.overlaid(_plan));
    super.notifyListeners();
  }

  /// BUT-2362: the placement guard for [plan], or null when the per-meal
  /// choice is off and no party's guests need anything (BUT-2546).
  /// An unread week ([plan] null) has nobody marked away, so every meal
  /// follows the whole household.
  Future<bool Function(Recipe, DayOfWeek, MealSlot)?> _allowedAtFor(
    WeeklyMenuPlan? plan,
    DateTime weekStart,
  ) async {
    final resolve = _allergenScope;
    final guests =
        plan != null &&
        DayOfWeek.values.any(
          (day) => plan.needsOn(day).isNotEmpty,
        );
    bool forGuests(Recipe recipe, DayOfWeek day, MealSlot slot) =>
        PartyNeedsVerdict.allows(plan, recipe, day, slot);
    if (resolve == null || !_allergenScopeOn()) {
      return guests ? forGuests : null;
    }
    final week = plan ?? WeeklyMenuPlan.empty(userId: '', date: weekStart);
    final scope = await resolve(_trips.overlaid(week)!);
    return guests
        ? (recipe, day, slot) =>
              scope.safeAt(recipe, day, slot) && forGuests(recipe, day, slot)
        : scope.safeAt;
  }

  /// BUT-2362: of [removed] — dishes the household allergen filter took out
  /// of the pool — the ids some lunch or middag of the week on screen can
  /// still take, from today on in the current week. Empty while the
  /// per-meal choice is off.
  Future<Set<String>> mealScopedRecipeIds(List<Recipe> removed) async {
    final plan = _plan;
    final resolve = _allergenScope;
    if (resolve == null || plan == null || !_allergenScopeOn()) {
      return const {};
    }
    final scope = await resolve(_trips.overlaid(plan)!);
    if (!scope.isScoped) return const {};
    final now = clock.now();
    final fromDay = IsoWeekUtils.weekStartOf(now) == currentWeekStart
        ? DayOfWeek.fromDateTime(now)
        : DayOfWeek.mon;
    return {
      for (final recipe in removed)
        if (mapMealTypeToSlot(recipe.mealType) case final slot
            when !slot.isMulti &&
                scope.safeAtSomeMeal(recipe, slot, fromDay: fromDay))
          recipe.id,
    };
  }

  final WeeklyMenuOverflowTrayStore _trayStore;
  final Future<List<Recipe>> Function()? _safePool;

  /// BUT-1625: memberId → disliked ingredients, read fresh for every
  /// placement and generation so a presence change is always seen.
  final Future<Map<String, Set<String>>> Function() _readDislikes;

  /// A dislike is not a safety control, so a read that throws means none.
  Future<Map<String, Set<String>>> _readDislikesOrNone() async {
    try {
      return await _readDislikes();
    } catch (e) {
      AppLogger.warning('Meal dislikes unreadable (${e.runtimeType})');
      return const {};
    }
  }

  /// [plan]'s dislikes, or null when nobody dislikes anything.
  MealDislikes? _dislikesFor(
    WeeklyMenuPlan? plan,
    Map<String, Set<String>> byMember,
  ) => byMember.isEmpty
      ? null
      : MealDislikes(dislikesByMember: byMember, plan: _trips.overlaid(plan));

  /// BUT-1625: ids in [pool] that no meal of their kind in the week on
  /// screen could take without someone at home disliking them, from today
  /// on in the current week. The generator down-weights these.
  Future<Set<String>> unplaceableRecipeIds(List<Recipe> pool) async {
    final byMember = await _readDislikesOrNone();
    final dislikes = _dislikesFor(_plan, byMember);
    if (dislikes == null) return const {};
    final now = clock.now();
    final fromDay = IsoWeekUtils.weekStartOf(now) == currentWeekStart
        ? DayOfWeek.fromDateTime(now)
        : DayOfWeek.mon;
    return dislikes.unplaceableIds(pool, fromDay: fromDay);
  }

  final StreamController<int> _trayDropped = StreamController<int>.broadcast();

  /// BUT-2345: how many kept tray dishes a restore removed because they no
  /// longer pass the household's allergen and diet filter.
  Stream<int> get trayDroppedAsUnsafe => _trayDropped.stream;

  /// BUT-2215: another caller of the service (the recipe scrub, the
  /// placement flow, a bulk action) wrote a week on this device. Without a
  /// re-read the next edit here is built on the copy this screen read, the
  /// rules refuse it, and the user is told the week was saved on another
  /// device.
  late final StreamSubscription<String?> _weekWritesSub;
  StreamSubscription<WeekRevision>? _revisionsSub;

  WeeklyMenuPlan? _plan;

  late final WeekConflictManager _conflicts;
  Stream<WeekConflict> get weekConflicts => _conflicts.weekConflicts;
  Stream<HouseholdMerge> get householdMerges => _conflicts.householdMerges;
  Stream<HouseholdWeekChange> get householdChanges =>
      _conflicts.householdChanges;
  Future<bool> keepMine(WeekConflict conflict) => _conflicts.keepMine(conflict);

  /// P5-U23/U24: the overflow tray, "ett arbetsförråd, inte en notis"
  /// Its recipes, the meal type each was
  /// generated for, why they did not fit, and how many recipes the
  /// distribution was given, so the tray can say "2 av 5 rätter placerade"
  _OverflowTray _tray = _OverflowTray.empty;

  /// Counts every [_setTray], so [undoDiscardOverflow] can tell that the
  /// tray it emptied has not been set again since (Q5-01).
  int _trayRevision = 0;

  /// Set once anything has changed the tray in this session, so a slow
  /// restore from the device never overwrites a newer tray.
  bool _trayTouched = false;
  bool _trayRestoreStarted = false;

  /// P5-U24: listens to the recipe list while a restored tray still holds
  /// ids the list could not answer for yet (a cold start, or web, where the
  /// recipes arrive from Firestore after the first week read).
  StreamSubscription<Object?>? _pendingTraySub;

  List<Recipe> get _overflow => _tray.recipes;

  /// Replaces the tray's recipes and keeps what the tray knows about them
  /// (reason, total, meal types). Every change is kept on the device.
  set _overflow(List<Recipe> recipes) => _setTray(_tray.withRecipes(recipes));

  /// P5-U23: the order the latest automatic placement followed, as entry
  /// ids. Shown as numbers in the cells.
  List<String> _placementOrder = const [];

  /// BUT-1975: an edit computed from `_plan` is being published.
  ///
  /// Offline a Firestore write applies locally but its Future does not
  /// complete until the server acks (measured 2026-08-28 on the web SDK). A
  /// guard that spans
  /// the save therefore lasts the whole outage, which would allow exactly one
  /// offline edit and silently drop every later one.
  bool _publishInFlight = false;

  /// Distribution keeps its own long guard: a double-tap must not distribute
  /// twice, and unlike a single-cell edit there is no sense in which the
  /// second run builds on the first.
  bool _applyInFlight = false;

  /// BUT-1987: what the placement button reads — the same flag, so the control
  /// is busy exactly while a second tap would be refused. The refusal itself
  /// stays silent: this surface ranks error above data, so a message here would
  /// replace the calendar the first tap just placed.
  bool get isPlacingGeneratedMenu => _applyInFlight;

  /// BUT-1939. Whether the last read of the week FAILED, as distinct from
  /// reading a week with nothing in it.
  /// The two protections are NOT independent: the same branch that sets this
  /// also sets `_plan = null`, which is the only thing stopping `assignRecipe`,
  /// `moveEntry`, `removeEntry`, `clearWeek`, `undoClearWeek` and
  /// `assignFromOverflow`. Keeping the last-known week on screen would remove
  /// that second guard for all six, so they would need their own.
  bool _readFailed = false;

  /// The week most recently asked for, so [currentWeekStart] can answer for a
  /// week whose read failed instead of falling back to today.
  DateTime? _requestedWeekStart;
  ParsedMenuRequest? _lastParsedRequest;

  // BUT-1241: entry ids placed by the most recent auto-distribution, used
  // by the calendar cells to render the "NY" badge. Cleared whenever a
  // (re)load replaces the plan — the badge only lives for the session that
  // triggered the generation.
  Set<String> _recentlyPlacedEntryIds = const {};

  // Hushållet del 6b: how many dish wishes the latest suggestion placed, and
  // the week it placed them in. Cleared with the placement badge, so the line
  // "N önskningar kommer med" shows on that week only.
  // The titles beside it are those that did not come along (BUT-2541).
  _DishWishReceipt _dishWishes = _noDishWishes;
  DateTime? _dishWishesWeek;

  _DishWishReceipt get _dishWishesShown =>
      _dishWishesWeek != null && _dishWishesWeek == _plan?.weekStartDate
      ? _dishWishes
      : _noDishWishes;

  /// Dish wishes and own marked dishes ("Ta med nästa vecka") the latest
  /// suggestion placed in the week on screen; zero on any other week and once
  /// the week has been loaded again. The three lists below empty with it.
  int get dishWishesPlaced => _dishWishesShown.placed;

  /// Titles of the dishes asked for that got no place and wait.
  List<String> get dishWishesWaiting => _dishWishesShown.waiting;

  /// Titles of the dishes asked for that do not suit everyone who eats.
  List<String> get dishWishesUnsuited => _dishWishesShown.unsuited;

  /// Titles of the dishes asked for that could not be checked in full.
  List<String> get dishWishesUnchecked => _dishWishesShown.unchecked;

  // BUT-2486 part 6: the days whose fridge or freezer box the latest
  // suggestion placed, for the same badge, and the outcome for the receipt.
  Set<DayOfWeek> _recentlyPlacedLunchboxDays = const {};
  int _lastStockLunchCount = 0;
  bool _lastStockLunchReadFailed = false;
  LeftoverOutcome _lastLeftovers = LeftoverOutcome.none;

  // Snapshot kept for the 7-second undo window after clearWeek. Both the
  // visible entries AND the overflow tray are captured so undo restores the
  // full pre-clear state — clearWeek wipes both, so undo must restore both or
  // the overflow recipes are lost permanently.
  List<WeeklyMenuPlanEntry>? _preClearEntries;

  /// Read only while [_preClearEntries] is set.
  WeekParties? _preClearParties;
  _OverflowTray? _preClearOverflow;

  // The leftover evenings the clear took out; read only while
  // [_preClearEntries] is set.
  Map<DayOfWeek, Lunchbox> _preClearEvenings = const {};

  // BUT-1043: long-press multi-select state for bulk-move. When
  // [_selectionMode] is on, calendar cells toggle selection on tap instead
  // of navigating; the selection bar then offers "move N to (day, slot)".
  // Kept separate from drag-and-drop (which owns long-press) so the two
  // gestures never collide.
  bool _selectionMode = false;
  final Set<String> _selectedEntryIds = <String>{};

  WeeklyMenuPlan? get plan => _plan;
  List<Recipe> get overflow => _overflow;
  ParsedMenuRequest? get lastParsedRequest => _lastParsedRequest;

  bool get selectionMode => _selectionMode;
  Set<String> get selectedEntryIds => Set.unmodifiable(_selectedEntryIds);
  int get selectedCount => _selectedEntryIds.length;
  bool isSelected(String entryId) => _selectedEntryIds.contains(entryId);

  /// BUT-1241: whether [entryId] was placed by the most recent
  /// auto-distribution (renders the "NY" badge).
  bool isRecentlyPlaced(String entryId) =>
      _recentlyPlacedEntryIds.contains(entryId);

  bool isLunchboxRecentlyPlaced(DayOfWeek day) =>
      _recentlyPlacedLunchboxDays.contains(day);

  /// How many fridge and freezer boxes the latest suggestion placed.
  int get lastStockLunchCount => _lastStockLunchCount;

  /// What the latest suggestion did with the evenings of leftovers.
  LeftoverOutcome get lastLeftovers => _lastLeftovers;

  /// Whether the latest suggestion asked for boxes and could not read them.
  bool get lastStockLunchReadFailed => _lastStockLunchReadFailed;

  /// P5-U23: the 1-based place of [entryId] in the order the latest
  /// automatic placement followed, or null when it was not part of it.
  /// "Placeringsordningen visas som siffror i rutorna, så resultatet inte är
  /// en gissning".
  int? placementOrderOf(String entryId) {
    final index = _placementOrder.indexOf(entryId);
    return index < 0 ? null : index + 1;
  }

  /// P5-U23: why the tray's recipes did not fit. Null without a tray, or for
  /// a tray whose reason is unknown.
  WeeklyMenuOverflowReason? get overflowReason =>
      _overflow.isEmpty ? null : _tray.reason;

  /// P5-U23: how many recipes the distribution behind the tray was given.
  int get overflowTotal =>
      _tray.total < _overflow.length ? _overflow.length : _tray.total;

  /// P5-U23: how many of [overflowTotal] have a place now. Placing a chip
  /// from the tray counts it as placed.
  int get overflowPlacedCount => overflowTotal - _overflow.length;

  /// A kept tray can outlive its week (P5-U24 keeps it 30 days): once the
  /// week it offers lies before the current week, the choice is not
  /// offered, so a past week is never filled.
  /// Not on "Min resa": the next week is read where the scope names.
  bool get canPlaceOverflowInNextWeek {
    final reason = _tray.reason;
    return !_tripView.onTrip &&
        _overflow.isNotEmpty &&
        reason != null &&
        reason.nextWeekOffered &&
        _nextWeekNotPassed(reason, clock.now());
  }

  /// Whether [reason]'s next week is the current ISO week or later. The
  /// current week itself is fine: distribution then starts from today.
  static bool _nextWeekNotPassed(
    WeeklyMenuOverflowReason reason,
    DateTime now,
  ) => !reason.nextWeekStart.isBefore(IsoWeekUtils.weekStartOf(now));

  /// The week this viewmodel is showing, whether or not its plan loaded.
  ///
  /// `_requestedWeekStart` is the middle term because `_plan` is null in two
  /// different situations: nothing has been requested yet, and a requested week
  /// failed to read. Without it the second case answers "this week", and the
  /// getter is PUBLIC (BUT-1939).
  DateTime get currentWeekStart =>
      _plan?.weekStartDate ??
      _requestedWeekStart ??
      IsoWeekUtils.weekStartOf(clock.now());

  bool get hasOverflow => _overflow.isNotEmpty;

  /// On "Min resa" only the dishes on the trip's days count.
  bool get hasEntries {
    final shown = shownDays;
    final entries = _plan?.entries ?? const <WeeklyMenuPlanEntry>[];
    return shown == null
        ? entries.isNotEmpty
        : entries.any((e) => shown.contains(e.day));
  }

  WeeklyMenuPlanEntry? get dishToOffer => _plan?.firstDish(clock.now());

  /// Dishes saved in the week on screen, or null while that week has not been
  /// read or its read failed, so a caller cannot mistake "unknown" for empty.
  int? get plannedDishCount => _plan?.entries.length;

  List<WeeklyMenuPlanEntry> entriesAt(DayOfWeek day, MealSlot slot) {
    return _plan?.entriesAt(day, slot) ?? const [];
  }

  /// BUT-1611: the explicit "who's home" selection for [day]/[slot], or null
  /// when the slot has none (= everyone, the default).
  List<String>? presentMemberIdsFor(DayOfWeek day, MealSlot slot) =>
      _plan?.presentMemberIdsFor(day, slot);

  int? eaterCountFor(DayOfWeek day, MealSlot slot) =>
      _plan?.eaterCountFor(day, slot);

  /// BUT-1611: persist who's home for a single meal [slot] on [day]. Null
  /// clears the slot back to the "everyone" default. [away] is the rest of
  /// the roster (BUT-2362, see [WeeklyMenuPlanService.withPresence]); [count]
  /// is the "Vilka äter?" count, null when it follows the ticked members.
  ///
  /// Returns whether the selection was actually persisted (BUT-1982). The view
  /// needs that: it announces the change, and a refusal already paints the
  /// error state, so announcing on top of it tells the user their attendance
  /// was saved when it was not.
  Future<bool> setSlotPresence(
    DayOfWeek day,
    MealSlot slot,
    List<String>? memberIds, {
    List<String> away = const [],
    int? count,
    bool whenShown = false,
  }) => _answered(
    whenShown,
    (shown) => _setPresence(
      day,
      [slot],
      memberIds,
      away: away,
      count: count,
      onPublished: shown,
    ),
  );

  /// BUT-1611 "Hela dagen": set the same selection on both meal slots of
  /// [day]. Null clears both back to the "everyone" default.
  ///
  /// Returns whether the selection was actually persisted, for the same reason
  /// as [setSlotPresence] (BUT-1982).
  Future<bool> setDayPresence(
    DayOfWeek day,
    List<String>? memberIds, {
    List<String> away = const [],
    int? count,
    bool whenShown = false,
  }) => _answered(
    whenShown,
    (shown) => _setPresence(
      day,
      kPresenceSlots,
      memberIds,
      away: away,
      count: count,
      onPublished: shown,
    ),
  );

  Future<bool> _setPresence(
    DayOfWeek day,
    List<MealSlot> slots,
    List<String>? memberIds, {
    required List<String> away,
    required int? count,
    void Function()? onPublished,
  }) async {
    if (_readFailed) return false;
    if (_warmEvenings() case final same? when !await same) return false;
    final current = _plan;
    if (current == null) return false;
    return _executeWrite(
      () async {
        final updated = WeeklyMenuPlanService.withEaters(
          plan: current,
          day: day,
          slots: slots,
          memberIds: memberIds,
          awayMemberIds: away,
          count: count,
        );
        if (isDisposed) return;
        await _publishThenSave(updated, current, onPublished: onPublished);
      },
      errorPrefix: AppLocale.current.weeklyMenuWhoIsHomeSaveFailed,
      guarded: false,
    );
  }

  /// What the calendar calls [entry]: the recipe's current title when it is
  /// loaded. No read is made for it.
  String entryTitle(WeeklyMenuPlanEntry entry) =>
      entry.titleFor(_recipeService.libraryRecipeById(entry.recipeId));

  /// Resolves a recipe by ID for navigation. Returns null if deleted.
  Recipe? resolveForNavigation(String recipeId) =>
      _recipeService.libraryRecipeById(recipeId);

  /// BUT-2486: [day]'s lunchbox on the week on screen, or null.
  Lunchbox? lunchboxAt(DayOfWeek day) => boxAt(day, MealSlot.lunch);

  /// The box at [day]'s [slot] on the week on screen, or null.
  Lunchbox? boxAt(DayOfWeek day, MealSlot slot) => _plan?.boxAt(day, slot);

  /// BUT-2486: the name of [day]'s lunchbox dish, or null when it has none.
  String? lunchboxTitle(DayOfWeek day) => boxTitle(day, MealSlot.lunch);

  /// The name of the dish in the box at [day]'s [slot], or null.
  String? boxTitle(DayOfWeek day, MealSlot slot) {
    final plan = _plan;
    final box = plan?.boxAt(day, slot);
    if (plan == null || box == null) return null;
    return WeeklyLunchboxes.titleOf(
      box,
      plan,
      _recipeService.libraryRecipeById,
    );
  }

  /// BUT-2486: the allergen verdict on [day]'s lunchbox, null without a box.
  LunchboxVerdict? lunchboxVerdict(DayOfWeek day) =>
      boxVerdict(day, MealSlot.lunch);

  /// The allergen verdict on the box at [day]'s [slot], null without a box.
  /// Without allergen marks wired, a box is never drawn as judged.
  LunchboxVerdict? boxVerdict(DayOfWeek day, MealSlot slot) {
    final marks = _allergenMarks;
    if (marks != null) {
      return marks.boxVerdict(_plan, (day: day, slot: slot));
    }
    return boxAt(day, slot) == null ? null : LunchboxVerdict.unjudged;
  }

  /// BUT-2540: [day]'s evening of leftovers on the week on screen, or null.
  LeftoverEveningView? leftoverEvening(DayOfWeek day) => LeftoverEveningView.of(
    _plan,
    day,
    recipeFor: _recipeService.libraryRecipeById,
    verdictAt: (at) => boxVerdict(at.day, at.slot),
  );

  /// How many portions [entry]'s dish is cooked in when an evening of
  /// leftovers comes from it, as the shopping list buys it; null for every
  /// other dish. [recipe] is [entry]'s.
  int? cookedPortionsOf(WeeklyMenuPlanEntry entry, Recipe recipe) {
    final plan = _trips.overlaid(_plan);
    return plan == null
        ? null
        : leftoverBatchPortions(
            plan,
            entry,
            recipe,
            householdSize: _evenings.judge.householdSize(plan),
          );
  }

  /// BUT-2486: the loaded recipes that suit a lunchbox. No read is made.
  List<Recipe> get lunchboxSuggestions =>
      WeeklyLunchboxes.suggestions(weekLibrary);

  /// What may be suggested for the week on screen. Without the recipes the
  /// person is only invited to on a household week, since the other members
  /// cannot open them (BUT-2660).
  List<Recipe> get weekLibrary => _libraryFor(_plan);

  List<Recipe> _libraryFor(WeeklyMenuPlan? week) => week?.householdId == null
      ? _recipeService.libraryRecipes
      : _recipeService.recipes;

  /// Who invited the person to [entry]'s recipe, when it stands in a household
  /// week, whose other members cannot open it. Null for every other dish.
  String? invitedOwnerIdOf(WeeklyMenuPlanEntry entry) =>
      _plan?.householdId == null
      ? null
      : _recipeService.libraryRecipeById(entry.recipeId)?.invitation?.ownerId;

  /// BUT-2486: [box] becomes [day]'s lunch (replacing a lunch dish there).
  Future<bool> setLunchbox(DayOfWeek day, Lunchbox box) =>
      setBox(BoxSlots.lunch(day), box);

  /// [box] stands at [at]; see `WeeklyMenuPlanLunchboxes.withBox`.
  Future<bool> setBox(BoxSlot at, Lunchbox box) =>
      _writeLunchboxes((plan) => plan.withBox(at, box));

  /// Step 3c: [fromDay]'s lunchbox becomes [toDay]'s lunch; see [moveBox].
  Future<bool> moveLunchbox(DayOfWeek fromDay, DayOfWeek toDay) =>
      moveBox(from: BoxSlots.lunch(fromDay), to: BoxSlots.lunch(toDay));

  /// The box at [from] moves to [to], trading places with what stands there
  /// (`WeeklyMenuPlanLunchboxes.withBoxMoved`). A middag that trades places
  /// takes its leftovers along, as any middag move does. False when the box
  /// cannot go there. Ångra is the move back, `moveBox(from: to, to: from)`
  /// with [takingBack].
  Future<bool> moveBox({
    required BoxSlot from,
    required BoxSlot to,
    bool takingBack = false,
  }) => _writeLunchboxes(
    (plan) => _followed(
      plan,
      _service.moveBox(
        plan: plan,
        from: from,
        to: to,
        takingBack: takingBack,
      ),
    ),
  );

  /// Whether the box at [from] may move to [to]: false for a day on or
  /// before the middag a box of leftovers is cooked from.
  bool canMoveBoxTo(BoxSlot from, BoxSlot to) =>
      _plan?.canMoveBox(from, to) ?? false;

  /// Step 3c: what the latest edit of a middag did to the lunchboxes made
  /// from it, for the message the week's screens show. Null after an edit
  /// that changed no box, and after a refused or conflicting save.
  LunchboxFollowResult? get lastLunchboxChange => _lastLunchboxChange;
  LunchboxFollowResult? _lastLunchboxChange;

  bool _suitsLunchbox(String recipeId) {
    final recipe = _recipeService.libraryRecipeById(recipeId);
    return recipe != null && ReheatRule.suits(recipe);
  }

  /// [after] with its lunchboxes kept on the middagar they come from.
  WeeklyMenuPlan _followed(WeeklyMenuPlan before, WeeklyMenuPlan after) {
    _lastLunchboxChange = null;
    _openedByFollow = null;
    if (identical(before, after)) return after;
    final result = LunchboxFollow.apply(
      before: before,
      after: after,
      suitsLunchbox: _suitsLunchbox,
      recipeFor: _recipeService.libraryRecipeById,
    );
    _lastLunchboxChange = result.isEmpty ? null : result;
    _openedByFollow = (week: result.plan, evenings: result.opened);
    return result.plan;
  }

  /// What the latest [_followed] took out, and the week it gave.
  ({WeeklyMenuPlan week, Map<DayOfWeek, Lunchbox> evenings})? _openedByFollow;

  /// The evenings taken out of [week] by the [_followed] that gave it.
  Map<DayOfWeek, Lunchbox> _openedIn(WeeklyMenuPlan week) {
    final opened = _openedByFollow;
    _openedByFollow = null;
    return identical(opened?.week, week) ? opened!.evenings : const {};
  }

  /// [_followed] for the bulk move, which the service saves on its own.
  WeeklyMenuPlan _followedAndSettled(
    WeeklyMenuPlan before,
    WeeklyMenuPlan after,
  ) {
    final next = _followed(before, after);
    final settled = _evenings.settle(
      before: before,
      after: next,
      opened: _openedIn(next),
    );
    return identical(settled, next) ? next : _choices.apply(settled, next);
  }

  /// BUT-2486: "Ingen matlåda". False when the day had no box to remove.
  Future<bool> clearLunchbox(DayOfWeek day) => clearBox(BoxSlots.lunch(day));

  /// "Ingen matlåda" for the box at [at]. False when there was none.
  Future<bool> clearBox(BoxSlot at) => _writeLunchboxes(
    (plan) => plan.lunchboxes.containsKey(at) ? plan.withoutBox(at) : plan,
  );

  Future<bool> _writeLunchboxes(
    WeeklyMenuPlan Function(WeeklyMenuPlan plan) edit,
  ) => _writeWeek(edit, errorPrefix: AppLocale.current.lunchboxSaveFailed);

  /// BUT-2546: saves a party edit ([PartyEdits], `withoutParty`) of the week on
  /// screen. False when [edit] changed nothing or the save was refused. Who
  /// may change the week is the caller's to check, as for a lunchbox.
  Future<bool> editParty(
    WeeklyMenuPlan Function(WeeklyMenuPlan plan) edit,
  ) => _shownWeek(edit, errorPrefix: AppLocale.current.weeklyMenuSaveFailed);

  Future<bool> _shownWeek(
    WeeklyMenuPlan Function(WeeklyMenuPlan plan) edit, {
    required String errorPrefix,
  }) => _answered(
    true,
    (shown) => _writeWeek(edit, errorPrefix: errorPrefix, onPublished: shown),
  );

  /// Runs [write]. With [whenShown] it answers once the change is on screen,
  /// not once the server has it, so what follows it (a party made or opened)
  /// works offline. A later refusal still rolls the week back and shows the
  /// write's error.
  Future<bool> _answered(
    bool whenShown,
    Future<bool> Function(void Function()? onPublished) write,
  ) {
    if (!whenShown) return write(null);
    final answer = Completer<bool>();
    unawaited(
      write(() => answer.complete(true)).then((ok) {
        if (!answer.isCompleted) answer.complete(ok);
      }),
    );
    return answer.future;
  }

  /// [recipe] as [course] of the party on [day].
  Future<bool> addPartyDish({
    required DayOfWeek day,
    required PartyCourse course,
    required Recipe recipe,
  }) => _shownWeek(
    (plan) => PartyEdits.addCourse(
      plan,
      day: day,
      course: course,
      dish: _service.newDish(
        plan: plan,
        day: day,
        slot: MealSlot.ovrigt,
        recipe: recipe,
      ),
    ),
    errorPrefix: AppLocale.current.weeklyMenuAddRecipeFailed,
  );

  /// Ångra for a move that broke up a party, took a dish out of one or put
  /// one in its main dish's place: [old] goes back from [toDay] and the party
  /// is as [before] had it. [tradedId] is the dish [old] changed places with
  /// at another meal: that one is moved back, since moving [old] out of a
  /// middag would end the party, and moving it to övrigt trades with no one.
  /// It answers with the server's reply: a refusal then is what makes the
  /// caller offer to lay the dish back.
  Future<bool> undoPartyMove(
    WeeklyMenuPlanEntry old, {
    required WeeklyMenuPlan before,
    required DayOfWeek toDay,
    String? tradedId,
  }) => _writeEntries((current) {
    bool has(String id) => current.entries.any((e) => e.id == id);
    if (current.id != before.id || !has(old.id)) return current;
    final traded = tradedId != null && has(tradedId)
        ? before.entries.where((e) => e.id == tradedId).firstOrNull
        : null;
    var back = _service.moveEntry(
      plan: current,
      entryId: traded?.id ?? old.id,
      toDay: traded?.day ?? old.day,
      toSlot: traded?.slot ?? old.slot,
      takingBack: true,
    );
    // [old] was made the main dish of a party that stood there, so going
    // home it must not take that party along.
    if (!identical(back, current) &&
        before.makesPartyMain(old, toDay, MealSlot.middag) &&
        old.slot == MealSlot.middag &&
        current.isPartyOn(toDay) &&
        current.entryAt(toDay, MealSlot.middag)?.id == old.id) {
      back = back.withPartiesSwapped(old.day, toDay);
    }
    // Either is left as it is when its party never went away.
    for (final day in {old.day, toDay}) {
      back = PartyEdits.restore(back, before: before, day: day);
    }
    if (old.course == null || identical(back, current)) return back;
    return back.copyWith(
      entries: [
        for (final e in back.entries)
          e.id == old.id && e.course != old.course
              ? PartyEdits.fitted(back, e.withCourse(old.course))
              : e,
      ],
    );
  }, errorPrefix: AppLocale.current.weeklyMenuMoveRecipeFailed);

  Future<bool> _writeWeek(
    WeeklyMenuPlan Function(WeeklyMenuPlan plan) edit, {
    required String errorPrefix,
    void Function()? onPublished,
  }) async {
    if (_readFailed) return false;
    if (_warmEvenings() case final same? when !await same) return false;
    final current = _plan;
    if (current == null) return false;
    final updated = edit(current);
    if (identical(updated, current)) return false;
    return _executeWrite(
      () async {
        if (isDisposed) return;
        await _publishThenSave(updated, current, onPublished: onPublished);
      },
      errorPrefix: errorPrefix,
    );
  }

  /// BUT-1975: `executeAsyncVoid` minus the loading flag, for WRITES.
  ///
  /// Reads own `isLoading`; writes must not, or an unacked write leaves the
  /// calendar showing a spinner over a plan it already has. Error handling is
  /// otherwise identical, so a refusal still reaches the user as its Swedish
  /// prefix.
  ///
  /// [guarded] takes [_publishInFlight] here, and the operation releases it
  /// itself once published.
  Future<bool> _executeWrite(
    Future<void> Function() operation, {
    required String errorPrefix,
    bool guarded = true,
  }) async {
    if (isDisposed) return false;
    if (guarded) {
      if (_publishInFlight) return false;
      _publishInFlight = true;
    }
    clearError();
    try {
      await operation();
      return true;
    } on WeekPlanConflictException {
      // BUT-2215: reported on [weekConflicts], never as this error (D-04).
      return false;
    } catch (e) {
      AppLogger.error(errorPrefix, e);
      if (!isDisposed) setError(errorPrefix);
      return false;
    } finally {
      if (guarded) _publishInFlight = false;
    }
  }

  /// BUT-1975/BUT-1965: put [updated] on screen now, persist after.
  ///
  /// Awaiting the save BEFORE assigning `_plan` is what made an offline edit
  /// invisible. A failure rolls the calendar back
  /// to [previous] and rethrows, so the caller's Swedish prefix still reaches
  /// the user.
  Future<void> _publishThenSave(
    WeeklyMenuPlan updated,
    WeeklyMenuPlan previous, {
    bool settleEvenings = true,
    void Function()? onPublished,
  }) async {
    // BUT-2215: the published copy is the one saved, so a second quick edit,
    // offline too, names this copy's revId as its base. BUT-2483: a new
    // dish's choices go on before it is shown, or the next save drops them.
    // BUT-2540: the evenings are settled on the chosen week, since a dish
    // cooked with a choice gives no leftovers.
    final opened = _openedIn(updated);
    final chosen = _choices.apply(updated, previous);
    final settled = settleEvenings
        ? _evenings.settle(before: previous, after: chosen, opened: opened)
        : chosen;
    final next =
        (identical(settled, chosen) ? chosen : _choices.apply(settled, chosen))
            .nextRevision();
    _plan = next;
    final endedPair = _endPairIfEmptied(next);
    notifyListeners();
    _refreshHouseholdChoices(next);
    // Released HERE, not when the save acks. A guard held across the save
    // lasts the whole outage and allows exactly one offline edit.
    _publishInFlight = false;
    onPublished?.call();
    try {
      await _conflicts.save(next, previous: previous);
    } on WeekPlanConflictException catch (e) {
      _lastLunchboxChange = null;
      if (await _conflicts.onConflict(next, e)) return;
      _putPairBack(endedPair);
      rethrow;
    } catch (_) {
      _putPairBack(endedPair);
      // Roll back only what is still on screen. The user may have navigated to
      // another week, or a later edit may have superseded this one, while the
      // refusal was in flight — restoring unconditionally would drag the
      // calendar back to a week they had left.
      if (!isDisposed && identical(_plan, next)) {
        _plan = previous;
        _lastLunchboxChange = null;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Ångra after Fyll i resten or Börja planera om (BUT-2530): [rewind]'s
  /// week comes back whole, saved once against the week on screen so a box
  /// taken from the fridge or freezer is given back in the same batch. Once
  /// the week has changed (`WeekRewind.armedOn`) nothing is done or saved.
  Future<bool> rewindWeek(WeekRewind rewind) async {
    final current = _plan;
    if (_readFailed || current == null || !rewind.armedOn(current)) {
      return false;
    }
    return _executeWrite(() async {
      if (isDisposed) return;
      if (!rewind.ofOneDish) {
        _setTray(_OverflowTray.empty);
        _recentlyPlacedEntryIds = const {};
        _dishWishes = _noDishWishes;
        _recentlyPlacedLunchboxDays = const {};
        _evenings.forget();
      }
      await _publishThenSave(
        rewind.restoredOn(current),
        current,
        settleEvenings: false,
      );
    }, errorPrefix: AppLocale.current.weeklyMenuSaveFailed);
  }

  void _onWeekWritten(String? weekId) {
    final shown = _plan;
    if (isDisposed || shown == null) return;
    if (weekId != null && weekId != shown.id) return;
    unawaited(_refreshShown(shown));
  }

  /// Another screen's save of the own week shown here. The household week
  /// has its own listener. A save of this view model's is already on screen,
  /// so only a copy taken from here is ever taken back.
  void _onRevision(WeekRevision r) {
    final shown = _plan;
    if (isDisposed || shown == null || shown.householdId != null) return;
    if (r.takenBack && !identical(shown, _fromElsewhere)) return;
    if (shown.id != r.to.id || shown.revId != r.from.revId) return;
    _plan = _fromElsewhere = r.to;
    notifyListeners();
    _refreshHouseholdChoices(r.to);
  }

  WeeklyMenuPlan? _fromElsewhere;

  /// Quiet: no spinner and no error. A failed read leaves [shown] as it was,
  /// and an edit made meanwhile is newer than this read, so it wins.
  Future<void> _refreshShown(WeeklyMenuPlan shown) async {
    final read = _tripView.onTrip
        ? await _service.readOwnWeek(shown.weekStartDate)
        : await _service.readWeek(shown.weekStartDate);
    if (isDisposed || read.readFailed || !identical(_plan, shown)) return;
    _plan = read.plan;
    notifyListeners();
  }

  Future<void> loadWeek(DateTime date) async {
    final targetWeekStart = IsoWeekUtils.weekStartOf(date);
    final shown = _plan;
    if (shown != null &&
        shown.weekStartDate == targetWeekStart &&
        _tripView.shows(shown)) {
      return;
    }
    // The calendar and the screen's own start both ask for the opening week;
    // they share one read instead of paying for two.
    final inFlight = _weekLoad;
    if (inFlight != null && _weekLoadStart == targetWeekStart) {
      return inFlight;
    }
    return _load(targetWeekStart);
  }

  /// For a widget that (re)appears and needs the week read, without moving
  /// the screen: it is taken out while a suggestion is generated and when the
  /// view switches, and the week the user moved to must survive that
  /// (BUT-2670). Opens on this week when no week has been asked for.
  Future<void> loadShownWeek() => loadWeek(
    (_weekLoad == null ? null : _weekLoadStart) ?? currentWeekStart,
  );

  Future<void> _load(DateTime targetWeekStart) async {
    final load = _fetchWeek(targetWeekStart);
    _weekLoad = load;
    _weekLoadStart = targetWeekStart;
    try {
      await load;
    } finally {
      if (identical(_weekLoad, load)) _weekLoad = null;
    }
  }

  Future<void>? _weekLoad;
  DateTime? _weekLoadStart;

  /// BUT-1241: adopt a plan already persisted —
  /// the saved document would otherwise be re-read from Firestore just to
  /// learn what we already hold in memory. [recentlyPlacedEntryIds] carries
  /// the session's placements.
  void adoptPlan(
    WeeklyMenuPlan plan, {
    Set<String> recentlyPlacedEntryIds = const {},
  }) {
    _plan = plan;
    // BUT-1939. Without this the flag outlives the failure: the placement
    // session read and saved this exact week successfully, but `loadWeek`
    // short-circuits on a matching `weekStartDate`, so nothing would ever
    // re-fetch and clear it — leaving every guarded action silently inert
    // until the user navigates away.
    _readFailed = false;
    // The placement session is the new truth for that week; whatever the
    // tray held that wasn't placed was deliberately left out.
    _setTray(_OverflowTray.empty);
    _recentlyPlacedEntryIds = recentlyPlacedEntryIds;
    _recentlyPlacedLunchboxDays = const {};
    _placementOrder = const [];
    notifyListeners();
  }

  Future<void> _fetchWeek(DateTime weekStart) async {
    _requestedWeekStart = weekStart;
    final own = _tripView.holdsFor(weekStart);
    // First, so a household week's read is answered by its listener.
    if (own) {
      _conflicts.showOwnWeek();
    } else {
      _conflicts.showWeek(weekStart);
    }
    // Someone's allergens may have changed since the scope was last read.
    _allergenMarks?.invalidate();
    // P5-U24: the first read of a week in this session also brings back the
    // tray this device kept. Not awaited: the week never waits for it.
    if (!_trayRestoreStarted) {
      _trayRestoreStarted = true;
      unawaited(restoreOverflowTray());
    }
    await executeAsyncVoid(
      () async {
        final WeeklyMenuPlanRead read;
        bool superseded() =>
            isDisposed ||
            weekStart != _requestedWeekStart ||
            own != _tripView.onTrip;
        try {
          read = own
              ? await _service.readOwnWeek(weekStart)
              : await _service.readWeek(weekStart);
        } catch (e) {
          // A superseded read that throws must not put its error over the
          // week the user moved on to.
          if (superseded()) {
            AppLogger.warning('Stale week read failed: $e');
            return;
          }
          rethrow;
        }
        // BUT-2275: a read of a week the user has already left must not land,
        // nor one of the tab the user has left.
        if (superseded()) return;
        if (read.readFailed) {
          // BUT-1939. `getWeek` spells a failed read as an EMPTY plan, which is
          // indistinguishable from a week with nothing saved.
          _plan = null;
          _readFailed = true;
          // The selection belongs to the week that just failed to load, so it
          // must not survive into the next one.
          _selectionMode = false;
          _selectedEntryIds.clear();
          setError(weeklyPlanReadFailedMessage);
          return;
        }
        _readFailed = false;
        final fetched = read.plan;
        _plan = fetched;
        _refreshHouseholdChoices(fetched);
        _recentlyPlacedEntryIds = const {};
        _dishWishes = _noDishWishes;
        _recentlyPlacedLunchboxDays = const {};
        _placementOrder = const [];
        // A week (re)load is a fresh context — drop any in-progress
        // selection so it can't apply to entries from a different week.
        _selectionMode = false;
        _selectedEntryIds.clear();
        notifyListeners();
      },
      errorPrefix: AppLocale.current.weeklyMenuLoadError,
    );
  }

  Future<void> nextWeek() async {
    await loadWeek(currentWeekStart.add(const Duration(days: 7)));
  }

  Future<void> previousWeek() async {
    await loadWeek(currentWeekStart.subtract(const Duration(days: 7)));
  }

  bool _lastApplyLeftWeekUnchanged = true;

  /// P5-U15: whether the last [applyGeneratedMenu] that did not go through
  /// left the week as it was: it failed before the week was published, or
  /// the refused save was rolled back. False when the rollback was skipped
  /// because the user had moved on, so a failure message claims the week is
  /// unchanged only when it is (BUT-2132: claim only an undo that happened).
  bool get lastApplyLeftWeekUnchanged => _lastApplyLeftWeekUnchanged;

  /// Apply a generated menu (from `MenuGenerator.generateMenuFromPrompt`)
  /// to the currently visible week. Guarded against concurrent runs so
  /// two rapid taps don't race each other on the same plan.
  ///
  /// BUT-1241: returns the number of entries actually placed (null when the
  /// call was skipped or failed) so the view can render the
  /// "N recept placerade" toast. Newly placed entry ids are tracked for the
  /// "NY" badge via [isRecentlyPlaced].
  /// [onPublished] fires the moment the distributed week is on screen, with
  /// the number of entries placed and the week it was built on, which
  /// [rewindWeek] can bring back — BEFORE the save is awaited. Offline the
  /// save never acks, so a caller that waits for the return value shows the
  /// user nothing at all (BUT-2124). It is the same publish-first contract
  /// BUT-1975 gave the plan itself. A later refusal rolls the week back and
  /// surfaces the error, so a caller must be able to undo what it did here.
  ///
  /// BUT-2483 D2: a dish of [choiceAdmitted] stays only where its choice is
  /// saved ([WeekEntryChoices.keepChosen]). It never goes to the tray, whose
  /// dishes are placed later without the wish: one that is not placed is
  /// dropped.
  ///
  /// BUT-2488: a dish of [dishSwaps] gets its swaps, and stays only where it
  /// is then surely free ([SuggestedSwapFill.keepFree]); like those of
  /// [choiceAdmitted] it is never put in the tray.
  ///
  /// Hushållet del 6b: the dishes [dishWishes] placed get their wish's
  /// proposer and hearts on the household week the wishes were read for.
  Future<int?> applyGeneratedMenu(
    Map<String, List<Recipe>> generated, {
    DateTime? now,
    ParsedMenuRequest? parsedRequest,
    bool replaceExisting = false,
    Set<DayOfWeek> lunchboxDays = const {},
    void Function(int placed, WeeklyMenuPlan? base)? onPublished,
    ChoiceAdmitted? choiceAdmitted,
    Map<String, SuggestedSwap> dishSwaps = const {},
    DishWishPlacementResult? dishWishes,
  }) async {
    // A refused second tap returns null WITHOUT setting an error: on this
    // surface `LoadingStateBuilder` ranks error above data, so a message here
    // replaces the whole calendar — including the week the first tap just
    // placed. The error state's own retry does not recover it either:
    // `onErrorRetry` calls `loadWeek`, which short-circuits when the resident
    // plan already matches that week, so it never reaches `clearError`.
    // Silence is the lesser fault; making the refusal visible needs a channel
    // the view can tell apart from failure, such as a sentinel result that
    // is neither success nor null. BUT-1987.
    if (_readFailed) {
      _lastApplyLeftWeekUnchanged = true;
      return null;
    }
    if (_applyInFlight) return null;
    _applyInFlight = true;
    // Suggested for an own week, or kept as a draft from one, and now placed on
    // a household's.
    if (_plan?.householdId != null) {
      generated = OwnWeekLibrary.withoutInvited(generated);
    }
    // Min resa: the boxes go on the trip's days only, as the dishes do.
    lunchboxDays = fillDaysOf(lunchboxDays);
    _lastApplyLeftWeekUnchanged = true;
    _lastStockLunchCount = 0;
    _lastStockLunchReadFailed = false;
    _lastLeftovers = LeftoverOutcome.none;
    final leftoverWish = parsedRequest?.leftovers ?? LeftoverWish.none;
    final placesEvenings =
        _leftoverDinnersOn() &&
        (leftoverWish.asksForSome || await _leftoverDinnersWanted());
    // Read before anything is captured: the rollback state below must be the
    // state the distribution actually builds on.
    final dislikesByMember = await _readDislikesOrNone();
    _dislikesByMember = dislikesByMember;
    bool Function(Recipe, DayOfWeek, MealSlot)? allowedAt;
    StockLunches stock = StockLunchFill.none;
    final swapFill = SuggestedSwapFill(
      dishSwaps,
      householdId: _plan?.householdId,
      on: _dishSwapsOn,
      portions: _plan == null ? null : _portionHousehold?.latest(_plan!),
    );
    generated = swapFill.usable(generated);
    try {
      // The guard has to be judged on the week it is applied to: a week
      // switch or a presence change during the read reads it again. The
      // fridge and freezer boxes are planned on that same week, inside the
      // loop, so nothing is awaited between the check and the write.
      WeeklyMenuPlan? judged;
      DateTime judgedWeek;
      do {
        judged = _plan;
        judgedWeek = currentWeekStart;
        // Judged with the wish's counts in, so guests it names widen the
        // allergen check before a dish is placed, not after.
        allowedAt = await _allowedAtFor(
          _withWishCounts(judged, parsedRequest),
          judgedWeek,
        );
        stock = await _stockLunchesFor(
          lunchboxDays,
          replaceExisting: replaceExisting,
          dislikesByMember: dislikesByMember,
          now: now ?? clock.now(),
        );
        await swapFill.ready(generated);
      } while (!isDisposed &&
          (!identical(_plan, judged) || currentWeekStart != judgedWeek));
    } catch (e) {
      // With the choice on the pool may hold dishes only some meals can
      // take, so placing them unguarded is not an option.
      AppLogger.warning('Meal allergen scope unreadable (${e.runtimeType})');
      _applyInFlight = false;
      notifyListeners();
      return null;
    }
    if (isDisposed) return null;
    _lastStockLunchReadFailed = stock.readFailed;
    final previousPlan = _plan;
    final previousTray = _tray;
    final previousPlacedIds = _recentlyPlacedEntryIds;
    final previousDishWishes = _dishWishes;
    final previousDishWishesWeek = _dishWishesWeek;
    final previousPlacedLunchboxDays = _recentlyPlacedLunchboxDays;
    final previousOrder = _placementOrder;
    final previousParsedRequest = _lastParsedRequest;
    int? placedCount;
    final ok = await _executeWrite(
      () async {
        final current = _withWishCounts(_plan, parsedRequest);
        // The wish again: emptying the week takes its parties, and one asked
        // for now is to stand before a dish is placed.
        final emptied = replaceExisting && current != null
            ? _withWishCounts(
                _tripView
                    .keepHiddenDays(
                      current,
                      current.withoutEntriesFromToday(now ?? clock.now()),
                    )
                    .withoutOrphanEvenings,
                parsedRequest,
              )
            : current;
        final base = emptied == null || stock.boxes.isEmpty
            ? emptied
            : emptied.copyWith(
                // A lunch chosen meanwhile wins over a planned box.
                lunchboxes: {
                  for (final e in stock.boxes.entries)
                    BoxSlots.lunch(e.key): e.value,
                  ...emptied.lunchboxes,
                },
              );
        final baseIds = base?.entries.map((e) => e.id).toSet() ?? const {};
        final result = _service.distributeFromGeneratedMenu(
          generated: swapFill.cooked(generated),
          weekStart: currentWeekStart,
          existing: base,
          dislikes: _dislikesFor(base, dislikesByMember),
          allowedAt: allowedAt,
          now: now,
          dayPins: parsedRequest?.dayPins ?? const [],
          dinnerDays: parsedRequest?.dinnerDays,
          fillDays: shownDays,
        );
        if (isDisposed) return;
        // Assigned only once the distribution has actually produced a result:
        // set before the guard is evaluated, a refused call would leave the
        // header chips describing a distribution that never ran.
        _lastParsedRequest = parsedRequest;
        final placed =
            dishWishes?.stampPlaced(result.plan, baseIds) ?? result.plan;
        final newIds = placed.entries
            .map((e) => e.id)
            .where((id) => !baseIds.contains(id))
            .toSet();
        // Before the lunchboxes, which take the dish as it is cooked.
        final distributed = swapFill.place(placed, newIds);
        final leftovers = LeftoverLunchFill.place(
          current == null ? distributed : _followed(current, distributed),
          lunchboxDays: lunchboxDays,
          newIds: newIds,
          stock: stock,
          dayPins: parsedRequest?.dayPins ?? const [],
          allowedAt: allowedAt,
          dislikesFor: (plan) => _dislikesFor(plan, dislikesByMember),
          recipeFor: _recipeService.libraryRecipeById,
          suitsLunchbox: _suitsLunchbox,
          now: now ?? clock.now(),
        );
        final wish = {
          ...?choiceAdmitted?.wishAllergens,
          ...?parsedRequest?.globalAllergenAvoid,
        };
        final chosen = _choices.apply(
          _withWishCounts(leftovers.plan, parsedRequest)!,
          current,
          wish: wish,
        );
        final admittedIds = choiceAdmitted?.recipeIds ?? const <String>{};
        final held = _choices.keepChosen(
          chosen,
          current,
          recipeIds: {...admittedIds, ...swapFill.ids},
          wish: wish,
        );
        final sure = swapFill.keepFree(
          held.plan,
          newIds,
          _recipeService.libraryRecipeById,
        );
        final tray = [
          for (final r in result.overflow)
            if (!admittedIds.contains(r.id) && !dishSwaps.containsKey(r.id)) r,
        ];
        final kept = held.removed.isEmpty && sure.removed.isEmpty
            ? chosen
            : _followed(chosen, sure.plan);
        final (plan: withEvenings, outcome: evenings) = placesEvenings
            ? _evenings.place(
                kept,
                newIds: newIds,
                request: parsedRequest,
                wish: leftoverWish,
                wishedRecipeIds: dishWishes?.placedRecipeIds ?? const {},
                hasOverflow: tray.isNotEmpty,
                allowedAt: allowedAt,
                dislikes: (week) => _dislikesFor(week, dislikesByMember),
              )
            : (plan: kept, outcome: LeftoverOutcome.none);
        final placedIds = newIds.intersection({
          for (final e in withEvenings.entries) e.id,
        });
        _evenings.forget();
        _openedByFollow = null;
        // BUT-1975/BUT-1965: publish FIRST. The old order awaited the save
        // before assigning `_plan`, so offline the generated week was never
        // rendered at all.
        final next = withEvenings.nextRevision();
        _plan = next;
        _lastApplyLeftWeekUnchanged = false;
        _setTray(
          _OverflowTray(
            recipes: List.unmodifiable(tray),
            mealTypes: _mealTypesFor(result, generated),
            reason: result.overflowReason,
            total: placedIds.length + tray.length,
          ),
        );
        _recentlyPlacedEntryIds = placedIds;
        _dishWishes = dishWishes == null
            ? _noDishWishes
            : (
                placed: dishWishes.countPlaced(next, baseIds),
                waiting: dishWishes.waitingAfter(next, baseIds, {
                  for (final dishes in generated.values)
                    for (final r in dishes) r.id,
                }),
                unsuited: dishWishes.unsuitedTitles,
                unchecked: dishWishes.uncheckedTitles,
              );
        _dishWishesWeek = next.weekStartDate;
        _recentlyPlacedLunchboxDays = Set.unmodifiable({
          ...stock.boxes.keys,
          ...leftovers.days,
        });
        _lastStockLunchCount = stock.boxes.length;
        _lastLeftovers = evenings;
        _placementOrder = List.unmodifiable(placedIds);
        placedCount = placedIds.length;
        notifyListeners();
        _publishInFlight = false;
        // A caller's callback does UI work, and it sits inside the write
        // closure: letting it throw would skip the save entirely.
        try {
          onPublished?.call(placedIds.length, previousPlan);
        } catch (e) {
          AppLogger.error('applyGeneratedMenu: onPublished threw', e);
        }
        void restoreApplyState() {
          _setTray(previousTray);
          _recentlyPlacedEntryIds = previousPlacedIds;
          _dishWishes = previousDishWishes;
          _dishWishesWeek = previousDishWishesWeek;
          _recentlyPlacedLunchboxDays = previousPlacedLunchboxDays;
          _lastStockLunchCount = 0;
          _lastLeftovers = LeftoverOutcome.none;
          _placementOrder = previousOrder;
          _lastParsedRequest = previousParsedRequest;
          _lastLunchboxChange = null;
        }

        try {
          // With the week it replaces, so a fridge or freezer box placed
          // here is taken in the same batch (BUT-2486 part 6).
          await _conflicts.save(
            next,
            previous: previousPlan?.weekStartDate == next.weekStartDate
                ? previousPlan
                : null,
          );
        } on WeekPlanConflictException catch (e) {
          // BUT-2215: caught here, before `_executeWrite`'s error handler, so
          // BUT-2132's one message is not touched. The server's week goes on
          // screen and the generated week waits behind "Behåll min"; a
          // week that is merged instead keeps its tray.
          final merges = _conflicts.merges(next, e);
          if (!merges && !isDisposed && identical(_plan, next)) {
            restoreApplyState();
          }
          if (await _conflicts.onConflict(next, e)) return;
          // The other week is on screen: tray and badges name dishes not in it.
          if (merges && !isDisposed) restoreApplyState();
          rethrow;
        } catch (_) {
          // Every piece this method set, including the parsed request the
          // header chips read — a refused distribution must not leave them
          // describing a week that was rejected. Only while it is still the
          // resident plan: the user may have moved on while the refusal was
          // in flight.
          if (!isDisposed && identical(_plan, next)) {
            _plan = previousPlan;
            restoreApplyState();
            _lastApplyLeftWeekUnchanged = true;
            notifyListeners();
          }
          rethrow;
        }
      },
      // BUT-2132, Malin's call 2026-09-20: ONE message on every path. The
      // rollback this method may or may not have performed is not in this
      // line, because a message that names it is false wherever the undo was
      // skipped — and that branch is reachable. P5-U15: the view adds "the
      // week is unchanged" only when [lastApplyLeftWeekUnchanged] says so.
      errorPrefix: AppLocale.current.weeklyMenuSaveFailed,
    );
    _applyInFlight = false;
    // BUT-1987: the footer reads this through `context.watch`, so the release
    // has to be announced or the button never stops spinning.
    if (!isDisposed) notifyListeners();
    if (!ok) return null;
    return placedCount;
  }

  WeeklyMenuPlan? _withWishCounts(
    WeeklyMenuPlan? plan,
    ParsedMenuRequest? request,
  ) => plan == null
      ? null
      : WeeklyMenuPlanService.withWishCounts(
          plan,
          request?.eaterCounts ?? const [],
          householdSize: _evenings.judge.householdSize(plan),
        );

  /// The fridge and freezer boxes a suggestion places on [days] (BUT-2486
  /// part 6), planned on the week it will be built on. A week that changed
  /// while the boxes were read gets none rather than a plan for another week.
  Future<StockLunches> _stockLunchesFor(
    Set<DayOfWeek> days, {
    required bool replaceExisting,
    required Map<String, Set<String>> dislikesByMember,
    required DateTime now,
  }) async {
    final week = _plan;
    if (days.isEmpty || week == null) return StockLunchFill.none;
    final base = replaceExisting ? week.withoutEntriesFromToday(now) : week;
    try {
      final stock = await _stockLunchFill.plan(
        week: base,
        days: days,
        now: now,
        recipeFor: _recipeService.libraryRecipeById,
        dislikes: _dislikesFor(base, dislikesByMember),
      );
      if (!identical(_plan, week)) return StockLunchFill.none;
      return stock;
    } catch (e) {
      // Boxes are an extra: a fault here costs them, never the week.
      AppLogger.warning('Stock lunches failed (${e.runtimeType})');
      return (
        boxes: const <DayOfWeek, Lunchbox>{},
        readFailed: true,
        prefs: null,
      );
    }
  }

  /// Returns whether the entry was actually persisted. [assignFromOverflow]
  /// needs that answer: nothing but the tray itself repopulates the tray (the
  /// device copy of P5-U24 mirrors it, it is not a second source), so pruning
  /// a chip after a refused save loses the recipe until the menu is
  /// regenerated.
  Future<bool> assignRecipe({
    required DayOfWeek day,
    required MealSlot slot,
    required Recipe recipe,
  }) async {
    if (_warmEvenings() case final same? when !await same) return false;
    final current = _plan;
    if (current == null) return false;
    final added = _service.addEntry(
      plan: current,
      day: day,
      slot: slot,
      recipe: recipe,
    );
    if (identical(added, current)) return false;
    return _executeWrite(
      () async {
        if (isDisposed) return;
        await _publishThenSave(_followed(current, added), current);
      },
      errorPrefix: AppLocale.current.weeklyMenuAddRecipeFailed,
    );
  }

  /// True only when the dish really moved and was published; a refused,
  /// conflicting or no-op move gives false so a caller offers no Ångra. With
  /// [whenShown] it is true once the move is on screen, so Ångra is offered
  /// offline too; a later refusal rolls the week back and shows the error.
  /// [takingBack] is Ångra.
  Future<bool> moveEntry({
    required String entryId,
    required DayOfWeek toDay,
    required MealSlot toSlot,
    bool whenShown = false,
    bool takingBack = false,
  }) => _answered(
    whenShown,
    (shown) => _writeEntries(
      (current) => _service.moveEntry(
        plan: current,
        entryId: entryId,
        toDay: toDay,
        toSlot: toSlot,
        takingBack: takingBack,
      ),
      errorPrefix: AppLocale.current.weeklyMenuMoveRecipeFailed,
      onPublished: shown,
    ),
  );

  /// "Byt rätt": the dish [entryId] becomes [recipeId] at the same day and
  /// meal, in one save. [recipeImageUrl] defaults to the loaded recipe's
  /// picture. True only when the dish really changed and was published, as
  /// [moveEntry]. Ångra is the same call with the old recipe and [variants].
  Future<bool> replaceEntryRecipe({
    required String entryId,
    required String recipeId,
    required String recipeTitle,
    String? recipeImageUrl,
    List<EntryVariant> variants = const [],
  }) => _writeEntries(
    (current) => _service.replaceEntryRecipe(
      plan: current,
      entryId: entryId,
      recipeId: recipeId,
      recipeTitle: recipeTitle,
      recipeImageUrl:
          recipeImageUrl ??
          _recipeService.libraryRecipeById(recipeId)?.primaryImageUrl,
      variants: variants,
    ),
    errorPrefix: AppLocale.current.weeklyMenuAddRecipeFailed,
  );

  /// "Laga något annat" on an evening of leftovers (BUT-2540): [recipe] is
  /// cooked on [day] instead, in one save. Allergens are not checked here: a
  /// hand pick is confirmed by the screen, as for [replaceEntryRecipe]. Gives
  /// Ångra for [rewindWeek], or null when [day] is no such evening or the save
  /// was refused.
  Future<WeekRewind?> replaceLeftoverEvening(DayOfWeek day, Recipe recipe) =>
      _changeEvening(
        day,
        (opened) => _service.addEntry(
          plan: opened,
          day: day,
          slot: MealSlot.middag,
          recipe: recipe,
        ),
      );

  /// Takes [day]'s evening of leftovers out and leaves the evening open.
  /// Answers as [replaceLeftoverEvening].
  Future<WeekRewind?> removeLeftoverEvening(DayOfWeek day) =>
      _changeEvening(day, (opened) => opened);

  Future<WeekRewind?> _changeEvening(
    DayOfWeek day,
    WeeklyMenuPlan Function(WeeklyMenuPlan opened) edit,
  ) async {
    if (_readFailed) return null;
    if (_warmEvenings() case final same? when !await same) return null;
    final current = _plan;
    if (current == null || !current.leftoverEvenings.containsKey(day)) {
      return null;
    }
    final updated = edit(
      current.withoutBox((day: day, slot: MealSlot.middag)),
    );
    WeekRewind? rewind;
    final ok = await _executeWrite(() async {
      if (isDisposed) return;
      final saving = _publishThenSave(_followed(current, updated), current);
      // Published before the save's first wait, so this is that revision.
      rewind = WeekRewind(
        before: current,
        publishedRevId: _plan?.revId,
        ofOneDish: true,
      );
      await saving;
    }, errorPrefix: AppLocale.current.weeklyMenuAddRecipeFailed);
    return ok ? rewind : null;
  }

  /// Makes [swaps] (row index to the whole row as it will be cooked) on the
  /// dish [entryId] for this week only; the recipe is untouched. The flag stops
  /// new swaps here and nothing else: a week, a box or Ångra that carries an
  /// existing one must never drop it (BUT-2488). Rows in [back] are the
  /// recipe's again in the same save. [portionFor] as in
  /// [EntryChoiceWriter.variantsWith].
  Future<DishSwapOutcome> swapRows({
    required String entryId,
    required Recipe recipe,
    required Map<int, String> swaps,
    Set<int> back = const {},
    Map<int, Set<String>>? portionFor,
  }) async {
    if (!_dishSwapsOn || swaps.isEmpty) return DishSwapOutcome.refused;
    var refused = false;
    final saved = await _writeEntries(
      (current) {
        final next = EntryChoiceWriter.withSwaps(
          back.isEmpty
              ? current
              : EntryChoiceWriter.withoutSwaps(current, entryId, rows: back),
          entryId,
          recipe,
          swaps,
          portionFor: portionFor,
        );
        refused = next == null;
        return next ?? current;
      },
      errorPrefix: AppLocale.current.weeklyMenuAddRecipeFailed,
    );
    if (refused) return DishSwapOutcome.refused;
    return saved ? DishSwapOutcome.saved : DishSwapOutcome.failed;
  }

  /// What the people eating [entry]'s meal avoid, a party's guests included,
  /// for the swaps offered on it.
  /// Read when the week's marks are not there yet, so nobody is left out.
  Future<UserAllergenPreferences> avoidedAt(WeeklyMenuPlanEntry entry) async {
    final week = _trips.overlaid(_plan);
    if (week == null) return UserAllergenPreferences.none;
    final scope =
        _allergenMarks?.scopeFor(week) ?? await _allergenScope?.call(week);
    final own =
        scope?.prefsAt(entry.day, entry.meal) ?? UserAllergenPreferences.none;
    return PartyNeedsVerdict.withGuests(own, week, entry);
  }

  /// "Ta bort bytet": the dish is cooked as the recipe says on [rows], or on
  /// every row.
  Future<bool> removeSwaps(
    String entryId, {
    Set<int>? rows,
    List<EntryVariant>? only,
  }) => _writeEntries(
    (current) => EntryChoiceWriter.withoutSwaps(
      current,
      entryId,
      rows: rows,
      only: only,
    ),
    errorPrefix: AppLocale.current.weeklyMenuAddRecipeFailed,
  );

  /// Ångra for [swapRows] and [removeSwaps]: [rows] of [entryId] are cooked as
  /// [before] had them, in one save. Not behind the flag: it carries what was
  /// there.
  Future<bool> restoreSwaps(
    String entryId, {
    required Set<int> rows,
    required List<EntryVariant> before,
  }) => _writeEntries(
    (current) {
      var next = EntryChoiceWriter.withoutSwaps(current, entryId, rows: rows);
      for (final v in before) {
        if (v.kind == EntryVariantKind.unreadable ||
            v.personId != null ||
            !rows.contains(v.ingredientIndex)) {
          continue;
        }
        next = _choices.withChoice(next, entryId, v);
      }
      return next;
    },
    errorPrefix: AppLocale.current.weeklyMenuSaveFailed,
  );

  /// What [recipe] was swapped for when it was cooked in the week before this
  /// one, for a box of last week's leftovers. One read, and only when such a
  /// box is chosen.
  Future<List<EntryVariant>> swapsOfPreviousWeek(Recipe recipe) async {
    final monday = plan?.weekStartDate;
    if (monday == null) return const [BoxSwaps.unreadable];
    final read = await _service.readWeek(
      DateTime(monday.year, monday.month, monday.day - 7),
    );
    return read.readFailed
        ? const [BoxSwaps.unreadable]
        : SwappedRows.cookedIn(read.plan, recipe);
  }

  /// True only when the dish was removed and published, so a caller offers
  /// Ångra ([restoreEntry]) only then.
  Future<bool> removeEntry(String entryId) => _writeEntries(
    (current) => _service.removeEntry(plan: current, entryId: entryId),
    errorPrefix: AppLocale.current.weeklyMenuRemoveRecipeFailed,
  );

  /// Hushållet del 7: [cookId] (a member or a child's profile id, null for
  /// nobody) cooks [entryId]. True only when it changed and was published.
  Future<bool> setEntryCook(String entryId, String? cookId) => _writeEntries(
    (current) =>
        _service.setEntryCook(plan: current, entryId: entryId, cookId: cookId),
    errorPrefix: AppLocale.current.weeklyMenuSaveFailed,
  );

  /// BUT-2483 "byt tillbaka": the choice on [entryId]'s line [ingredientIndex]
  /// is taken away, so the dish reads as the recipe is written. True only
  /// when a choice was removed and published.
  Future<bool> useOriginalLine(String entryId, int ingredientIndex) =>
      _writeEntries(
        (current) => _choices.withoutChoice(current, entryId, ingredientIndex),
        errorPrefix: AppLocale.current.weeklyMenuSaveFailed,
      );

  /// BUT-2483: the choice [entry] shows under its name, if any.
  EntryChoiceNote? choiceNoteFor(WeeklyMenuPlanEntry entry) =>
      _choices.noteFor(entry, plan: _plan);

  /// Ångra for [useOriginalLine]: [variant] back on [entryId].
  Future<bool> restoreChoice(String entryId, EntryVariant variant) =>
      _writeEntries(
        (current) => _choices.withChoice(current, entryId, variant),
        errorPrefix: AppLocale.current.weeklyMenuSaveFailed,
      );

  /// The leftovers boxes made from [entry] while it is the week's middag on
  /// its day. Read before [removeEntry], whose follow takes them out or
  /// gives them another middag, so Ångra can bring them back.
  Map<BoxSlot, Lunchbox> boxesMadeFrom(WeeklyMenuPlanEntry entry) {
    final plan = _plan;
    if (plan == null ||
        entry.slot != MealSlot.middag ||
        plan.entryAt(entry.day, MealSlot.middag)?.id != entry.id) {
      return const {};
    }
    return {
      for (final MapEntry(key: at, value: box) in plan.lunchboxes.entries)
        if (box.followsMiddag && box.fromDay == entry.day) at: box,
    };
  }

  /// Ångra for [removeEntry]: [entry] back with its own id, day, meal and
  /// recipe, and [lunchboxes] ([boxesMadeFrom] before the removal) back
  /// where they still fit, in one save. False when its meal now holds
  /// another dish or a box, or the entry is still in the week.
  Future<bool> restoreEntry(
    WeeklyMenuPlanEntry entry, {
    Map<BoxSlot, Lunchbox> lunchboxes = const {},
  }) => _writeEntries(
    (current) => _service.restoreEntry(
      plan: current,
      entry: entry,
      lunchboxes: lunchboxes,
    ),
    errorPrefix: AppLocale.current.weeklyMenuAddRecipeFailed,
  );

  Future<bool> _writeEntries(
    WeeklyMenuPlan Function(WeeklyMenuPlan current) edit, {
    required String errorPrefix,
    void Function()? onPublished,
  }) async {
    if (_warmEvenings() case final same? when !await same) return false;
    final current = _plan;
    if (current == null) return false;
    var changed = false;
    final ok = await _executeWrite(() async {
      final updated = _followed(current, edit(current));
      if (isDisposed || identical(updated, current)) return;
      changed = true;
      await _publishThenSave(updated, current, onPublished: onPublished);
    }, errorPrefix: errorPrefix);
    return ok && changed;
  }

  /// Clear every entry from the visible week ("Rensa veckan" action).
  ///
  /// Snapshots both the current entries and the overflow tray before wiping so
  /// [undoClearWeek] can restore the full state within the 7-second SnackBar
  /// window. The overflow snapshot is required because clearWeek also wipes the
  /// tray — without it, undo would silently lose the overflow recipes.
  /// Returns whether the week was actually cleared. The view needs that: the
  /// success snackbar carries the "Ångra" affordance, and a refused clear arms
  /// no undo snapshot, so announcing it would offer a dead button on top of
  /// the error state.
  Future<bool> clearWeek() async {
    final current = _plan;
    if (current == null) return false;
    if (current.isEmpty &&
        _overflow.isEmpty &&
        (current.parties?.isEmpty ?? true)) {
      return false;
    }
    final previousOverflow = _tray;
    return _executeWrite(
      () async {
        final clearedPlan = _tripView
            .keepHiddenDays(current, _service.clearWeek(current))
            .withoutOrphanEvenings;
        if (isDisposed) return;
        // A clear only removes, so the same counts are the same week.
        final cleared =
            clearedPlan.entries.length == current.entries.length &&
                clearedPlan.parties?.length == current.parties?.length
            ? current
            : clearedPlan.nextRevision();
        // Snapshots read the PRE-clear values, so they are taken from `current`
        // and `_overflow` before the assignments below.
        _preClearEntries = List.unmodifiable(current.entries);
        _preClearParties = current.parties;
        _preClearOverflow = previousOverflow;
        _preClearEvenings = {
          for (final e in current.leftoverEvenings.entries)
            if (!clearedPlan.leftoverEvenings.containsKey(e.key))
              e.key: e.value,
        };
        _plan = cleared;
        final endedPair = _clearedPair = _endPairIfEmptied(cleared);
        _setTray(_OverflowTray.empty);
        notifyListeners();
        _publishInFlight = false;
        if (identical(cleared, current)) return;
        try {
          await _conflicts.save(cleared);
        } on WeekPlanConflictException catch (e) {
          // A clear that is merged keeps its Ångra armed.
          final merges = _conflicts.merges(cleared, e);
          if (!merges && !isDisposed && identical(_plan, cleared)) {
            _setTray(previousOverflow);
            _preClearEntries = null;
            _preClearOverflow = null;
          }
          if (await _conflicts.onConflict(cleared, e)) return;
          _putPairBack(endedPair);
          rethrow;
        } catch (_) {
          _putPairBack(endedPair);
          // The clear was shown before it was persisted, so a refusal puts
          // back all four pieces — plan, tray, and both halves of the undo
          // window it armed. Leaving the snapshot would offer "Ångra" for a
          // clear that never happened. Only if it is still the resident plan:
          // the user may have moved on while the refusal was in flight.
          if (!isDisposed && identical(_plan, cleared)) {
            _plan = current;
            _setTray(previousOverflow);
            _preClearEntries = null;
            _preClearOverflow = null;
            notifyListeners();
          }
          rethrow;
        }
      },
      errorPrefix: AppLocale.current.weeklyMenuClearFailed,
    );
  }

  /// Restore the entries and overflow tray present before the last [clearWeek]
  /// call. No-op if no snapshot exists (undo window expired or never set).
  /// On a household week the entries go back on top of the week as it is
  /// now, and nothing is restored when a meal a cleared dish stood at has
  /// been filled since (`HouseholdPutBack.restoreOnTop`). False then.
  Future<bool> undoClearWeek() async {
    final snapshot = _preClearEntries;
    final overflowSnapshot = _preClearOverflow;
    final current = _plan;
    if (snapshot == null || current == null) return false;
    final back = current.householdId == null
        ? _service.restoreWeek(current, snapshot, parties: _preClearParties)
        : HouseholdPutBack.restoreOnTop(
            current,
            snapshot,
            parties: _preClearParties,
          );
    if (back == null) {
      if (current.householdId != null) {
        _conflicts.refuseUndo(snapshot, _preClearParties);
      }
      return false;
    }
    final previousOverflow = _tray;
    return _executeWrite(
      () async {
        final restored = back
            .withEveningsBack(_preClearEvenings)
            .nextRevision();
        if (isDisposed) return;
        _plan = restored;
        final clearedPair = _clearedPair;
        _clearedPair = null;
        _putPairBack(clearedPair);
        // Restore the tray too — clearWeek wiped it, so undo must bring it back
        // or the overflow recipes vanish even though the user tapped "Ångra".
        _setTray(overflowSnapshot ?? _OverflowTray.empty);
        _preClearEntries = null;
        _preClearOverflow = null;
        notifyListeners();
        _publishInFlight = false;
        try {
          await _conflicts.save(restored, undoing: snapshot);
        } on WeekPlanConflictException catch (e) {
          final merges = _conflicts.merges(restored, e);
          if (!merges && !isDisposed && identical(_plan, restored)) {
            _setTray(previousOverflow);
          }
          if (await _conflicts.onConflict(restored, e)) return;
          rethrow;
        } catch (_) {
          // Shown before persisted, so a refusal puts the cleared week back
          // AND re-arms the snapshot — otherwise the user has neither their
          // week nor a second chance at "Ångra".
          if (!isDisposed && identical(_plan, restored)) {
            _plan = current;
            _setTray(previousOverflow);
            _preClearEntries = snapshot;
            _preClearOverflow = overflowSnapshot;
            _clearedPair = _endPairIfEmptied(current);
            notifyListeners();
          }
          rethrow;
        }
      },
      errorPrefix: AppLocale.current.weeklyMenuUndoClearFailed,
    );
  }

  /// The Ångra that was refused on a household week, once.
  RefusedUndo takeRefusedUndo() => _conflicts.takeRefusedUndo();

  /// "Lägg tillbaka" after a refused Ångra on week [weekId]: [entries] and
  /// [parties] go on the week as it is now, as one new change
  /// ([HouseholdPutBack.onTop]). A
  /// dish with no free meal goes to the tray. False when it did not happen.
  Future<bool> putBack(
    List<WeeklyMenuPlanEntry> entries, {
    required String weekId,
    WeekParties? parties,
  }) async {
    if (_warmEvenings() case final same? when !await same) return false;
    final current = _plan;
    final put = _putBackOf(entries, parties);
    if (current == null || current.id != weekId || put == null) return false;
    if (!_changes(put, current)) return false;
    final t = _tray;
    final noChange = identical(put.plan, current);
    return _executeWrite(() async {
      if (isDisposed) return;
      _setTray(t.withAdded(put.recipes, put.pending));
      if (put.pending.isNotEmpty) _watchPendingTray();
      notifyListeners();
      if (noChange) return;
      try {
        await _publishThenSave(_followed(current, put.plan), current);
      } catch (_) {
        if (!isDisposed) _setTray(t);
        rethrow;
      }
    }, errorPrefix: AppLocale.current.weeklyMenuSaveFailed);
  }

  /// Whether [putBack] of [entries] would change the week or the tray now.
  bool canPutBack(List<WeeklyMenuPlanEntry> entries, {WeekParties? parties}) {
    final put = _putBackOf(entries, parties);
    return put != null && _changes(put, _plan!);
  }

  PutBack? _putBackOf(
    List<WeeklyMenuPlanEntry> entries,
    WeekParties? parties,
  ) {
    final current = _plan;
    if (current == null || current.householdId == null) return null;
    final t = _tray;
    return HouseholdPutBack.onTop(
      current,
      entries,
      parties: parties,
      inTray: {for (final r in t.recipes) r.id, ...t.unresolvedIds},
      recipeFor: _recipeService.libraryRecipeById,
    );
  }

  static bool _changes(PutBack put, WeeklyMenuPlan from) =>
      !identical(put.plan, from) ||
      put.recipes.isNotEmpty ||
      put.pending.isNotEmpty;

  void _watchPendingTray() {
    _pendingTraySub ??= _recipeService.stateStream.listen(
      (_) => unawaited(_resolvePendingTray()),
    );
  }

  /// P6-U02: the visible week's placements for the merge sheet, or null
  /// when the week could not be read (a failure, never "nothing to
  /// generate").
  ///
  /// Two weeks one wish filled are read together until they are sent
  /// (BUT-2548).
  ///
  /// On the household week the trips are read once more here (hushållet del
  /// 5b), so the amounts leave out a traveller's lunch and middag. One read
  /// is for both weeks.
  Future<MenuShoppingSource?> shoppingSource() async {
    if (_readFailed) return null;
    final ownWeek = _tripView.onTrip;
    if (!ownWeek) await _trips.refresh(_plan);
    return _shoppingListGenerator.sourceForWeek(
      currentWeekStart,
      alsoWeeks: _weeksToSendToo,
      ownWeek: ownWeek,
      overlay: ownWeek ? null : (plan) => _trips.overlaid(plan) ?? plan,
    );
  }

  /// P6-U02: the pantry for the merge sheet.
  Future<MenuShoppingPantry> readPantryForShopping() =>
      _shoppingListGenerator.readPantry();

  /// Kärnflöde 8B: whether confirming the sheet updates rows [source] wrote
  /// earlier ([MenuShoppingListGenerator.weekListHasRowsFrom]).
  bool shoppingListHasRowsFrom(MenuShoppingSource source) =>
      _shoppingListGenerator.weekListHasRowsFrom(
        source.week,
        source.origin,
        ownWeek: source.ownWeek,
        alsoWeeks: _besideFirst(source),
        nothingToBuy: _bothEmpty(source),
      );

  /// Meny till lista B: the lists the sheet offers for [source]'s rows.
  MenuShoppingListTargets shoppingListTargets(MenuShoppingSource source) =>
      _shoppingListGenerator.listTargets(
        source.week,
        ownWeek: source.ownWeek,
        alsoWeeks: _besideFirst(source),
        nothingToBuy: _bothEmpty(source),
      );

  static bool _bothEmpty(MenuShoppingSource source) =>
      source.sent != null && source.isEmpty;

  static List<DateTime> _besideFirst(MenuShoppingSource source) => [
    ...?source.sent?.mondays.skip(1),
  ];

  /// Whether the visible week has been sent to a shopping list.
  bool get weekIsOnShoppingList => _shoppingListGenerator.weekHasList(
    currentWeekStart,
    ownWeek: _tripView.onTrip,
  );

  bool _mergeInFlight = false;

  /// Whether a confirmed merge is being written.
  bool get isMergingShoppingList => _mergeInFlight;

  bool _shoppingFlowRunning = false;

  /// Whether a "Till inköpslistan" flow is running: the week and pantry
  /// reads, the open sheet and the write. The FAB shows it as busy.
  bool get isShoppingFlowRunning => _shoppingFlowRunning || _mergeInFlight;

  /// P6-U02: runs [flow] unless one is already running. The guard covers
  /// the whole flow, not just the write: the reads before the sheet can take
  /// up to [MenuShoppingListGenerator.pantryReadTimeout], and a second tap
  /// then must not open a second sheet whose confirm adds the week's rows
  /// again. A second call is silence, not an error.
  Future<void> runShoppingFlow(Future<void> Function() flow) async {
    if (_shoppingFlowRunning) return;
    _shoppingFlowRunning = true;
    notifyListeners();
    try {
      await flow();
    } finally {
      _shoppingFlowRunning = false;
      if (!isDisposed) notifyListeners();
    }
  }

  /// P6-U02: writes the merge the user confirmed in the sheet. Returns the
  /// receipt, null when nothing could be written, or
  /// [shoppingMergeAlreadyRunning] when a merge is already being written: a
  /// double tap renders as silence, not an error. [targetListId] is the list
  /// picked in the sheet, null for the week's list.
  Future<MenuShoppingMergeReceipt?> applyShoppingMerge(
    MenuShoppingMergePreview merge, {
    String? targetListId,
  }) async {
    if (_mergeInFlight) return shoppingMergeAlreadyRunning;
    _mergeInFlight = true;
    notifyListeners();
    try {
      final receipt = await _shoppingListGenerator.apply(
        merge,
        targetListId: targetListId,
      );
      if (receipt != null) _pairSent(merge.source, receipt);
      return receipt;
    } catch (e) {
      AppLogger.error('Could not write the week to the shopping list', e);
      return null;
    } finally {
      _mergeInFlight = false;
      if (!isDisposed) notifyListeners();
    }
  }

  /// P6-U02: Ångra for a merge.
  Future<bool> undoShoppingMerge(MenuShoppingMergeReceipt receipt) async {
    final undone = await _shoppingListGenerator.undo(receipt);
    if (undone) _pairBackAfterSend(receipt);
    return undone;
  }

  /// Drop a recipe from the overflow tray into a slot.
  Future<void> assignFromOverflow({
    required Recipe recipe,
    required DayOfWeek day,
    required MealSlot slot,
  }) async {
    // BUT-1986: prune at publish, and put the chip back if the save is
    // refused. Waiting for the ack left the chip on screen through an offline
    // outage, so the same recipe could be dropped into a second slot. The tray
    // is the recipe's only remaining home — `_fetchWeek` does not repopulate
    // it — so the restore is what keeps a refused save from losing it.
    final before = _overflow;
    final lineage = _tray.lineage;
    final targetWeek = currentWeekStart;
    final index = before.indexWhere((r) => r.id == recipe.id);
    final pruned = before.where((r) => r.id != recipe.id).toList();
    if (pruned.length != before.length) {
      _overflow = pruned;
      notifyListeners();
    }
    final saved = await assignRecipe(day: day, slot: slot, recipe: recipe);
    if (isDisposed || saved) return;
    // BUT-2125: restore into whatever tray is resident NOW, not only the one
    // this drop pruned. The old identity test lost the recipe outright when a
    // SECOND drop pruned its own chip first: the tray was then that drop's
    // list, the test failed, and the recipe was in neither the tray nor the
    // week. The conditions below all have to hold before it goes back:
    //   - the chip was in the tray to begin with,
    //   - the resident tray is the one the chip came from (BUT-2131): a
    //     placement, a cleared week or a new generation retired it on purpose,
    //   - the user is still on the week this drop targeted,
    //   - the recipe is not already in the tray (a duplicate chip), and
    //   - no entry on the resident week carries it, which is what a later
    //     re-distribution that actually placed it would leave behind.
    if (index < 0) return;
    if (!identical(_tray.lineage, lineage)) return;
    if (currentWeekStart != targetWeek) return;
    if (_overflow.any((r) => r.id == recipe.id)) return;
    final placed = _plan?.entries.any((e) => e.recipeId == recipe.id) ?? false;
    if (placed) return;
    final restored = List<Recipe>.of(_overflow);
    restored.insert(index.clamp(0, restored.length), recipe);
    _overflow = restored;
    notifyListeners();
  }

  /// Distributes the tray's recipes into the week after the one that had no
  /// room, the same way a generation is distributed (from Monday, occupied
  /// places are left alone).
  ///
  /// Publish first, like every write here (BUT-1975): the tray changes at
  /// once and a refused save puts it back. Returns how many recipes moved,
  /// or null when nothing was done or the save was refused.
  ///
  /// Brickan C: with [recipeId] only that dish is distributed. The rest of
  /// the tray, its reason included, stays as it is, so next week is still
  /// offered for the others; a dish that found no place there stays too
  /// and nothing is written (0).
  Future<int?> placeOverflowInNextWeek({
    String? recipeId,
    DateTime? now,
  }) async {
    final reason = _tray.reason;
    if (_tripView.onTrip ||
        _overflow.isEmpty ||
        reason == null ||
        !reason.nextWeekOffered) {
      return null;
    }
    if (recipeId != null && !_overflow.any((r) => r.id == recipeId)) {
      return null;
    }
    if (!_nextWeekNotPassed(reason, now ?? clock.now())) return null;
    if (_applyInFlight) return null;
    _applyInFlight = true;
    final target = reason.nextWeekStart;
    final before = _tray;
    final toPlace = [
      for (final recipe in before.recipes)
        if (recipeId == null || recipe.id == recipeId) recipe,
    ];
    int? moved;
    _OverflowTray? oneDishPrev;
    var oneDishRevision = -1;
    void rollBack() {
      if (oneDishPrev == null) return _setTray(before);
      if (_trayRevision == oneDishRevision) return _setTray(oneDishPrev!);
      final index = before.recipes.indexWhere((r) => r.id == recipeId);
      _putBackTrayDish(before.recipes[index], index, before.lineage);
    }

    final ok = await _executeWrite(
      () async {
        final dislikesByMember = await _readDislikesOrNone();
        final read = await _service.readWeek(target);
        if (isDisposed) return;
        if (read.readFailed) throw StateError(weeklyPlanReadFailedMessage);
        final allowedAt = await _allowedAtFor(read.plan, target);
        if (isDisposed) return;
        final generated = <String, List<Recipe>>{};
        for (final recipe in toPlace) {
          final mealType = before.mealTypes[recipe.id] ?? recipe.mealType;
          (generated[mealType] ??= []).add(recipe);
        }
        final result = _service.distributeFromGeneratedMenu(
          generated: generated,
          weekStart: target,
          existing: read.plan,
          now: now,
          dislikes: _dislikesFor(read.plan, dislikesByMember),
          allowedAt: allowedAt,
        );
        if (isDisposed) return;
        final rest = result.overflow;
        moved = toPlace.length - rest.length;
        if (recipeId != null) {
          if (moved == 0) return;
          oneDishPrev = _tray;
          _setTray(
            _tray.withRecipes([
              for (final recipe in _tray.recipes)
                if (recipe.id != recipeId) recipe,
            ]),
          );
          oneDishRevision = _trayRevision;
        } else {
          _setTray(
            _OverflowTray(
              recipes: List.unmodifiable(rest),
              mealTypes: before.mealTypes,
              reason: WeeklyMenuOverflowReason(
                weekStart: target,
                nextWeekOffered: false,
                allergenBlocked:
                    result.overflowReason?.allergenBlocked ?? false,
              ),
              total: before.total,
              unresolvedIds: rest.isEmpty ? const [] : before.unresolvedIds,
              lineage: before.lineage,
            ),
          );
        }
        final showsTarget = _plan?.weekStartDate == target;
        final previousPlan = _plan;
        final next = _choices.apply(result.plan, read.plan).nextRevision();
        if (showsTarget) _plan = next;
        notifyListeners();
        try {
          await _conflicts.save(next);
        } on WeekPlanConflictException catch (e) {
          if (_conflicts.merges(next, e) &&
              await _conflicts.onConflict(next, e)) {
            return;
          }
          if (!isDisposed) {
            rollBack();
            notifyListeners();
          }
          unawaited(_conflicts.onConflict(next, e));
          rethrow;
        } catch (_) {
          if (!isDisposed) {
            rollBack();
            if (showsTarget && identical(_plan, next)) {
              _plan = previousPlan;
            }
            notifyListeners();
          }
          rethrow;
        }
      },
      errorPrefix: AppLocale.current.weeklyMenuSaveFailed,
      guarded: false,
    );
    _applyInFlight = false;
    if (!isDisposed) notifyListeners();
    return ok ? moved : null;
  }

  /// Q5-01 = A (produktbeslut 2026-09-24): the tray's "Släng resten". The
  /// tray comes back quietly (P5-U24) and this is how it leaves without
  /// being placed. The recipes themselves stay in Mina recept; only the
  /// tray, and its copy on this device, goes.
  ///
  /// Data disappears, so it is class 1: immediate, with a 7 s Ångra
  /// Returns the tray as it was, for
  /// [undoDiscardOverflow], or null when there was nothing to discard.
  OverflowTrayDiscard? discardOverflow() {
    if (_overflow.isEmpty && _tray.unresolvedIds.isEmpty) return null;
    final tray = _tray;
    _setTray(_OverflowTray.empty);
    notifyListeners();
    return OverflowTrayDiscard._(tray, _trayRevision);
  }

  /// Ångra for [discardOverflow]: the tray comes back as it was. A tray that
  /// has been set again since (a new generation or placement, even one that
  /// left it empty) is newer and is left alone, so Ångra never overwrites
  /// it. Returns whether the tray came back.
  bool undoDiscardOverflow(OverflowTrayDiscard discarded) {
    if (isDisposed) return false;
    if (_trayRevision != discarded._revision) return false;
    if (_overflow.isNotEmpty || _tray.unresolvedIds.isNotEmpty) return false;
    _setTray(discarded._tray);
    if (discarded._tray.unresolvedIds.isNotEmpty) {
      _watchPendingTray();
    }
    notifyListeners();
    return true;
  }

  /// Does nothing when this session already changed the
  /// tray, so a restore never overwrites a newer tray.
  ///
  /// An id the recipe list cannot answer for right now is NOT treated as a
  /// deleted recipe: the list may simply not have loaded yet (cold start,
  /// web). The device copy is left exactly as it was, the chip is hidden
  /// until the list answers, and [_resolvePendingTray] brings it back when
  /// the recipe list changes.
  ///
  /// BUT-2345: every dish comes back through the allergen-safe pool, the
  /// same way a weekly-menu draft does. One that no longer passes is removed
  /// from the tray and counted on [trayDroppedAsUnsafe]; the recipe itself
  /// stays in the collection. While the pool cannot be read, nothing is
  /// shown and the device copy is kept for the next try.
  Future<void> restoreOverflowTray() async {
    final owner = _service.overflowTrayOwnerId;
    if (owner == null) return;
    final kept = await _trayStore.load(owner);
    if (kept == null || isDisposed || _trayTouched) return;
    final sorted = await _sortAgainstSafePool(kept.recipeIds);
    if (isDisposed || _trayTouched) return;
    _tray = _OverflowTray(
      recipes: List.unmodifiable(sorted.safe),
      mealTypes: kept.mealTypes,
      reason: kept.reason,
      total: _totalWithout(kept.total, sorted.unsafe),
      unresolvedIds: List.unmodifiable(sorted.pending),
    );
    if (sorted.pending.isNotEmpty) {
      _watchPendingTray();
    }
    _reportUnsafe(sorted.unsafe);
    notifyListeners();
  }

  /// P5-U24: moves ids the recipe list now answers for from the hidden
  /// pending set back into the tray. The set of ids kept on the device does
  /// not change unless one of them failed the allergen check (BUT-2345).
  Future<void> _resolvePendingTray() async {
    if (isDisposed || _resolvingPendingTray) return;
    final pending = _tray.unresolvedIds;
    if (pending.isEmpty) {
      _stopPendingTray();
      return;
    }
    if (!pending.any((id) => _recipeService.libraryRecipeById(id) != null)) {
      return;
    }
    final revision = _trayRevision;
    _resolvingPendingTray = true;
    final OverflowPoolSort sorted;
    try {
      sorted = await _sortAgainstSafePool(pending);
    } finally {
      _resolvingPendingTray = false;
    }
    // The tray changed while the pool was read: its pending ids may be gone.
    if (isDisposed || revision != _trayRevision) return;
    if (sorted.safe.isEmpty && sorted.unsafe.isEmpty) return;
    _tray = _OverflowTray(
      recipes: List.unmodifiable([..._tray.recipes, ...sorted.safe]),
      mealTypes: _tray.mealTypes,
      reason: _tray.reason,
      total: _totalWithout(_tray.total, sorted.unsafe),
      unresolvedIds: List.unmodifiable(sorted.pending),
      lineage: _tray.lineage,
    );
    if (sorted.pending.isEmpty) _stopPendingTray();
    _reportUnsafe(sorted.unsafe);
    notifyListeners();
  }

  bool _resolvingPendingTray = false;

  /// Splits kept ids into dishes that pass the household pool, dishes that
  /// no longer do, and ids still waiting for the recipe list.
  ///
  /// [recipeFor] answers for an id; the recipe list by default.
  Future<OverflowPoolSort> _sortAgainstSafePool(
    List<String> ids, {
    Recipe? Function(String id)? recipeFor,
  }) => OverflowPoolSort.of(
    ids,
    readPool: _safePool,
    recipeFor: recipeFor ?? _recipeService.libraryRecipeById,
  );

  static int _totalWithout(int total, List<String> unsafe) =>
      total - unsafe.length < 0 ? 0 : total - unsafe.length;

  /// Removed dishes leave the device copy too, so they are counted once.
  void _reportUnsafe(List<String> unsafe) {
    if (unsafe.isEmpty) return;
    _persistTray();
    _trayDropped.add(unsafe.length);
  }

  void _stopPendingTray() {
    unawaited(_pendingTraySub?.cancel());
    _pendingTraySub = null;
  }

  @override
  void dispose() {
    _trips.dispose();
    _tripView.dispose();
    _allergenMarks?.dispose();
    _fixedDayMarks?.dispose();
    unawaited(_recipesForMarksSub?.cancel());
    CorrectionTrust.changes.removeListener(notifyListeners);
    _stopPendingTray();
    unawaited(_weekWritesSub.cancel());
    unawaited(_revisionsSub?.cancel());
    _conflicts.dispose();
    unawaited(_trayDropped.close());
    super.dispose();
  }

  /// Sets the tray and keeps it on this device (P5-U24).
  void _setTray(_OverflowTray tray) {
    _trayRevision++;
    _trayTouched = true;
    _tray = tray;
    _persistTray();
  }

  void _persistTray() {
    final owner = _service.overflowTrayOwnerId;
    if (owner == null) return;
    final tray = _tray;
    // Ids still waiting for the recipe list are kept with the rest; they
    // go only when the visible tray is emptied (withRecipes drops them).
    final ids = [for (final r in tray.recipes) r.id, ...tray.unresolvedIds];
    if (tray.unresolvedIds.isEmpty) _stopPendingTray();
    unawaited(
      _trayStore.save(
        owner,
        ids.isEmpty
            ? null
            : WeeklyMenuOverflowTraySnapshot(
                recipeIds: ids,
                mealTypes: {
                  for (final id in ids)
                    if (tray.mealTypes[id] != null) id: tray.mealTypes[id]!,
                },
                total: tray.total,
                savedAt: clock.now(),
                reason: tray.reason,
              ),
      ),
    );
  }

  /// The meal type each overflowed recipe was generated for. A result built
  /// without them (older callers) falls back to the generated map's keys.
  static Map<String, String> _mealTypesFor(
    WeeklyMenuDistributionResult result,
    Map<String, List<Recipe>> generated,
  ) {
    if (result.overflowMealTypes.isNotEmpty) return result.overflowMealTypes;
    return {
      for (final entry in generated.entries)
        for (final recipe in entry.value) recipe.id: entry.key,
    };
  }

  /// BUT-1043: copy every entry from the visible week into the following
  /// ISO week, surfacing the additive, duplicate-skipping `copyWeek` service
  /// primitive as a UI action ("Kopiera denna vecka → nästa vecka").
  ///
  /// Returns the number of entries copied (0 when the next week already has
  /// all of them / this week is empty), or null when the call failed — the
  /// view distinguishes "nothing to copy" (count 0) from an error (null).
  /// Does NOT navigate to next week; the user stays on the current week so
  /// the copy is a non-disruptive background action.
  Future<int?> copyWeekToNext() async {
    if (_readFailed || !wholeWeekToolsOn) return null;
    final from = currentWeekStart;
    final to = from.add(const Duration(days: 7));
    int? copied;
    final ok = await _executeWrite(
      () async {
        final scopeOf = _allergenScope;
        final evenings =
            scopeOf != null &&
            _leftoverDinnersOn() &&
            await _leftoverDinnersWanted();
        copied = await _service.copyWeek(
          fromWeekStart: from,
          toWeekStart: to,
          leftoverRules: evenings
              ? (week) => _leftoverRulesFor(week, scopeOf)
              : null,
        );
      },
      errorPrefix: AppLocale.current.weeklyMenuCopyToNextFailed,
      guarded: false,
    );
    if (!ok) return null;
    return copied;
  }

  /// The rules for evenings of leftovers in [week], which is not the one on
  /// screen: those who eat then, with their trips, and what they avoid.
  Future<LeftoverDinnerRules> _leftoverRulesFor(
    WeeklyMenuPlan week,
    Future<MealAllergenScope> Function(WeeklyMenuPlan plan) scopeOf,
  ) async {
    final scope = await scopeOf(_trips.overlaid(week)!);
    return _evenings.judge
        .withPrefs((_, day) => scope.knownPrefsAt(day, MealSlot.middag))
        .rules();
  }

  /// BUT-1043: enter multi-select mode with an empty selection (header
  /// "Välj flera att flytta" button). Cells then toggle selection on tap.
  /// No-op if already selecting.
  void beginSelection() {
    if (_selectionMode) return;
    _selectionMode = true;
    notifyListeners();
  }

  /// Toggle [entryId] in the current selection. Exiting the last selection
  /// also leaves selection mode so the cells revert to navigate-on-tap.
  void toggleSelection(String entryId) {
    if (_selectedEntryIds.contains(entryId)) {
      _selectedEntryIds.remove(entryId);
    } else {
      _selectedEntryIds.add(entryId);
    }
    if (_selectedEntryIds.isEmpty) _selectionMode = false;
    notifyListeners();
  }

  /// Cancel selection mode and clear every selected id.
  void clearSelection() {
    if (!_selectionMode && _selectedEntryIds.isEmpty) return;
    _selectionMode = false;
    _selectedEntryIds.clear();
    notifyListeners();
  }

  /// The dishes and boxes [bulkMoveSelected] would give guests with needs, to
  /// ask about first. Worked out from the week on screen, so it needs no
  /// connection.
  List<GuestDish> guestDishesOfBulkMove({
    required DayOfWeek toDay,
    required MealSlot toSlot,
  }) {
    final current = _plan;
    if (current == null || !_hasGuestNeeds(current)) return const [];
    return _newGuestDishes(
      current,
      _service
          .movedTogether(
            plan: current,
            entryIds: _selectedEntryIds.toList(growable: false),
            toDay: toDay,
            toSlot: toSlot,
          )
          .plan,
    );
  }

  /// [guestDishesOfBulkMove] for [moveBox], which can also bring what the box
  /// trades places with.
  List<GuestDish> guestDishesOfBoxMove(BoxSlot from, BoxSlot to) {
    final current = _plan;
    if (current == null || !_hasGuestNeeds(current)) return const [];
    return _newGuestDishes(
      current,
      _service.moveBox(plan: current, from: from, to: to),
    );
  }

  /// What [moved] gives the guests once its boxes have followed their middag.
  List<GuestDish> _newGuestDishes(
    WeeklyMenuPlan current,
    WeeklyMenuPlan moved, {
    Set<String> also = const {},
  }) => newGuestDishes(
    before: current,
    after: LunchboxFollow.apply(
      before: current,
      after: moved,
      suitsLunchbox: _suitsLunchbox,
      recipeFor: _recipeService.libraryRecipeById,
    ).plan,
    recipeFor: _recipeService.libraryRecipeById,
    also: also,
  );

  /// [guestDishesOfBulkMove] for [moveEntry] of [entry], whose move can bring
  /// a second dish to a party's day by trading places with it.
  List<GuestDish> guestDishesOfMove(
    WeeklyMenuPlanEntry entry, {
    required DayOfWeek toDay,
    required MealSlot toSlot,
  }) {
    final current = _plan;
    if (current == null ||
        !_hasGuestNeeds(current) ||
        !current.entries.any((e) => e.id == entry.id)) {
      return const [];
    }
    return _newGuestDishes(
      current,
      _service.moveEntry(
        plan: current,
        entryId: entry.id,
        toDay: toDay,
        toSlot: toSlot,
      ),
      // A dish that becomes the main one is asked about whatever it was
      // before, a starter of the same party too.
      also: {
        if (current.makesPartyMain(entry, toDay, toSlot)) entry.id,
      },
    );
  }

  static bool _hasGuestNeeds(WeeklyMenuPlan plan) =>
      plan.parties?.values.any((needs) => needs.isNotEmpty) ?? false;

  /// BUT-1043: move every selected entry to (toDay, toSlot) in a single
  /// persisted write via the service's `bulkMoveEntries`, then refresh the
  /// in-memory plan and leave selection mode. Returns the number moved, or
  /// null on failure (view shows an error). A no-op selection returns 0.
  Future<int?> bulkMoveSelected({
    required DayOfWeek toDay,
    required MealSlot toSlot,
  }) async {
    if (_readFailed || !wholeWeekToolsOn) return null;
    if (_selectedEntryIds.isEmpty) return 0;
    final ids = _selectedEntryIds.toList(growable: false);
    final weekStart = currentWeekStart;
    if (_warmEvenings() case final same? when !await same) return null;
    int? moved;
    final ok = await _executeWrite(
      () async {
        moved = await _service.bulkMoveEntries(
          weekStart: weekStart,
          entryIds: ids,
          toDay: toDay,
          toSlot: toSlot,
          adjust: _followedAndSettled,
        );
        if (isDisposed) return;
        // Re-read so the calendar reflects the persisted layout. The plan's
        // weekStart hasn't changed, so loadWeek would short-circuit — force
        // a fetch.
        await _fetchWeek(weekStart);
      },
      errorPrefix: AppLocale.current.weeklyMenuMoveFailed,
      guarded: false,
    );
    if (!ok) _lastLunchboxChange = null;
    // Clear selection regardless of outcome — a failed move shouldn't leave
    // the user trapped in selection mode over a now-uncertain plan.
    _selectionMode = false;
    _selectedEntryIds.clear();
    if (isDisposed) return null;
    notifyListeners();
    if (!ok) return null;
    return moved;
  }
}

/// P5-U23/U24: the overflow tray's state. Immutable, so a rollback can put
/// the whole tray back in one assignment.
/// Q5-01: a tray that "Släng resten" took away, held for its Ångra.
class OverflowTrayDiscard {
  const OverflowTrayDiscard._(this._tray, this._revision);

  final _OverflowTray _tray;

  /// The tray's revision right after the discard.
  final int _revision;

  /// How many recipes the tray showed ("3 rätter slängdes ur brickan").
  int get count => _tray.recipes.length;
}

/// What became of the dishes asked for next week in the latest suggestion.
typedef _DishWishReceipt = ({
  int placed,
  List<String> waiting,
  List<String> unsuited,
  List<String> unchecked,
});

const _DishWishReceipt _noDishWishes = (
  placed: 0,
  waiting: [],
  unsuited: [],
  unchecked: [],
);

class _OverflowTray {
  _OverflowTray({
    required this.recipes,
    this.mealTypes = const {},
    this.reason,
    this.total = 0,
    this.unresolvedIds = const [],
    Object? lineage,
    this.displacedTitle,
    this.placing = false,
  }) : lineage = lineage ?? Object();

  /// "Jag placerar själv" (Malin 2026-12-07): the tray holds a suggestion
  /// the user places by hand, so the calendar lights the places it fits.
  /// Not kept on the device.
  final bool placing;

  /// Brickan C: the week dish the latest "Ersätt" put in the tray, for the
  /// tray's "… fick lämna veckan". Any other change to the tray drops it.
  final String? displacedTitle;

  /// A fresh empty tray. Each call starts a new [lineage], so an emptying
  /// that retires the tray is never mistaken for a drop that pruned it.
  static _OverflowTray get empty => _OverflowTray(recipes: const []);

  /// BUT-2131: shared by every tray derived from one generation, placement
  /// or restore, and by nothing else. A drop's refusal puts its chip back
  /// only while the resident tray carries the lineage the chip came from.
  final Object lineage;

  /// P5-U24: kept ids the recipe list could not answer for yet. Hidden from
  /// the tray, never dropped as "deleted" (see restoreOverflowTray).
  final List<String> unresolvedIds;

  final List<Recipe> recipes;
  final Map<String, String> mealTypes;
  final WeeklyMenuOverflowReason? reason;
  final int total;

  /// Emptying the visible tray empties it for good: pending ids go too.
  _OverflowTray withRecipes(List<Recipe> next) => _OverflowTray(
    recipes: List.unmodifiable(next),
    mealTypes: mealTypes,
    reason: reason,
    total: total,
    unresolvedIds: next.isEmpty ? const [] : unresolvedIds,
    lineage: lineage,
    placing: placing,
  );

  /// Dishes put back that had no free meal; [waiting] are ids whose recipe
  /// this device cannot read yet.
  _OverflowTray withAdded(List<Recipe> added, List<String> waiting) =>
      _OverflowTray(
        recipes: List.unmodifiable([...recipes, ...added]),
        mealTypes: mealTypes,
        reason: reason,
        total: total + added.length,
        unresolvedIds: List.unmodifiable([...unresolvedIds, ...waiting]),
        lineage: lineage,
      );
}
