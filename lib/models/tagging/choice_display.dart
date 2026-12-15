enum ChoiceKeyKind { allergen, diet }

/// An allergen or diet the recipe is free of only when cooked with picked
/// alternatives ("Blir mjölkfritt om du väljer margarin", BUT-2483), as a screen shows it.
class ChoiceDisplay {
  /// The picked alternatives, in recipe order.
  final List<String> picks;

  /// The choice lines the picks were made on, as the ingredient list shows
  /// them ("smör eller margarin").
  final List<String> lines;

  /// A pick some brands still make with the key, so the recipe page adds
  /// "Läs förpackningen".
  final bool checkPackage;

  const ChoiceDisplay({
    required this.picks,
    required this.lines,
    this.checkPackage = false,
  });
}

/// The choice an allergen or diet is free with, or null when it is not.
typedef ChoiceDisplayOf =
    ChoiceDisplay? Function(ChoiceKeyKind kind, String key);
