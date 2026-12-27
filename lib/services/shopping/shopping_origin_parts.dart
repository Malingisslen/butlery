// lib/services/shopping/shopping_origin_parts.dart

import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/recipe/recipe_origin.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/services/pantry/pantry_unit_factor.dart';
import 'package:butlery/utils/text/quantity_parser.dart';

/// BUT-2485: the day and meal of one placement, for the row's origins. Null
/// fields for a dish not placed on a day.
typedef ShoppingPlacementSlot = ({DayOfWeek? day, ShoppingOriginMeal? meal});

/// BUT-2485: what each placement asks of one aggregated line, one part per
/// placement and unit, in the unit its recipe wrote. A recipe naming the
/// ingredient on two lines in one unit ("3" and "2 st" are one) is one part,
/// and that part is a swap only when both lines swapped away from the same
/// thing.
class ShoppingOriginParts {
  final List<_Part> _parts = [];

  void add(
    int placement,
    double? amount,
    String unit, {
    String? insteadOf,
  }) {
    for (final part in _parts) {
      final sameUnit =
          part.unit == unit ||
          (PantryUnitFactor.isCount(part.unit) &&
              PantryUnitFactor.isCount(unit));
      if (part.placement == placement && sameUnit) {
        part.add(amount);
        if (part.insteadOf != insteadOf) part.insteadOf = null;
        return;
      }
    }
    _parts.add(_Part(placement, unit, insteadOf)..add(amount));
  }

  /// Joins [others] into this, kept in placement order.
  void addAll(Iterable<ShoppingOriginParts> others) {
    for (final other in others) {
      for (final part in other._parts) {
        add(
          part.placement,
          part.amount,
          part.unit,
          insteadOf: part.insteadOf,
        );
      }
    }
    _parts.sort((a, b) => a.placement.compareTo(b.placement));
  }

  /// The origins, with each placement's recipe from [recipeAt] and its day
  /// and meal from [slots] when there are any. [weeks] is each placement's
  /// ISO week, when they are not all of one (BUT-2548).
  List<ShoppingItemOrigin> build(
    Recipe Function(int placement) recipeAt,
    List<ShoppingPlacementSlot>? slots, [
    List<String>? weeks,
  ]) => [
    for (final part in _parts)
      ShoppingItemOrigin(
        recipeId: _idOf(recipeAt(part.placement)),
        recipeName: nameOf(recipeAt(part.placement)),
        day: slots?[part.placement].day,
        meal: slots?[part.placement].meal,
        amount: part.amount,
        unit: part.unit,
        insteadOf: part.insteadOf,
        week: weeks?[part.placement],
      ),
  ];

  /// Empty for a linked recipe that is not saved: its id exists nowhere
  /// (BUT-681).
  static String _idOf(Recipe recipe) =>
      recipe.createdBy == RecipeOrigin.linkCreator ? '' : recipe.id;

  /// The one place a row's dish name is chosen. Malin decided (2026-12-06)
  /// that every member of a shared list sees the name, a private recipe's
  /// included.
  static String nameOf(Recipe recipe) =>
      ShoppingItemOrigins.boundedName(recipe.title);
}

class _Part {
  _Part(this.placement, this.unit, this.insteadOf);
  final int placement;
  final String unit;
  String? insteadOf;

  /// Null while every line it joined stated no amount.
  double? amount;

  void add(double? more) {
    if (more == null) return;
    amount = QuantityParser.finiteQuantityOr1(
      (amount ?? 0) + more,
      'menu_shopping_aggregator origin amount',
    );
  }
}
