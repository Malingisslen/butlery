part of 'ingredient_parser.dart';

/// Structured representation of a regex-parsed ingredient.
///
/// Named distinctly from the canonical [ParsedIngredient] model to avoid
/// class name collisions when both are imported.
class RegexParseResult {
  final double quantity;
  final String unit;
  final String name;

  const RegexParseResult({
    required this.quantity,
    required this.unit,
    required this.name,
  });

  /// Generates a grouping key for ingredient consolidation.
  String get key => unit.isEmpty ? name : '$unit $name';

  @override
  String toString() {
    if (unit.isEmpty) return '$quantity $name';
    return '$quantity $unit $name';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RegexParseResult &&
        other.quantity == quantity &&
        other.unit == unit &&
        other.name == name;
  }

  @override
  int get hashCode => Object.hash(quantity, unit, name);
}
