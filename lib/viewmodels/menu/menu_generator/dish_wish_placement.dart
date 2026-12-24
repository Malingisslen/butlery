/// The household's dish wishes in the household week's suggestion (hushållet
/// del 6b): read once when an adult asks for a suggestion, never when a week
/// is opened (read budget H-74).
library;

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/dish_familiarity.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_prefs.dart';
import 'package:butlery/viewmodels/menu/menu_generator/shared_household_pool.dart';

/// What the placement put in a suggestion.
class DishWishPlacementResult {
  const DishWishPlacementResult({this.householdId, this.placed = const []});

  static const DishWishPlacementResult none = DishWishPlacementResult();

  /// The household whose wishes were read; null when none were.
  final String? householdId;

  /// The wishes whose dish went into the suggestion, in placement order.
  final List<HouseholdDishWish> placed;

  /// The wishes placed in the suggestion, before any later edit.
  int get count => placed.length;

  /// [entries] with `proposedBy` and `votedInBy` (the account hearts) of the
  /// placed wish whose dish an entry holds, matched on recipe id and owner.
  List<WeeklyMenuPlanEntry> stamp(List<WeeklyMenuPlanEntry> entries) {
    if (placed.isEmpty) return entries;
    return [
      for (final entry in entries) _stamped(entry) ?? entry,
    ];
  }

  /// [plan] with the entries not in [before] stamped, when [plan] is the
  /// week of the household whose wishes were placed; otherwise [plan].
  WeeklyMenuPlan stampPlaced(WeeklyMenuPlan plan, Set<String> before) {
    if (placed.isEmpty || householdId == null) return plan;
    if (plan.householdId != householdId) return plan;
    return plan.copyWith(
      entries: [
        for (final entry in plan.entries)
          before.contains(entry.id) ? entry : _stamped(entry) ?? entry,
      ],
    );
  }

  /// The placed wishes whose dish is among [plan]'s entries not in
  /// [before], when [plan] is the week of the household whose wishes were
  /// placed: a wished dish swapped out before it was placed is not counted.
  int countPlaced(WeeklyMenuPlan plan, Set<String> before) {
    if (placed.isEmpty || householdId == null) return 0;
    if (plan.householdId != householdId) return 0;
    final added = [
      for (final entry in plan.entries)
        if (!before.contains(entry.id)) entry,
    ];
    return placed.where((w) => added.any((e) => _holds(e, w))).length;
  }

  static bool _holds(WeeklyMenuPlanEntry entry, HouseholdDishWish wish) =>
      wish.recipeId == entry.recipeId &&
      (entry.recipeOwnerId == null ||
          entry.recipeOwnerId == wish.recipeOwnerId);

  WeeklyMenuPlanEntry? _stamped(WeeklyMenuPlanEntry entry) {
    final wish = placed.firstWhereOrNull((w) => _holds(entry, w));
    if (wish == null) return null;
    return entry.copyWith(
      proposedBy: wish.proposedBy,
      votedInBy: List.unmodifiable(wish.votedInBy),
    );
  }
}

/// A suggestion with the wishes placed, and what was placed.
typedef DishWishPlaced = ({
  Map<String, List<Recipe>> menu,
  DishWishPlacementResult result,
});

/// Puts wished dishes on the suggestion's free middag places, after the
/// fixed days: most hearts first, then the oldest. A wish whose recipe
/// cannot be read, or does not pass the whole household's allergens and
/// diets by the shared pool's strict check ([SharedHouseholdPool.admit]), is
/// skipped and stays for a later week. A wish whose dish is already in the
/// week is left alone, and one whose dish stands in a saved household week
/// from this week on is deleted: the save that took it did not get to.
class DishWishPlacement {
  DishWishPlacement({
    required this.householdIdFor,
    this.wishes,
    required this.sharedPool,
    required this.readRecipe,
    required this.householdPrefs,
    required this.handOut,
    required this.dayPins,
    required this.currentUserId,
    this.weekWish,
    this.eatenIds = const {},
    DateTime Function()? now,
  }) : _now = now ?? clock.now;

  /// The household whose week is planned, or null for a person's own week,
  /// someone who is not an adult or anything else that takes no wishes.
  final Future<String?> Function() householdIdFor;

  /// Null when the wish service is not registered: no wishes then.
  final HouseholdDishWishService? wishes;

  /// The other adults' recipes shared with the household (already read for
  /// the suggestion's pool, so no extra read).
  final Future<List<Recipe>> Function() sharedPool;

  /// The recipe [recipeId] of [ownerId]: the person's own from memory,
  /// another member's with one read. Null when it cannot be read.
  final Future<Recipe?> Function(String ownerId, String recipeId) readRecipe;

  /// Marks another member's recipe as handed out
  /// ([HouseholdRecipePoolService.markHandedOut]), so a menu the person saves
  /// or sends leaves it out. Null: another member's recipe is never placed.
  final void Function(String ownerId, String recipeId)? handOut;

  /// What the whole household avoids; null when that is not known.
  final Future<UserAllergenPreferences?> Function() householdPrefs;

  /// The day pins the suggestion was generated with.
  final Future<List<DayPin>> Function() dayPins;
  final String? currentUserId;

  /// What the suggestion was asked to be: a wished dish that does not follow it
  /// waits for a later week.
  final Future<WeekWish> Function()? weekWish;

  /// Dishes that are not brand new though nobody pressed "Lagat"
  /// ([DishFamiliarities.of]).
  final Set<String> eatenIds;
  final DateTime Function() _now;

  /// The wiring the menu generator uses.
  factory DishWishPlacement.fromLocator({
    required OwnProfileReader users,
    required MenuService menuService,
    required UnifiedRecipeService recipeService,
    required String prompt,
    required MenuWeekScope? scope,
    required bool ownWeek,
    Set<String> eatenIds = const {},
  }) {
    final profile = users.currentUserProfile;
    final uid = profile?.uid;
    final weekScope = ServiceLocator.tryGet<HouseholdWeekScope>();
    final pool = ServiceLocator.tryGet<HouseholdRecipePoolService>();
    final wishService = ServiceLocator.tryGet<HouseholdDishWishService>();
    // The shared pool's gate: an adult with the household allergen filter
    // on and a household to union, on their own (the household's) week.
    final takesWishes =
        ownWeek &&
        scope != null &&
        uid != null &&
        weekScope != null &&
        wishService != null &&
        (profile?.isAccountAdult ?? false) &&
        profile!.useHouseholdAllergens &&
        (ServiceLocator.tryGet<HouseholdService>()?.hasHousehold ?? false);
    return DishWishPlacement(
      householdIdFor: () async =>
          takesWishes ? weekScope.householdIdFor(uid) : null,
      wishes: wishService,
      sharedPool: () async =>
          uid == null || pool == null ? const [] : pool.sharedRecipesFor(uid),
      readRecipe: (ownerId, recipeId) async => ownerId == uid
          ? recipeService.getRecipeById(recipeId)
          : recipeService.fetchFriendRecipe(
              ownerId: ownerId,
              recipeId: recipeId,
            ),
      householdPrefs: () async =>
          (await MenuPoolPrefs.resolveHousehold(users)).$1,
      handOut: pool?.markHandedOut,
      dayPins: () async =>
          (await menuService.parsePrompt(prompt, scope: scope))?.dayPins ??
          const [],
      currentUserId: uid,
      weekWish: () => WeekWishes.read([prompt], menuService.loadLexicon),
      eatenIds: eatenIds,
    );
  }

  /// [generated] with the wishes placed. Never throws: anything that fails
  /// leaves the suggestion as it was.
  Future<DishWishPlaced> place(
    Map<String, List<Recipe>> generated, {
    MenuWeekScope? scope,
  }) async {
    try {
      return await _place(generated, scope);
    } catch (e, stack) {
      AppLogger.error(
        'Dish wish placement skipped',
        e,
        'DishWishPlacement',
        stack,
      );
      return (menu: generated, result: DishWishPlacementResult.none);
    }
  }

  Future<DishWishPlaced> _place(
    Map<String, List<Recipe>> generated,
    MenuWeekScope? scope,
  ) async {
    final unchanged = (menu: generated, result: DishWishPlacementResult.none);
    final key = generated.keys.firstWhereOrNull(
      (k) => mapMealTypeToSlot(k) == MealSlot.middag,
    );
    if (key == null || (generated[key]?.isEmpty ?? true)) return unchanged;
    final wishes = this.wishes;
    if (wishes == null) return unchanged;
    final householdId = await householdIdFor();
    if (householdId == null) return unchanged;

    final inWeek = scope?.excludeRecipeIds ?? const <String>{};
    var candidates = [
      for (final wish in await wishes.list(householdId))
        if (!inWeek.contains(wish.recipeId)) wish,
    ];
    if (candidates.isEmpty) return _read(householdId, generated);
    final standing = await wishes.standingInSavedWeeks(
      householdId,
      now: _now(),
    );
    final taken = {
      for (final w in candidates)
        if (standing.contains(w.id)) w.id,
    };
    if (taken.isNotEmpty) {
      await wishes.deleteWishes(householdId, taken);
      candidates = [
        for (final w in candidates)
          if (!taken.contains(w.id)) w,
      ];
    }
    if (candidates.isEmpty) return _read(householdId, generated);

    final dishes = generated[key]!;
    final pinTaken = _takenByPins(await dayPins(), key, dishes);
    final fill = [
      for (final r in dishes)
        if (!pinTaken.contains(r.id)) r,
    ];
    final capacity = _capacity(scope, pinTaken.length, fill.length);
    if (capacity == 0) return _read(householdId, generated);

    final elsewhere = {
      for (final e in generated.entries)
        for (final r in e.value)
          if (e.key != key || pinTaken.contains(r.id)) r.id,
    };
    final prefs = await householdPrefs();
    if (prefs == null) return _read(householdId, generated);
    final shared = await sharedPool();
    final weekWish = await this.weekWish?.call() ?? WeekWish.none;
    final placed = <HouseholdDishWish>[];
    final placedRecipes = <Recipe>[];
    for (final wish in candidates) {
      if (placed.length >= capacity) break;
      if (elsewhere.contains(wish.recipeId)) continue;
      final foreign = wish.recipeOwnerId != currentUserId;
      if (foreign && handOut == null) continue;
      final recipe = await _recipeFor(wish, shared);
      if (recipe == null) continue;
      if (SharedHouseholdPool.admit(
        [recipe],
        prefs,
        ownIds: const {},
      ).isEmpty) {
        continue;
      }
      if (!weekWish.fits(recipe, MealSlot.middag) ||
          !(scope?.admits?.call(recipe) ?? true)) {
        continue;
      }
      if (foreign) handOut!(wish.recipeOwnerId, wish.recipeId);
      placed.add(wish);
      placedRecipes.add(recipe);
    }
    if (placed.isEmpty) return _read(householdId, generated);

    final newFill = _fillWith(placedRecipes, fill);
    return (
      menu: {
        for (final e in generated.entries)
          e.key: e.key == key
              ? [
                  for (final r in dishes)
                    if (pinTaken.contains(r.id)) r,
                  ...newFill,
                ]
              : e.value,
      },
      result: DishWishPlacementResult(
        householdId: householdId,
        placed: List.unmodifiable(placed),
      ),
    );
  }

  /// [fill] with [placed] first. Each wish takes the place of a drawn dish,
  /// so the week asks for as many dishes as before; a wish the generator also
  /// drew keeps one. A brand new wished dish takes a drawn brand new one's
  /// place first, so the wish does not add to the week's new dishes.
  List<Recipe> _fillWith(List<Recipe> placed, List<Recipe> fill) {
    bool isFresh(Recipe r) =>
        DishFamiliarities.of(r, eatenIds: eatenIds) == DishFamiliarity.fresh;
    final drawnIds = {for (final r in fill) r.id};
    final placedIds = {for (final r in placed) r.id};
    final rest = [
      for (final r in fill)
        if (!placedIds.contains(r.id)) r,
    ];
    for (final wished in placed) {
      if (drawnIds.contains(wished.id) || rest.isEmpty) continue;
      final at = isFresh(wished) ? rest.lastIndexWhere(isFresh) : -1;
      rest.removeAt(at < 0 ? rest.length - 1 : at);
    }
    return [...placed, ...rest];
  }

  static DishWishPlaced _read(
    String householdId,
    Map<String, List<Recipe>> generated,
  ) => (
    menu: generated,
    result: DishWishPlacementResult(householdId: householdId),
  );

  /// The dishes the day pins take when the week is placed, found the way
  /// `DayPinPlacement.place` scans [dishes]: a rule pin the first dish that
  /// meets its constraint, a typed pin the first with its tags. The
  /// generator draws the pins' dishes first, so placing the wishes after
  /// these leaves every pin its own dish.
  static Set<String> _takenByPins(
    List<DayPin> pins,
    String key,
    List<Recipe> dishes,
  ) {
    final taken = <String>{};
    for (final pin in pins) {
      if (pin.mealType != key) continue;
      final match = dishes.firstWhereOrNull(
        (r) =>
            !taken.contains(r.id) &&
            (pin.fromRule
                ? MenuService.matchesConstraint(r, pin.constraint)
                : pin.constraint.requiredTags.isEmpty ||
                      (r.tagResult?.hasAllTags(pin.constraint.requiredTags) ??
                          false)),
      );
      if (match != null) taken.add(match.id);
    }
    return taken;
  }

  /// The middag places the fill can still give a wish: the week's middag
  /// days from the day it is counted from, less the pinned ones, and never
  /// more than the dishes the fill holds.
  static int _capacity(MenuWeekScope? scope, int pinned, int fillLength) {
    if (scope == null) return fillLength;
    final days = scope.dinnerDays.where((d) => d >= scope.fromWeekday).length;
    final free = days - pinned;
    if (free <= 0) return 0;
    return free < fillLength ? free : fillLength;
  }

  /// The wish's recipe: from the household's shared pool when it is there,
  /// otherwise read from its owner. Null when it cannot be read or is not
  /// the recipe the wish names, so the dish is never stamped with the wrong
  /// owner.
  Future<Recipe?> _recipeFor(
    HouseholdDishWish wish,
    List<Recipe> shared,
  ) async {
    final pooled = shared.firstWhereOrNull(
      (r) => r.id == wish.recipeId && r.ownerUid == wish.recipeOwnerId,
    );
    Recipe? recipe = pooled;
    if (recipe == null) {
      try {
        recipe = await readRecipe(wish.recipeOwnerId, wish.recipeId);
      } catch (e) {
        AppLogger.warning(
          'Wished recipe unreadable (${e.runtimeType})',
          'DishWishPlacement',
        );
        return null;
      }
    }
    if (recipe == null || recipe.id != wish.recipeId) return null;
    final owner = recipe.ownerUid ?? currentUserId;
    return owner == wish.recipeOwnerId ? recipe : null;
  }
}
