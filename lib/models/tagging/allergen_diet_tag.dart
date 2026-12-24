/// The words of a tag that names an allergen or a diet. The same list as
/// `ALLERGEN_AND_DIET_WORDS` in `functions/src/recipes/invited-recipe-copy.ts`;
/// `allergen_diet_tag_test.dart` holds the two together.
const Set<String> allergenAndDietWords = {
  'alkohol', 'blötdjur', 'fisk', 'fläsk', 'gluten', 'jordnötter', 'kräftdjur',
  'kött', 'laktos', 'lupin', 'mjölk', 'nötkött', 'nötter', 'selleri', 'senap',
  'sesam', 'skaldjur', 'soja', 'sulfiter', 'trädnötter', 'ägg', //
  'aip-vänlig', 'barnvänlig', 'graviditetssäker', 'halalanpassad',
  'kosheranpassad', 'nötkötsfri', 'pescetarian', 'vegansk', 'vegetarisk',
};

/// `STATES_FREEDOM` in the same file.
final RegExp statesFreedom = RegExp(
  r'(fri|fria|fritt)$|^(utan|innehåller|ej|inte)\s|^(vegan|vegetar|vego|pesc|halal|kosher|aip)|\bfree\b',
);

/// Whether [tag] says something about an allergen or a diet. Such a tag never
/// travels between an owner and someone they invited: only the owner's own
/// allergen corrections do, and the app decides what those count for.
bool isAllergenOrDietTag(String tag) {
  final name = tag.trim().toLowerCase();
  return allergenAndDietWords.contains(name) || statesFreedom.hasMatch(name);
}
