/// Shared low-level helpers for the parser sub-modules.
library;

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

final _wordRe = RegExp(r'^[a-zåäö]+');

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
  'helst',
  'gärna',
  'garna',
  'minst',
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
