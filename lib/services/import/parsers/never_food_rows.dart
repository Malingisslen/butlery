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

  /// What a page says of the recipe: the meal it is for, and what it is free
  /// of. Such a line stands anywhere, also in the middle of the list. "Glutenfri
  /// pasta" is food and no label.
  static bool isLabel(String line) =>
      meals.contains(_word(line)) || _freeOf.hasMatch(line.trim());

  static const meals = {
    'frukost',
    'brunch',
    'lunch',
    'middag',
    'mellanmål',
    'förrätt',
    'förrätter',
    'varmrätt',
    'varmrätter',
    'huvudrätt',
    'huvudrätter',
    'efterrätt',
    'efterrätter',
    'dessert',
    'desserter',
  };

  static const _mark =
      r'(?:(?:gluten|laktos|mjölk|mjölkprotein|nöt|ägg|soja|fisk|skaldjurs|'
      r'socker)fri(?:tt|a)?|vegetarisk[at]?|vegansk[at]?)';
  static final _freeOf = RegExp(
    '^$_mark(?:\\s*(?:[,/|·•&+]|och)\\s*$_mark)*\\s*[:.!]?\$',
    caseSensitive: false,
  );

  static bool matches(String line) =>
      isUtensil(line) || headings.contains(_word(line));

  static bool isUtensil(String line) =>
      utensils.contains(_word(line)) || _pan.hasMatch(line.trim());

  /// "Pyrex Attraction 26cm Sautepan". Any other word before it can be food:
  /// "200 ml milk, warmed in a saucepan".
  static final _pan = RegExp(
    r'^(?:pyrex\s+(?:\p{L}+\s+)?)?(?:\d+\s?cm\s+)?'
    r'(?:saut[eé]|frying|sauce)[ -]?pan$',
    caseSensitive: false,
    unicode: true,
  );

  static String _word(String line) {
    final word = line.trim().toLowerCase();
    return word.endsWith(':')
        ? word.substring(0, word.length - 1).trimRight()
        : word;
  }
}
