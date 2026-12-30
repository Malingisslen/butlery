/// Deterministic in-memory food/dish search terms for Swedish wish words
/// that have no dedicated tag in [ReservedTags] (BUT-2794).
///
/// Pure functions — zero I/O, zero Firestore reads. Only exact and
/// diacritic-stripped matching is used (no fuzzy Levenshtein) so unknown words
/// or misspelled allergy words never turn into false-positive dish filters.
library;

import 'package:butlery/constants/known_ingredients.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/parser/allergy_words.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/parser_utils.dart';
import 'package:butlery/services/menu/parser/text_normalizer.dart';
import 'package:butlery/services/search/denied_food.dart';
import 'package:butlery/services/search/plain_wish.dart';
import 'package:butlery/services/search/wish_text.dart';

/// Canonical search stems for common Swedish base foods and dishes that have
/// no dedicated tag in the tagger's `ReservedTags`.
const Map<String, String> foodSearchTerms = {
  'köttfärs': 'köttfärs',
  'kottfars': 'köttfärs',
  'köttfärssås': 'köttfärssås',
  'kottfarssas': 'köttfärssås',
  'färs': 'färs',
  'fars': 'färs',
  'korv': 'korv',
  'korvar': 'korv',
  'falukorv': 'falukorv',
  'prinskorv': 'prinskorv',
  'halloumi': 'halloumi',
  'bacon': 'bacon',
  'skinka': 'skinka',
  'fläskfilé': 'fläskfilé',
  'flaskfile': 'fläskfilé',
  'entrecote': 'entrecote',
  'entrecôte': 'entrecote',
  'kebab': 'kebab',
  'falafel': 'falafel',
  'hummus': 'hummus',
  'pesto': 'pesto',
  'ramen': 'ramen',
  'gnocchi': 'gnocchi',
  'carbonara': 'carbonara',
  'bolognese': 'bolognese',
  'stroganoff': 'stroganoff',
  'gulasch': 'gulasch',
  'paella': 'paella',
  'fajitas': 'fajitas',
  'quesadilla': 'quesadilla',
  'nachos': 'nachos',
  'kikärter': 'kikärt',
  'kikärtor': 'kikärt',
  'kikarter': 'kikärt',
  'kikartor': 'kikärt',
  'linser': 'lins',
  'lins': 'lins',
  'bönor': 'bön',
  'bonor': 'bön',
  'svamp': 'svamp',
  'broccoli': 'broccoli',
  'spenat': 'spenat',
  'avokado': 'avokado',
  'blomkål': 'blomkål',
  'blomkal': 'blomkål',
  'sötpotatis': 'sötpotatis',
  'sotpotatis': 'sötpotatis',
  'köttbullar': 'köttbull',
  'kottbullar': 'köttbull',
  'köttbulle': 'köttbull',
  'fetaost': 'fetaost',
  'sparris': 'sparris',
  'zucchini': 'zucchini',
  'squash': 'squash',
  'aubergine': 'aubergine',
  'vitkål': 'vitkål',
  'vitkal': 'vitkål',
  'morot': 'morot',
  'morötter': 'moröt',
  'morotter': 'moröt',
  'rödbeta': 'rödbet',
  'rödbetor': 'rödbet',
  'rodbetor': 'rödbet',
  'palsternacka': 'palsternack',
  'majs': 'majs',
  'ärtor': 'ärt',
  'artor': 'ärt',
  'grönkål': 'grönkål',
  'gronkal': 'grönkål',
  'ruccola': 'ruccola',
  'quinoa': 'quinoa',
  'couscous': 'couscous',
  'bulgur': 'bulgur',
  'tortilla': 'tortilla',
  'gnudi': 'gnudi',
  'lasagnette': 'lasagnette',
};

final Map<String, String> _foldedAllergenNouns = DeniedFood.allergenNouns(
  CodeLexiconProvider.lexicon,
);

/// Non-risk Swedish ingredient names derived from [KnownIngredients.vegetables]
/// so common food words (e.g. `sparris`, `zucchini`, `aubergine`, `avokado`,
/// `blomkål`, `sötpotatis`) work via in-memory search without hardcoding every
/// vegetable. Risk foods / allergens (e.g. `selleri`, `lupin`) are filtered out.
final Set<String> _knownSafeVegetables = {
  for (final name in KnownIngredients.vegetables)
    if (!name.contains(' ') &&
        name.length >= 4 &&
        !PlainWish.isRiskFood(WishText.fold(name), _foldedAllergenNouns) &&
        DeniedFood.allergenNamed(WishText.fold(name), _foldedAllergenNouns) ==
            null)
      WishText.fold(name),
};

/// Looks up [token] in [foodSearchTerms] (and non-risk
/// [KnownIngredients.vegetables]) using exact and diacritic-stripped matching
/// only. Returns the canonical search term or null.
String? lookupFoodSearchTerm(String token) {
  final lower = token.toLowerCase();
  final exact = foodSearchTerms[lower];
  if (exact != null) return exact;
  final stripped = stripDiacritics(lower);
  if (stripped != lower) {
    final s = foodSearchTerms[stripped];
    if (s != null) return s;
  }
  if (lower.length < 4 ||
      wishStopWords.contains(lower) ||
      looksLikeAllergyWord(lower)) {
    return null;
  }
  final folded = WishText.fold(lower);
  if (PlainWish.isRiskFood(folded, _foldedAllergenNouns)) return null;
  if (DeniedFood.allergenNamed(folded, _foldedAllergenNouns) != null) {
    return null;
  }
  if (_knownSafeVegetables.contains(folded)) return lower;
  return null;
}

final RegExp _nonLetterRe = RegExp(r'[^a-zåäöéèüñ]+');

Iterable<String> _tokens(String text) =>
    text.toLowerCase().split(_nonLetterRe).where((t) => t.isNotEmpty);

bool _tokenMatches(String token, String term) {
  if (token == term) return true;
  if (term.length >= 4 && token.startsWith(term)) return true;
  return false;
}

/// Returns true if [recipe] matches [term] in its title or any ingredient line.
/// Runs strictly in memory on already-loaded recipe data (0 Firestore reads).
bool recipeMatchesSearchTerm(Recipe recipe, String term) {
  final t = term.toLowerCase();
  if (t.isEmpty) return false;
  if (recipe.tagResult?.tags.contains(t) ?? false) return true;
  for (final tok in _tokens(recipe.title)) {
    if (_tokenMatches(tok, t)) return true;
  }
  for (final line in recipe.ingredients) {
    for (final tok in _tokens(line)) {
      if (_tokenMatches(tok, t)) return true;
    }
  }
  return false;
}
