// lib/viewmodels/menu/meal_allergen_scope.dart

import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/menu/present_diner_prefs_resolver.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';
import 'package:butlery/viewmodels/menu/portion_household_reader.dart';

part 'meal_portion_verdicts.dart';

/// Which allergens a dish has to avoid at each meal of one week (BUT-2362).
///
/// Every meal follows the whole household unless the per-meal choice is on
/// and the week says who is away at that lunch or middag; then that meal
/// follows everyone else. Övrigt always follows the whole household. Built
/// fresh for each placement and each calendar read, never persisted.
class MealAllergenScope {
  MealAllergenScope({
    required this.household,
    Map<(DayOfWeek, MealSlot), UserAllergenPreferences> byMeal = const {},
    Map<BoxSlot, LunchboxTakerPrefs> byLunchbox = const {},
    this.isComplete = true,
    this.portions,
  }) : _byMeal = byMeal,
       _byLunchbox = byLunchbox;

  /// What the whole household avoids: the same set menu generation filters by.
  final UserAllergenPreferences household;

  /// Whether what everyone in the household avoids was read. When false,
  /// [household] holds the common-allergen floor for whoever was not.
  final bool isComplete;

  /// Who may get a swap on their own portion (BUT-2488 del 5). Null when that
  /// is not known: a dish with such a swap is then free only of what every
  /// portion of it is free of.
  final PortionHousehold? portions;

  final Map<(DayOfWeek, MealSlot), UserAllergenPreferences> _byMeal;

  final Map<BoxSlot, LunchboxTakerPrefs> _byLunchbox;

  /// Whether any meal follows fewer people than the whole household.
  bool get isScoped => _byMeal.isNotEmpty;

  UserAllergenPreferences prefsAt(DayOfWeek day, MealSlot slot) =>
      slot.isMulti ? household : (_byMeal[(day, slot)] ?? household);

  /// [prefsAt], or null when someone eating that meal could not be read, for
  /// a caller that must not act on a guess.
  UserAllergenPreferences? knownPrefsAt(DayOfWeek day, MealSlot slot) =>
      (slot.isMulti ? null : _byMeal[(day, slot)]) ??
      (isComplete ? household : null);

  /// Whether everyone eating [slot] on [day] can eat [recipe], judged by the
  /// filter menu generation uses, so an unknown allergen is handled the same.
  bool safeAt(Recipe recipe, DayOfWeek day, MealSlot slot) =>
      _passes(recipe, prefsAt(day, slot));

  bool safeForHousehold(Recipe recipe) => _passes(recipe, household);

  /// Whether some [slot]-kind meal from [fromDay] on can take [recipe].
  bool safeAtSomeMeal(
    Recipe recipe,
    MealSlot slot, {
    DayOfWeek fromDay = DayOfWeek.mon,
  }) {
    if (safeForHousehold(recipe)) return true;
    if (slot.isMulti) return false;
    for (var i = fromDay.index; i < DayOfWeek.values.length; i++) {
      if (safeAt(recipe, DayOfWeek.values[i], slot)) return true;
    }
    return false;
  }

  /// The entries in [plan] the meal's filter keeps out: [unsafe] when
  /// someone eating it avoids an allergen the dish contains, [unchecked] when
  /// only an allergen nobody could check keeps it out (the user's choice to
  /// leave unknown dishes out of the menu), or a swap on it is not read yet
  /// (BUT-2488), whatever that choice says. A party's dish is also held to what
  /// its guests need ([PartyNeedsVerdict]). Unknown is never called contains
  /// (B-160, BUT-2550). An entry whose recipe [recipeFor] cannot find is not
  /// judged.
  ({Set<String> unsafe, Set<String> unchecked}) entryVerdicts(
    WeeklyMenuPlan plan,
    Recipe? Function(String recipeId) recipeFor,
  ) {
    final (:unsafe, :unchecked) = PartyNeedsVerdict.marks(plan, recipeFor);
    for (final entry in plan.entries) {
      final written = recipeFor(entry.recipeId);
      if (written == null) continue;
      switch (_judgeEntry(plan, entry, written)) {
        case _Judged.safe:
          break;
        case _Judged.unchecked:
          unchecked.add(entry.id);
        case _Judged.unsafe:
          unsafe.add(entry.id);
      }
    }
    return (unsafe: unsafe, unchecked: unchecked.difference(unsafe));
  }

  /// What [entry]'s dish is to those of the household who eat it.
  _Judged _judgeEntry(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    Recipe written,
  ) {
    final portions = _portionsOf(plan, entry, written);
    if (portions != null && portions.groups.isNotEmpty) {
      return _judgePortions(plan, entry, written, portions);
    }
    final CookedDish(:recipe, :settled) = SwappedDish.asCooked(
      written,
      portions?.rest ?? entry.variants,
    );
    final mustKnow =
        !settled && prefsAt(entry.day, entry.meal).trackedAllergens.isNotEmpty;
    if (!mustKnow && _entrySafe(this, recipe, entry)) return _Judged.safe;
    return _entrySafe(_unknownPasses, recipe, entry)
        ? _Judged.unchecked
        : _Judged.unsafe;
  }

  /// BUT-2483 D2: whether [entry]'s dish, as cooked, is safe at its own
  /// meal for what that meal avoids and for [wish], the allergens of a
  /// week's wish. A wish allergen is judged as the wish judges it: only
  /// FREE or freed by a stored choice passes, never unknown, and so is what
  /// the guests of a party need. [plan] is the week it stands in.
  bool entrySafeWith(
    Recipe recipe,
    WeeklyMenuPlanEntry entry,
    Set<String> wish, {
    required WeeklyMenuPlan plan,
  }) {
    if (PartyNeedsVerdict.worst(PartyNeedsVerdict.of(plan, entry, recipe)) !=
        PartyNeedState.free) {
      return false;
    }
    final portions = _portionsOf(plan, entry, recipe);
    if (portions != null && portions.groups.isNotEmpty) {
      return _judgePortions(plan, entry, recipe, portions, wish: wish) ==
          _Judged.safe;
    }
    final cooked = SwappedDish.asCooked(recipe, entry.variants);
    return cooked.settled && _entrySafe(this, cooked.recipe, entry, wish: wish);
  }

  /// Whether [scope] keeps [entry]'s dish in as cooked, [recipe] being that
  /// dish with its swaps made ([SwappedDish.asCooked]): an allergen the
  /// dish's stored choices make free (BUT-2483, [AllergenVerdict.forEntry])
  /// no longer keeps it out; every other allergen is judged as [safeAt] does,
  /// and each of [wish] must besides read FREE.
  static bool _entrySafe(
    MealAllergenScope scope,
    Recipe recipe,
    WeeklyMenuPlanEntry entry, {
    Set<String> wish = const {},
  }) {
    final meal = scope.prefsAt(entry.day, entry.meal);
    final prefs = wish.isEmpty
        ? meal
        : meal.copyWith(trackedAllergens: {...meal.trackedAllergens, ...wish});
    bool passes(Set<String> freed) =>
        _passes(
          recipe,
          prefs.copyWith(
            trackedAllergens: prefs.trackedAllergens.difference(freed),
          ),
        ) &&
        wish
            .difference(freed)
            .every(
              (a) =>
                  AllergenVerdict.forAllergen(recipe, a).effective ==
                  TriState.free,
            );
    final asWritten = passes(const {});
    if (asWritten || entry.variants.isEmpty) return asWritten;
    final verdict = AllergenVerdict.forEntry(
      recipe,
      entry.variants,
      allergens: prefs.trackedAllergens,
      diets: const {},
    );
    final freed = {
      for (final MapEntry(:key, :value) in verdict.allergens.entries)
        if (value.verdict == ChoiceVerdict.freeWithChoice) key,
    };
    if (freed.isEmpty) return false;
    return passes(freed);
  }

  /// This scope with every unknown allergen let through, so that what it
  /// still refuses is a dish that contains something.
  late final MealAllergenScope _unknownPasses = MealAllergenScope(
    household: _lettingUnknown(household),
    byMeal: _byMeal.map((k, v) => MapEntry(k, _lettingUnknown(v))),
    byLunchbox: _byLunchbox.map(
      (k, v) => MapEntry(
        k,
        LunchboxTakerPrefs(_lettingUnknown(v.prefs), alone: v.alone),
      ),
    ),
    isComplete: isComplete,
    portions: portions,
  );

  static UserAllergenPreferences _lettingUnknown(UserAllergenPreferences p) =>
      p.copyWith(includeUnknownInMenu: true);

  /// BUT-2486: whether everyone taking [day]'s lunchbox can eat [recipe],
  /// whichever source the box has and whether or not they ate the middag it
  /// came from. Without takers' allergens it follows the household filter.
  bool safeForLunchbox(Recipe recipe, DayOfWeek day) =>
      safeForBox(recipe, BoxSlots.lunch(day));

  /// Whether everyone eating the box at [at] can eat [recipe]. A lunch is
  /// judged as [safeForLunchbox] says. A box at middag or övrigt is eaten by
  /// whoever eats that meal, so it must pass that meal's own filter
  /// ([safeAt]) and, besides, everyone named on the box: never fewer people
  /// than a dish at the same meal (meny-inkop, 2026-11-30).
  bool safeForBox(Recipe recipe, BoxSlot at) {
    final takers = _byLunchbox[at];
    if (at.slot == MealSlot.lunch) {
      if (takers != null && takers.alone) return _passes(recipe, takers.prefs);
      if (!_passes(recipe, household)) return false;
      return takers == null || _passes(recipe, takers.prefs);
    }
    if (!safeAt(recipe, at.day, at.slot)) return false;
    return takers == null || _passes(recipe, takers.prefs);
  }

  /// The boxes of [plan] someone eating them cannot eat, and the boxes whose
  /// dish could not be judged. An unjudged box is never reported as safe.
  ({Set<BoxSlot> unsafe, Set<BoxSlot> unjudged}) lunchboxVerdicts(
    WeeklyMenuPlan plan,
    Recipe? Function(String recipeId) recipeFor,
  ) {
    final (:unsafe, unchecked: unjudged) = PartyNeedsVerdict.boxMarks(
      plan,
      recipeFor,
    );
    for (final MapEntry(key: at, value: box) in plan.lunchboxes.entries) {
      final id = box.recipeIdIn(plan);
      final written = id == null ? null : recipeFor(id);
      if (written == null) {
        unjudged.add(at);
        continue;
      }
      // A box holds the dish as it was cooked, also when the recipe has been
      // rewritten since.
      final CookedDish(:recipe, :settled) = SwappedDish.asCooked(
        written,
        box.variantsIn(plan),
        alreadyCooked: true,
      );
      final mustKnow =
          !settled &&
          (household.trackedAllergens.isNotEmpty ||
              (_byLunchbox[at]?.prefs.trackedAllergens.isNotEmpty ?? false));
      if (mustKnow || !safeForBox(recipe, at)) {
        if (_unknownPasses.safeForBox(recipe, at)) {
          unjudged.add(at);
        } else {
          unsafe.add(at);
        }
      }
    }
    return (unsafe: unsafe, unjudged: unjudged.difference(unsafe));
  }

  static bool _passes(Recipe recipe, UserAllergenPreferences prefs) =>
      MenuGenerator.filterByPrefs([recipe], prefs, allergens: true).isNotEmpty;

  /// Whether the user's per-meal choice applies: it is on, the household
  /// filter it narrows is on, and there is a household. A stored `true`
  /// without the other two is ignored.
  static bool isOn(OwnProfileReader userService) {
    final profile = userService.currentUserProfile;
    if (!(profile?.useMealAllergenScope ?? false)) return false;
    if (!(profile?.useHouseholdAllergens ?? true)) return false;
    return ServiceLocator.tryGet<HouseholdService>()?.hasHousehold ?? false;
  }

  /// The scope for [plan]. A meal whose people cannot be resolved with
  /// certainty follows the whole household; if the household itself cannot
  /// be read, every meal follows the user's own allergens plus the
  /// common-allergen floor.
  static Future<MealAllergenScope> resolve({
    required OwnProfileReader userService,
    required WeeklyMenuPlan? plan,
  }) async {
    if (userService.currentUserProfile?.useHouseholdAllergens ?? true) {
      await ServiceLocator.tryGet<HouseholdService>()?.ensureReady();
    }
    final (household, isComplete) = await _householdPrefs(userService);
    if (plan == null) {
      return MealAllergenScope(household: household, isComplete: isComplete);
    }
    final portions = await ServiceLocator.tryGet<PortionHouseholdReader>()
        ?.forPlan(plan, fresh: true);
    final scoped = isOn(userService);
    final byLunchbox = await _lunchboxTakers(plan, scoped: scoped);
    if (!scoped) {
      return MealAllergenScope(
        household: household,
        byLunchbox: byLunchbox,
        isComplete: isComplete,
        portions: portions,
      );
    }

    final accounts =
        ServiceLocator.tryGet<HouseholdService>()?.getHouseholdMemberIds() ??
        const <String>[];
    final byMeal = <(DayOfWeek, MealSlot), UserAllergenPreferences>{};
    final byAwaySet = <String, UserAllergenPreferences?>{};
    for (final day in DayOfWeek.values) {
      for (final slot in kPresenceSlots) {
        final away = plan.allergenAwayIdsFor(day, slot);
        if (away.isEmpty) continue;
        final key = (away.toList()..sort()).join('\u0000');
        final UserAllergenPreferences? prefs;
        if (byAwaySet.containsKey(key)) {
          prefs = byAwaySet[key];
        } else {
          prefs = await _homePrefsOrNull(away, accounts);
          byAwaySet[key] = prefs;
        }
        if (prefs != null) byMeal[(day, slot)] = prefs;
      }
    }
    return MealAllergenScope(
      household: household,
      byMeal: byMeal,
      byLunchbox: byLunchbox,
      isComplete: isComplete,
      portions: portions,
    );
  }

  /// The allergens of the people named on each lunchbox, read once per
  /// distinct set of takers. A box with no takers is left out and follows the
  /// household. Takers stand [alone] only when the per-meal choice is on and
  /// every one of them was read; otherwise the box must also pass the
  /// household filter, so a named taker counts even with household allergens
  /// switched off.
  static Future<Map<BoxSlot, LunchboxTakerPrefs>> _lunchboxTakers(
    WeeklyMenuPlan plan, {
    required bool scoped,
  }) async {
    if (plan.lunchboxes.isEmpty) return const {};
    final result = <BoxSlot, LunchboxTakerPrefs>{};
    final byTakerSet = <String, PresentDinerPrefs?>{};
    for (final MapEntry(key: at, value: box) in plan.lunchboxes.entries) {
      if (box.takerIds.isEmpty) continue;
      final ids = box.takerIds.toSet().toList()..sort();
      final key = ids.join('\u0000');
      final PresentDinerPrefs? read;
      if (byTakerSet.containsKey(key)) {
        read = byTakerSet[key];
      } else {
        read = await _takerPrefsOrNull(ids);
        byTakerSet[key] = read;
      }
      if (read == null) continue;
      result[at] = LunchboxTakerPrefs(
        read.preferences,
        alone: scoped && read.isComplete,
      );
    }
    return result;
  }

  /// Null only when the takers cannot be looked up at all (no household,
  /// signed out). A failure is the whole household plus the common-allergen
  /// floor, the same as a total failure on the who's-eating path (BUT-2076),
  /// even with household allergens switched off.
  static Future<PresentDinerPrefs?> _takerPrefsOrNull(List<String> ids) async {
    try {
      return await PresentDinerPrefsResolver(
        householdLinksFromLocator(),
      ).resolve(ids);
    } catch (e) {
      AppLogger.warning('Lunchbox allergen read failed (${e.runtimeType})');
      return PresentDinerPrefs(await _householdAndFloor(), isComplete: false);
    }
  }

  /// What the whole household avoids, and whether everyone in it was read.
  static Future<(UserAllergenPreferences, bool)> _householdPrefs(
    OwnProfileReader userService,
  ) async {
    try {
      final (prefs, source) = await MenuGenerator.resolveHouseholdPrefs(
        userService,
      );
      final own = userService.currentUserProfile;
      final ownRead =
          own != null &&
          (own.allergenPreferences != null || own.settingsMerged);
      return (prefs, ownRead && !source.isRosterIncomplete);
    } catch (e) {
      AppLogger.warning(
        'Meal allergen household read failed (${e.runtimeType})',
      );
      return (
        HouseholdService.widenWithSafetyFloor(
          HouseholdService.ownMenuPreferences(userService.currentUserProfile),
        ),
        false,
      );
    }
  }

  static Future<UserAllergenPreferences> _householdAndFloor() async {
    final households = ServiceLocator.tryGet<HouseholdService>();
    if (households == null) return _floorOnly;
    try {
      return HouseholdService.widenWithSafetyFloor(
        (await households.aggregateAllergenPreferences()).preferences,
      );
    } catch (e) {
      AppLogger.warning('Lunchbox household read failed (${e.runtimeType})');
      return _floorOnly;
    }
  }

  static final _floorOnly = HouseholdService.widenWithSafetyFloor(
    UserAllergenPreferences.none,
  );

  /// [resolve] with the registered [UserService], for wiring a viewmodel.
  /// With none registered every meal follows the user's own allergens and
  /// the common-allergen floor.
  static Future<MealAllergenScope> resolveFromLocator(WeeklyMenuPlan plan) {
    final users = ServiceLocator.tryGet<OwnProfileReader>();
    if (users == null) {
      return Future.value(
        MealAllergenScope(household: _floorOnly, isComplete: false),
      );
    }
    return resolve(userService: users, plan: plan);
  }

  /// What the whole household avoids, with the registered [UserService].
  static Future<UserAllergenPreferences> householdFromLocator() async {
    final users = ServiceLocator.tryGet<OwnProfileReader>();
    if (users == null) return _floorOnly;
    return (await _householdPrefs(users)).$1;
  }

  /// [isOn] with the registered [UserService]; off when there is none.
  static bool isOnFromLocator() {
    final users = ServiceLocator.tryGet<OwnProfileReader>();
    return users != null && isOn(users);
  }

  static Future<UserAllergenPreferences?> _homePrefsOrNull(
    Set<String> away,
    List<String> accounts,
  ) async {
    try {
      return await PresentDinerPrefsResolver(
        householdLinksFromLocator(),
      ).resolveAllExcept(
        away,
        householdAccountIds: accounts,
      );
    } catch (e) {
      AppLogger.warning('Meal allergen read failed (${e.runtimeType})');
      return null;
    }
  }
}

/// The allergens of the people taking one lunchbox (BUT-2486). [alone]: the
/// box is judged by these alone; otherwise also by the household filter.
class LunchboxTakerPrefs {
  const LunchboxTakerPrefs(this.prefs, {required this.alone});

  final UserAllergenPreferences prefs;
  final bool alone;
}
