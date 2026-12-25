/// Shared low-level helpers for the parser sub-modules.
library;

import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/parser/text_normalizer.dart';

int skipSpaces(String s, int from) {
  int i = from;
  while (i < s.length && s[i] == ' ') {
    i++;
  }
  return i;
}

String? readWord(String s, int from) {
  final m = _wordRe.firstMatch(s.substring(from));
  return m?.group(0);
}

bool isWordChar(int code) {
  return (code >= 97 && code <= 122) ||
      (code >= 65 && code <= 90) ||
      (code >= 48 && code <= 57) ||
      code == 0xE5 ||
      code == 0xE4 ||
      code == 0xF6;
}

/// Exact → diacritic-stripped → Levenshtein ≤1 fallback lookup.
String? lexiconLookup(String token, Map<String, String> map) {
  final exact = map[token];
  if (exact != null) return exact;
  final stripped = stripDiacritics(token);
  if (stripped != token) {
    final s = map[stripped];
    if (s != null) return s;
  }
  return levenshtein1Lookup(token, map);
}

/// The diet [token] names. "Barnvänlig" is a look, not a demand on what is in
/// the food, so a slip in it is read either way.
String? dietLookup(String token, Lexicon lexicon) {
  final diets = lexicon.of(LexiconCategory.dietaryStems);
  final key = lexiconLookup(token, diets);
  if (key == null || key == childFriendlyKey || lexicon.guessesDemands) {
    return key;
  }
  if (diets.containsKey(token) || diets.containsKey(stripDiacritics(token))) {
    return key;
  }
  return diets.keys.any((word) => isWordFormOf(token, word)) ? key : null;
}

const childFriendlyKey = 'barnvänlig';

/// Whether [a] and [b] differ in their endings only: "gravida", "gravid".
bool isWordFormOf(String a, String b) => _bare(a) == _bare(b);

String _bare(String word) => word.replaceFirst(_formEndings, '');

final _formEndings = RegExp(r'(?:a|e|t|s|n|ts|as)$');

final _wordRe = RegExp(r'^[a-zåäö]+');

/// [digits] as a number, or null when it is longer than any count or time a
/// wish can mean. Null is reported as not understood, never read as something
/// else, and int.parse would throw on it.
int? readWishNumber(String digits) =>
    digits.length > 4 ? null : int.tryParse(digits);

final _digitOnlyRe = RegExp(r'^\d+$');

/// Whether [token] is a number the parser can read; an unreadable one is worth
/// telling the user about.
bool isReadableNumber(String token) =>
    _digitOnlyRe.hasMatch(token) && readWishNumber(token) != null;

/// Words that make what they stand beside a wish rather than a demand.
const preferenceWords = {'helst', 'gärna', 'garna'};

/// Words that say "this many or more": a demand, not a wish.
const floorWords = {'minst', 'åtminstone', 'atminstone'};

final preferenceRe = RegExp(
  '(?<![a-zåäö])(?:${preferenceWords.join('|')})(?![a-zåäö])',
);

final _leadingPreferenceRe = RegExp(
  '^(?:(?:${[...preferenceWords, ...floorWords].join('|')})'
  r'(?![a-zåäö])\s*)+',
);

/// [text] without the preference and floor words it starts with. They hide the
/// count after them: "minst 2 vegetariska" is two dishes.
({bool any, bool soft, String rest}) takeLeadingPreference(String text) {
  final trimmed = text.trim();
  final m = _leadingPreferenceRe.firstMatch(trimmed);
  if (m == null) return (any: false, soft: false, rest: trimmed);
  return (
    any: true,
    soft: preferenceRe.hasMatch(m.group(0)!),
    rest: trimmed.substring(m.end).trim(),
  );
}

/// Whether [before], the text in front of a dish, ends with "gärna" or
/// "helst".
bool endsWithPreference(String before) =>
    preferenceWords.contains(before.trimRight().split(' ').last);

/// What people call the whole week's plan: "en vegetarisk veckomeny".
const weekMenuWords = {
  'veckomeny',
  'veckomenyn',
  'meny',
  'menyn',
  'matsedel',
  'matsedeln',
};

/// Words that carry no constraint of their own, so they are never reported as
/// not understood.
const wishStopWords = {
  'och',
  'eller',
  'samt',
  'plus',
  'som',
  'ska',
  'vara',
  'är',
  'ar',
  'en',
  'ett',
  'med',
  'till',
  'för',
  'for',
  'av',
  'i',
  'på',
  'pa',
  'denna',
  'vecka',
  'veckan',
  ...weekMenuWords,
  ...preferenceWords,
  ...floorWords,
  'dagar',
  'dag',
  // Spoken-register correction markers: an unresolved stray marker (no
  // same-vocabulary pair for last-wins) carries no constraint meaning and
  // must not pollute the not-understood trace. Deliberately NOT included:
  // 'vänta'/'jag'/'menar' — they carry meaning in typed prompts ("vänta med
  // fisken till fredag") and suppressing them would hide legitimate
  // not-understood feedback.
  'nej',
  'förlåt',
  'ursäkta',
};
