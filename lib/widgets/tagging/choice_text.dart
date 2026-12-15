import 'package:butlery/l10n/app_localizations.dart';

/// "margarin", "margarin och havredryck", "margarin, havredryck och ris".
String choiceList(AppLocalizations l10n, List<String> items) {
  if (items.length < 2) return items.join();
  return l10n.choiceListAnd(
    items.sublist(0, items.length - 1).join(', '),
    items.last,
  );
}

/// The ASCII id `choiceAdjective` selects on, per allergen key
/// (`AllergenConfig`) and diet key (`DietaryConfig`). ARB select ids cannot
/// hold "ö" or "-", so the key itself cannot be the id.
const Map<String, String> choiceAdjectiveIds = {
  'gluten': 'gluten',
  'mjölk': 'milk',
  'ägg': 'egg',
  'fisk': 'fish',
  'kräftdjur': 'crustacean',
  'blötdjur': 'mollusc',
  'trädnötter': 'treeNut',
  'jordnötter': 'peanut',
  'soja': 'soy',
  'sesam': 'sesame',
  'selleri': 'celery',
  'senap': 'mustard',
  'lupin': 'lupin',
  'sulfiter': 'sulphites',
  'laktos': 'lactose',
  'alkohol': 'alcohol',
  'kött': 'meat',
  'fläsk': 'pork',
  'nötkött': 'beef',
  'skaldjur': 'shellfish',
  'nötter': 'nuts',
  'vegetarisk': 'vegetarian',
  'vegansk': 'vegan',
  'pescetarian': 'pescetarian',
  'graviditetssäker': 'pregnancySafe',
  'barnvänlig': 'childFriendly',
  'halalanpassad': 'halal',
  'kosheranpassad': 'kosher',
  // The diet key is spelled "nötkötsfri"; only its tagSv has both t's.
  'nötkötsfri': 'beef',
  'aip-vänlig': 'aip',
};

/// "Blir glutenfritt om du väljer margarin" (BUT-2483): what the recipe
/// becomes for [keys] (allergen or diet keys) with the [picks] chosen.
String choiceBecomes(
  AppLocalizations l10n,
  Iterable<String> keys,
  List<String> picks,
) {
  final choices = choiceList(l10n, picks);
  final ids = [for (final k in keys) choiceAdjectiveIds[k]];
  if (ids.isEmpty || ids.contains(null)) return l10n.choiceNeutral(choices);
  final adjectives = {for (final id in ids) l10n.choiceAdjective(id!)}.toList();
  return l10n.choiceBecomes(choiceList(l10n, adjectives), choices);
}
