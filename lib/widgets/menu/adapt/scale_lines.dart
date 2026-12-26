/// A recipe's ingredient lines at the amounts the recipe page shows.
library;

import 'package:butlery/models/recipe/batch_size.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/widgets/common/input/portion_scaler_logic.dart';

List<String> scaleLines(
  Recipe recipe, {
  required int portions,
  required BatchSize batch,
}) {
  final base = recipe.portions;
  if (base == null || base <= 0) {
    return PortionScalerLogic.scaleEntriesByFactor(
      recipe.structuredIngredients,
      batch.factor,
      false,
    );
  }
  return base == portions
      ? List.of(recipe.ingredients)
      : PortionScalerLogic.scaleEntries(
          recipe.structuredIngredients,
          base,
          portions,
          false,
        );
}
