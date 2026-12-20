/// How large a serving the nutrition values assume where a recipe gives no
/// weight and the table's standard serving is used (Malin 2026-12-20).
///
/// Only that guess follows it: the recipe's own amounts, the household's
/// entered amounts, the shopping list and the weekly menu never do.
enum PortionSize {
  small('small', smallFactor),
  normal('normal', normalFactor),
  large('large', largeFactor);

  const PortionSize(this.storageValue, this.factor);

  static const double smallFactor = 0.75;
  static const double normalFactor = 1.0;
  static const double largeFactor = 1.3;

  /// The value stored in the settings document.
  final String storageValue;

  /// What the standard serving's grams are multiplied by.
  final double factor;

  /// A missing or unknown stored value reads as [normal].
  static PortionSize parse(Object? raw) {
    for (final size in values) {
      if (size.storageValue == raw) return size;
    }
    return normal;
  }
}
