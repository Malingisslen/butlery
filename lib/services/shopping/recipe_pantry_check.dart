// lib/services/shopping/recipe_pantry_check.dart
//
// Q4-03 = A (produktbeslut 2026-09-24): the recipe's add-to-shopping-list
// button says "Lägg {n} varor i inköpslistan", counting the ingredients the
// pantry does not already cover (content-style-guide.md:76). The count and
// what the button then adds come from one computation, so they always agree.

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/services/ingredients/ingredient_identity.dart';
import 'package:butlery/services/pantry/food_keeping.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/pantry/pantry_unit_factor.dart';
import 'package:butlery/services/shopping/menu_shopping_aggregator.dart';
import 'package:butlery/services/shopping/menu_shopping_merge.dart';
import 'package:butlery/services/shopping/shopping_line_cleaner.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';

/// Q4-03: what a recipe's items come to against the pantry.
@immutable
class RecipePantryResult {
  const RecipePantryResult({
    required this.toBuy,
    required this.coveredAtHome,
    required this.lessened,
  });

  /// The items to add.
  final List<UnifiedShoppingItem> toBuy;

  /// Names left off because enough is at home ("raden
  /// visas i 'Har hemma'").
  final List<String> coveredAtHome;

  /// Names added with less than the recipe asks for, because some is at
  /// home.
  final List<String> lessened;
}

/// Q4-03: what of a recipe has to be bought.
class RecipePantryCheck {
  const RecipePantryCheck._();

  /// [recipe] at [portions] against [pantry], counted exactly as the week
  /// menu counts its shopping list (kärnflöde steg 8C): the recipe is one
  /// placement for [MenuShoppingAggregator], and its rows go through
  /// [MenuShoppingMergePlanner.againstPantry]. An empty [pantry] subtracts
  /// nothing. With [variants] the dish is bought as the week cooks it (swaps
  /// and chosen alternatives included).
  static RecipePantryResult check(
    Recipe recipe, {
    required int portions,
    double? batchFactor,
    List<PantryItem> pantry = const [],
    List<EntryVariant> variants = const [],
  }) {
    final choices = variants.isEmpty
        ? null
        : [
            SwappedRows.sharedAt(
              SwappedRows.unreadAsOne(recipe, variants, portions),
              portions,
            ),
          ];
    final aggregation = MenuShoppingAggregator.aggregateForMerge(
      [(recipe: recipe, factor: _factor(recipe, portions, batchFactor))],
      choices: choices,
    );
    final pass = MenuShoppingMergePlanner.againstPantry(
      aggregation.items,
      pantry,
    );
    return RecipePantryResult(
      toBuy: List.unmodifiable([for (final line in pass.lines) line.toItem()]),
      coveredAtHome: pass.coveredAtHome,
      lessened: pass.lessened,
    );
  }

  /// Whether everything [recipe] needs is in [pantry] ("allt i skafferiet").
  /// A shortage or a passed date says no, and so does fresh food bought more
  /// than two weeks ago. Stock in an amount nobody can count (a bag of flour
  /// against 2 dl) says yes, since nothing shows it is short.
  /// Water is not asked for.
  /// With [variants] the dish is counted as the week cooks it.
  static bool allAtHome(
    Recipe recipe,
    List<PantryItem> pantry, {
    List<EntryVariant> variants = const [],
  }) {
    if (pantry.isEmpty) return false;
    final pass = MenuShoppingMergePlanner.againstPantry([
      for (final row in _rows(recipe, variants)) ..._perAmount(row),
    ], pantry);
    var found = pass.atHomeCount > 0;
    for (final line in pass.lines) {
      if (line.uncertain && line.mark == MenuShoppingPantryMark.none) {
        continue;
      }
      if (IngredientIdentity.nameKey(line.name) == _water) continue;
      if (!_bothAtHome(line, pantry)) return false;
      found = true;
    }
    return found;
  }

  /// A row in two units ("200 g" and "2 msk" of butter) as one row each: the
  /// planner compares no amount on a row that has several.
  /// Amounts that do convert ("2" and "1 st") are added together, so the same
  /// stock is not counted against each.
  static List<AggregatedShoppingItem> _perAmount(AggregatedShoppingItem row) {
    final amounts = [(amount: row.amount, unit: row.unit)];
    for (final extra in row.extraAmounts) {
      final at = amounts.indexWhere(
        (a) => PantryUnitFactor.unitsOfToPerFrom(extra.unit, a.unit) != null,
      );
      if (at < 0) {
        amounts.add((amount: extra.amount, unit: extra.unit));
        continue;
      }
      final into = amounts[at];
      final factor = PantryUnitFactor.unitsOfToPerFrom(extra.unit, into.unit)!;
      amounts[at] = (
        amount: (into.amount ?? 0) + extra.amount * factor,
        unit: into.unit,
      );
    }
    return [
      for (final (:amount, :unit) in amounts)
        AggregatedShoppingItem(
          name: row.name,
          amount: amount,
          unit: unit,
          category: row.category,
          sourceCount: row.sourceCount,
          ingredientId: row.ingredientId,
        ),
    ];
  }

  static final String _water = IngredientIdentity.nameKey('vatten');

  /// "salt och peppar" is one row in the recipe and two in the pantry.
  static bool _bothAtHome(MenuShoppingMergeLine line, List<PantryItem> pantry) {
    final parts = line.name.split(' och ');
    if (parts.length < 2 ||
        line.amount != null ||
        line.mark != MenuShoppingPantryMark.none) {
      return false;
    }
    final keys = {
      for (final item in pantry)
        if (item.expiryStatus != PantryExpiryStatus.expired &&
            (!FoodKeeping.isPastFresh(item) ||
                FoodKeeping.mayStillBeHome(item)))
          _keyOf(item),
    };
    return parts.every(
      (part) => keys.contains(IngredientIdentity.nameKey(part)),
    );
  }

  static String _keyOf(PantryItem item) => IngredientIdentity.nameKey(
    ShoppingLineCleaner.clean(item.ingredientName).name,
  );

  /// The fewest days left among the items of [expiring] that a recipe uses,
  /// or null when it uses none of them.
  static int? Function(Recipe) soonestExpiryIn(List<PantryItem> expiring) {
    final used = usedOf([
      for (final item in expiring)
        if (item.daysUntilExpiry != null) item,
    ]);
    return (recipe) => used(recipe).firstOrNull?.daysUntilExpiry;
  }

  /// Which of [items] a recipe uses, the one with the fewest days left first
  /// and undated ones last.
  static List<PantryItem> Function(Recipe) usedOf(List<PantryItem> items) {
    const undated = 1 << 30;
    final keyed =
        [
          for (final item in items) (item: item, key: _keyOf(item)),
        ]..sort(
          (a, b) => (a.item.daysUntilExpiry ?? undated).compareTo(
            b.item.daysUntilExpiry ?? undated,
          ),
        );
    return (recipe) {
      if (keyed.isEmpty) return const [];
      final rows = [
        for (final row in _rows(recipe))
          (row: row, key: IngredientIdentity.nameKey(row.name)),
      ];
      return [
        for (final (:item, :key) in keyed)
          // [IngredientIdentity.sameItem], with each key computed once.
          if (rows.any(
            (r) =>
                r.key == key ||
                IngredientIdentity.sameId(
                  r.row.name,
                  r.row.ingredientId,
                  item.ingredientName,
                  item.ingredientId,
                ),
          ))
            item,
      ];
    };
  }

  static List<AggregatedShoppingItem> _rows(
    Recipe recipe, [
    List<EntryVariant> variants = const [],
  ]) => MenuShoppingAggregator.aggregateForMerge(
    [(recipe: recipe, factor: 1.0)],
    choices: [variants],
  ).items;

  /// The amounts follow the portions the recipe shows. A recipe without a
  /// portion count is scaled from 1, as its screen scales it
  /// (`RecipeDetailActions.initializeScaling`), and one stating 0 portions
  /// is not scaled. [batchFactor] replaces both for a recipe without portions.
  static double _factor(Recipe recipe, int portions, double? batchFactor) {
    if (batchFactor != null && (recipe.portions ?? 0) <= 0) return batchFactor;
    final base = recipe.portions ?? 1;
    return base > 0 ? portions / base : 1.0;
  }
}

/// Q4-03: follows the signed-in user's pantry for a view that counts
/// against it.
///
/// [pantry] is null while the first read is on its way, when no one is
/// signed in, when the pantry is not available (no service) and after a
/// failed read. The button then says "Lägg i inköpslistan" and adds every
/// ingredient, as before: nothing is left off on a guess.
class RecipePantryWatcher {
  RecipePantryWatcher({
    required this.onChanged,
    required PantryService? pantryService,
    required String? userId,
  }) {
    _start(pantryService, userId);
  }

  /// Called when [pantry] changes.
  final void Function() onChanged;

  List<PantryItem>? _pantry;
  StreamSubscription<List<PantryItem>>? _sub;
  bool _disposed = false;

  /// The pantry as last read, or null when it is not known.
  List<PantryItem>? get pantry => _pantry;

  void _start(PantryService? service, String? userId) {
    if (service == null || userId == null) return;
    try {
      _sub = service
          .watchForRecipe(userId)
          .listen(
            (items) => _set(List.unmodifiable(items)),
            onError: (Object e) {
              AppLogger.warning(
                'RecipePantryWatcher: the pantry could not be read; the '
                'button counts nothing ($e)',
              );
              _set(null);
            },
          );
    } catch (e) {
      AppLogger.warning('RecipePantryWatcher: no pantry stream ($e)');
    }
  }

  void _set(List<PantryItem>? next) {
    if (_disposed) return;
    _pantry = next;
    onChanged();
  }

  void dispose() {
    _disposed = true;
    unawaited(_sub?.cancel());
    _sub = null;
  }
}
