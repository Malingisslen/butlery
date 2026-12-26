/// The words of "Anpassa". A dish is named free of something only here, and
/// only when the verdict says so.
library;

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_viewmodel.dart';

/// [text] with a capital first letter.
String capitalised(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

String lowered(String text) =>
    text.isEmpty ? text : '${text[0].toLowerCase()}${text.substring(1)}';

/// "a, b och c".
String joinedWords(AppLocalizations l10n, List<String> words) =>
    words.length < 2
    ? words.join()
    : l10n.adaptListAnd(
        words.sublist(0, words.length - 1).join(', '),
        words.last,
      );

/// "Mjölkfri" for `mjölk`. Only for a dish known to be free of [key].
String freeName(AppLocalizations l10n, String key) => switch (key) {
  'gluten' => l10n.filterGlutenFree,
  'mjölk' => l10n.filterDairyFree,
  'laktos' => l10n.filterLactoseFree,
  'nötter' => l10n.filterNutFree,
  'ägg' => l10n.filterEggFree,
  'soja' => l10n.filterSoyFree,
  'fisk' => l10n.filterFishFree,
  'sesam' => l10n.filterSesameFree,
  'selleri' => l10n.filterCeleryFree,
  'senap' => l10n.filterMustardFree,
  'skaldjur' => l10n.filterShellfishFree,
  'lupin' => l10n.filterLupinFree,
  'sulfiter' => l10n.filterSulfiteFree,
  'jordnötter' => l10n.filterPeanutFree,
  'trädnötter' => l10n.filterTreeNutFree,
  'alkohol' => l10n.filterAlcoholFree,
  'kräftdjur' => l10n.adaptFreeCrustacean,
  'blötdjur' => l10n.adaptFreeMollusc,
  'kött' => l10n.adaptFreeMeat,
  'fläsk' => l10n.adaptFreePork,
  'nötkött' => l10n.adaptFreeBeef,
  'vegetarisk' => l10n.filterVegetarian,
  'vegansk' => l10n.filterVegan,
  'pescetarian' => l10n.filterPescetarian,
  _ => allergenLabel(l10n, key),
};

/// What "Byt ut …" names for [key].
String _theFood(AppLocalizations l10n, String key) => switch (key) {
  'mjölk' => l10n.adaptTheMilk,
  'gluten' => l10n.adaptTheGluten,
  'laktos' => l10n.adaptTheLactose,
  'ägg' => l10n.adaptTheEgg,
  'fisk' => l10n.adaptTheFish,
  'skaldjur' => l10n.adaptTheShellfish,
  'kräftdjur' => l10n.adaptTheCrustacean,
  'blötdjur' => l10n.adaptTheMollusc,
  'nötter' => l10n.adaptTheNuts,
  'jordnötter' => l10n.adaptThePeanut,
  'trädnötter' => l10n.adaptTheTreeNut,
  'soja' => l10n.adaptTheSoy,
  'sesam' => l10n.adaptTheSesame,
  'selleri' => l10n.adaptTheCelery,
  'senap' => l10n.adaptTheMustard,
  'lupin' => l10n.adaptTheLupin,
  'sulfiter' => l10n.adaptTheSulfite,
  'alkohol' => l10n.adaptTheAlcohol,
  'kött' => l10n.adaptTheMeat,
  'fläsk' => l10n.adaptThePork,
  'nötkött' => l10n.adaptTheBeef,
  'vegetarisk' || 'pescetarian' => l10n.adaptTheMeatFish,
  'vegansk' => l10n.adaptTheAnimal,
  _ => l10n.adaptTheOther,
};

/// "mjölkfri och vegetarisk", for a title.
String freeNames(AppLocalizations l10n, Iterable<String> keys) => joinedWords(
  l10n,
  [for (final key in keys) lowered(freeName(l10n, key))],
);

/// "Mjölkfri" when the dish with the picked foods is known to be free, and
/// otherwise "Byt ut mjölken", which promises nothing.
String cardName(AppLocalizations l10n, AdaptationCard card) {
  final keys = card.adaptation.keys;
  return card.verdict == AdaptedVerdict.free
      ? capitalised(freeNames(l10n, keys))
      : l10n.adaptSwapOut(
          joinedWords(l10n, {for (final k in keys) _theFood(l10n, k)}.toList()),
        );
}
