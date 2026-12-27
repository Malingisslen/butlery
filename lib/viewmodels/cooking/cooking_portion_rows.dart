/// Cooking mode's part of a swap on one person's portion (BUT-2488 del 5).
library;

import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/viewmodels/cooking/portion_lines.dart';

/// [lines] for the amounts written into the steps. A split row has no one
/// amount there: the others' is written, and with no others only the food.
List<String> stepAmountLines(
  List<RecipeIngredient> entries,
  List<String> lines,
  Map<int, List<PortionLine>> split,
) => [
  for (final (i, line) in lines.indexed)
    if (split[i] case final parts?)
      parts.first.share == null ? parts.first.text : entries[i].name
    else
      line,
];
