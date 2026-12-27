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

import 'dart:async';

import 'package:clock/clock.dart';

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/guest_needs.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/guest_dish_verdict.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu/cook_quick_pool.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/viewmodels/hem/hem_week_saves.dart';
import 'package:butlery/viewmodels/hem/hem_dish_read.dart';
import 'package:butlery/viewmodels/base_viewmodel.dart';
import 'package:butlery/viewmodels/hem/hem_leftover_dinner.dart';
import 'package:butlery/viewmodels/hem/hem_dinner_mover.dart';
import 'package:butlery/viewmodels/hem/hem_dish_swap.dart';
import 'package:butlery/viewmodels/hem/hem_hero.dart';
import 'package:butlery/viewmodels/hem/hem_party.dart';
import 'package:butlery/viewmodels/hem/hem_suggestion_pool.dart';
import 'package:butlery/viewmodels/hem/hem_viewmodel_from_services.dart';

export 'package:butlery/viewmodels/hem/hem_dinner_mover.dart';
export 'package:butlery/viewmodels/hem/hem_dish_swap.dart';
export 'package:butlery/viewmodels/hem/hem_hero.dart';
export 'package:butlery/viewmodels/hem/hem_pantry_read.dart';
export 'package:butlery/viewmodels/hem/hem_party.dart';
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
    HemLeftoverDinner? leftoverDinner,
    NextWeekService? Function()? nextWeek,
    Future<PortionHousehold?> Function(WeeklyMenuPlan week)? portionHousehold,
    Stream<void>? weekSaved,
    bool Function() partyEnabled = partyDinnerEnabled,
  }) : _readWeek = readWeek,
       _partyEnabled = partyEnabled,
       _leftoverDinner =
           leftoverDinner ?? HemLeftoverDinner(recipeById: recipeById),
       _recipeById = recipeById,
       _isOnline = isOnline,
       _expiryRanking = HemExpiryRanking(pantry),
       _library = library,
       _householdPrefs = householdPrefs,
       _currentUserId = currentUserId,
       _replaceDish = replaceDish,
       _weekWish = weekWish,
       _cooks = HemCookRoster(householdRoster) {
    _dish = HemDishRead(pantry, portionHousehold);
    dinnerMover = HemDinnerMover(
      recipeById: recipeById,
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
      nextWeek: nextWeek,
    );
    _weekSaves = HemWeekSaves(weekSaved, () {
      if (!isDisposed && _generation > 0) unawaited(_load(keepPool: true));
    });
  }

  late final HemWeekSaves _weekSaves;

  factory HemViewModel.fromServices() => hemViewModelFromServices();

  final Future<WeeklyMenuPlanRead> Function(DateTime date) _readWeek;
  final Recipe? Function(String recipeId) _recipeById;
  final bool Function() _isOnline;
  final HemExpiryRanking _expiryRanking;
  final List<Recipe> Function()? _library;
  final Future<UserAllergenPreferences?> Function()? _householdPrefs;
  final String? Function()? _currentUserId;
  final HemReplaceDish? _replaceDish;
  final HemLeftoverDinner _leftoverDinner;
  final HemCookRoster _cooks;
  final Future<WeekWish> Function(DateTime week)? _weekWish;
  late final HemDishRead _dish;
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

  final bool Function() _partyEnabled;

  /// Tonight's party, also when no main dish is planned for it.
  HemParty? get party => hemPartyTonight(
    _plan,
    _hero,
    on: _partyEnabled(),
    recipeById: _recipeById,
  );

  /// [party] as the card last heard of it.
  HemParty? _toldParty;

  /// What the guests need when the shown dish stands on a party, for "Börja
  /// laga" (V-257).
  GuestNeeds? get guestNeeds => switch (_hero?.entry) {
    final entry? => GuestDishVerdict.needsOf(
      _plan,
      entry,
      on: _partyEnabled(),
    ),
    null => null,
  };

  /// Read from the library each time: the hero holds the recipe as it was
  /// when the week was read, before any cook since.
  bool get cookedTonight {
    final held = _hero?.recipe;
    return hemCookedTonight(
      _hero,
      plan: _plan,
      recipe: held == null ? null : _recipeById(held.id) ?? held,
      now: clock.now(),
    );
  }

  /// [cookedTonight] as the card last heard of it.
  bool _toldCooked = false;

  /// A cook was recorded or taken back from Hem. A suggestion stays as it is,
  /// so the dish just cooked is not ranked away; a planned dish rereads the
  /// week, which carries the household's mark.
  Future<void> cooksChanged() async {
    if (isDisposed) return;
    if (_hero?.isSuggestion == true) {
      notifyListeners();
    } else {
      await _load(keepPool: true);
    }
  }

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

  /// How many portions "Börja laga" cooks the shown dish in when leftovers
  /// come from it; null for every other dish.
  int? cookedPortionsOf(Recipe recipe) =>
      _leftoverDinner.batchOf(_plan, _hero?.entry, recipe);

  /// When the shown plan was last read while online. Null until then: a
  /// plan read offline comes from the device and its age is not known.
  DateTime? get fetchedAt => _fetchedAt;

  @override
  void dispose() {
    _weekSaves.dispose();
    dinnerMover.dispose();
    super.dispose();
  }

  /// Reads the week of today. A second call while one runs wins.
  Future<void> load() => _load(keepPool: false);

  /// [load] when the hero is leftovers, whose verdict depends on allergies and
  /// eaters changed elsewhere in the app. Reads nothing for any other hero.
  Future<void> rereadLeftover() async {
    if (_hero?.leftover != null) await load();
  }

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
    final leftover = picked != null && picked.isLeftovers
        ? await _leftoverDinner.read(read.plan, picked.entry.day)
        : null;
    final recipe = picked == null || picked.isLeftovers
        ? null
        : _recipeById(picked.entry.recipeId);
    final dish = picked == null || recipe == null
        ? null
        : await _dish.read(read.plan, picked.entry, recipe);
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
        : leftover != null
        ? HemHero.leftovers(
            // The library may have changed during the reads above.
            _leftoverDinner.seen(read.plan, leftover.day) ?? leftover,
            isTonight: picked.isTonight,
          )
        : HemHero(
            entry: picked.entry,
            isTonight: picked.isTonight,
            recipe: recipe,
            variants: dish?.variants,
            allInPantry: dish?.allInPantry ?? false,
          );
    if (online) _fetchedAt = now;
    _status = HemPlanStatus.ready;
    // Before the notify, so the next later dinner is not drawn in between.
    if (_leftTonight != null) await _showSuggestion();
    if (isDisposed || generation != _generation) return;
    _toldParty = party;
    _toldCooked = cookedTonight;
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
  /// of the library. The party's other dishes are judged by the library too,
  /// and one of them can change what the card warns of.
  Future<void> resolveRecipe() async {
    final hero = _hero;
    if (party case final now when now != _toldParty) {
      _toldParty = now;
      notifyListeners();
    }
    if (cookedTonight != _toldCooked) {
      _toldCooked = !_toldCooked;
      notifyListeners();
    }
    if (hero == null) {
      await _suggest();
      return;
    }
    final entry = hero.entry;
    if (hero.isSuggestion) return;
    if (entry != null) {
      await _fillRecipe(hero, entry);
    } else {
      final changed = _leftoverDinner.changed(_plan, hero.leftover!);
      if (changed != null) {
        _hero = HemHero.leftovers(changed, isTonight: hero.isTonight);
        notifyListeners();
      }
    }
    await _suggest();
  }

  Future<void> _fillRecipe(HemHero hero, WeeklyMenuPlanEntry entry) async {
    if (_resolving || hero.recipe != null) return;
    final recipe = _recipeById(entry.recipeId);
    final plan = _plan;
    if (recipe == null || plan == null) return;
    final generation = _generation;
    _resolving = true;
    final ({bool allInPantry, List<EntryVariant> variants}) dish;
    try {
      dish = await _dish.read(plan, entry, recipe);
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
      variants: dish.variants,
      allInPantry: dish.allInPantry,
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
    final leftover = _hero?.leftover;
    final dish = _hero?.entry ?? leftover?.dish;
    final writes = leftover == null ? _replaceDish : _leftoverDinner.replace;
    return dish != null && writes != null && _dishCandidates(dish).isNotEmpty;
  }

  List<Recipe> _dishCandidates(WeeklyMenuPlanEntry entry) => hemSwapCandidates(
    _cooks.poolFor(_suggestionPool, entry.cookId),
    fits: (r) =>
        _wish.fits(r, entry.meal) &&
        PartyNeedsVerdict.allows(_plan, r, entry.day, entry.meal),
    currentRecipeId: entry.recipeId,
    inWeek: _weekRecipeIds,
  );

  /// "Byt rätt": the planned dish becomes the next recipe of the safe pool,
  /// in the week itself. The result carries what Ångra
  /// ([undoDishSwap]) needs. On an evening of leftovers the recipe is cooked
  /// instead of them.
  Future<HemSwapResult> swapPlannedDish() async {
    final leftover = _hero?.leftover;
    final entry = _hero?.entry ?? leftover?.dish;
    final weekOf = _weekOf;
    if (entry == null || weekOf == null || _swappingDish) {
      return const HemSwapResult(HemSwapStatus.unchanged);
    }
    // Hem stays loaded while the week gets a new wish in Meny.
    _wish = await _weekWish?.call(weekOf) ?? WeekWish.none;
    final candidates = _dishCandidates(entry);
    if (candidates.isEmpty) return const HemSwapResult(HemSwapStatus.unchanged);
    final at = (hemDayNumber(clock.now()) + _dishSkip) % candidates.length;
    HemDishSwap? swap;
    final HemSwapStatus status;
    if (leftover == null) {
      swap = hemDishSwapTo(weekOf, entry, candidates[at]);
      status = await _writeDish(swap);
    } else {
      status = await _writing(() async {
        final done = await _leftoverDinner.replace?.call(
          _plan!,
          leftover,
          candidates[at],
        );
        swap = done?.swap;
        return done?.write ?? HemDishWrite.changed;
      });
    }
    if (status != HemSwapStatus.swapped) return HemSwapResult(status);
    _dishSkip++;
    return HemSwapResult(status, swap);
  }

  /// Ångra for [swapPlannedDish]: the previous recipe back, only while the
  /// dish still holds the one the swap put there.
  Future<HemSwapStatus> undoDishSwap(HemDishSwap swap) =>
      swap is HemLeftoverSwap
      ? _writing(
          () async =>
              await _leftoverDinner.undo?.call(swap) ?? HemDishWrite.changed,
        )
      : _writeDish(swap.reversed);

  Future<HemSwapStatus> _writeDish(HemDishSwap swap) => _writing(
    () async => await _replaceDish?.call(swap) ?? HemDishWrite.changed,
  );

  Future<HemSwapStatus> _writing(Future<HemDishWrite> Function() write) async {
    if (_swappingDish) return HemSwapStatus.unchanged;
    _swappingDish = true;
    HemSwapStatus status;
    try {
      status = switch (await write()) {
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
    final tonight = DayOfWeek.fromDateTime(clock.now());
    final pool = [
      for (final r in suggestions.without(left))
        if (PartyNeedsVerdict.allows(_plan, r, tonight, MealSlot.middag)) r,
    ];
    if (pool.isEmpty) return;
    final generation = _generation;
    // Started before the ranking so both share one pantry read.
    final pantry = _dish.pantryItems();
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
}
