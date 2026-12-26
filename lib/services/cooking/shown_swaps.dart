/// A week's swaps as they are written out for the person cooking (BUT-2488).
library;

import 'package:collection/collection.dart' show IterableExtension;

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/utils/text/ingredient_swap.dart';

/// [name] stands in for [original] on the recipe's row [index].
class ShownSwap {
  const ShownSwap({
    required this.index,
    required this.name,
    required this.row,
    required this.original,
    required this.originalRow,
  });

  final int index;
  final String name;

  /// The whole row as it is cooked.
  final String row;

  /// The food the recipe names; the first one of a choice.
  final String original;
  final String originalRow;
}

abstract final class ShownSwaps {
  /// The swaps on [recipe]'s rows as it is written now, in row order.
  static List<ShownSwap> of(Recipe recipe, List<EntryVariant> variants) {
    final rows = SwappedRows.read(recipe, variants).rows;
    final choices = recipe.tagResult?.lineChoices?.lines ?? const [];
    return [
      for (final index in rows.keys.toList()..sort())
        () {
          final written = recipe.core.ingredients[index];
          return ShownSwap(
            index: index,
            name: foodNameOfLine(rows[index]!) ?? rows[index]!,
            row: rows[index]!,
            original:
                choices
                    .firstWhereOrNull((c) => c.index == index)
                    ?.alternatives
                    .firstOrNull
                    ?.name ??
                foodNameOfLine(written) ??
                written,
            originalRow: written,
          );
        }(),
    ];
  }

  /// Which of [swaps] each of [steps] names the original food of, so the
  /// cook is told there. [unplaced] are the ones no step names, for a line
  /// above the steps: a swap is never left unsaid.
  static ({List<List<ShownSwap>> bySteps, List<ShownSwap> unplaced}) inSteps(
    List<String> steps,
    List<ShownSwap> swaps,
  ) {
    final words = [
      for (final step in steps)
        {for (final m in _word.allMatches(step.toLowerCase())) m[0]!},
    ];
    final bySteps = [
      for (final said in words)
        [
          for (final swap in swaps)
            if (_names(said, swap.original)) swap,
        ],
    ];
    return (
      bySteps: bySteps,
      unplaced: [
        for (final swap in swaps)
          if (!bySteps.any((s) => s.contains(swap))) swap,
      ],
    );
  }

  static final RegExp _word = RegExp('[a-zåäöéè]+');

  /// Endings a step puts on the food a row names: "kycklingen", "löken".
  static const List<String> _endings = [
    'erna', 'orna', 'arna', 'ena', 'na', 'en', 'et', 'ar', 'er', 'or', //
    'n', 't', 'r', 's', '',
  ];

  /// How a step says to cook, when that is also how a food's name begins.
  static const Set<String> _verbs = {
    'stek', 'stekt', 'grill', 'visp', 'riven', 'rivet', 'rökt', //
  };

  /// Whether [said] names [food] itself, its last part ("grädden" for
  /// "vispgrädde") or its first ("kycklingen" for "kycklingfilé"). A note too
  /// many costs a line; a missing one is shown above the steps instead.
  static bool _names(Set<String> said, String food) {
    final parts = _word.allMatches(food.toLowerCase()).map((m) => m[0]!);
    if (parts.isEmpty) return false;
    final forms = _forms(parts.last);
    for (final word in said) {
      for (final form in _forms(word)) {
        if (_verbs.contains(form)) continue;
        if (forms.contains(form)) return true;
        if (form.length >= 4 && forms.any((f) => f.endsWith(form))) return true;
        if (form.length >= 5 && forms.any((f) => f.startsWith(form))) {
          return true;
        }
      }
    }
    return false;
  }

  static Set<String> _forms(String word) => {
    for (final ending in _endings)
      if (word.length - ending.length >= 3 && word.endsWith(ending))
        word.substring(0, word.length - ending.length),
  };
}
