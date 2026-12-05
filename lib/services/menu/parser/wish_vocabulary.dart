/// Words the wish box reads on top of the base lexicon, and the Swedish
/// adjective forms every adjective gets by rule, so "asiatiska" and
/// "billigt" read like "asiatisk" and "billig" without a hand-written entry
/// per form. Allergy words are not here: their forms live in
/// `allergy_words.dart`, where each rule is tested for allergy safety.
library;

import 'package:butlery/services/menu/parser/lexicon_provider.dart';

/// "enkel" → enkla, enkelt; "billig" → billiga, billigt; "lättlagad" →
/// lättlagade, lättlagat; "mild" → milda, milt. Every form but the base.
Set<String> adjectiveForms(String base) {
  final forms = <String>{};
  if (base.length < 4) return forms;
  if (base.endsWith('el') || base.endsWith('en') || base.endsWith('er')) {
    forms.add('${base.substring(0, base.length - 2)}${base[base.length - 1]}a');
    forms.add('${base}t');
  } else if (base.endsWith('ad')) {
    forms.add('${base}e');
    forms.add('${base.substring(0, base.length - 1)}t');
  } else if (base.endsWith('ld') || base.endsWith('nd')) {
    forms.add('${base}a');
    forms.add('${base.substring(0, base.length - 1)}t');
  } else if (base.endsWith('t')) {
    forms.add('${base}a');
  } else {
    forms.add('${base}a');
    forms.add('${base}t');
  }
  return forms;
}

// base adjective -> canonical key, per category.
const _adjectiveThemes = {
  'enkel': 'enkel',
  'lättlagad': 'enkel',
  'billig': 'budgetvänlig',
  'mild': 'mild',
  'lyxig': 'lyxig',
  'proteinrik': 'proteinrik',
  'grönsaksrik': 'grönsaksrik',
  'frysbar': 'frysbar',
  'mysig': 'comfort-food',
  'barnvänlig': 'barnvänlig',
};

const _themes = {
  'storkok': 'storkok',
  'storkoka': 'storkok',
  'grönsaker': 'grönsaksrik',
  'plåtmat': 'plåtmat',
  'plåt': 'plåtmat',
  'comfort-food': 'comfort-food',
  'lyx': 'lyxig',
};

const _formats = {
  'hamburgare': 'hamburgare',
  'burgare': 'hamburgare',
  'köttbullar': 'köttbullar',
  'köttbulle': 'köttbullar',
  'plåtmat': 'plåtmat',
};

const _cuisines = {
  'thaimat': 'thailandsk',
};

const _dietary = {
  'vegetariskt': 'vegetarisk',
};

/// [base] with the wish vocabulary and adjective forms added; entries already
/// in [base] always win.
Map<LexiconCategory, Map<String, String>> withWishVocabulary(
  Map<LexiconCategory, Map<String, String>> base,
) {
  final out = {
    for (final e in base.entries) e.key: {...e.value},
  };
  void add(LexiconCategory c, String key, String value) {
    out.putIfAbsent(c, () => {}).putIfAbsent(key, () => value);
  }

  _themes.forEach((k, v) => add(LexiconCategory.themeStems, k, v));
  _formats.forEach((k, v) => add(LexiconCategory.formatStems, k, v));
  _cuisines.forEach((k, v) => add(LexiconCategory.cuisineStems, k, v));
  _dietary.forEach((k, v) => add(LexiconCategory.dietaryStems, k, v));

  for (final e in _adjectiveThemes.entries) {
    add(LexiconCategory.themeStems, e.key, e.value);
    for (final f in adjectiveForms(e.key)) {
      add(LexiconCategory.themeStems, f, e.value);
    }
  }

  // Adjective plurals of the cuisines and diets that have only the base and
  // the neuter form ("asiatisk", "asiatiskt").
  for (final cat in [
    LexiconCategory.cuisineStems,
    LexiconCategory.dietaryStems,
  ]) {
    final map = out[cat] ?? {};
    for (final e in map.entries.toList()) {
      if (e.key.endsWith('sk')) add(cat, '${e.key}a', e.value);
      if (e.key.endsWith('ig')) add(cat, '${e.key}a', e.value);
    }
  }
  return out;
}
