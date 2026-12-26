/// Lines that a site puts in its ingredient list and that name no food: a
/// group heading or something the food is baked on (BUT-2697).
///
/// Whole line only, and every word here must be one that can never be food. A
/// row taken out is a row allergen tagging never reads, so a word that could
/// be bought or eaten ("Pesto", "Krustader", "Dekorationssocker") stays out
/// of both sets.
abstract final class NeverFoodRows {
  /// Headings. The rows below one belong to it.
  static const headings = {
    'servering',
    'till servering',
    'garnering',
    'till garnering',
    'dekoration',
    'till dekoration',
    'tillbehör',
  };

  /// Utensils. They stand among a group's rows and do not end the group.
  static const utensils = {
    'cocotteformar',
    'muffinsformar',
    'knäckformar',
    'bakplåtspapper',
    'aluminiumfolie',
    'plastfolie',
    'träspett',
    'tandpetare',
  };

  static bool matches(String line) =>
      isUtensil(line) || headings.contains(_word(line));

  static bool isUtensil(String line) => utensils.contains(_word(line));

  static String _word(String line) =>
      line.trim().toLowerCase().replaceFirst(_trailingColon, '');

  static final _trailingColon = RegExp(r'\s*:$');
}
