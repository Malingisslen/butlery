/// Deterministic in-memory food/dish search terms for Swedish wish words
/// that have no dedicated tag in [ReservedTags] (BUT-2794).
///
/// Pure functions — zero I/O, zero Firestore reads. Only exact and
/// diacritic-stripped matching is used (no fuzzy Levenshtein) so unknown words
/// or misspelled allergy words never turn into false-positive dish filters.
library;

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/parser/text_normalizer.dart';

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
  'kikarter': 'kikärt',
  'linser': 'lins',
  'lins': 'lins',
  'bönor': 'bön',
  'bonor': 'bön',
  'svamp': 'svamp',
  'broccoli': 'broccoli',
  'spenat': 'spenat',
};

/// Looks up [token] in [foodSearchTerms] using exact and diacritic-stripped
/// matching only. Returns the canonical search term or null.
String? lookupFoodSearchTerm(String token) {
  final lower = token.toLowerCase();
  final exact = foodSearchTerms[lower];
  if (exact != null) return exact;
  final stripped = stripDiacritics(lower);
  if (stripped != lower) return foodSearchTerms[stripped];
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
