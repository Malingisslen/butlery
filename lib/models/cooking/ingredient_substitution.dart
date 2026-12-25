/// One suggestion for what to use in place of a food (BUT-202).
class IngredientSubstitution {
  /// Display name of the substitute (e.g. "yoghurt").
  final String name;

  /// Proportional amount relative to original — 1.0 = 1:1, 0.75 = 75%.
  final double ratio;

  /// Optional context hint, e.g. "i bakning", "för stekning". May be null.
  final String? context;

  /// Whether it is counted in pieces as the food is: four tortillas may be
  /// four gluten-free ones, four chicken fillets are not four tofu.
  final bool counted;

  const IngredientSubstitution({
    required this.name,
    required this.ratio,
    this.context,
    this.counted = true,
  });
}
