/// The dishes asked for next week in a suggestion: the household's dish wishes
/// (hushållet del 6b), read once when an adult asks for a suggestion, never
/// when a week is opened (read budget H-74), and the person's own recipes
/// marked "Ta med nästa vecka", which cost no read (BUT-2541).
library;

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/menu_week_scope.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart' show MealSlot;
import 'package:butlery/models/recipe/recipe_ownership.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/services/family/household_dish_wish_service.dart';
import 'package:butlery/services/family/household_recipe_pool_service.dart';
import 'package:butlery/services/household_service.dart';
import 'package:butlery/services/menu/dish_familiarity.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/own_next_week_marks.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/menu/week_wishes.dart';
import 'package:butlery/services/menu_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement_result.dart';
import 'package:butlery/viewmodels/menu/menu_generator/menu_pool_prefs.dart';
import 'package:butlery/viewmodels/menu/menu_generator/shared_household_pool.dart';

export 'package:butlery/viewmodels/menu/menu_generator/dish_wish_placement_result.dart';

/// A suggestion with the wishes placed, and what was placed.
typedef DishWishPlaced = ({
  Map<String, List<Recipe>> menu,
  DishWishPlacementResult result,
});

/// Puts wished dishes on the suggestion's free middag places, after the
/// fixed days: most hearts first, then the oldest. A wish whose recipe
/// cannot be read, or does not pass the whole household's allergens and
/// diets by the shared pool's strict check ([SharedHouseholdPool.suits]), is
/// skipped and stays for a later week. A wish whose dish is already in the
/// week is left alone, and one a saved household week has taken is deleted:
/// the save that took it did not get to.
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
    this.ownMarks,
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

  /// The person's own recipes marked for next week, from memory. A mark counts
  /// as one heart; a wish for the same recipe goes before it.
  final List<Recipe> Function()? ownMarks;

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

  /// The wiring the menu generator uses. [poolPrefs] is what the suggestion
  /// was filtered by, when that was the whole household's allergens and diets;
  /// null has them read again.
  factory DishWishPlacement.fromLocator({
    required OwnProfileReader users,
    required MenuService menuService,
    required UnifiedRecipeService recipeService,
    required String prompt,
    required MenuWeekScope? scope,
    required bool ownWeek,
    UserAllergenPreferences? poolPrefs,
    Set<String> eatenIds = const {},
  }) {
    final profile = users.currentUserProfile;
    final uid = profile?.uid;
    final weekScope = ServiceLocator.tryGet<HouseholdWeekScope>();
    final pool = ServiceLocator.tryGet<HouseholdRecipePoolService>();
    final wishService = ServiceLocator.tryGet<HouseholdDishWishService>();
    // The shared pool's gate: an adult with the household allergen filter
    // on and a household to union, on their own (the household's) week.
    final takesAny = ownWeek && (scope?.takesWishes ?? false) && uid != null;
    final takesWishes =
        takesAny &&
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
          poolPrefs ?? (await MenuPoolPrefs.resolveHousehold(users)).$1,
      ownMarks: !takesAny
          ? null
          : () => [
              for (final r in recipeService.recipes)
                if (r.nextWeekAt != null && OwnNextWeekMarks.isOwn(r, uid)) r,
            ],
      handOut: pool?.markHandedOut,
      dayPins: () async =>
          (await menuService.parsePrompt(prompt, scope: scope))?.dayPins ??
          const [],
      currentUserId: uid,
      weekWish: () => WeekWishes.ofPrompt(prompt, menuService),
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

    // A dish in the other week of a wish for two is planned already.
    final inWeek = {...?scope?.excludeRecipeIds, ...?scope?.repeatRecipeIds};
    final householdId = await householdIdFor();
    final wished = householdId == null
        ? const <HouseholdDishWish>[]
        : await _wishesOf(householdId, inWeek);
    final marks = _marksBeside(wished, inWeek);
    final candidates = marks.isEmpty
        ? wished
        : HouseholdDishWish.ordered([...wished, ...marks.keys]);
    if (candidates.isEmpty) return _read(householdId, generated);

    final dishes = generated[key]!;
    final pinTaken = _takenByPins(await dayPins(), key, dishes);
    final fill = [
      for (final r in dishes)
        if (!pinTaken.contains(r.id)) r,
    ];
    final capacity = _capacity(scope, pinTaken.length, fill.length);
    final elsewhere = {
      for (final e in generated.entries)
        for (final r in e.value)
          if (e.key != key || pinTaken.contains(r.id)) r.id,
    };
    final prefs = await householdPrefs();
    final shared = householdId == null ? const <Recipe>[] : await sharedPool();
    final weekWish = await this.weekWish?.call() ?? WeekWish.none;
    final placed = <HouseholdDishWish>[];
    final placedRecipes = <Recipe>[];
    final waiting = <HouseholdDishWish>[];
    final unsuited = <HouseholdDishWish>[];
    final unchecked = <HouseholdDishWish>[];
    for (final wish in candidates) {
      if (elsewhere.contains(wish.recipeId)) continue;
      final full = placed.length >= capacity;
      final foreign = wish.recipeOwnerId != currentUserId;
      // Another member's recipe may cost a read, so none without a place.
      if (full && foreign) {
        waiting.add(wish);
        continue;
      }
      final recipe = foreign && handOut == null
          ? null
          : marks[wish] ?? await _recipeFor(wish, shared);
      if (recipe == null || prefs == null) {
        unchecked.add(wish);
        continue;
      }
      switch (SharedHouseholdPool.suits(recipe, prefs, own: !foreign)) {
        case DishSuits.no:
          unsuited.add(wish);
          continue;
        case DishSuits.unsure:
          unchecked.add(wish);
          continue;
        case DishSuits.yes:
      }
      if (full ||
          !weekWish.fits(recipe, MealSlot.middag) ||
          !(scope?.admits?.call(recipe) ?? true)) {
        waiting.add(wish);
        continue;
      }
      if (foreign) handOut!(wish.recipeOwnerId, wish.recipeId);
      placed.add(wish);
      placedRecipes.add(recipe);
    }

    final newFill = _fillWith(placedRecipes, fill);
    final menu = placed.isEmpty
        ? generated
        : {
            for (final e in generated.entries)
              e.key: e.key == key
                  ? [
                      for (final r in dishes)
                        if (pinTaken.contains(r.id)) r,
                      ...newFill,
                    ]
                  : e.value,
          };
    // The generator can have drawn a dish on its own: it comes along then.
    final coming = {
      for (final dishes in menu.values)
        for (final r in dishes) r.id,
    };
    List<String> titles(List<HouseholdDishWish> wishes) => List.unmodifiable([
      for (final w in wishes)
        if (!coming.contains(w.recipeId)) w.recipeTitle,
    ]);
    return (
      menu: menu,
      result: DishWishPlacementResult(
        householdId: householdId,
        placed: List.unmodifiable([
          for (final w in placed)
            if (!marks.containsKey(w)) w,
        ]),
        placedMarks: List.unmodifiable([
          for (final w in placed)
            if (marks.containsKey(w))
              (recipeId: w.recipeId, title: w.recipeTitle),
        ]),
        waitingTitles: titles(waiting),
        unsuitedTitles: titles(unsuited),
        uncheckedTitles: titles(unchecked),
      ),
    );
  }

  /// [householdId]'s wishes not in the week yet, less those a saved week has
  /// already taken, which are deleted.
  Future<List<HouseholdDishWish>> _wishesOf(
    String householdId,
    Set<String> inWeek,
  ) async {
    final wishes = this.wishes;
    if (wishes == null) return const [];
    final candidates = [
      for (final wish in await wishes.list(householdId))
        if (!inWeek.contains(wish.recipeId)) wish,
    ];
    if (candidates.isEmpty) return candidates;
    final taken = await wishes.fulfilledIn(
      householdId,
      candidates,
      now: _now(),
    );
    if (taken.isEmpty) return candidates;
    await wishes.deleteWishes(householdId, taken);
    return [
      for (final w in candidates)
        if (!taken.contains(w.id)) w,
    ];
  }

  /// The person's fresh own marks as wishes with one heart, each with its
  /// recipe, without those in the week or among [wished].
  Map<HouseholdDishWish, Recipe> _marksBeside(
    List<HouseholdDishWish> wished,
    Set<String> inWeek,
  ) {
    final me = currentUserId;
    final recipes = ownMarks?.call() ?? const <Recipe>[];
    if (me == null || recipes.isEmpty) return const {};
    final wishedIds = {for (final w in wished) w.id};
    final now = _now();
    final marks = Map<HouseholdDishWish, Recipe>.identity();
    for (final recipe in recipes) {
      final id = HouseholdDishWish.idFor(me, recipe.id);
      if (inWeek.contains(recipe.id) || wishedIds.contains(id)) continue;
      final wish = HouseholdDishWish(
        id: id,
        recipeId: recipe.id,
        recipeOwnerId: me,
        recipeTitle: recipe.title,
        votedInBy: [me],
        createdAt: recipe.nextWeekAt,
      );
      if (wish.isFresh(now)) marks[wish] = recipe;
    }
    return marks;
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
    String? householdId,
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
