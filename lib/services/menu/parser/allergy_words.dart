/// How the wish parser reads a single word that names an allergy: the
/// "-fri"/"-fritt"/"-frit"/"-fria" forms, the "-allergi" compounds, and which
/// unread words are close enough to an allergy that the app must ask.
/// Pure: no I/O.
library;

import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:butlery/services/menu/parser/text_normalizer.dart';

// "frit" is the common slip for "fritt" ("glutenfrit"). It is read only in
// front of a known allergen noun, like the other endings; "pommes frit" and
// "fritt val" have none, and an unknown stem ("räkfrit") is asked about.
const _freeEndings = ['fritt', 'frit', 'fria', 'fri', 'free'];

const _allergyEndings = [
  'allergiker',
  'allergiska',
  'allergisk',
  'allergier',
  'allergi',
  'intolerans',
  'intolerant',
];

/// The allergen a "-fri", "-fritt", "-frit" or "-fria" word keeps out
/// ("nötfritt", "jordnötsfria", "glutenfrit"), or null when it names none.
String? allergenFreeKey(String token, Lexicon lexicon) {
  final free = lexicon.of(LexiconCategory.allergenFreeStems);
  String? lookup(String word) => lexicon.guessesDemands
      ? lexiconLookup(word, free)
      : free[word] ?? free[stripDiacritics(word)];
  final direct = lookup(token);
  if (direct != null) return direct;
  for (final ending in _freeEndings) {
    if (token.length <= ending.length || !token.endsWith(ending)) continue;
    final stem = token.substring(0, token.length - ending.length);
    if (ending != 'fri') {
      final asFri = lookup('${stem}fri');
      if (asFri != null) return asFri;
    }
    return _allergenNoun(stem, lexicon);
  }
  return null;
}

/// [text] without the "glutenfree" that [keptOut] already holds, and with one
/// said of a single dish as "glutenfri", so what is read is not asked about as
/// an unknown word too. "Nutfree" names no allergen here and stays.
String withoutReadFree(String text, Lexicon lexicon, Set<String> keptOut) =>
    text
        .replaceAllMapped(
          RegExp(r'(?<![a-zåäö0-9])([a-zåäö]+)free(?![a-zåäö0-9])'),
          (m) => switch (allergenFreeKey(m[0]!, lexicon)) {
            null => m[0]!,
            final key when keptOut.contains(key) => '',
            _ => '${m[1]}fri',
          },
        )
        .replaceAll(RegExp(' {2,}'), ' ')
        .trim();

/// Every allergen the "-fri" words of [text] keep out.
Set<String> allergenFreeKeysIn(String text, Lexicon lexicon) => {
  for (final word in text.split(RegExp(r'[\s\-_]+')))
    ?allergenFreeKey(word, lexicon),
};

// Coeliac disease ("celiaki") and those who have it mean no gluten.
const _celiacWords = {
  'celiaki', 'celiaker', 'celiakiker', 'celiakier', 'coeliaki', //
};

/// The allergen an "-allergi" or "-intolerans" word names ("nötallergi",
/// "laktosintolerant", or "celiaki" for gluten), or null.
String? allergyCompoundKey(String token, Lexicon lexicon) {
  if (_celiacWords.contains(token)) return 'gluten';
  for (final ending in _allergyEndings) {
    if (token.length <= ending.length || !token.endsWith(ending)) continue;
    return _allergenNoun(
      token.substring(0, token.length - ending.length),
      lexicon,
    );
  }
  return null;
}

/// Whether an unread [token] is shaped like an allergy word, so the app
/// asks instead of making a menu without it.
bool looksLikeAllergyWord(String token) {
  if (token.length <= 3) return false;
  // "fritt val" and "fria händer" have no allergen in front of the ending.
  return _freeEndings.any(
        (e) => token.length > e.length + 2 && token.endsWith(e),
      ) ||
      token.contains('allerg') ||
      token.contains('intoler') ||
      token.contains('celiak');
}

/// Whether [token] speaks of an allergy ("nötallergi", "glutenfritt",
/// "allergisk", "intolerant"), read or not.
bool isAllergyWord(String token, Lexicon lexicon) =>
    looksLikeAllergyWord(token) ||
    allergyCompoundKey(token, lexicon) != null ||
    allergenFreeKey(token, lexicon) != null;

/// The one allergen an unread allergy-shaped [token] most likely means
/// ("nöttfri" → nötter), or null when none or several fit.
String? suggestAllergen(String token, Lexicon lexicon) {
  var stem = token;
  for (final ending in [..._allergyEndings, ..._freeEndings]) {
    if (stem.length > ending.length && stem.endsWith(ending)) {
      stem = stem.substring(0, stem.length - ending.length);
      break;
    }
  }
  if (stem.endsWith('s') && stem.length > 3) {
    stem = stem.substring(0, stem.length - 1);
  }
  stem = stripDiacritics(stem);
  if (stem.length < 3) return null;
  final found = <String>{};
  for (final entry in lexicon.of(LexiconCategory.allergenNounStems).entries) {
    final key = stripDiacritics(entry.key);
    if (key.length < 3) continue;
    if (key.startsWith(stem) || stem.startsWith(key)) found.add(entry.value);
  }
  // "nöt" sits inside "nötter" and "nötkött": a stem both start with is
  // not a guess the app makes.
  return found.length == 1 ? found.single : null;
}

/// The allergen a definite or plural form names ("nötterna", "fisken",
/// "sojan") or that the food is made of ("mjölkprodukter"), or null: the same
/// word, so it filters like the bare noun.
String? inflectedAllergenNoun(String token, Lexicon lexicon) {
  final nouns = lexicon.of(LexiconCategory.allergenNounStems);
  for (final ending in const ['erna', 'arna', 'na', 'en', 'et', 'n']) {
    if (token.length - ending.length < 3 || !token.endsWith(ending)) continue;
    final hit = nouns[token.substring(0, token.length - ending.length)];
    if (hit != null) return hit;
  }
  return _madeOfAllergen(token, nouns);
}

/// The one allergen an unknown word is a single slip away from ("nöter"),
/// or null. Never used to filter: a near miss is asked about, not guessed.
String? nearAllergenNoun(String token, Lexicon lexicon) {
  if (token.length < 4) return null;
  final found = <String>{};
  for (final entry in lexicon.of(LexiconCategory.allergenNounStems).entries) {
    if (entry.key.length >= 4 && withinOneEdit(token, entry.key)) {
      found.add(entry.value);
    }
  }
  return found.length == 1 ? found.single : null;
}

String? _allergenNoun(String stem, Lexicon lexicon) {
  if (stem.length < 3) return null;
  final nouns = lexicon.of(LexiconCategory.allergenNounStems);
  // The linking s of a compound: "jordnöts-fri", "skaldjurs-fritt".
  final withoutLink = stem.endsWith('s')
      ? stem.substring(0, stem.length - 1)
      : null;
  for (final candidate in [stem, ?withoutLink]) {
    final hit = nouns[candidate] ?? nouns[stripDiacritics(candidate)];
    if (hit != null) return hit;
  }
  return _madeOfAllergen(stem, nouns);
}

final _madeOf = RegExp(
  r'^(.{3,}?)s?(?:produkt(?:er|erna|en)?|protein(?:er|et)?|pulver|pulvret)s?$',
);

/// "mjölkpulver", "jordnötsprodukter": the food in another form is the same
/// allergen.
String? _madeOfAllergen(String word, Map<String, String> nouns) {
  final food = _madeOf.firstMatch(word)?.group(1);
  return food == null ? null : nouns[food] ?? nouns[stripDiacritics(food)];
}
