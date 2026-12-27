import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';

/// What the hero card needs to know of the planned dish it shows.
class HemDishRead {
  const HemDishRead(this._pantry, [this._portionHousehold]);

  final Future<List<PantryItem>> Function() _pantry;
  final Future<PortionHousehold?> Function(WeeklyMenuPlan week)?
  _portionHousehold;

  Future<List<PantryItem>> pantryItems() async {
    try {
      return await _pantry();
    } catch (_) {
      // The pantry line is extra information; without it the card stands.
      return const [];
    }
  }

  /// The dish as it is cooked, with whose portion a swap is on, and whether
  /// all of it is at home. A household that cannot be read leaves the swaps as
  /// they are stored, which nobody reads as safe, and never says that all is at
  /// home: how much of which food is needed is then not known.
  Future<({List<EntryVariant> variants, bool allInPantry})> read(
    WeeklyMenuPlan week,
    WeeklyMenuPlanEntry entry,
    Recipe recipe,
  ) async {
    final onPortion = entry.variants.any((v) => v.isPortionSwap);
    final household = onPortion ? await _portionHousehold?.call(week) : null;
    final variants =
        household?.portionsAt(week, entry, recipe).shown ?? entry.variants;
    final unread =
        household == null &&
        SwappedRows.portionsIn(recipe, entry.variants).isNotEmpty;
    return (
      variants: variants,
      allInPantry:
          !unread &&
          RecipePantryCheck.allAtHome(
            recipe,
            await pantryItems(),
            variants: variants,
          ),
    );
  }
}
