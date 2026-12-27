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
      if (v.isPortionSwap) {
        // Part of the food is another dish than the rest, and only the meal
        // knows which part.
        if (alreadyCooked || _stands(recipe, v)) readable = false;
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

  /// Whether [v] still changes [recipe] as it is written now: its row reads as
  /// it did, and a swap the app made is still one the table offers. One whose
  /// food cannot be told from its amount stands.
  static bool _stands(Recipe recipe, EntryVariant v) {
    final written = recipe.core.ingredients;
    if (v.ingredientIndex >= written.length ||
        LineChoices.hashOf(written[v.ingredientIndex]) != v.lineHash) {
      return false;
    }
    final food = foodNameOfLine(v.chosen);
    return !v.auto || food == null || Substitutions.offers(food);
  }

  /// The swaps on one person's portion that still stand, in row order.
  static List<EntryVariant> portionsIn(
    Recipe recipe,
    List<EntryVariant> variants,
  ) => [
    for (final v in variants)
      if (v.isPortionSwap && _stands(recipe, v)) v,
  ]..sort((a, b) => a.ingredientIndex.compareTo(b.ingredientIndex));

  /// [variants] for whoever eats the dish as the rest of the table does.
  static List<EntryVariant> restOf(List<EntryVariant> variants) => [
    for (final v in variants)
      if (!v.isPortionSwap) v,
  ];

  /// [variants] for a portion cooked with [portion], some of [portionsIn]: on
  /// their rows they take the place of what the rest of the dish has.
  static List<EntryVariant> withPortion(
    List<EntryVariant> variants,
    List<EntryVariant> portion,
  ) {
    final rows = {for (final v in portion) v.ingredientIndex};
    return [
      for (final v in variants)
        if (!v.isPortionSwap &&
            (v.kind == EntryVariantKind.unreadable ||
                !rows.contains(v.ingredientIndex)))
          v,
      for (final v in portion) v.onWholeDish,
    ];
  }

  /// [variants] with each swap on one person's portion that has no share, since
  /// the household could not be read, put on one of [portions]: it is
  /// somebody's, so its food is still seen, bought and used.
  static List<EntryVariant> unreadAsOne(
    Recipe recipe,
    List<EntryVariant> variants,
    int portions,
  ) {
    if (portions < 1) return variants;
    final standing = {
      for (final v in portionsIn(recipe, variants))
        if (v.share == null) v,
    };
    if (standing.isEmpty) return variants;
    return [
      for (final v in variants)
        if (standing.contains(v))
          v.sharedBy((
            group: 0,
            self: false,
            names: const [],
            unnamed: 1,
            nth: 1,
            portions: 1,
            total: portions,
          ))
        else
          v,
    ];
  }

  /// [variants] when the dish is cooked in [portions] instead: each person with
  /// a swap still eats what they did, and the others get the rest. With fewer
  /// portions than that the dish is only made smaller.
  static List<EntryVariant> sharedAt(
    List<EntryVariant> variants,
    int portions,
  ) {
    final shares = {
      for (final v in variants)
        for (final share in [?v.share]) share.group: share,
    }.values;
    if (portions < 1 || shares.every((s) => s.total == portions)) {
      return variants;
    }
    final swapped = shares.fold(0, (sum, s) => sum + s.portions);
    return [
      for (final v in variants)
        if (v.share case final share?
            when share.portions == share.total || swapped < portions)
          v.sharedBy((
            group: share.group,
            self: share.self,
            names: share.names,
            unnamed: share.unnamed,
            nth: share.nth,
            portions: share.portions == share.total ? portions : share.portions,
            total: portions,
          ))
        else
          v,
    ];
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
