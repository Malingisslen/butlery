/// Names the registry can read without taking a preparation for another food.
/// This text is only used for lookup. The recipe and its quantities stay as
/// written. No rule consumes a free-form suffix, even inside parentheses.
abstract final class RegistryLine {
  // A colon alone is insufficient. "Mjöl:", "Soja:" and a heading with
  // ingredients on the same line must still go through the allergen checks.
  static final _heading = RegExp(
    r'^(?:till (?:såsen|fyllningen|degen|toppingen|garneringen|serveringen)|'
    r'garnering|till servering|for the (?:sauce|filling|dough|topping)|'
    r'ingredients|ingredienser)\s*:$',
    caseSensitive: false,
  );
  static bool isHeading(String raw) => _heading.hasMatch(raw.trim());

  static final _names = RegExp(
    r'(^|[\s,(])((?:rimmat\s+)?bogfläsk|stek av älg|broccoli florets?|'
    r'(?:crushed )?red pepper flakes|krusmynta|baby potatoes|'
    r'(?:(?:fish sauce|fisksås)\s*)?\(nam pla\))(?=$|[\s,.;)])',
    caseSensitive: false,
  );
  static final _prep = RegExp(
    r',\s*(?:(?:drained and )?rinsed|cut into chunks|'
    r'(?:oskalad,\s*borstad och )?skuren i (?:halvor|bitar|skivor|tärningar)|'
    r'fint strimlade och lagda i en skål med kallt vatten|'
    r'skuret i (?:stora bitar|smala strimlor))\s*\.?$',
    caseSensitive: false,
  );

  static String forLookup(String raw) {
    final text = raw.replaceFirst(_prep, '');
    return text.replaceAllMapped(_names, (m) {
      final food = switch (m[2]!.toLowerCase()) {
        'stek av älg' => 'älgstek',
        'broccoli floret' || 'broccoli florets' => 'broccoli',
        'red pepper flakes' || 'crushed red pepper flakes' => 'chiliflakes',
        'krusmynta' => 'mynta',
        'baby potatoes' => 'potatis',
        final word when word.endsWith('bogfläsk') => 'fläskbog',
        _ => 'fisksås',
      };
      return m[1]! + food;
    });
  }
}
