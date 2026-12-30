// lib/services/shopping/menu_shopping_source_reader.dart

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/services/shopping/lunchbox_shopping_portions.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_links.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/menu_week_placements.dart';
import 'package:butlery/services/shopping/week_list_reconciler.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';

/// Lays something over a week in memory before its amounts are computed;
/// the result is read, never saved.
typedef MenuWeekOverlay = WeeklyMenuPlan Function(WeeklyMenuPlan plan);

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
  /// source means there is nothing to generate. [ownWeek] reads the person's
  /// own week whatever week they plan in otherwise ("Min resa").
  ///
  /// [overlay] lays the household members' trips over the week read
  /// (hushållet del 5b): on a traveller's lunch and middag the amounts
  /// follow the members home without them, as "Vilka äter?" counts them,
  /// and a stored count stands. Not on [ownWeek]: on "Min resa" the person
  /// shops for their own trip days.
  Future<MenuShoppingSource> readWeek(
    DateTime date, {
    bool ownWeek = false,
    MenuWeekOverlay? overlay,
  }) async {
    final menuService = _links.menuPlans();
    final recipeService = _links.recipes();

    // BUT-1962: `getWeek` answers a failed read with an empty plan, which
    // would read as "your week has no meals" for a week we never read.
    final read = ownWeek
        ? await menuService.readOwnWeek(date)
        : await menuService.readWeek(date);
    if (read.readFailed) {
      throw StateError(
        'Refusing to generate a shopping list: the week could not be read',
      );
    }
    final plan = overlay == null || ownWeek ? read.plan : overlay(read.plan);
    if (plan.entries.isEmpty && plan.lunchboxes.isEmpty) {
      return MenuShoppingSource(
        week: date,
        placements: const [],
        recipeCount: 0,
        ownWeek: ownWeek,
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
      final resolved = recipeService.libraryRecipeById(id);
      if (resolved != null) recipeById[id] = resolved;
    }
    // BUT-2561: a household week holds other members' dishes, which are
    // not in the person's own recipes; the dish names its owner.
    final tried = <String>{};
    for (final entry in plan.entries) {
      final owner = entry.recipeOwnerId;
      if (owner == null || recipeById.containsKey(entry.recipeId)) continue;
      if (!tried.add(entry.recipeId)) continue;
      try {
        final fetched = await recipeService.fetchFriendRecipe(
          ownerId: owner,
          recipeId: entry.recipeId,
        );
        if (fetched != null) recipeById[entry.recipeId] = fetched;
      } catch (e) {
        AppLogger.warning(
          '$logName: a household dish could not be read '
          '(${e.runtimeType}) — left out of the list',
        );
      }
    }
    final unresolved = distinctIds.length - recipeById.length;
    if (unresolved > 0) {
      AppLogger.warning(
        '$logName: $unresolved of ${distinctIds.length} menu recipes '
        'could not be resolved — list generated from the rest',
      );
    }

    final boxes = LunchboxShoppingPortions.of(
      plan,
      (id) => recipeById[id],
      householdSize: _links.householdSize?.call(plan),
    );
    final week = MenuWeekPlacements.of(
      plan,
      recipeById,
      boxes,
      household: await _householdOf(plan),
    );
    return MenuShoppingSource(
      week: date,
      placements: week.placements,
      slots: week.slots,
      choices: week.choices,
      recipeCount: recipeById.length,
      unresolvedRecipes: unresolved,
      scaledMeals: week.scaledMeals,
      lunchboxPortions: boxes.portions,
      ownWeek: ownWeek,
    );
  }

  /// Throws when the week holds a swap on someone's portion and the household
  /// could not be read: a list without the swap would take its rows off a list
  /// that has them.
  Future<PortionHousehold> _householdOf(WeeklyMenuPlan plan) async {
    final carries = plan.entries.any(
      (e) => e.variants.any((v) => v.isPortionSwap),
    );
    if (!carries) return PortionHousehold.off;
    final household = await _links.portionHousehold?.call(plan);
    if (household == null) {
      throw StateError(
        'Refusing to generate a shopping list: the household could not be read',
      );
    }
    return household;
  }

  /// The generated menu in list mode (not yet placed in a week): each dish
  /// once, at its authored amounts. Its rows land in the list of the week
  /// [week] falls in. [variantsByRecipe] carries any explicit swaps or choices
  /// per recipe id, and [avoided] fills in choices for choice lines not already
  /// covered by [variantsByRecipe].
  static MenuShoppingSource sourceForMenu(
    Map<String, List<Recipe>> menu,
    DateTime week, {
    Map<String, List<EntryVariant>> variantsByRecipe = const {},
    UserAllergenPreferences? avoided,
  }) {
    final placements = <ScaledRecipe>[
      for (final recipes in menu.values)
        for (final recipe in recipes) (recipe: recipe, factor: 1.0),
    ];
    final hasAvoided =
        avoided != null &&
        (avoided.trackedAllergens.isNotEmpty ||
            avoided.trackedDietary.isNotEmpty);
    final choices = variantsByRecipe.isEmpty && !hasAvoided
        ? null
        : List<List<EntryVariant>>.unmodifiable([
            for (final p in placements)
              _variantsForMenuRecipe(
                p.recipe,
                variantsByRecipe[p.recipe.id] ?? const [],
                hasAvoided ? avoided : null,
              ),
          ]);
    return MenuShoppingSource(
      week: week,
      placements: List.unmodifiable(placements),
      choices: choices,
      recipeCount: placements.map((p) => p.recipe.id).toSet().length,
      origin: ShoppingRowOrigin.menu,
    );
  }

  static List<EntryVariant> _variantsForMenuRecipe(
    Recipe recipe,
    List<EntryVariant> explicit,
    UserAllergenPreferences? avoided,
  ) {
    if (avoided == null) return explicit;
    final cooked = SwappedRows.shown(recipe, explicit);
    final derived = EntryChoiceWriter.choicesFor(
      cooked,
      allergens: avoided.trackedAllergens,
      diets: avoided.trackedDietary,
    );
    if (derived.isEmpty) return explicit;
    final covered = {for (final v in explicit) v.ingredientIndex};
    return List.unmodifiable([
      ...explicit,
      for (final v in derived)
        if (!covered.contains(v.ingredientIndex)) v,
    ]);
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
}
