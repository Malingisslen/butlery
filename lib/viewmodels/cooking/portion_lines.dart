/// A row some portions have another food on, written once for each food
/// (BUT-2488): "450 g kycklingfilé" for the others and "120 g halloumi" for
/// one person.
library;

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';

class PortionLine {
  const PortionLine({required this.text, required this.portions, this.share});

  /// The line in the amount its portions need.
  final String text;
  final int portions;

  /// Whose portion it is; null on the line for the others.
  final PortionShare? share;
}

abstract final class PortionLines {
  /// The lines of each row of [recipe] that is split, when the dish is cooked
  /// in [portions]. Rows that are not split are left out, and so is every row
  /// when nobody's portion differs.
  static Map<int, List<PortionLine>> of(
    Recipe recipe,
    List<EntryVariant> variants, {
    required int portions,
  }) => _split(recipe, variants, portions, portions / (recipe.portions ?? 1));

  /// [recipe] as it is bought when it is cooked in [portions]: its whole-dish
  /// swaps in place and each split row one row for each food, still in the
  /// amounts of the recipe's own portions. For lists only, never judged or
  /// saved.
  static Recipe toBuy(
    Recipe recipe,
    List<EntryVariant> variants, {
    required int portions,
  }) {
    final cooked = SwappedRows.shown(recipe, variants);
    final split = _split(recipe, variants, portions, 1);
    if (split.isEmpty) return cooked;
    final entries = [
      for (final (i, entry) in cooked.structuredIngredients.indexed)
        if (split[i] case final lines?)
          for (final line in lines)
            StructuredIngredientDeriver.derive(
              line.text,
            ).copyWithSection(entry.section)
        else
          entry,
    ];
    return cooked.copyWith(
      ingredients: [for (final e in entries) e.raw],
      structuredIngredients: entries,
      ingredientsNormalized: null,
    );
  }

  /// A swap whose household could not be read is somebody's: one portion, so
  /// its food is still seen and bought.
  static PortionShare _unread(int portions) => (
    group: 0,
    self: false,
    names: const [],
    unnamed: 1,
    portions: 1,
    total: portions,
  );

  static Map<int, List<PortionLine>> _split(
    Recipe recipe,
    List<EntryVariant> variants,
    int portions,
    double factor,
  ) {
    if ((recipe.portions ?? 0) < 1 || portions < 1) return const {};
    final shared = SwappedRows.sharedAt([
      for (final v in variants)
        v.isPortionSwap && v.share == null ? v.sharedBy(_unread(portions)) : v,
    ], portions);
    final rest = SwappedRows.shown(recipe, shared).structuredIngredients;
    final byRow = <int, List<({String food, PortionShare share})>>{};
    for (final v in SwappedRows.portionsIn(recipe, shared)) {
      final share = v.share;
      if (share == null || share.total < 1) continue;
      // One swap two needs explain is one; two groups' are two.
      final swap = (food: v.chosen, share: share);
      final row = byRow[v.ingredientIndex] ??= [];
      final said = row.any(
        (s) => s.food == v.chosen && s.share.group == share.group,
      );
      if (!said) row.add(swap);
    }
    String line(RecipeIngredient entry, int part, int total) =>
        PortionScalerLogic.scaleEntriesByFactor(
          [entry],
          factor * part / total,
          false,
        ).single;
    return {
      for (final MapEntry(key: index, value: swaps) in byRow.entries)
        index: () {
          final total = swaps.first.share.total;
          final others = swaps.fold(total, (n, s) => n - s.share.portions);
          return [
            if (others > 0)
              PortionLine(
                text: line(rest[index], others, total),
                portions: others,
              ),
            for (final (:food, :share) in swaps)
              PortionLine(
                text: line(
                  StructuredIngredientDeriver.derive(food),
                  share.portions,
                  total,
                ),
                portions: share.portions,
                share: share,
              ),
          ];
        }(),
    };
  }
}
