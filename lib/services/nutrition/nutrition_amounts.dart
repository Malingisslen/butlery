part of 'nutrition_calculator.dart';

extension _NutritionAmounts on NutritionCalculator {
  /// A small unit the parser left at the head of the name ("2 tärningar
  /// grönsaksbuljong"), so the line is still known to be light.
  String? _leadingSmallUnit(String name) {
    final first = name.trim().split(RegExp(r'\s+')).first.toLowerCase();
    return NutritionSummary.smallUnits.contains(first) ? first : null;
  }

  /// The amount to count a line with none of its own: the household's amount
  /// for this recipe, then its amount for every recipe, then the curated
  /// usual amount. Null when none of them weighs out.
  ({double grams, double amount, String unit, NutritionAmountSource source})?
  _estimate(
    String? storageKey,
    String? recipeId,
    double scale,
    IngredientMatch weights, {
    required bool allowUsual,
  }) {
    final recipeKey = storageKey == null || recipeId == null
        ? null
        : NutritionAmountChoice.recipeKey(recipeId, storageKey);
    final candidates = [
      (amountChoices[recipeKey], 1.0, NutritionAmountSource.thisRecipe),
      (amountChoices[storageKey], scale, NutritionAmountSource.household),
      (
        allowUsual ? weights.defaultAmount : null,
        NutritionAmount.isServingSizedUsual(weights)
            ? scale * portionSize.factor
            : scale,
        NutritionAmountSource.usual,
      ),
    ];
    for (final (choice, factor, source) in candidates) {
      if (choice == null) continue;
      final amount = choice.amount * factor;
      final grams = NutritionAmount.grams(
        amount: amount,
        unit: choice.unit,
        match: weights,
      );
      if (grams != null) {
        return (
          grams: grams,
          amount: amount,
          unit: choice.unit,
          source: source,
        );
      }
    }
    return null;
  }

  List<String> _enterableUnits(IngredientMatch weights) => [
    for (final unit in NutritionAmountChoice.allowedUnits)
      if (unit == 'g' ||
          unit == 'kg' ||
          (unit == 'st'
              ? weights.gramsPerUnit.containsKey('st')
              : weights.gramsPerDl != null))
        unit,
  ];
}
