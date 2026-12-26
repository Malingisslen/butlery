/// A recipe's rows as a week's dish is cooked (BUT-2488).
library;

import 'package:collection/collection.dart' show UnorderedIterableEquality;

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/menu/box_swaps.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/cooking/substitutions.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';

/// Which rows a dish's swaps replace, and with what. Pure: what the dish then
/// contains is `SwappedDish`'s to say, never this one's.
abstract final class SwappedRows {
  /// The whole row that replaces each swapped row of [recipe], by row index.
  ///
  /// [readable] is false when a swap changes the dish in a way the app cannot
  /// say. For food still to be cooked a swap on a row that has been rewritten
  /// lapses; when the food is [alreadyCooked] it holds what was put in it, so
  /// a swap that no longer fits the recipe makes it unreadable instead.
  static ({Map<int, String> rows, bool readable}) read(
    Recipe recipe,
    List<EntryVariant> variants, {
    bool alreadyCooked = false,
  }) {
    final written = recipe.core.ingredients;
    final rows = <int, String>{};
    var readable = true;
    for (final v in variants) {
      if (v.isChoice) continue;
      if (v.kind == EntryVariantKind.unreadable) {
        readable = false;
        continue;
      }
      final index = v.ingredientIndex;
      if (index >= written.length ||
          LineChoices.hashOf(written[index]) != v.lineHash) {
        if (alreadyCooked) readable = false;
        continue;
      }
      if (v.auto && !Substitutions.offers(foodNameOfLine(v.chosen).orEmpty())) {
        // A name that cannot be told from its amount may still be offered.
        if (alreadyCooked || foodNameOfLine(v.chosen) == null) readable = false;
        continue;
      }
      // One person's portion is not the whole dish.
      if (v.personId != null) {
        readable = false;
        continue;
      }
      if ((rows[index] ?? v.chosen) != v.chosen) readable = false;
      rows.putIfAbsent(index, () => v.chosen);
    }
    return (rows: rows, readable: readable);
  }

  /// What a box of [recipe], cooked now with [variants], keeps: the swaps that
  /// were made, and [BoxSwaps.unreadable] when one of them cannot be named.
  /// [alreadyCooked] is for food cooked on an earlier day.
  static List<EntryVariant> forBox(
    Recipe recipe,
    List<EntryVariant> variants, {
    bool alreadyCooked = false,
  }) {
    final (:rows, :readable) = read(
      recipe,
      variants,
      alreadyCooked: alreadyCooked,
    );
    return [
      for (final MapEntry(key: index, value: row) in rows.entries)
        EntryVariant(
          ingredientIndex: index,
          lineHash: LineChoices.hashOf(recipe.core.ingredients[index]),
          chosen: row,
          kind: EntryVariantKind.swap,
        ),
      if (!readable) BoxSwaps.unreadable,
    ];
  }

  /// The swaps [recipe] was cooked with in [week]; [BoxSwaps.unreadable] when
  /// it stood there more than once, cooked differently.
  static List<EntryVariant> cookedIn(WeeklyMenuPlan week, Recipe recipe) {
    final ways = [
      for (final e in week.entries)
        if (e.recipeId == recipe.id)
          forBox(recipe, e.variants, alreadyCooked: true),
    ];
    if (ways.isEmpty) return const [];
    final same = ways.every(
      (w) => const UnorderedIterableEquality<EntryVariant>().equals(
        w,
        ways.first,
      ),
    );
    return same ? ways.first : const [BoxSwaps.unreadable];
  }

  /// [recipe] with its swapped rows in place, for lists, amounts and cooking;
  /// [recipe] itself when nothing is swapped. Its tags are still the written
  /// recipe's, so it is never judged, and it is never saved.
  static Recipe shown(Recipe recipe, List<EntryVariant> variants) {
    final swaps = read(recipe, variants).rows;
    if (swaps.isEmpty) return recipe;
    final written = recipe.structuredIngredients;
    return recipe.copyWith(
      ingredients: [
        for (final (i, row) in recipe.core.ingredients.indexed) swaps[i] ?? row,
      ],
      structuredIngredients: <RecipeIngredient>[
        for (final (i, entry) in written.indexed)
          if (swaps[i] case final row?)
            StructuredIngredientDeriver.derive(
              row,
            ).copyWithSection(entry.section)
          else
            entry,
      ],
      ingredientsNormalized: null,
    );
  }
}
