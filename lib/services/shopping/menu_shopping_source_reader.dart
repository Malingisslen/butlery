// lib/services/shopping/menu_shopping_source_reader.dart

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';

/// The read half of `MenuShoppingListGenerator`: what the week menu asks to
/// buy, and what the pantry already holds. Writes nothing.
class MenuShoppingSourceReader {
  MenuShoppingSourceReader(this._links, {required this.logName});

  final MenuShoppingLinks _links;

  /// The generator's service name, so warnings read as before the split.
  final String logName;

  /// How long a pantry read may take before the merge goes on without it.
  static const Duration pantryReadTimeout = Duration(seconds: 10);

  /// The week's placements. Throws when the week could not be read; an empty
  /// source means there is nothing to generate.
  Future<MenuShoppingSource> readWeek(DateTime date) async {
    final menuService = _links.menuPlans();
    final recipeService = _links.recipes();

    // BUT-1962: `getWeek` answers a failed read with an empty plan, which
    // would read as "your week has no meals" for a week we never read.
    final read = await menuService.readWeek(date);
    if (read.readFailed) {
      throw StateError(
        'Refusing to generate a shopping list: the week could not be read',
      );
    }
    final plan = read.plan;
    if (plan.entries.isEmpty && plan.lunchboxes.isEmpty) {
      return MenuShoppingSource(
        week: date,
        placements: const [],
        recipeCount: 0,
      );
    }

    // BUT-1613: resolve each DISTINCT recipe once (no repeat lookups), but
    // scale + aggregate PER PLACEMENT. The same recipe planned at two
    // (day, slot) cells contributes its ingredients twice — each scaled to
    // that meal's present count.
    final distinctIds = {
      ...plan.entries.map((e) => e.recipeId),
      ...LunchboxShoppingPortions.recipeIdsOf(plan),
    };
    final recipeById = <String, Recipe>{};
    for (final id in distinctIds) {
      final resolved = recipeService.getRecipeById(id);
      if (resolved != null) recipeById[id] = resolved;
    }
    final unresolved = distinctIds.length - recipeById.length;
    if (unresolved > 0) {
      AppLogger.warning(
        '$logName: $unresolved of ${distinctIds.length} menu recipes '
        'could not be resolved — list generated from the rest',
      );
    }

    final boxes = LunchboxShoppingPortions.of(plan, (id) => recipeById[id]);
    var scaledMeals = 0;
    final placements = <ScaledRecipe>[];
    final slots = <ShoppingPlacementSlot>[];
    for (final entry in plan.entries) {
      final recipe = recipeById[entry.recipeId];
      if (recipe == null) continue; // unresolved — already counted above
      final factor = _presenceFactor(plan, entry, recipe);
      if (factor != 1.0) scaledMeals++;
      placements.add((
        recipe: recipe,
        factor: factor + _lunchboxFactor(entry, recipe, boxes),
      ));
      slots.add((day: entry.day, meal: _mealOf(entry.slot)));
    }
    placements.addAll(boxes.placements);
    slots.addAll([
      for (final day in boxes.placementDays)
        (day: day, meal: ShoppingOriginMeal.lunchbox),
    ]);
    return MenuShoppingSource(
      week: date,
      placements: List.unmodifiable(placements),
      slots: List.unmodifiable(slots),
      recipeCount: recipeById.length,
      unresolvedRecipes: unresolved,
      scaledMeals: scaledMeals,
      lunchboxPortions: boxes.portions,
    );
  }

  /// The generated menu in list mode (not yet placed in a week): each dish
  /// once, at its authored amounts. Its rows land in the list of the week
  /// [week] falls in.
  static MenuShoppingSource sourceForMenu(
    Map<String, List<Recipe>> menu,
    DateTime week,
  ) {
    final placements = <ScaledRecipe>[
      for (final recipes in menu.values)
        for (final recipe in recipes) (recipe: recipe, factor: 1.0),
    ];
    return MenuShoppingSource(
      week: week,
      placements: List.unmodifiable(placements),
      recipeCount: placements.map((p) => p.recipe.id).toSet().length,
      origin: ShoppingRowOrigin.menu,
    );
  }

  /// Reads the signed-in user's pantry. A failed or slow read gives
  /// [MenuShoppingPantry.unavailable]: the list is then made without pantry
  /// deduction, and the sheet says so with a way to try again
  Future<MenuShoppingPantry> readPantry() async {
    try {
      final userId = _links.auth().currentUserId;
      if (userId == null) return const MenuShoppingPantry.read([]);
      final items = await _links
          .pantry()
          .watchAll(userId)
          .first
          .timeout(pantryReadTimeout);
      return MenuShoppingPantry.read(List.unmodifiable(items));
    } catch (e) {
      AppLogger.warning(
        '$logName: the pantry could not be read — the list is made '
        'without pantry deduction ($e)',
      );
      return const MenuShoppingPantry.unavailable();
    }
  }

  /// BUT-1613: the presence-derived scale factor for one plan entry. Returns
  /// 1.0 (no scaling — buy/cook the authored amount) when:
  /// - the slot is övrigt with no "Vilka äter?" count (snacks/baking are eaten
  ///   by the whole household regardless of who's home — the BUT-1611→BUT-1625
  ///   exemption, applied to quantities here rather than candidate scoping);
  /// - the recipe has no usable authored serving count (can't form a ratio —
  ///   the same guard cooking mode uses, BUT-1322); or
  /// - presence is unset/empty, so [WeeklyMenuPlan.servingsFor] falls back to
  ///   the recipe's own portions (→ factor 1.0).
  /// Otherwise factor = [WeeklyMenuPlan.servingsFor] / authored portions.
  double _presenceFactor(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    Recipe recipe,
  ) {
    final counted = plan.eaterCountFor(entry.day, entry.slot) != null;
    if (entry.slot.isMulti && !counted) return 1.0; // övrigt
    final portions = recipe.portions;
    if (portions == null || portions <= 0) return 1.0;
    final servings = plan.servingsFor(
      entry.day,
      entry.slot,
      fallback: portions,
    );
    return servings / portions;
  }

  static ShoppingOriginMeal _mealOf(MealSlot slot) => switch (slot) {
    MealSlot.lunch => ShoppingOriginMeal.lunch,
    MealSlot.middag => ShoppingOriginMeal.middag,
    MealSlot.ovrigt => ShoppingOriginMeal.ovrigt,
  };

  /// BUT-2486: what leftovers boxes add to a middag's factor, kept apart from
  /// presence so "Mängderna följer vilka som är hemma" stays about presence.
  double _lunchboxFactor(
    WeeklyMenuPlanEntry entry,
    Recipe recipe,
    LunchboxShoppingPortions boxes,
  ) {
    if (entry.slot != MealSlot.middag) return 0;
    final extra = boxes.extraMiddagPortions[entry.day];
    final portions = recipe.portions;
    if (extra == null || portions == null || portions <= 0) return 0;
    return extra / portions;
  }
}
